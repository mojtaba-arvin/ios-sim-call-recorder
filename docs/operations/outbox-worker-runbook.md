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

The operations dashboard includes a dedicated recording/retention panel. The following alarms are created only when `enable_live_twilio=true`; each routes to the pre-created `alarm_sns_topic_arn` only when that ARN is supplied and the subscription is verified:

| Alarm | Threshold | Severity | Responsible role | First response |
|---|---:|---|---|---|
| Webhook account-scope rejection | 10 in 5 minutes | High | Twilio account operator | Compare configured account routing with the provider console; do not copy SIDs or callback bodies into logs. |
| Recording ingestion rejected | 1 in 5 minutes | High | Service operator | Inspect the stable `error_code`, WAV/channel validation and callback path; keep the session degraded and do not bypass media validation. |
| Recording ingestion retries | 5 in 15 minutes | Warning | Service operator | Inspect the exception class and durable retry state; reconcile provider/S3 effects before any manual replay. |
| Retention cycle failure / delete retries | Existing threshold alarms | High / Warning | Service operator | Inspect sanitized retention events and retry state; do not clear leases or mark assets deleted manually. |

A missing SNS destination means the CloudWatch alarm still exists but notification delivery is not configured. Do not treat Terraform plan output as proof of delivered alerts; verify delivery only in the approved staging account with synthetic events.

Metrics must use bounded labels (provider, operation, stable error code); never use session IDs, tenant IDs, phone numbers or provider SIDs as metric labels. The worker emits one `worker_error_category` event per stable error code and cycle, with an aggregate count only; it does not log the command ID or exception text.

## Safe local verification

```sh
PYTHONPATH=backend python -m unittest backend.tests.test_worker backend.tests.test_dispatcher -v
PYTHONPATH=backend python -m unittest discover -s backend/tests -v
```

CI should run these on PostgreSQL 16 and 17 through Release Preflight. The local unit tests do not make live provider calls.

## Release boundary

No Twilio call, AWS resource, production worker, alert destination or paid service is provisioned by this runbook. Live staging acceptance requires explicit account authorization, two consenting test participants, approved disclosure and a bounded test budget.
