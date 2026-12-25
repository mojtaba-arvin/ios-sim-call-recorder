# Twilio credential rotation

**Status:** runtime support and the rotation procedure are implemented; no live credential rotation has been performed. The staging operation remains gated by the non-production account, budget and account-owner controls in Issues #122, #123 and #149.

## Credential ownership

Use role ownership rather than embedding personal names or secret identifiers in repository documentation:

- **Twilio Account Administrator:** creates and revokes API Keys and Auth Tokens, confirms the provider account and updates webhook configuration.
- **AWS Account Operator:** owns the Secrets Manager JSON secret version and ECS task-definition rollout.
- **Service Maintainer:** verifies API, outbox-worker and retention-worker health, callback signatures, recording ingestion and retention after deployment.
- **Security Incident Lead:** coordinates emergency revocation and records the incident evidence.

The change record must assign actual people to these roles before a live staging rotation begins. Do not put secret values, full Account SIDs, phone numbers, callback payloads or signed media URLs in the change record.

## Rotation policy

- Review the Twilio credential set every **90 days** and rotate the API Key pair and webhook signing Auth Token at least every **90 days**.
- Rotate immediately after suspected disclosure, an administrator or service-owner departure, an access-scope change, or a provider/security incident.
- Keep API-key overlap only long enough to deploy and verify the replacement task revision; the normal overlap window must not exceed **24 hours**.
- The webhook verifier accepts one active token or at most two concurrently valid tokens. The normal dual-token overlap must not exceed **24 hours**; remove the old token immediately after the new provider configuration is verified.
- Record the completion date and next review due date (completion date + 90 days) in Issue #149. The issue is the standing review reminder; no secret values or secret payloads belong in comments.

## Runtime secret contract

The ECS task definitions use Secrets Manager JSON-key selectors from `var.application_secret_arn`; Terraform passes references such as `<secret-arn>:TWILIO_API_KEY::`, not secret values.

| Runtime | REST credentials | Webhook signing tokens |
|---|---|---|
| API | `TWILIO_API_KEY` + `TWILIO_API_SECRET` | `TWILIO_AUTH_TOKENS_JSON` |
| Outbox worker | `TWILIO_API_KEY` + `TWILIO_API_SECRET` | Not required |
| Retention worker | `TWILIO_API_KEY` + `TWILIO_API_SECRET` | Not required |

`TWILIO_ACCOUNT_SID` and the opaque `TWILIO_PROVIDER_ACCOUNT_ID` are separately injected where required. REST authentication always uses the dedicated API Key SID/secret pair. Webhook signature verification uses the Auth Token set. Never substitute an Account Auth Token for REST authentication.

The API task receives `TWILIO_AUTH_TOKENS_JSON`; the worker and retention task do not need webhook signing tokens. The legacy `TWILIO_AUTH_TOKEN` input exists only for local compatibility and is not included in the production ECS secret-key lists.

Terraform must not read or manage secret values. Do not add `aws_secretsmanager_secret_version`, secret strings, API key values, Auth Token values or credential-bearing `tfvars` to this repository. ECS resolves the JSON-key selectors at task start. A secret-version change requires a new ECS deployment; changing Secrets Manager alone does not replace credentials already loaded into running processes.

## Routine rotation procedure

1. Open or update the staging change record and Issue #149. Confirm the staging account, approved test window, budget, verified notification route and assigned credential owners. Do not use production credentials for this procedure.
2. Create a replacement Twilio API Key. Keep the current API Key active while preparing the cutover.
3. Write the new `TWILIO_API_KEY` and `TWILIO_API_SECRET` values into a new Secrets Manager JSON version. Do not put the values in Terraform variables, workflow inputs, command-line arguments or logs.
4. Update `TWILIO_AUTH_TOKENS_JSON` to contain the current and replacement Auth Tokens during the provider-supported overlap, with no more than two entries.
5. Roll the API, outbox-worker and retention-worker ECS services to task definitions that resolve the new secret version. Wait for all old tasks to drain; do not assume that a secret update changes already-running task environments.
6. Verify service health, worker heartbeat, a synthetic provider REST operation, a signed synthetic webhook using the new token, and the recording/retention path. Use only synthetic staging identities and media.
7. Update the provider webhook configuration to the replacement Auth Token. Verify the callback signature and then set `TWILIO_AUTH_TOKENS_JSON` to the new token only. Redeploy the API and confirm the old token is no longer accepted.
8. Revoke the old API Key and old Auth Token in Twilio. Complete this within the 24-hour overlap window.
9. Record only sanitized evidence: secret version identifier (not contents), ECS task-definition revision identifiers, deployment/workflow URLs, verification timestamps and the next review due date. Never attach a secret JSON document or raw provider payload.

If the provider account cannot safely accept an overlapping Auth Token, use a scheduled maintenance cutover: prepare the replacement, update the secret and provider configuration together, deploy, verify, then revoke the old token. Do not temporarily accept more than two tokens.

## Emergency revocation

For suspected compromise, do not wait for the normal rotation window:

1. Disable the affected Twilio integration or webhook path if a safe replacement cannot be deployed immediately; fail closed rather than falling back to an Account Auth Token for REST.
2. Create a replacement API Key and Auth Token through the Twilio Account Administrator.
3. Update the Secrets Manager version and deploy the API, outbox worker and retention worker as applicable.
4. Revoke the compromised API Key and Auth Token immediately. Do not preserve a compromised token in the overlap set.
5. Verify health and signed callback handling with synthetic staging traffic, then record sanitized incident evidence and the next review date.

## Rollback

- **Before old credentials are revoked:** restore the previous Secrets Manager version, redeploy all affected ECS services, verify the previous key/token pair, and stop the cutover. Keep the failed replacement isolated for investigation.
- **After old credentials are revoked:** do not restore or reuse the revoked credential. Create another replacement API Key/Auth Token and perform a fresh cutover.
- If webhook verification fails during overlap, keep the known-good token only if it is not suspected compromised; never expand the set beyond two entries.

## Evidence and external acceptance boundary

CI validates configuration parsing, the one/two-token limit, dedicated REST API-key use and the Terraform secret-reference contract. CI must never rotate a live credential, call Twilio, apply AWS infrastructure or claim that an alert subscription was verified.

Live rotation acceptance requires the approved non-production AWS account and spend controls in #122/#123, a verified notification route, and the Twilio Account Administrator's authorization. Until those prerequisites exist, this runbook is prepared but no live secret version, ECS task or provider credential is changed.
