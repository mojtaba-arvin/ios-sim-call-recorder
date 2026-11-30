# Contributing

## Branching

Never commit directly to `main`. Before creating a branch, search for and reuse a relevant open Issue or create a real Issue in this repository. Every new human-authored task branch and PR head must match:

```regex
^(main|(feat|fix|test|docs|refactor|perf|ci|build|chore|audit|quality)/issue-[0-9]+-[a-z0-9]+(-[a-z0-9]+)*)$
```

Allowed prefixes are exactly `feat`, `fix`, `test`, `docs`, `refactor`, `perf`, `ci`, `build`, `chore`, `audit` and `quality`. `main` is the only exception. Use the actual Issue number and a lowercase ASCII kebab-case slug describing the work; do not use dates, PR numbers, Command/session IDs or agent identity.

Examples:

- `feat/issue-123-add-audio-ingestion`
- `fix/issue-124-handle-empty-transcript`
- `docs/issue-125-update-contributor-guide`
- `chore/issue-126-refresh-ci-cache`

Validate before publishing:

```sh
python3 scripts/validate_branch_name.py feat/issue-123-add-audio-ingestion
```

The Repository policy workflow validates PR head names after branch creation; it does not prevent arbitrary Git ref creation. Existing legacy refs are preserved and inventoried; they are not valid names for new work. See [the canonical branch naming policy](docs/governance/branch-naming.md).

## Commits

Use the canonical [commit message policy](docs/commit-message-policy.md), which defines allowed types, optional scopes, breaking-change syntax, local validation, and PR enforcement. Install the advisory hook with `git config core.hooksPath .githooks`.
- Separate unrelated changes into separate commits.
- Do not include generated files, secrets, personal call recordings or unredacted diagnostics.

## Pull requests

- Open a Draft PR early when feedback is useful; mark it ready only when its scope is reviewable.
- Explain problem, approach, alternatives, risks, validation and compatibility impact.
- Link issues and attach reproducible evidence for device/carrier behavior.
- State clearly whether claims are confirmed, observed, hypothetical or rejected.
- Do not merge with failing required checks or unresolved high-impact review comments.
- Use the repository-approved merge strategy. Do not squash a dependency stack when doing so would erase prerequisite ancestry or make downstream review ambiguous.

## Testing and evidence

- Simulator-only success is not proof of cellular call audio capture.
- Record exact device identifier, iOS version/build, region, carrier/plan, SIM, network, call scenario and audio route.
- Verify local and remote audio independently.
- Include failure cases and repeat counts; do not report only successful runs.
- Never upload real call content without informed consent and an approved secure test procedure.

## Security and privacy

Never commit credentials, provisioning profiles, private keys, personal data or raw recordings. Use synthetic fixtures by default. Report vulnerabilities privately to the repository owner rather than publishing exploit details in an issue.


## GitHub Issue titles

Use the repository's canonical [Issue title convention](docs/issue-title-convention.md): `<type>(<scope>): <short, clear description>`, with a lowercase Conventional Commit type and concise lowercase kebab-case scope. Keep priority and tracking metadata in labels, milestones, or the Issue body.
