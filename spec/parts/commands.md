# commands: the slash commands, the skill and the landing scripts

Part of the [spec](../../SPEC.md). Starts at [commands/](../../commands/) (five slash commands) and [skills/merge-coordinator/SKILL.md](../../skills/merge-coordinator/SKILL.md), which Claude Code matches by its description; each command runs scripts in `scripts/`. Runs on the developer's machine, inside a Claude Code session.

## Does / does not

**Does:** the coordination itself. Registers a branch as a draft with the paths it expects to touch; starts a pull request's CI only when nothing overlapping is already in CI, by taking it out of draft or, where the config's `ciStart` is `request`, by re-running its run; reports what is in flight; lands a pull request through the landing sequence (deps, preflight, claim, freshness, verify, land, release guard, notify); reviews a Dependabot pull request and records a verdict.

**Does not:**
- run local git work while landing: `land.sh` prints the rebase commands and stops ([land.sh](../../scripts/land.sh), header);
- carry state between runs: every step re-reads GitHub ([protocol](../../skills/merge-coordinator/references/protocol.md));
- let a declared footprint remove a warning or change the landing order ([SKILL.md](../../skills/merge-coordinator/SKILL.md));
- read any repository specifics from anywhere but `.github/merge-coordinator.json`; there is no fallback to `config.example.json` ([lib/gh.sh](../../scripts/lib/gh.sh)).

## Components

| Code | What it does | Detail |
|---|---|---|
| `commands/merge-register.md` → `scripts/register.sh` | Opens or updates the draft pull request and its footprint block (an empty commit if the branch has none) | [protocol](../../skills/merge-coordinator/references/protocol.md), "Registration" |
| `commands/merge-ready.md` → `scripts/ready.sh` | Title, duplicate-claim and Dependabot stops, then `overlap.sh --ci-ahead`, then `gh pr ready`. Where `ciStart` is `request`: title and duplicate-claim stops, `gh pr ready`, then `request-ci.sh` | [merge-ready](../../commands/merge-ready.md) |
| `scripts/request-ci.sh` | Where `ciStart` is `request`: starts CI by re-running the pull request's own run, after the Dependabot and overlap stops. Refuses a pull request that is not the session's branch without `--user-approved` | [adopting](../../skills/merge-coordinator/references/adopting.md), 5b |
| `commands/merge-status.md` → `scripts/queue-state.sh`, `scripts/overlap.sh` | What is in flight: freshness, checks (`no CI` where nobody has requested it), claims, worktrees, Dependabot; then the ordering analysis | [merge-status](../../commands/merge-status.md) |
| `commands/merge-land.md` → `scripts/land.sh` | The landing sequence, steps 0 to 7; `--post-merge` finishes steps 6 and 7 after a merge queue lands | [protocol](../../skills/merge-coordinator/references/protocol.md) |
| `commands/merge-deps.md` → `scripts/deps.sh` | Facts on one Dependabot pull request; `--record` sets a `deps:*` label and a verdict comment | [protocol](../../skills/merge-coordinator/references/protocol.md), "Dependabot gate" |
| `scripts/overlap.sh` | Ordering: textual, hotspot, dependency and declared overlap between open pull requests | [protocol](../../skills/merge-coordinator/references/protocol.md), "Ordering" |
| `scripts/claims.sh`, `scripts/lib/claims.py` | Which open pull request claims which issue; the lowest number holds | [protocol](../../skills/merge-coordinator/references/protocol.md), "Issue claims" |
| `scripts/lib/freshness.py` | The freshness rule: whether a head that is behind the base is still fresh because the base changed none of its files and no hotspot it is in, and neither side changed a `rule: alone` hotspot, read by `land.sh` step 3 and `queue-state.sh` on `serialized-claim` | [protocol](../../skills/merge-coordinator/references/protocol.md), "Step 3 — freshness" |
| `scripts/deps-open.sh` | Lists open Dependabot pull requests, behind the Dependabot stop in ready and land | [protocol](../../skills/merge-coordinator/references/protocol.md), "Dependabot gate" |
| `scripts/queue-cost.sh` | What a land cost in CI runs, printed after `--post-merge` | |
| `scripts/lib/gh.sh` | The `gh` wrapper (`MC_GH`), config readers, and the shared reads every script uses | [lib/gh.sh](../../scripts/lib/gh.sh) |
| `skills/merge-coordinator/` | When a session should coordinate, the four traps, recovery | [SKILL.md](../../skills/merge-coordinator/SKILL.md) |

## Talks to

- **In:** a Claude Code session, through the slash commands; the [hooks](hooks.md) part runs `register.sh`, `overlap.sh`, `claims.sh`, `deps-open.sh` and `request-ci.sh --mode`.
- **Out:** GitHub through `gh`: pull requests, labels, comments, check runs and statuses, compare, update-branch, merge (squash, or `--auto` to a merge queue), workflow dispatch for `outOfQueueCi`, workflow runs and their re-run for `request-ci.sh`, the config on the default branch when the checkout's does not say how CI starts, the CHANGELOG on the default branch for the release guard, and the `docsOnlyPathsFile` list on the default branch for step 3 and `/merge-status`. `git` to read where it is (`git rev-parse`, `git worktree list`, `git branch --show-current`), and to write only in `register.sh` (an empty commit and a push of the session's own branch).

## Owns

- **Data:** on GitHub, per adopting repository: the labels `labels.landing`, `labels.blocked` and `labels.needsRebase` name in the config (`merge:landing`, `merge:blocked`, `merge:needs-rebase` in the example) and the fixed `deps:safe`, `deps:unsafe`, `deps:needs-fixup`; the `<!-- merge-coordinator:footprint -->` block in a pull request body; the notify and verdict comments. It reads, but does not write, the duplicate-claim label the [adopter-ci](adopter-ci.md) part owns.
- **Interfaces:** the five slash commands and their flags; the config file `.github/merge-coordinator.json` ([config.example.json](../../config.example.json) has every key and why); exit codes 0 / 1 / 2 / 3 where a script answers a question.

## Decisions

None recorded in the repository. [CHANGELOG](../../CHANGELOG.md) says what each release changed.
