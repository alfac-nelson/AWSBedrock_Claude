import json
import gzip
import base64
import boto3
import os

from datetime import datetime, timedelta
from decimal import Decimal
from botocore.exceptions import ClientError

dynamodb = boto3.resource("dynamodb")
cloudwatch = boto3.client("cloudwatch")
iam = boto3.client("iam")
sns = boto3.client("sns")

LEDGER_TABLE = os.environ["LEDGER_TABLE"]
SNS_TOPIC_ARN = os.environ["SNS_TOPIC_ARN"]

ledger = dynamodb.Table(LEDGER_TABLE)

CONFIG_KEY = {"entity_id": "CONFIG", "period": "SETTINGS"}

POLICY_NAME = "aflac-bedrock-quota-exceeded"

DENY_POLICY = {
    "Version": "2012-10-17",
    "Statement": [
        {
            "Effect": "Deny",
            "Action": [
                "bedrock:InvokeModel",
                "bedrock:InvokeModelWithResponseStream"
            ],
            "Resource": "*"
        }
    ]
}

CURRENCY_CODE = None
COST_PER_TOKEN = None


def lambda_handler(event, context):

    global CURRENCY_CODE, COST_PER_TOKEN

    config = ledger.get_item(Key=CONFIG_KEY)["Item"]
    CURRENCY_CODE = config["currency_code"]
    COST_PER_TOKEN = Decimal(str(config["cost_per_token"]))

    payload = json.loads(
        gzip.decompress(
            base64.b64decode(
                event["awslogs"]["data"]
            )
        )
    )

    for log_event in payload["logEvents"]:

        record_id = log_event["id"]

        if not acquire_record(record_id):
            continue

        process_record(log_event)

    return {"statusCode": 200}


def acquire_record(record_id):

    expiry = int(
        (
            datetime.utcnow() +
            timedelta(days=32)
        ).timestamp()
    )

    try:

        ledger.put_item(
            Item={
                "entity_id": f"EVENT#{record_id}",
                "period": "EVENT",
                "expiry": expiry
            },
            ConditionExpression=
            "attribute_not_exists(entity_id)"
        )

        return True

    except ClientError as e:

        if (
            e.response["Error"]["Code"]
            == "ConditionalCheckFailedException"
        ):
            return False

        raise


def profile_key(entity_id):
    return {"entity_id": entity_id, "period": "PROFILE"}


def current_month():
    return datetime.utcnow().strftime("%Y-%m")


def describe(tokens):
    return f"{tokens:,} tokens ({tokens * COST_PER_TOKEN:,.2f} {CURRENCY_CODE})"


def process_record(log_event):

    message = json.loads(
        log_event["message"]
    )

    arn = (
        message.get("identity", {})
               .get("arn", "")
    )

    if not arn:
        return

    user = arn.split("/")[-1]
    month = current_month()

    input_tokens = int(
        message.get("input", {})
               .get("inputTokenCount", 0)
    )

    output_tokens = int(
        message.get("output", {})
               .get("outputTokenCount", 0)
    )

    usage = message.get("usage", {})

    cache_read_tokens = int(
        usage.get(
            "cacheReadInputTokens",
        0
        )
    )
    cache_write_tokens = int(
        usage.get(
            "cacheWriteInputTokens",
            0
        )
    )

    total = (
        input_tokens
        + output_tokens
        + cache_read_tokens
        + cache_write_tokens
    )

    key = profile_key(user)
    profile = ledger.get_item(Key=key).get("Item")

    if not profile or "budget_tokens" not in profile:
        block_user(user=user, used=0, budget=0, reason="UnknownUser")
        return

    budget = profile["budget_tokens"]

    if budget == 0:
        return

    roll_over(key, month)

    updated = ledger.update_item(
        Key=key,
        UpdateExpression="""
            SET currency_code = :cur
            ADD
              input_tokens :i,
              output_tokens :o,
              cache_read_tokens :cr,
              cache_write_tokens :cw,
              total_tokens :t
        """,
        ExpressionAttributeValues={
            ":cur": CURRENCY_CODE,
            ":i": input_tokens,
            ":o": output_tokens,
            ":cr": cache_read_tokens,
            ":cw": cache_write_tokens,
            ":t": total
        },
        ReturnValues="ALL_NEW"
    )["Attributes"]

    used = updated.get("total_tokens", 0)

    ledger.update_item(
        Key=key,
        UpdateExpression="SET total_cost = :c",
        ExpressionAttributeValues={":c": used * COST_PER_TOKEN}
    )

    cloudwatch.put_metric_data(
        Namespace="BedrockQuota",
        MetricData=[
            {
                "MetricName": "UserPercentUsed",
                "Dimensions": [{"Name": "User", "Value": user}],
                "Value": float(round(used / budget * 100, 2))
            },
            {
                "MetricName": "UserBudgetTokens",
                "Dimensions": [{"Name": "User", "Value": user}],
                "Value": float(budget)
            }
        ]
    )

    if used >= budget:
        block_user(user=user, used=used, budget=budget, reason="QuotaExceeded")

    team_id = profile.get("team_id")

    if team_id:
        charge_team(team_id, month, total)


def roll_over(key, month):

    try:

        ledger.update_item(
            Key=key,
            UpdateExpression="""
                SET
                  usage_month = :m,
                  input_tokens = :z,
                  output_tokens = :z,
                  cache_read_tokens = :z,
                  cache_write_tokens = :z,
                  total_tokens = :z,
                  total_cost = :z
            """,
            ConditionExpression=
            "attribute_not_exists(usage_month) OR usage_month <> :m",
            ExpressionAttributeValues={
                ":m": month,
                ":z": 0
            }
        )

    except ClientError as e:

        if (
            e.response["Error"]["Code"]
            == "ConditionalCheckFailedException"
        ):
            return

        raise


def charge_team(team_id, month, tokens):

    key = profile_key(f"TEAM#{team_id}")
    team = ledger.get_item(Key=key).get("Item")

    if not team or "budget_tokens" not in team:
        return

    roll_over(key, month)

    updated = ledger.update_item(
        Key=key,
        UpdateExpression="SET currency_code = :cur ADD total_tokens :t",
        ExpressionAttributeValues={":cur": CURRENCY_CODE, ":t": tokens},
        ReturnValues="ALL_NEW"
    )["Attributes"]

    team_used = updated["total_tokens"]
    team_budget = team["budget_tokens"]

    ledger.update_item(
        Key=key,
        UpdateExpression="SET total_cost = :c",
        ExpressionAttributeValues={":c": team_used * COST_PER_TOKEN}
    )

    cloudwatch.put_metric_data(
        Namespace="BedrockQuota",
        MetricData=[
            {
                "MetricName": "TeamUsageTokens",
                "Dimensions": [{"Name": "Team", "Value": team_id}],
                "Value": float(team_used)
            },
            {
                "MetricName": "TeamBudgetTokens",
                "Dimensions": [{"Name": "Team", "Value": team_id}],
                "Value": float(team_budget)
            }
        ]
    )

    if team_budget and team_used >= team_budget:
        block_team(
            team_id=team_id,
            used=team_used,
            budget=team_budget,
            members=team.get("members", [])
        )


def block_team(team_id, used, budget, members):

    try:

        ledger.update_item(
            Key=profile_key(f"TEAM#{team_id}"),
            UpdateExpression="SET blocked = :true, blocked_at = :timestamp",
            ConditionExpression=
            "attribute_not_exists(blocked) OR blocked = :false",
            ExpressionAttributeValues={
                ":true": True,
                ":false": False,
                ":timestamp": datetime.utcnow().isoformat()
            }
        )

    except ClientError as e:

        if (
            e.response["Error"]["Code"]
            == "ConditionalCheckFailedException"
        ):
            return

        raise

    for member in members:
        block_user(
            user=member,
            used=used,
            budget=budget,
            reason="TeamQuotaExceeded"
        )


def block_user(user, used, budget, reason):

    try:
        iam.put_user_policy(
            UserName=user,
            PolicyName=POLICY_NAME,
            PolicyDocument=json.dumps(DENY_POLICY)
        )
    except ClientError as e:
        if e.response["Error"]["Code"] == "NoSuchEntity":
            print(f"Cannot block {user}: not an IAM user")
            return
        raise

    try:

        ledger.update_item(
            Key=profile_key(user),
            UpdateExpression="""
                SET
                    blocked = :true,
                    blocked_at = :timestamp,
                    block_reason = :reason
            """,
            ConditionExpression=
            "attribute_not_exists(blocked) OR blocked = :false",
            ExpressionAttributeValues={
                ":true": True,
                ":false": False,
                ":timestamp": datetime.utcnow().isoformat(),
                ":reason": reason
            }
        )

    except ClientError as e:

        if (
            e.response["Error"]["Code"]
            == "ConditionalCheckFailedException"
        ):
            return

        raise

    if reason == "UnknownUser":
        subject = f"Bedrock Access Blocked - Unknown Caller {user}"
        body = (
            f"No budget is set for {user}.\n"
            "AWS Bedrock access has been blocked."
        )
    elif reason == "TeamQuotaExceeded":
        subject = f"Bedrock Team Quota Exceeded - {user}"
        body = (
            f"Team used: {describe(used)}\n"
            f"Team allowed: {describe(budget)}\n\n"
            "AWS Bedrock access has been blocked for all team members.\n"
            "Ask the admin to raise the team budget to restore access."
        )
    else:
        subject = f"Bedrock Quota Exceeded - {user}"
        body = (
            f"Used: {describe(used)}\n"
            f"Allowed: {describe(budget)}\n\n"
            "AWS Bedrock access has been blocked.\n"
            "Ask the admin to raise the budget to restore access."
        )

    sns.publish(
        TopicArn=SNS_TOPIC_ARN,
        Subject=subject,
        Message=f"User: {user}\n\n{body}\n\nTimestamp: {datetime.utcnow().strftime('%Y-%m-%d %H:%M:%S UTC')}"
    )
