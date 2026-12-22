import json
import os

from datetime import datetime
from decimal import Decimal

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

        image = deserialize(record["dynamodb"]["NewImage"])
        old = deserialize(record["dynamodb"].get("OldImage", {}))

        if image.get("period") != "PROFILE":
            continue

        if record["eventName"] == "MODIFY" and (
            old.get("budget_tokens") == image.get("budget_tokens")
        ):
            continue

        entity_id = image["entity_id"]
        budget = Decimal(str(image.get("budget_tokens", 0)))

        exceeded = team_limit_exceeded(entity_id, budget, image)
        if exceeded:
            revert_change(entity_id, record["eventName"], old, exceeded)
            continue

        print(json.dumps({
            "event": "budget_change",
            "entity": entity_id,
            "change": record["eventName"],
            "budget_tokens": float(budget)
        }))

        if entity_id.startswith("TEAM#"):
            members = image.get("members", [])
            sync_team(
                team_id=entity_id[len("TEAM#"):],
                budget=budget,
                members=members
            )
            report_team(entity_id[len("TEAM#"):], image, members)
        else:
            sync_budget(user=entity_id, budget=budget)
            report_user(entity_id, image)

    return {"statusCode": 200}


def deserialize(image):
    return {
        key: deserializer.deserialize(value)
        for key, value in image.items()
    }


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


def describe(tokens):
    return f"{tokens:,} tokens"


def current_month():
    return datetime.utcnow().strftime("%Y-%m")


def current_usage(item):
    if item.get("usage_month") != current_month():
        return Decimal(0)
    return Decimal(str(item.get("total_tokens", 0)))


def profile_key(entity_id):
    return {"entity_id": entity_id, "period": "PROFILE"}


def report_user(user, profile):

    team_id = profile.get("team_id")
    team = None

    if team_id:
        team = ledger.get_item(
            Key=profile_key(f"TEAM#{team_id}")
        ).get("Item")

    print_usage(user, profile, team_id, team)


def report_team(team_id, team, members):

    budget = Decimal(str(team.get("budget_tokens", 0)))
    used = current_usage(team)

    cloudwatch.put_metric_data(
        Namespace="BedrockQuota",
        MetricData=[
            {
                "MetricName": "TeamUsageTokens",
                "Dimensions": [{"Name": "Team", "Value": team_id}],
                "Value": float(used)
            },
            {
                "MetricName": "TeamBudgetTokens",
                "Dimensions": [{"Name": "Team", "Value": team_id}],
                "Value": float(budget)
            },
            {
                "MetricName": "TeamPercentUsed",
                "Dimensions": [{"Name": "Team", "Value": team_id}],
                "Value": float(round(used / budget * 100, 2))
                if budget else 0.0
            }
        ]
    )

    for member in members:
        profile = ledger.get_item(Key=profile_key(member)).get("Item")
        if profile:
            print_usage(member, profile, team_id, team)


def print_usage(user, profile, team_id, team):

    budget = int(Decimal(str(profile.get("budget_tokens", 0))))
    used = int(current_usage(profile))
    invocations = (
        int(profile.get("invocations", 0))
        if profile.get("usage_month") == current_month()
        else 0
    )

    line = {
        "user": user,
        "team": team_id,
        "invocations": invocations,
        "total_tokens": used,
        "user_allowed": budget,
        "usage": f"{used}/{budget}"
    }

    if team:
        team_used = int(current_usage(team))
        team_budget = int(Decimal(str(team.get("budget_tokens", 0))))
        line["team_usage"] = f"{team_used}/{team_budget}"

    print(json.dumps(line))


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

    publish_blocked(f"TEAM#{team_id}", False)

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

    publish_blocked(user, False)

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
