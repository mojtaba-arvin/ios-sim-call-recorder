# Outbox worker reliability runbook

**Current implementation:** lease-based PostgreSQL outbox, provider reconciliation before side effects, bounded polling worker.  
**Status:** software controls exist; live Twilio side effects remain disabled until external gates pass.

## Lease and batch contract

- The production entry point sets a 60-second command lease and the Twilio SDK client uses a 10-second HTTP timeout.
- Dispatch is sequential inside a claimed batch. A batch of 10 can leave later commands waiting while earlier commands perform provider reconciliation and execution, consuming their lease before they start.
- The runtime default is therefore set to `WORKER_BATCH_SIZE=1`. This reduces lease starvation but does not establish exactly-once provider effects.
- Do not raise batch size until lease renewal is implemented or a measured worst-case reconciliation + execution bound (with margin) is proven below the lease duration.
- A lease-token mismatch must prevent stale acknowledgement/failure updates. Expired leases are eligible for reclamation; the provider adapter must reconcile before any repeat side effect.

## Retry / reconciliation contract

1. Claim commands transactionally and commit before provider I/O.
2. Reconcile provider resources before executing any command.
3. `APPLIED` means persist discovered resource IDs and acknowledge.
4. `NOT_APPLIED` means execute only when the adapter can prove the previous side effect did not happen.
5. `UNKNOWN` means defer for reconciliation; never blindly retry a non-idempotent provider operation.
6. Persist resource mappings before acknowledging the outbox row.
7. Keep consent-call SIDs separate from Conference participant call SIDs.
8. Do not claim exactly-once remote execution. Database idempotency and provider-side idempotency are different guarantees.

## Operational observability

The worker emits sanitized cycle logs with worker ID, claimed count, acknowledged count, deferred count and cycle duration in milliseconds. When the queue remains empty, it emits an idle heartbeat every 30 seconds so operators can distinguish a healthy idle process from a stopped worker. It emits a generic cycle-failed event without exception text.

Never log command payloads, participant addresses, phone numbers, Twilio credentials, Call/Conference/Recording SIDs, callback bodies or signed media URLs.

The source configuration now defines aggregate CloudWatch metrics for pending/leased/dead commands, oldest unfinished command age, deferred commands, unknown reconciliation outcomes, worker-cycle duration/failure/heartbeat, stable provider-command error categories, signed webhook outcomes and retention failures/retries. The operations dashboard visualizes queue health, dispatch/webhook outcomes and command age. The corresponding outbox/worker alarms are created only when the live provider path is explicitly enabled; notification delivery still requires an approved SNS destination and a verified subscription.

The aggregate outbox health snapshot includes the count of currently expired leases (leased rows whose lease deadline has passed), with a CloudWatch metric, dashboard series and threshold alarm. This is a point-in-time count, not a cumulative reclaim counter; it deliberately avoids exposing command identifiers. Non-acceptance staging enhancements still deferred are age of unknown reconciliations, provider REST latency distribution and separate timeout/429/5xx rates, command execution duration compared with lease expiry, and consent-to-conference transition latency/failure taxonomy. Add these only with stable, privacy-safe event contracts and deterministic tests.

### Provider webhook, recording and retention outcomes

The API emits one identifier-free `provider_webhook_outcome` event per signed callback. Stable outcomes include `accepted`, `signature_rejected`, `account_scope_rejected`, `rate_limited`, `admission_unavailable`, `unknown_session`, `invalid_event` and `internal_error`. A valid signature with an `AccountSid` that does not match the configured provider account is returned as HTTP 403 and increments `WebhookAccountScopeRejected`; it is not folded into the generic malformed-event count.

Recording ingestion emits only:
- `recording_ingestion_rejected error_code=<stable-code>` when a recording is rejected by media/WAV/dual-channel validation.
- `recording_ingestion_retry_scheduled error_type=<exception-class>` when a durable retry is successfully scheduled.

The event contract never includes recording SIDs, session/tenant IDs, phone numbers, object keys, URLs, credentials or exception messages. The same metrics aggregate events from the API callback path and the retention worker's recovery path.

The operations dashboard includes dedicated outbox/worker, provider webhook, API admission, recording and retention panels.

### Alarm catalog, severity and response ownership

All outbox/worker/provider/recording/retention alarms below are created only when
`enable_live_twilio=true`. The two API alarms are defined independently because
API admission remains active while provider delivery is disabled. Each alarm
routes alarm/recovery actions to the pre-created `alarm_sns_topic_arn` only when
that ARN is supplied and its subscription is confirmed.

Severity semantics: **Critical** means immediate data-integrity or unknown
provider-side-effect risk and requires immediate on-call response; **High**
means user-visible service degradation or sustained processing risk and
requires prompt operator response; **Warning** means elevated rejection/retry
volume that must be reviewed during the current operational window. The owner
column names the accountable operating role, not an individual.

| Alarm | Threshold / evaluation | Severity | Responsible role | First response |
|---|---|---|---|---|
| Outbox dead-letter commands | At least 1 in 60 seconds | High | Service operator | Stop blind replay; inspect the stable error category and reconcile provider state before deciding whether a command is safe to retry. |
| Oldest pending outbox command | At least 300 seconds for 2 consecutive 1-minute periods | High | Service operator | Check worker heartbeat, database contention and provider backpressure; do not raise batch size or bypass lease checks. |
| Expired outbox leases | At least 1 in 5 minutes | High | Service operator | Inspect worker saturation and lease ownership; reconcile the remote side effect before reclaim/retry. |
| Deferred outbox commands | At least 10 in 5 minutes | Warning | Service operator | Review bounded provider/dispatcher error categories and retry state; keep unknown outcomes in reconciliation. |
| Worker heartbeat missing | No heartbeat for 2 consecutive 1-minute periods | Critical | Service operator | Check ECS task health, desired count, database connectivity and worker logs; do not infer a healthy idle queue. |
| Worker cycle failure | At least 1 in 60 seconds | High | Service operator | Inspect the sanitized cycle category and database availability; verify lease state before restarting or replaying. |
| Provider reconciliation required | At least 1 in 5 minutes | Critical | Provider operations operator | Treat the remote result as unknown; query/reconcile provider state before any retry or acknowledgement. |
| Webhook internal errors | At least 1 in 60 seconds | High | API operator | Check API readiness and callback dependencies; preserve signature verification and fail-closed behavior. |
| Webhook admission unavailable | At least 1 in 60 seconds | High | API operator | Restore the authoritative rate-limit/admission store; callbacks must remain fail-closed while it is unavailable. |
| Webhook signature rejected | At least 10 in 5 minutes | Warning | Twilio security operator | Check signing-token rotation and callback configuration; never weaken signature validation to clear the alarm. |
| Webhook account-scope rejection | At least 10 in 5 minutes | High | Twilio account operator | Compare configured account routing with the provider console; do not copy SIDs or callback bodies into logs. |
| Recording ingestion rejected | At least 1 in 5 minutes | High | Service operator | Inspect the stable `error_code`, WAV/channel validation and callback path; keep the session degraded and do not bypass media validation. |
| Recording ingestion retries | At least 5 in 15 minutes | Warning | Service operator | Inspect the exception class and durable retry state; reconcile provider/S3 effects before any manual replay. |
| Retention cycle failure | At least 1 in 60 seconds | High | Service operator | Inspect sanitized retention events and durable retry state; do not clear leases or report deletion complete. |
| Retention deletion retries | At least 3 in 15 minutes | Warning | Service operator | Verify provider-recording and object-storage deletion independently; keep the tombstone until both are confirmed. |
| Retention worker heartbeat missing | No successful cycle for 2 consecutive 3-minute periods | High | Service operator | Check task health and scheduled-cycle execution; verify no deletion is reported complete without both provider and object-store confirmation. |
| API rate-limit store unavailable | At least 1 in 5 minutes | High | API operator | Restore the authoritative rate-limit store; the API must continue to fail closed with 503 rather than bypass admission. |
| API internal request failures | At least 5 in 5 minutes | Warning | API operator | Inspect sanitized event counts and service health; never add request payloads, tenant identity or exception text to logs. |

API authentication rejections and expected 401/429 rate-limit rejections are
dashboard signals, not paging alarms. The allowed/rejected/unavailable rate-limit
decision metrics contain only bounded event, bucket and decision fields.

A missing SNS destination means the CloudWatch alarm still evaluates but
notification delivery is not configured. Do not treat Terraform plan output as
proof of delivered alerts; verify delivery only in the approved staging account
with synthetic events. CloudWatch custom metrics, dashboards and alarms may
incur charges; include them in the owner-approved #123 budget before apply.

Metrics must use bounded labels (provider, operation and the finite worker error-code allowlist); never use session IDs, tenant IDs, phone numbers or provider SIDs as metric labels. The worker emits one `worker_error_category` event per allowlisted error category and cycle, with an aggregate count only; unfamiliar values collapse to `dispatcher_error_other`, and command IDs/exception text are never logged.

## Safe local verification

```sh
PYTHONPATH=backend python -m unittest backend.tests.test_worker backend.tests.test_dispatcher -v
PYTHONPATH=backend python -m unittest discover -s backend/tests -v
```

CI should run these on PostgreSQL 16 and 17 through Release Preflight. The local unit tests do not make live provider calls.

## Release boundary

No Twilio call, AWS resource, production worker, alert destination or paid service is provisioned by this runbook. Live staging acceptance requires explicit account authorization, two consenting test participants, approved disclosure and a bounded test budget.
