# AWS staging deployment

This directory contains Terraform for an isolated AWS staging environment:
Application Load Balancer (HTTPS), ECS Fargate API/worker/retention services,
private PostgreSQL RDS, encrypted S3 media storage, KMS, Secrets Manager,
CloudWatch logs, aggregate metrics, an operations dashboard and alarms, ECR and GitHub Actions OIDC deployment.

## Safety defaults

- `enable_live_twilio = false` by default. The API therefore does not enqueue
  outbound consent calls and worker/retention desired counts remain zero.
- No Twilio credentials, API token hashes, participant-address key or database
  password belong in Terraform variables, tfvars, Git or GitHub repository
  variables. Inject them through the referenced Secrets Manager JSON secret.
- Public ingress is HTTPS only; HTTP redirects to HTTPS. The database is private.
- The S3 bucket blocks public access and uses a customer-managed KMS key.
- ECS deployments use the deployment circuit breaker with rollback enabled.
- This stack is not free: ALB, RDS, ECS, NAT/egress, KMS, S3 and CloudWatch can
  incur charges. Review the AWS Pricing Calculator and budget alarms before apply.

## Cost guardrails

Terraform defines both an owner-approved monthly staging budget and a separate
daily cost-alert budget for short test windows. Both amounts are required inputs
with no defaults; do not invent values. Cost Anomaly Detection uses a separately
approved absolute USD threshold. Budget and anomaly notifications share an
owner-controlled SNS email topic. Each recipient must confirm the SNS
subscription before it is treated as operational.

AWS Budgets and Cost Anomaly Detection are delayed alerts, not hard spending
caps. Keep any live test window bounded and supervised, and destroy temporary
resources afterward. The daily budget recurs; it does not automatically expire
or stop resources.

## Prerequisites

1. An AWS account with a VPC, at least two public subnets and two private
   subnets across availability zones.
2. An ACM certificate for a hostname you control and a DNS record pointing that
   hostname to the resulting ALB.
3. A GitHub Actions OIDC provider already registered in IAM:
   `https://token.actions.githubusercontent.com`, audience
   `sts.amazonaws.com`.
4. A Secrets Manager JSON secret containing at minimum
   `BRIDGE_API_TOKEN_HASHES`. When enabling live Twilio, also provide
   `TWILIO_ACCOUNT_SID`, `TWILIO_AUTH_TOKENS_JSON` (one active token or two
   overlapping tokens), `TWILIO_API_KEY`, `TWILIO_API_SECRET`,
   `TWILIO_PROVIDER_ACCOUNT_ID`, `TWILIO_FROM_NUMBER`,
   `TWILIO_CONSENT_POLICY_VERSION`, `TWILIO_CONSENT_DISCLOSURE`, and
   `PARTICIPANT_ADDRESS_KEY_HEX` (32 random bytes encoded as 64 hex chars).
5. Terraform >=1.6 and AWS credentials with permissions to create the listed
   resources.

## Bootstrap

Copy `terraform.tfvars.example` to `terraform.tfvars`, fill infrastructure
identifiers, and leave `enable_live_twilio = false`.

The monthly and daily budget amounts, anomaly threshold and alert recipients
must be supplied from values approved by the AWS account owner. Keep the
populated tfvars file private and out of Git; never substitute arbitrary
example values merely to make a plan pass.

```sh
terraform -chdir=infra/aws init
terraform -chdir=infra/aws fmt -check
terraform -chdir=infra/aws validate
terraform -chdir=infra/aws plan
```

Review the plan and estimated monthly cost. Only then apply:

```sh
terraform -chdir=infra/aws apply
```

RDS manages its master password in Secrets Manager; Terraform never receives or
stores the password in its state. The application secret is created/managed
separately by the operator. The output
`github_deploy_role_arn` is the IAM role for GitHub OIDC; add it as the
repository Actions secret `AWS_ROLE_ARN`. Add repository variables
`AWS_REGION`, `ECR_REPOSITORY`, `ECS_CLUSTER`, `ECS_API_SERVICE`,
`ECS_WORKER_SERVICE`, `ECS_RETENTION_SERVICE`, and `STAGING_API_URL`
from Terraform outputs.

The public hostname must resolve to the ALB and match the ACM certificate and
`public_origin`. Do not enable `TWILIO_ENABLED` until the consent disclosure
has legal approval and the live provider/carrier tests are authorized.

## Deploy

The `Deploy staging` workflow is manual. It builds the backend image, resolves
the exact ECR content digest for the source commit, and registers new API,
worker and retention task-definition revisions that all reference that digest.
The migration task runs from the same digest before the API rollout. The API
and provider services are then updated to those exact task-definition revisions;
worker and retention remain at desired count zero unless Terraform was applied
with `enable_live_twilio = true`.

Terraform owns the ECS service configuration and task-definition templates.
The deployment workflow owns the active task-definition revision, so the ECS
services ignore Terraform changes to `task_definition`. Changes to task
definition settings in Terraform are picked up by the next manual deployment,
which clones the latest Terraform-managed family revision and replaces only
the container image with the new commit digest. This prevents a mutable
`:staging` tag from changing the code of already-running or subsequently
restarted tasks without an explicit deployment.

## Current state

Terraform and deployment automation are source artifacts only. No AWS account,
VPC, certificate, DNS, Secrets Manager secret or cloud resources were provisioned
from this session; no spend was incurred. The stack must pass `terraform
validate` and an operator-reviewed plan before deployment.

## ALB edge protection

The API ALB is associated with a regional AWS WAF web ACL. The ACL applies
AWS-managed Common Rule Set and Known Bad Inputs protections and a per-source-IP
rate rule over a five-minute evaluation window. The default threshold is 2,000
requests per IP per window and can be adjusted with
`waf_rate_limit_per_ip` (100–20,000).

This is defense in depth, not a replacement for bearer authentication,
tenant-scoped PostgreSQL limits, or Twilio signature verification. The WAF
rate rule runs before application signature verification and therefore uses
only the network source IP; it does not trust caller-supplied forwarding headers
or payload identity. The threshold is deliberately conservative to reduce the
risk of blocking legitimate provider callback bursts, but must be observed and
tuned against real traffic before production use. Managed-rule false positives
must be handled with narrowly scoped exclusions, not by disabling the ACL.

WAF sampled requests and WAF logging are disabled in this baseline to avoid
retaining request metadata by default. CloudWatch aggregate rule metrics remain
enabled. AWS WAF incurs additional usage charges; review pricing before apply.

## Outbox and provider operations dashboard

`observability.tf` defines a staging dashboard for aggregate outbox queue health,
worker delivery/liveness, provider callback outcomes, API admission decisions,
retention outcomes and API CPU. Metric filters consume only the worker's bounded
JSON fields, the API's bounded JSON event categories and the webhook ingress's
stable outcome strings. They do not create dimensions from tenant/session IDs,
command IDs, phone numbers, provider SIDs, URLs, request payloads or exception
text.

The staging defaults alert on a sustained pending queue (25 commands), oldest
pending age (300 seconds), any dead-letter command, missing worker heartbeat,
worker-cycle failures, API rate-limit-store unavailability, repeated API internal
errors, and a provider webhook failure rate above 10% after at least five failures
in a five-minute window. These are conservative starting thresholds, not
production SLOs; tune them only after observing an approved staging workload.

Worker/provider metric filters and their alarms are created only when
`enable_live_twilio = true`. API admission metrics and the dashboard are defined
independently. Alarm and recovery notifications are sent only when
`alarm_sns_topic_arn` points to an approved SNS topic with a confirmed,
actively monitored subscription. A null topic means alarms evaluate without
sending notifications.

This is Terraform source, not deployment or alert-delivery evidence. No
dashboard, metric filter, alarm or notification is provisioned until an
owner-approved staging plan is applied after the #123 cost guardrails and #122
staging prerequisites are satisfied. Verify delivery with synthetic events
before treating any alarm as operational.

## Retention worker alarms

When `enable_live_twilio = true`, Terraform creates metric filters and CloudWatch alarms for retention cycle failures, repeated deletion retries, and missing successful-cycle heartbeat. These resources are absent while the retention service is disabled.

Set `alarm_sns_topic_arn` to an already-created, approved SNS topic ARN to route alarm and recovery notifications. If it is null, CloudWatch alarms still evaluate but send no notifications. The topic subscription and delivery must be verified by the operator. Thresholds are conservative staging defaults (one cycle failure in 60 seconds; three retries in 15 minutes; no successful cycle across two three-minute periods) and must be tuned against observed workload before production use.

Terraform source is not deployed evidence: run a reviewed plan, apply only with explicit environment approval, then trigger controlled failure/retry/heartbeat tests and verify notifications.

## Account-level staging cost guardrails

The Terraform stack requires an explicit `staging_monthly_budget_usd`, a
`staging_test_window_daily_budget_usd`, a `cost_anomaly_threshold_usd` and at
least one `budget_alert_emails` recipient. The example values are placeholders,
not approved thresholds. Replace them only after the AWS account owner approves
the monthly USD ceiling, daily test-window ceiling, anomaly impact threshold and
recipients. Do not commit real email addresses or account-specific values; keep
the populated tfvars file out of Git.

Terraform creates monthly and daily AWS Budgets with actual-cost notifications
at 50%, 80% and 100%, plus a forecasted-cost notification at 100%. Notifications
are delivered through an SNS topic with an account-scoped publish policy. Each
email subscription must be confirmed by its recipient. Before applying the
staging stack, send a controlled test notification and verify delivery to an
actively monitored mailbox.

The daily budget is a recurring alert threshold, not a one-time timer. It does
not expire after a test window and does not stop or tear down resources. The
operator must explicitly end the approved window and run the documented
teardown procedure; the daily alert is only an additional cost signal.

The budget and anomaly resources use a dedicated `us-east-1` provider because
the billing APIs are region-constrained. The application stack remains in the
selected `region`. Cost Explorer must be enabled in the account, and the
anomaly impact threshold must be explicitly approved. The Terraform
configuration is not proof that anomaly reports have been generated or delivered.

AWS Budgets and Cost Anomaly Detection are delayed alerting controls, **not hard
spending caps**. They do not automatically stop resources or guarantee
prevention of overspend. Review AWS Cost Explorer and the AWS Pricing
Calculator, set a short-lived test-window spend ceiling, and keep an
operator-controlled teardown procedure.

The budget and anomaly resources are source configuration only until an
approved plan is applied and notification delivery is verified. No AWS
resources or charges are created by CI validation.

## Outbox and provider operational telemetry

The worker emits aggregate JSON events every cycle and an aggregate outbox
health snapshot with its 30-second heartbeat. The snapshot contains only
pending, leased, expired-lease and dead-letter counts plus the age of the oldest
unfinished command. It intentionally excludes command/session/tenant IDs, phone numbers,
provider SIDs, payloads and exception text.

Terraform creates the staging operations dashboard, metric filters and alarms
for dead letters, expired leases, oldest pending age, deferred
provider/dispatcher commands, worker-cycle failures and missing worker heartbeat. Alarm resources are gated
by `enable_live_twilio`; an optional `alarm_sns_topic_arn` controls
notification delivery. Confirm the SNS subscription and test delivery in the
approved staging account before relying on notifications. The deferred-command
metric is an aggregate operational signal, not a provider-specific error
taxonomy or proof of successful remediation. No metrics or alarms are deployed
until an approved Terraform apply.

Signed Twilio webhook ingress emits identifier-free outcome events for accepted
callbacks, rejected signatures, rate limits, admission-store failures and
internal errors. CloudWatch filters and alarms track those categories without
recording callback payloads, phone numbers, tenant IDs or provider SIDs.


## Provider credential rotation

Live Twilio tasks require a dedicated API Key SID and API Key Secret for REST
requests. The account Auth Token is used only for signed webhook verification.
Do not fall back to the account Auth Token for REST API authentication.

For an API key rotation:

1. Create a replacement API key in the dedicated Twilio subaccount. Keep the
   existing key active during the overlap.
2. Update the application Secrets Manager JSON values `TWILIO_API_KEY` and
   `TWILIO_API_SECRET` to the new pair.
3. Deploy the same reviewed image digest to API and worker tasks. Wait for all
   old tasks to drain and verify readiness plus a non-billable/read-only
   provider API check.
4. Revoke the old API key only after the new tasks are healthy and the new key
   is confirmed in use. Record the secret version and deployment revision,
   never the key values.

For webhook Auth Token rotation, set `TWILIO_AUTH_TOKENS_JSON` to a JSON
array containing the old and new valid tokens during the provider-supported
overlap window, for example a JSON string value representing
`["old-token", "new-token"]`. Deploy the API, verify signatures generated
under both tokens with synthetic tests, then complete the provider's primary /
secondary token cutover. Remove the retired token from the array and deploy
again before revoking it. If the provider account cannot keep both tokens
valid concurrently, use an approved maintenance window; do not assume overlap.

Rollback: restore the previous Secrets Manager version and redeploy the
previous task-definition revision before revoking the old credential. Never
write secrets to Terraform variables/state, GitHub logs, issue comments or
application telemetry. CI uses synthetic tokens only; live rotation requires
explicit account-owner approval and a dedicated non-production account.
