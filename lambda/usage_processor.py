import json
import gzip
import base64
import boto3
import os

from datetime import datetime, timedelta
from botocore.exceptions import ClientError

dynamodb = boto3.resource("dynamodb")
dynamodb_client = boto3.client("dynamodb")
cloudwatch = boto3.client("cloudwatch")
iam = boto3.client("iam")
sns = boto3.client("sns")

LEDGER_TABLE = os.environ["LEDGER_TABLE"]
SNS_TOPIC_ARN = os.environ["SNS_TOPIC_ARN"]

ledger = dynamodb.Table(LEDGER_TABLE)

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

def lambda_handler(event, context):

    payload = json.loads(
        gzip.decompress(
            base64.b64decode(
                event["awslogs"]["data"]
            )
        )
    )

    for log_event in payload["logEvents"]:

        process_record(log_event["id"], log_event)

    return {"statusCode": 200}


def typed(key):
    return {k: {"S": v} for k, v in key.items()}


def count_usage(record_id, user, team_id, month, tokens):

    expiry = int(
        (
            datetime.utcnow() +
            timedelta(days=32)
        ).timestamp()
    )

    user_key = profile_key(user)
    team_key = profile_key(f"TEAM#{team_id}") if team_id else None

    for _ in range(3):

        items = [
            {
                "Put": {
                    "TableName": LEDGER_TABLE,
                    "Item": {
                        "entity_id": {"S": f"EVENT#{record_id}"},
                        "period": {"S": "EVENT"},
                        "expiry": {"N": str(expiry)}
                    },
                    "ConditionExpression":
                    "attribute_not_exists(entity_id)"
                }
            },
            {
                "Update": {
                    "TableName": LEDGER_TABLE,
                    "Key": typed(user_key),
                    "UpdateExpression":
                    "ADD invocations :one, total_tokens :t",
                    "ConditionExpression": "usage_month = :m",
                    "ExpressionAttributeValues": {
                        ":one": {"N": "1"},
                        ":t": {"N": str(tokens)},
                        ":m": {"S": month}
                    }
                }
            }
        ]

        if team_key:
            items.append({
                "Update": {
                    "TableName": LEDGER_TABLE,
                    "Key": typed(team_key),
                    "UpdateExpression": "ADD total_tokens :t",
                    "ConditionExpression": "usage_month = :m",
                    "ExpressionAttributeValues": {
                        ":t": {"N": str(tokens)},
                        ":m": {"S": month}
                    }
                }
            })

        try:

            dynamodb_client.transact_write_items(
                TransactItems=items
            )

            return True

        except ClientError as e:

            if (
                e.response["Error"]["Code"]
                != "TransactionCanceledException"
            ):
                raise

            reasons = [
                r.get("Code")
                for r in e.response.get("CancellationReasons", [])
            ]

            if reasons and reasons[0] == "ConditionalCheckFailed":
                return False

            roll_over(user_key, month)

            if team_key:
                roll_over(team_key, month)

    raise RuntimeError(f"Could not count record {record_id}")


def profile_key(entity_id):
    return {"entity_id": entity_id, "period": "PROFILE"}


def current_month():
    return datetime.utcnow().strftime("%Y-%m")


def describe(tokens):
    return f"{tokens:,} tokens"


def process_record(record_id, log_event):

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

    team_id = profile.get("team_id")

    if team_id and "budget_tokens" not in ledger.get_item(
        Key=profile_key(f"TEAM#{team_id}")
    ).get("Item", {}):
        team_id = None

    if not count_usage(record_id, user, team_id, month, total):
        return

    updated = ledger.get_item(Key=key, ConsistentRead=True)["Item"]
    used = updated.get("total_tokens", 0)

    if team_id:
        report_team(team_id)

    print(json.dumps({
        "user": user,
        "team": team_id,
        "invocations": int(updated.get("invocations", 0)),
        "total_tokens": int(used),
        "user_allowed": int(budget),
        "usage": f"{int(used)}/{int(budget)}",
        "input_tokens": input_tokens,
        "output_tokens": output_tokens,
        "cache_read_tokens": cache_read_tokens,
        "cache_write_tokens": cache_write_tokens
    }))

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

    publish_blocked(user, bool(profile.get("blocked")))

    if used >= budget:
        block_user(user=user, used=used, budget=budget, reason="QuotaExceeded")


def roll_over(key, month):

    try:

        ledger.update_item(
            Key=key,
            UpdateExpression="""
                SET
                  usage_month = :m,
                  invocations = :z,
                  total_tokens = :z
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


def report_team(team_id):

    key = profile_key(f"TEAM#{team_id}")
    team = ledger.get_item(Key=key, ConsistentRead=True).get("Item")

    if not team or "budget_tokens" not in team:
        return

    team_used = team.get("total_tokens", 0)
    team_budget = team["budget_tokens"]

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
            },
            {
                "MetricName": "TeamPercentUsed",
                "Dimensions": [{"Name": "Team", "Value": team_id}],
                "Value": float(round(team_used / team_budget * 100, 2))
                if team_budget else 0.0
            }
        ]
    )

    publish_blocked(f"TEAM#{team_id}", bool(team.get("blocked")))

    if team_budget and team_used >= team_budget:
        block_team(
            team_id=team_id,
            used=team_used,
            budget=team_budget,
            members=team.get("members", [])
        )

    for member in team.get("members", []):
        print(json.dumps({
            "user": member,
            "team": team_id,
            "team_usage": f"{int(team_used)}/{int(team_budget)}"
        }))


def publish_blocked(entity_id, blocked):

    if entity_id.startswith("TEAM#"):
        dimension = {"Name": "Team", "Value": entity_id[len("TEAM#"):]}
    else:
        dimension = {"Name": "User", "Value": entity_id}

    cloudwatch.put_metric_data(
        Namespace="BedrockQuota",
        MetricData=[
            {
                "MetricName": "Blocked",
                "Dimensions": [dimension],
                "Value": 1.0 if blocked else 0.0
            }
        ]
    )


def block_team(team_id, used, budget, members):

    try:

        ledger.update_item(
            Key=profile_key(f"TEAM#{team_id}"),
            UpdateExpression="SET blocked = :true",
            ConditionExpression=
            "attribute_not_exists(blocked) OR blocked = :false",
            ExpressionAttributeValues={
                ":true": True,
                ":false": False
            }
        )

    except ClientError as e:

        if (
            e.response["Error"]["Code"]
            == "ConditionalCheckFailedException"
        ):
            return

        raise

    publish_blocked(f"TEAM#{team_id}", True)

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
            UpdateExpression="SET blocked = :true",
            ConditionExpression=
            "attribute_not_exists(blocked) OR blocked = :false",
            ExpressionAttributeValues={
                ":true": True,
                ":false": False
            }
        )

    except ClientError as e:

        if (
            e.response["Error"]["Code"]
            == "ConditionalCheckFailedException"
        ):
            return

        raise

    publish_blocked(user, True)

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
