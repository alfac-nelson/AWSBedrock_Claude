import os

from datetime import datetime
from decimal import Decimal

import boto3
from boto3.dynamodb.conditions import Attr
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

CONFIG_KEY = {"entity_id": "CONFIG", "period": "SETTINGS"}

POLICY_NAME = "aflac-bedrock-quota-exceeded"

CURRENCY_CODE = None
COST_PER_TOKEN = None


def lambda_handler(event, context):

    global CURRENCY_CODE, COST_PER_TOKEN

    for record in event["Records"]:

        if record["eventName"] not in ("INSERT", "MODIFY"):
            continue

        image = deserialize(record["dynamodb"]["NewImage"])
        old = deserialize(record["dynamodb"].get("OldImage", {}))

        if image.get("period") == "SETTINGS":

            if record["eventName"] == "MODIFY" and (
                old.get("currency_code") == image.get("currency_code")
                and old.get("cost_per_token") == image.get("cost_per_token")
            ):
                continue

            CURRENCY_CODE = image["currency_code"]
            COST_PER_TOKEN = Decimal(str(image["cost_per_token"]))
            refresh_all_profiles()
            continue

        if image.get("period") != "PROFILE":
            continue

        if record["eventName"] == "MODIFY" and (
            old.get("budget_tokens") == image.get("budget_tokens")
        ):
            continue

        load_config()

        entity_id = image["entity_id"]
        budget = Decimal(str(image.get("budget_tokens", 0)))

        exceeded = team_limit_exceeded(entity_id, budget, image)
        if exceeded:
            revert_change(entity_id, record["eventName"], old, exceeded)
            continue

        set_currency_fields(entity_id, budget)

        if entity_id.startswith("TEAM#"):
            sync_team(
                team_id=entity_id[len("TEAM#"):],
                budget=budget,
                members=image.get("members", [])
            )
        else:
            sync_budget(user=entity_id, budget=budget)

    return {"statusCode": 200}


def deserialize(image):
    return {
        key: deserializer.deserialize(value)
        for key, value in image.items()
    }


def load_config():

    global CURRENCY_CODE, COST_PER_TOKEN

    config = ledger.get_item(Key=CONFIG_KEY)["Item"]
    CURRENCY_CODE = config["currency_code"]
    COST_PER_TOKEN = Decimal(str(config["cost_per_token"]))


def team_limit_exceeded(entity_id, budget, image):

    if entity_id.startswith("TEAM#"):
        team_entity = entity_id
        team_budget = budget
    else:
        team_id = image.get("team_id")
        if not team_id:
            return None
        team_entity = f"TEAM#{team_id}"
        team_budget = None

    team = ledger.get_item(Key=profile_key(team_entity)).get("Item")

    if not team:
        return None

    if team_budget is None:
        team_budget = Decimal(str(team.get("budget_tokens", 0)))

    total = Decimal(0)

    for member in team.get("members", []):
        if member == entity_id:
            total += budget
            continue
        profile = ledger.get_item(Key=profile_key(member)).get("Item", {})
        total += Decimal(str(profile.get("budget_tokens", 0)))

    if total <= team_budget:
        return None

    return team_entity, team_budget, total


def revert_change(entity_id, event_name, old, exceeded):

    team_entity, team_budget, total = exceeded

    if event_name == "INSERT":
        ledger.delete_item(Key=profile_key(entity_id))
    else:
        ledger.update_item(
            Key=profile_key(entity_id),
            UpdateExpression="SET budget_tokens = :o",
            ExpressionAttributeValues={":o": old["budget_tokens"]}
        )

    team_name = team_entity[len("TEAM#"):]

    sns.publish(
        TopicArn=SNS_TOPIC_ARN,
        Subject=f"Bedrock Team Limit Exceeded - Reverted - {team_name}"[:100],
        Message=f"""
Change to {entity_id} was reverted.

Team: {team_name}
Team budget: {team_budget:,} tokens
Sum of member limits after change: {total:,} tokens

Member limits must add up to no more than the team budget.
Edit the team budget or member limits so they fit, then apply the change again.

Timestamp:
{datetime.utcnow().strftime('%Y-%m-%d %H:%M:%S UTC')}
"""
    )


def set_currency_fields(entity_id, tokens):

    load_config()

    ledger.update_item(
        Key=profile_key(entity_id),
        UpdateExpression="SET budget = :b, currency_code = :c",
        ExpressionAttributeValues={
            ":b": tokens * COST_PER_TOKEN,
            ":c": CURRENCY_CODE
        }
    )


def refresh_all_profiles():

    scan_args = {"FilterExpression": Attr("period").eq("PROFILE")}

    while True:

        response = ledger.scan(**scan_args)

        for item in response.get("Items", []):

            tokens = item.get("budget_tokens")

            if tokens is None:
                continue

            tokens = Decimal(str(tokens))
            used_tokens = Decimal(str(item.get("total_tokens", 0)))

            ledger.update_item(
                Key=profile_key(item["entity_id"]),
                UpdateExpression="SET budget = :b, currency_code = :c, total_cost = :t",
                ExpressionAttributeValues={
                    ":b": tokens * COST_PER_TOKEN,
                    ":c": CURRENCY_CODE,
                    ":t": used_tokens * COST_PER_TOKEN
                }
            )

        if "LastEvaluatedKey" not in response:
            break

        scan_args["ExclusiveStartKey"] = response["LastEvaluatedKey"]


def describe(tokens):
    return f"{tokens:,} tokens ({tokens * COST_PER_TOKEN:,.2f} {CURRENCY_CODE})"


def current_month():
    return datetime.utcnow().strftime("%Y-%m")


def current_usage(item):
    if item.get("usage_month") != current_month():
        return Decimal(0)
    return Decimal(str(item.get("total_tokens", 0)))


def profile_key(entity_id):
    return {"entity_id": entity_id, "period": "PROFILE"}


def sync_budget(user, budget):

    if budget <= 0:
        return

    profile = ledger.get_item(Key=profile_key(user)).get("Item")

    if not profile:
        return

    used = current_usage(profile)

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

    if not profile.get("blocked") or used >= budget:
        return

    if team_is_blocked(profile):
        return

    unblock_user(user, used, budget)


def sync_team(team_id, budget, members):

    if budget <= 0:
        return

    key = profile_key(f"TEAM#{team_id}")
    team = ledger.get_item(Key=key).get("Item")

    if not team or not team.get("blocked"):
        return

    if current_usage(team) >= budget:
        return

    ledger.update_item(
        Key=key,
        UpdateExpression="SET blocked = :false, restored_at = :t",
        ExpressionAttributeValues={
            ":false": False,
            ":t": datetime.utcnow().isoformat()
        }
    )

    for member in members:
        restore_member(member)


def restore_member(user):

    profile = ledger.get_item(Key=profile_key(user)).get("Item")

    if not profile or not profile.get("blocked"):
        return

    budget = Decimal(str(profile.get("budget_tokens", 0)))
    used = current_usage(profile)

    if budget <= 0 or used >= budget:
        return

    unblock_user(user, used, budget)


def team_is_blocked(profile):

    team_id = profile.get("team_id")

    if not team_id:
        return False

    team = ledger.get_item(
        Key=profile_key(f"TEAM#{team_id}")
    ).get("Item", {})

    return bool(team.get("blocked"))


def unblock_user(user, used, budget):

    try:
        iam.delete_user_policy(
            UserName=user,
            PolicyName=POLICY_NAME
        )
    except ClientError as e:
        if e.response["Error"]["Code"] != "NoSuchEntity":
            raise

    ledger.update_item(
        Key=profile_key(user),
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

Allowed: {describe(budget)}
Used: {describe(used)}

AWS Bedrock access has been restored.

Timestamp:
{datetime.utcnow().strftime('%Y-%m-%d %H:%M:%S UTC')}
"""
    )
