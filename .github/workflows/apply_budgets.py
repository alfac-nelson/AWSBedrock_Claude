"""Write Bedrock token budgets from var.budgets (terraform.tfvars) to the DynamoDB usage ledger.

Run by the limits-apply workflow after `terraform apply`, from the repository root:

    LEDGER_TABLE=<table> python3 .github/workflows/apply_budgets.py

Only budget_tokens, team_id and members are written, on rows that already exist. Usage and block
fields are never touched.
"""
import json, os, subprocess

TABLE = os.environ["LEDGER_TABLE"]

raw = subprocess.run(
    ["terraform", "console", "-no-color", "-var-file=terraform.tfvars"],
    input="jsonencode(var.budgets)\n", capture_output=True, text=True, check=True,
).stdout.strip()
budgets = json.loads(json.loads(raw))

def key(entity):
    return {"entity_id": {"S": entity}, "period": {"S": "PROFILE"}}

def update(entity, budget, team=None, members=None):
    names = {"#budget": "budget_tokens", "#team": "team_id"}
    values = {":budget": {"N": str(budget)}}
    sets = ["#budget = :budget"]
    if team is None:
        remove = " REMOVE #team"
    else:
        remove = ""
        sets.append("#team = :team")
        values[":team"] = {"S": team}
    if members is not None:
        names["#members"] = "members"
        values[":members"] = {"L": [{"S": m} for m in members]}
        sets.append("#members = :members")
    return {"Update": {
        "TableName": TABLE,
        "Key": key(entity),
        "UpdateExpression": "SET " + ", ".join(sets) + remove,
        "ConditionExpression": "attribute_exists(entity_id)",
        "ExpressionAttributeNames": names,
        "ExpressionAttributeValues": values,
    }}

# One transaction per standalone user, and one per team (team row + members together),
# so the enforcer never sees a half-applied team change.
transactions = []
for user, limit in budgets["users"].items():
    transactions.append((user, [update(user, limit)]))
for team, spec in budgets["teams"].items():
    items = [update(f"TEAM#{team}", spec["budget"], members=sorted(spec["members"]))]
    items += [update(m, limit, team=team) for m, limit in spec["members"].items()]
    transactions.append((f"team-{team}", items))

for name, items in transactions:
    body = json.dumps({"TransactItems": items})
    path = f"budget-{name}.json"
    with open(path, "w") as f:
        f.write(body)
    print(f"Writing {name}: {body}")
    subprocess.run(
        ["aws", "dynamodb", "transact-write-items", "--cli-input-json", f"file://{path}"],
        check=True,
    )
    print(f"Applied {name}")