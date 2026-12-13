import json
import base64
import gzip
import time
import boto3
import os
from datetime import datetime

iam = boto3.client('iam')
logs = boto3.client('logs')
sns = boto3.client('sns')

# Read from environment variables
SNS_TOPIC_ARN = os.environ.get('SNS_TOPIC_ARN')
USAGE_LOG_GROUP = os.environ.get('USAGE_LOG_GROUP')
USER_QUOTA_WINDOW_HOURS = int(os.environ.get('QUOTA_WINDOW_HOURS', '24'))

# Parse allowed tokens from environment variable (JSON format)
ALLOWED_TOKENS = json.loads(os.environ.get('ALLOWED_TOKENS', '{}'))

def lambda_handler(event, context):
    """
    Triggered by CloudWatch Subscription Filter.
    Checks if user exceeded quota and applies deny policy + sends email if needed.
    """
    if not ALLOWED_TOKENS:
        print("WARNING: No ALLOWED_TOKENS configured in environment variables")
        return {'statusCode': 200, 'body': 'No quotas configured'}

    # Decode the CloudWatch log data
    log_data = json.loads(gzip.decompress(base64.b64decode(event['awslogs']['data'])))

    for log_event in log_data['logEvents']:
        message = json.loads(log_event['message'])

        # Extract user from identity.arn
        identity_arn = message.get('identity', {}).get('arn', '')
        if not identity_arn:
            continue

        user = identity_arn.split('/')[-1]

        # Check if this user has a quota
        if user not in ALLOWED_TOKENS:
            continue

        # Get user's total token usage
        allowed = ALLOWED_TOKENS[user]
        used = get_used_tokens(user)

        print(f"User: {user}, Used: {used}, Allowed: {allowed}")

        # If exceeded, apply deny policy and send email
        if used >= allowed:
            print(f"QUOTA EXCEEDED for {user}. Applying deny policy and sending email.")
            apply_deny_policy(user, used, allowed)
        else:
            print(f"User {user} within quota ({used}/{allowed})")

    return {'statusCode': 200}


def get_used_tokens(user, window_hours=None):
    """Query CloudWatch Logs for user's total token usage"""
    if window_hours is None:
        window_hours = USER_QUOTA_WINDOW_HOURS

    end = int(time.time())
    start = end - window_hours * 3600

    query = (
        f'fields input.inputTokenCount as input_tokens, '
        f'output.outputTokenCount as output_tokens '
        f'| filter identity.arn like /{user}/ '
        f'| stats sum(input_tokens + output_tokens) as total'
    )

    qid = logs.start_query(
        logGroupName=USAGE_LOG_GROUP,
        startTime=start,
        endTime=end,
        queryString=query
    )['queryId']

    # Wait for query to complete
    for _ in range(30):
        result = logs.get_query_results(queryId=qid)
        if result['status'] in ('Complete', 'Failed', 'Cancelled'):
            break
        time.sleep(0.5)

    if not result.get('results') or not result['results']:
        return 0

    return int(float(result['results'][0][0]['value']))


def apply_deny_policy(user, used, allowed):
    """Apply IAM policy to deny Bedrock access and send email notification"""
    policy_name = 'aflac-bedrock-quota-exceeded'
    policy_document = {
        "Version": "2012-10-17",
        "Statement": [{
            "Effect": "Deny",
            "Action": [
                "bedrock:InvokeModel",
                "bedrock:InvokeModelWithResponseStream"
            ],
            "Resource": "*"
        }]
    }

    try:
        # Apply deny policy
        iam.put_user_policy(
            UserName=user,
            PolicyName=policy_name,
            PolicyDocument=json.dumps(policy_document)
        )
        print(f"Applied deny policy to user: {user}")

        # Send email notification
        email_subject = f"🚫 Bedrock Token Quota Exceeded - {user}"
        email_message = f"""
Bedrock Token Quota Exceeded
=================================

User: {user}
Tokens Consumed: {used:,} tokens
Tokens Allowed: {allowed:,} tokens
Time Window: Last {USER_QUOTA_WINDOW_HOURS} hours
Status: Access to AWS Bedrock has been BLOCKED

Action Required:
- Contact your administrator to increase quota or reset usage
- Current deny policy: {policy_name}

To reset quota, run:
aws iam delete-user-policy --user-name {user} --policy-name {policy_name}

Timestamp: {datetime.utcnow().strftime('%Y-%m-%d %H:%M:%S UTC')}
"""

        sns.publish(
            TopicArn=SNS_TOPIC_ARN,
            Subject=email_subject,
            Message=email_message
        )
        print(f"Email notification sent for user: {user}")

    except Exception as e:
        print(f"Error applying policy or sending email for {user}: {str(e)}")
