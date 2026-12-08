# adopter-ci: what an adopting repository runs in its own GitHub Actions

Part of the [spec](../../SPEC.md). Runs in the adopting repository's GitHub Actions, from its pinned copy in `tools/merge-coordinator/` (made by `scripts/vendor.sh <tag>`), because GitHub Actions cannot see an installed plugin. Starts at [issue-claim.example.yml](../../issue-claim.example.yml) and [issue-claim-others.example.yml](../../issue-claim-others.example.yml), which the repository copies to `.github/workflows/`, and `scripts/check-vendored.sh`, which it adds to its own CI.

## Does / does not

**Does:** gates a pull request on its issue claim (one open pull request per issue; the lowest number holds), re-checks the other pull requests a change affects, and holds the pinned copy to the release its stamp names.

**Does not:**
- run code from a pull request's head: both claim workflows run the copy from the base or default branch;
- get edited in place: a change is made in this repository, released, and re-vendored with the installed plugin's `vendor.sh` ([README](../../README.md#releases-and-copies-in-other-repositories)).

## Components

| Code | What it does | Detail |
|---|---|---|
| `issue-claim.example.yml` → `scripts/claim-gate.sh <pr>` | The `issue claim` check on `pull_request`; passes on `merge_group`. Writes one claim comment and the duplicate-claim label | [protocol](../../skills/merge-coordinator/references/protocol.md), "Issue claims" |
| `issue-claim-others.example.yml` → `claim-gate.sh --reconcile` / `--after-close` | On `pull_request_target`, re-runs the claim check on the pull requests a change or a close affects | [protocol](../../skills/merge-coordinator/references/protocol.md), "Issue claims" |
| `scripts/claims.sh`, `scripts/lib/claims.py` | The claim rule, the same code the [commands](commands.md) part uses | |
| `scripts/check-vendored.sh` | Compares the copy's git blobs with the stamp: 0 matches, 1 drifted, 2 could not look | [adopting](../../skills/merge-coordinator/references/adopting.md), 1b |

## Talks to

- **In:** GitHub Actions events on the adopting repository.
- **Out:** GitHub through `gh` with the workflow's token: pull requests, issue comments, labels, workflow runs (to re-run the claim check).

## Owns

- **Data:** the `<!-- merge-coordinator:issue-claim -->` comment on each pull request; the duplicate-claim label; the stamp `.github/merge-coordinator.vendor` (source, tag, commit, path, and every file's blob id), written by `vendor.sh`.
- **Interfaces:** the `issue claim` check name, which branch protection can require; the claim workflow's file name, which `claim-gate.sh` finds runs by (`MC_CLAIM_WORKFLOW`, default `issue-claim.yml`).

## Decisions

None recorded in the repository.
