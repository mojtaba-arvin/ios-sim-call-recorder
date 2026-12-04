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

The aggregate outbox health snapshot now includes the count of currently expired leases (leased rows whose lease deadline has passed), with a CloudWatch metric, dashboard series and threshold alarm. This is a point-in-time count, not a cumulative reclaim counter; it deliberately avoids exposing command identifiers. Remaining staging-observation extensions are age of unknown reconciliations, provider REST latency distribution and separate timeout/429/5xx rates, command execution duration compared with lease expiry, and consent-to-conference transition latency/failure taxonomy. Add these only with stable, privacy-safe event contracts and deterministic tests.

Metrics must use bounded labels (provider, operation, stable error code); never use session IDs, tenant IDs, phone numbers or provider SIDs as metric labels. The worker emits one `worker_error_category` event per stable error code and cycle, with an aggregate count only; it does not log the command ID or exception text.

## Safe local verification

```sh
PYTHONPATH=backend python -m unittest backend.tests.test_worker backend.tests.test_dispatcher -v
PYTHONPATH=backend python -m unittest discover -s backend/tests -v
```

CI should run these on PostgreSQL 16 and 17 through Release Preflight. The local unit tests do not make live provider calls.

## Release boundary

No Twilio call, AWS resource, production worker, alert destination or paid service is provisioned by this runbook. Live staging acceptance requires explicit account authorization, two consenting test participants, approved disclosure and a bounded test budget.
