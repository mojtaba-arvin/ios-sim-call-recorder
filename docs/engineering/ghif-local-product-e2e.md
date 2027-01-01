# GHif local Product E2E

The dedicated `ghif-product-e2e.yml` workflow verifies the native iOS app against the pinned GHif API and the real pinned VoxPipe processing pipeline. It is an integration/simulator check, not physical-device or carrier-capture evidence.

## Resource-aware startup phases

The workflow deliberately stages the local Compose stack around the native Simulator lifecycle:

1. **Prepare** — check out exact GHif/VoxPipe revisions and validate the Compose overlay. After selecting the exact Simulator UDID, start its cold boot and a bounded system-UI readiness monitor before the native app build; the monitor runs concurrently with `xcodebuild`, and the already-running Simulator remains warm while Docker setup, image loading and backend preparation proceed.
2. **Core backend** — start only `ghif-postgres`, `ghif-minio`, `ghif-minio-ready` and `ghif-api`. Require healthy PostgreSQL/API and successful MinIO initialization, then provision the disposable GHif identity. Do not start VoxPipe processing or the GHif worker yet.
3. **Simulator + OTP** — after core API readiness, re-open and revalidate the same selected UDID and require `SpringBoard`, `backboardd` and `AccessibilityUIServer` before starting OTP. The cold boot and first UI-process wait already ran concurrently with the native build under a 900-second hard bound; the later E2E readiness check remains mandatory and fail-closed. The test runner fetches a short-lived OTP fixture through a bearer-authenticated bridge bound exclusively to `127.0.0.1`. The bridge does not log fixture values or tokens.
4. **Processing backend** — after the app submits OTP verification, the UI test calls the bridge's authenticated, idempotent `/start-processing` endpoint. It starts `ghif-worker` and only its actual Compose dependency graph: VoxPipe PostgreSQL/bootstrap/API/model initialization/workflow worker and the E2E fault proxy. The standalone `voxpipe-worker` service is not started because this GHif processing path uses the VoxPipe API/workflow worker.
5. **Product acceptance** — upload the real WAV generated from the pinned VoxPipe workflow-worker image, verify the transcript in the app, terminate/relaunch the app, and verify transcript restoration. Upload sanitized evidence and diagnostics, then clean up the disposable stack.

## Bounds and invariants

- Cold Simulator boot and initial system-UI readiness are bounded to 900 seconds and run concurrently with the native build, before Docker image loading. The E2E phase rechecks the same UDID and all required system-UI processes under its own finite 900-second guard; preboot is not an acceptance pass and does not permit device switching.
- Core backend startup and processing startup have separate finite deadlines. Processing startup is bounded to 600 seconds; Compose startup and service readiness each receive at most half of that budget.
- Health-bearing services must be `running healthy`; one-shot initialization services must be `exited 0`. A process being merely present is not readiness. The readiness poll batches Compose container discovery into one bounded query and inspects all required services together, retrying transient daemon-query timeouts only within the existing finite deadline.
- E2E worker polling uses a 5-second interval and the fault-proxy healthcheck uses a 10-second interval to avoid unnecessary contention with the Simulator. Readiness and transcript assertions remain mandatory.
- The bridge accepts only the loopback bind address and compares bearer tokens in constant time. The processing action is unavailable until an OTP fixture exists and runs at most once after successful completion.
- Image source revisions, immutable GHif image digests, test assertions, sanitized evidence, and cleanup requirements are not relaxed by the staged startup.
- A failed, cancelled, queued, or stale run is not acceptance. Close the tracking Issue only after the exact PR-head run and a fresh merged-main verification both pass.

The orchestration is implemented by `scripts/ios/start_ghif_product_backend.py`, `scripts/ios/ghif_local_otp_bridge.py`, `scripts/ios/prepare_ghif_product_backend.py`, and `Apps/CallRecorderApp/UITests/GhifLocalProductE2ETests.swift`.
