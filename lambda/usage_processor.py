import json
import gzip
import base64
import boto3
import os

from datetime import datetime, timedelta
from botocore.exceptions import ClientError

dynamodb = boto3.resource("dynamodb")
cloudwatch = boto3.client("cloudwatch")
eventbridge = boto3.client("events")

LEDGER_TABLE = os.environ["LEDGER_TABLE"]
EVENTS_TABLE = os.environ["EVENTS_TABLE"]
BUDGET_TABLE = os.environ["BUDGET_TABLE"]

ledger = dynamodb.Table(LEDGER_TABLE)
events_table = dynamodb.Table(EVENTS_TABLE)
budgets = dynamodb.Table(BUDGET_TABLE)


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

        events_table.put_item(
            Item={
                "record_id": record_id,
                "expiry": expiry
            },
            ConditionExpression=
            "attribute_not_exists(record_id)"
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

    # Get budget first (needed for ledger update)
    budget_item = budgets.get_item(
        Key={"entity_id": user}
    ).get("Item", {})

    user_budget = int(
        budget_item.get("budget", 0)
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

              budget =
                if_not_exists(budget,:budget),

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