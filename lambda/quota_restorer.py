import os
import boto3

from datetime import datetime
from boto3.dynamodb.conditions import Attr
from botocore.exceptions import ClientError

dynamodb = boto3.resource("dynamodb")
iam = boto3.client("iam")

LEDGER_TABLE = os.environ["LEDGER_TABLE"]

ledger = dynamodb.Table(
    LEDGER_TABLE
)

POLICY_NAME = (
    "aflac-bedrock-quota-exceeded"
)


def lambda_handler(event, context):
    """
    Triggered monthly by EventBridge.

    Removes all active quota blocks
    and resets blocked state.
    """

    response = ledger.scan(
        FilterExpression=
        Attr("blocked").eq(True)
    )

    blocked_items = response.get(
        "Items",
        []
    )

    while "LastEvaluatedKey" in response:

        response = ledger.scan(
            FilterExpression=
            Attr("blocked").eq(True),

            ExclusiveStartKey=
            response["LastEvaluatedKey"]
        )

        blocked_items.extend(
            response.get(
                "Items",
                []
            )
        )

    print(
        f"Found {len(blocked_items)} "
        "blocked entries"
    )

    for item in blocked_items:

        restore_user(item)

    return {
        "statusCode": 200,
        "users_restored":
        len(blocked_items)
    }


def restore_user(item):

    user = item["entity_id"]
    period = item["period"]

    try:

        try:

            iam.delete_user_policy(
                UserName=user,
                PolicyName=POLICY_NAME
            )

            print(
                f"Removed deny policy "
                f"from {user}"
            )

        except ClientError as e:

            if (
                e.response["Error"]["Code"]
                != "NoSuchEntity"
            ):
                raise

        ledger.update_item(
            Key={
                "entity_id": user,
                "period": period
            },
            UpdateExpression="""
                SET
                    blocked = :false,
                    restored_at = :timestamp,
                    restore_reason = :reason
            """,
            ExpressionAttributeValues={
                ":false": False,
                ":timestamp":
                    datetime.utcnow()
                    .isoformat(),
                ":reason":
                    "MonthlyReset"
            }
        )

        print(
            f"Ledger updated for "
            f"{user}"
        )

    except Exception as e:

        print(
            f"Failed restoring "
            f"{user}: {str(e)}"
        )

        raise