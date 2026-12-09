import json
import os
import boto3

from datetime import datetime
from boto3.dynamodb.conditions import Attr
from botocore.exceptions import ClientError

dynamodb = boto3.resource("dynamodb")
iam = boto3.client("iam")
sns = boto3.client("sns")

LEDGER_TABLE = os.environ["LEDGER_TABLE"]
SNS_TOPIC_ARN = os.environ["SNS_TOPIC_ARN"]

ledger = dynamodb.Table(LEDGER_TABLE)

POLICY_NAME = "aflac-bedrock-quota-exceeded"


def lambda_handler(event, context):
    """
    Triggered from EventBridge when CloudWatch alarm enters ALARM state.
    Finds users in the current period that exceeded their budget and blocks them.
    """

    print("Received event:")
    print(json.dumps(event))

    current_period = datetime.utcnow().strftime("%Y-%m")

    response = ledger.scan(
        FilterExpression=Attr("blocked").ne(True)
    )

    items = response.get("Items", [])

    while "LastEvaluatedKey" in response:
        response = ledger.scan(
            FilterExpression=Attr("blocked").ne(True),
            ExclusiveStartKey=response["LastEvaluatedKey"]
        )
        items.extend(response.get("Items", []))

    for item in items:

        if item.get("period") != current_period:
            continue

        user = item["entity_id"]

        used = int(
            item.get(
                "total_tokens",
                0
            )
        )

        budget = int(
            item.get(
                "budget",
                0
            )
        )

        if budget <= 0:
            continue

        percent_used = (used / budget) * 100

        if percent_used < 100:
            continue

        enforce_user(
            user=user,
            used=used,
            budget=budget,
            period=current_period
        )

    return {
        "statusCode": 200
    }


def enforce_user(user, used, budget, period):

    try:

        policy = {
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

        iam.put_user_policy(
            UserName=user,
            PolicyName=POLICY_NAME,
            PolicyDocument=json.dumps(policy)
        )

        print(
            f"Applied deny policy to {user}"
        )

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
            ExpressionAttributeValues={
                ":true": True,
                ":timestamp": datetime.utcnow().isoformat(),
                ":reason": "QuotaExceeded"
            }
        )

        sns.publish(
            TopicArn=SNS_TOPIC_ARN,
            Subject=f"Bedrock Quota Exceeded - {user}",
            Message=f"""
User: {user}

Quota exceeded.

Used Tokens: {used:,}
Allowed Tokens: {budget:,}

AWS Bedrock access has been blocked.

Policy Applied:
{POLICY_NAME}

Timestamp:
{datetime.utcnow().strftime('%Y-%m-%d %H:%M:%S UTC')}
"""
        )

        print(
            f"Notification sent for {user}"
        )

    except ClientError as e:

        print(
            f"Failed to block {user}: "
            f"{str(e)}"
        )

        raise
