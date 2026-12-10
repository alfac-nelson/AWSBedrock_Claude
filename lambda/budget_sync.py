import os

from datetime import datetime

import boto3
from boto3.dynamodb.types import TypeDeserializer
from botocore.exceptions import ClientError

dynamodb = boto3.resource("dynamodb")
iam = boto3.client("iam")
sns = boto3.client("sns")
cloudwatch = boto3.client("cloudwatch")
deserializer = TypeDeserializer()

LEDGER_TABLE = os.environ["LEDGER_TABLE"]
SNS_TOPIC_ARN = os.environ["SNS_TOPIC_ARN"]
ledger = dynamodb.Table(LEDGER_TABLE)

POLICY_NAME = "aflac-bedrock-quota-exceeded"


def lambda_handler(event, context):

    for record in event["Records"]:

        if record["eventName"] not in ("INSERT", "MODIFY"):
            continue

        image = {
            key: deserializer.deserialize(value)
            for key, value in record["dynamodb"]["NewImage"].items()
        }

        if image.get("period") != "BUDGET":
            continue

        sync_budget(
            user=image["entity_id"],
            budget=int(image.get("budget", 0))
        )

    return {"statusCode": 200}


def sync_budget(user, budget):

    if budget <= 0:
        return

    period = datetime.utcnow().strftime("%Y-%m")
    key = {"entity_id": user, "period": period}

    usage = ledger.get_item(Key=key).get("Item")

    if not usage:
        return

    ledger.update_item(
        Key=key,
        UpdateExpression="SET budget = :b",
        ExpressionAttributeValues={":b": budget}
    )

    used = int(usage.get("total_tokens", 0))

    cloudwatch.put_metric_data(
        Namespace="BedrockQuota",
        MetricData=[
            {
                "MetricName": "UserPercentUsed",
                "Dimensions": [{"Name": "User", "Value": user}],
                "Value": round((used / budget) * 100, 2)
            }
        ]
    )

    if not usage.get("blocked") or used >= budget:
        return

    try:
        iam.delete_user_policy(
            UserName=user,
            PolicyName=POLICY_NAME
        )
    except ClientError as e:
        if e.response["Error"]["Code"] != "NoSuchEntity":
            raise

    ledger.update_item(
        Key=key,
        UpdateExpression=
        "SET blocked = :false, restored_at = :t, restore_reason = :r",
        ExpressionAttributeValues={
            ":false": False,
            ":t": datetime.utcnow().isoformat(),
            ":r": "BudgetIncreased"
        }
    )

    sns.publish(
        TopicArn=SNS_TOPIC_ARN,
        Subject=f"Bedrock Access Restored - {user}",
        Message=f"""
User: {user}

Budget increased to {budget:,} tokens.
Used Tokens: {used:,}

AWS Bedrock access has been restored.

Timestamp:
{datetime.utcnow().strftime('%Y-%m-%d %H:%M:%S UTC')}
"""
    )
