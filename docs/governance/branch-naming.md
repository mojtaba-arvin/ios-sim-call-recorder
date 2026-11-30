# Human-authored branch naming policy

## Canonical contract

Every new human-authored task branch and pull-request head must match this exact full-string pattern:

```regex
^(main|(feat|fix|test|docs|refactor|perf|ci|build|chore|audit|quality)/issue-[0-9]+-[a-z0-9]+(-[a-z0-9]+)*)$
```

Allowed type prefixes are exactly:

- `feat` — product capability
- `fix` — defect correction
- `test` — tests and validation
- `docs` — documentation
- `refactor` — behavior-preserving restructuring
- `perf` — performance
- `ci` — continuous integration
- `build` — build and packaging
- `chore` — maintenance and governance
- `audit` — evidence-based audit
- `quality` — quality engineering

`main` is the only human-authored exception and remains the repository default branch.

## Issue and slug requirements

- Search for and reuse a relevant open Issue, or create one before creating a task branch.
- The Issue number must be a real Issue in this repository. A PR number, Command ID, date, session ID or invented number is not a substitute.
- Use `<type>/issue-<number>-<slug>`; the slug is lowercase ASCII kebab-case and describes the work.
- Do not put agent, bot, command, session, date or other contributor identity in a branch name.
- Validate locally with `python3 scripts/validate_branch_name.py <branch-name>`.

Examples accepted:

- `main`
- `feat/issue-123-add-audio-ingestion`
- `fix/issue-124-handle-empty-transcript`
- `docs/issue-125-update-contributor-guide`
- `chore/issue-112-enforce-branch-naming-policy`

Examples rejected:

- `feature/123-audio` (unsupported prefix and missing issue marker)
- `feat/add-audio` (missing Issue number)
- `feat/issue-123` (missing slug)
- `research/issue-123-carrier-study` (unsupported prefix)
- `feat/issue-123-add_audio` (underscore)
- `feat/issue-123-Add-Audio` (uppercase)

## CI enforcement boundary

The Repository policy workflow runs the validator on the actual pull-request head name after a branch and PR exist. This is a PR-time gate; it does not prevent arbitrary Git ref creation. Do not claim pre-creation enforcement from this workflow.

The validator has no bot-name exception. No GitHub-generated bot branch is present in the baseline inventory. If a bot-generated PR ref is introduced later, any exemption must be a narrowly identified CI condition for the authenticated bot actor, documented separately; bot refs must remain invalid under the human validator.

## Legacy transition

The policy applies immediately to new human-authored branches and PR heads. Existing refs are historical work, not compliant naming alternatives. Preserve their exact tips, commits, open PRs and review history. Do not mass-rename, delete, force-push, rewrite history, recreate PRs or retarget PRs as cosmetic cleanup.

A legacy open-PR head remains a visible compliance blocker until a lossless migration is separately authorized and completed. A rename may close the existing PR and affect checks/reviews; any migration must preserve its exact head commit and PR metadata/review evidence.

### Baseline inventory (2026-11-30)

Default branch: `main` at `be96d7895a56032cd990fa250152efdacaffe804`.

Canonical existing branches:

| Branch | Head SHA | PR |
|---|---|---|
| `main` | `be96d7895a56032cd990fa250152efdacaffe804` | — |
| `chore/issue-106-commit-identity-policy` | `12164210895937b105f34c5f3241d4e9c1878a32` | #107 |
| `docs/issue-104-issue-title-contract` | `433eb824a7ce484d8e5327e76d399c48eb0229de` | #105 |

Legacy refs preserved without renaming or deletion:

| Branch | Head SHA | PR / disposition |
|---|---|---|
| `docs/carrier-capability-register-20261124` | `f0a1c48619e51548e308c4063a6f802751e1bd14` | No open PR found; preserve |
| `docs/carrier-capability-register-20261125` | `3bbc84936d363000b672a928f06e2e1e02855bb7` | No open PR found; preserve |
| `feat/library-search-and-sorting-20261122` | `d0bca3c2d57c43042e679251bdad21f6335841c4` | No open PR found; preserve |
| `feat/retention-cloudwatch-alerts-20261126` | `160c5287ad961fa55e1399d28e9da289f1ea9585` | No open PR found; preserve |
| `feat/retention-cloudwatch-alerts-20261126-refresh` | `b95a8c20212d46c213f0887017be477a88245962` | No open PR found; preserve |
| `feat/retention-cloudwatch-alerts-20261126-refresh2` | `d1a5342f29e6b08038359f11742be7944a290b5a` | Open PR #103; preserve unchanged; nonconforming active PR head |
| `feat/tenant-api-rate-limits-20261122` | `4dc1fd8ce637a2da010ac20443973ac6d0639fcf` | No open PR found; preserve |
| `feat/twilio-live-acceptance-harness-20261122` | `834d8b91a30c547e67739cbe370bc2b46e0738a7` | No open PR found; preserve |
| `feat/twilio-webhook-rate-limits-20261122` | `94b7027b0c3642d49be5b925bcf15b96486aa126` | No open PR found; preserve |

Open PR #103 uses a legacy date-suffixed head and remains an outstanding active compliance exception. Do not rename/recreate it without a separate lossless migration plan and authorization. PR #105 and #107 already have canonical head names. This inventory is a point-in-time baseline; refresh branch and PR state before any migration or cleanup.

## Ownership and change control

This document and `scripts/validate_branch_name.py` define the source of truth. Any future policy change must update the validator, positive/negative tests, this document, contributor/agent guidance and the PR workflow together. Do not add target-specific human prefixes or exceptions.
