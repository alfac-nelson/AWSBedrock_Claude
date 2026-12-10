import json
import gzip
import base64
import boto3
import os

from datetime import datetime, timedelta
from botocore.exceptions import ClientError

dynamodb = boto3.resource("dynamodb")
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

    period = datetime.utcnow().strftime(
        "%Y-%m"
    )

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

    user_budget = int(
        ledger.get_item(
            Key={"entity_id": user, "period": "BUDGET"}
        ).get("Item", {}).get("budget", 0)
    )

    ledger.update_item(
        Key={
            "entity_id": user,
            "period": period
        },
        UpdateExpression="""
            SET
              input_tokens =
                if_not_exists(input_tokens,:z)
                + :i,

              output_tokens =
                if_not_exists(output_tokens,:z)
                + :o,

              cache_read_tokens =
                if_not_exists(cache_read_tokens,:z)
                + :cr,

              cache_write_tokens =
                if_not_exists(cache_write_tokens,:z)
                + :cw,

              budget = :budget,

              total_tokens =
                if_not_exists(total_tokens,:z)
                + :t
        """,

        ExpressionAttributeValues={
            ":budget": user_budget,
            ":z": 0,
            ":i": input_tokens,
            ":o": output_tokens,
            ":cr": cache_read_tokens,
            ":cw": cache_write_tokens,
            ":t": total
        }
    )

    usage = ledger.get_item(
        Key={
            "entity_id": user,
            "period": period
        }
    ).get("Item", {})

    used = int(
        usage.get(
            "total_tokens",
            0
        )
    )

    if user_budget == 0:
        return

    percent = round(
        (used / user_budget) * 100,
        2
    )

    cloudwatch.put_metric_data(
        Namespace="BedrockQuota",
        MetricData=[
            {
                "MetricName":
                "UserPercentUsed",
                "Dimensions": [
                    {
                        "Name": "User",
                        "Value": user
                    }
                ],
                "Value": percent
            }
        ]
    )

    if used >= user_budget:
        block_user(
            user=user,
            period=period,
            used=used,
            budget=user_budget
        )


def block_user(user, period, used, budget):

    iam.put_user_policy(
        UserName=user,
        PolicyName=POLICY_NAME,
        PolicyDocument=json.dumps(DENY_POLICY)
    )

    try:

        ledger.update_item(
            Key={
                "entity_id": user,
                "period": period
            },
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
                ":reason": "QuotaExceeded"
            }
        )

    except ClientError as e:

        if (
            e.response["Error"]["Code"]
            == "ConditionalCheckFailedException"
        ):
            return

        raise

    sns.publish(
        TopicArn=SNS_TOPIC_ARN,
        Subject=f"Bedrock Quota Exceeded - {user}",
        Message=f"""
User: {user}

Quota exceeded.

Used Tokens: {used:,}
Allowed Tokens: {budget:,}

AWS Bedrock access has been blocked.
Ask the admin to raise the budget to restore access.

Timestamp:
{datetime.utcnow().strftime('%Y-%m-%d %H:%M:%S UTC')}
"""
    )
