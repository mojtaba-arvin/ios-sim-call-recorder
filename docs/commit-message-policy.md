# Commit message policy

This is the canonical commit-subject contract for this repository. It applies to human-authored commits and squash-merge PR titles. Issue titles are governed separately from commit messages by [the repository's Issue title convention](issue-title-convention.md).

## Header

Use:

```text
<type>(<optional-scope>): <short summary>
<type>(<optional-scope>)!: <short summary>
```

- Type is lowercase and must be one of: `build`, `chore`, `ci`, `docs`, `feat`, `fix`, `infra`, `perf`, `refactor`, `research`, `revert`, `security`, `style`, or `test`.
- Scope is optional. When present, use lowercase ASCII kebab-case (for example `backend`, `ios`, `retention`, `audio-import`).
- Separate the header with exactly one colon and one space.
- Keep the complete subject at or below 100 characters; do not add leading/trailing whitespace or a trailing period.
- Write a specific, action-oriented summary. Prefer imperative wording. Avoid generic subjects such as `updates`, `work`, `misc`, `fix stuff`, and `WIP`.
- Imperative mood and meaningfulness are editorial review criteria; the validator checks only deterministic syntax and prohibited generic summaries.

The allowed types intentionally include established repository history (`infra`, `research`, `security`, and `style`) as well as common Conventional Commit types. Do not remove a type without first auditing its use in reachable history and active branches.

## Breaking changes

A breaking header uses `!` immediately before the colon and must include a non-empty `BREAKING CHANGE:` footer after a blank line. The footer must explain the incompatible behavior and migration impact. A footer without the header marker is permitted only when describing a breaking change in an explicitly documented context; prefer using both together.

## Narrow exceptions

- Git-generated default merge commits are not ordinary commit subjects. The PR commit validator permits them only when GitHub reports at least two parents and the subject begins with `Merge `. This does not exempt ordinary commits that merely contain the word “merge”.
- Custom merge commits may use the normal typed header `merge(<optional-scope>): <summary>`, but only when GitHub reports at least two parents. The scope remains optional as in the general header grammar; a single-parent commit using type `merge` is rejected. All normal length, punctuation, generic-summary and breaking-change checks still apply.
- The initial repository commit is historical and is not rewritten. It is not expected to pass the normal header grammar.
- Revert commits use the `revert` type and should identify the reverted change in the summary or body.
- Genuine automation must follow the separate commit identity and attribution policy; identity exceptions do not waive message syntax.

## Validation

Run the validator locally:

```sh
python3 scripts/check_commit_message.py --message-file .git/COMMIT_EDITMSG
```

Install the repository's advisory hook in each clone:

```sh
git config core.hooksPath .githooks
```

The `commit-msg` hook rejects malformed messages before commit creation. It is local developer feedback and can be bypassed or may not be installed.

The Release Preflight workflow validates the squash PR title and every PR commit using complete GitHub API pagination. Its `commit-message` job checks out the trusted default branch (never the PR head), runs validator tests, and validates all commit pages with read-only `contents` and `pull-requests` permissions. The required aggregate `repository-policy` job uses `if: always()` and an explicit failing guard when the dependency is failed, cancelled, or skipped; therefore a skipped aggregate cannot accidentally pass. The active ruleset already requires the `repository-policy` context. No branch-protection or ruleset change is needed. PR CI validates after a PR exists; it does not prevent arbitrary branch/ref creation. Required-at-merge enforcement exists only if GitHub branch protection/rulesets require the aggregate check.

## Rollout and history

The initial audit covers all commits reachable from `main` and every currently open PR. Historical merged commits are reported, not rewritten. Legacy subjects, GitHub-generated merge commits, and the initial commit remain intact. New commits and PR titles must comply prospectively.


## Examples

Valid subjects:

```text
feat(backend): add durable command dispatch
fix: reject malformed consent proof
docs(git): clarify subject grammar
ci(workflows): validate all pull request commits
infra(ops): add retention worker alarms
```
