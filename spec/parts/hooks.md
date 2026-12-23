# hooks: guards and notices inside a Claude Code session

Part of the [spec](../../SPEC.md). Declared in [hooks/hooks.json](../../hooks/hooks.json), which Claude Code loads by itself; each entry runs `bash "${CLAUDE_PLUGIN_ROOT}/scripts/<script>.sh"`. Runs on the developer's machine, in every session where the plugin is installed.

## Does / does not

**Does:** keeps sessions on the landing path. Before a tool call it refuses the shortcuts (a bare merge, a non-draft pull request, a ready while something overlapping is in CI or a Dependabot pull request waits, a worktree for an issue another pull request claims, an edit inside a pinned copy). After entering a worktree it registers the branch as a draft. At session start it says when a pinned copy or the installed plugin is behind the newest release.

**Does not:**
- act in a repository with no `.github/merge-coordinator.json`, except that the merge and ready guards refuse a command whose target repository they cannot read, and the pinned-copy hooks follow the `.github/merge-coordinator.vendor` stamp ([adopting](../../skills/merge-coordinator/references/adopting.md));
- act as a security boundary: it reads the command Claude asked to run, not its subprocesses ([SECURITY](../../SECURITY.md));
- refuse a draft, or `gh pr ready --undo` ([README](../../README.md#hooks-that-keep-sessions-on-the-path)).

## Components

| Code | When | What it does | Detail |
|---|---|---|---|
| `scripts/guard-merge.sh` | Before Bash | Refuses `gh pr merge` or a REST merge of a pull request without the landing label. Fails closed | [protocol](../../skills/merge-coordinator/references/protocol.md) |
| `scripts/guard-ready.sh` | Before Bash | Refuses a non-draft `gh pr create`; refuses `gh pr ready` while a Dependabot pull request waits or `overlap.sh --ci-ahead` finds overlapping work in CI (or cannot look). Where the config's `ciStart` is `request`, being ready starts no CI and it lets both through | [protocol](../../skills/merge-coordinator/references/protocol.md) |
| `scripts/guard-claim.sh` | Before EnterWorktree | Refuses a worktree named for an issue another open pull request claims. Fails open: the issue claim check on GitHub is the gate | [protocol](../../skills/merge-coordinator/references/protocol.md), "Issue claims" |
| `scripts/guard-vendored-edit.sh` | Before Edit, Write, MultiEdit, NotebookEdit | Refuses an edit under a pinned copy's path. Fails open | [adopting](../../skills/merge-coordinator/references/adopting.md), 1b |
| `scripts/register-hook.sh` | After EnterWorktree | Runs `register.sh`, then lists open Dependabot pull requests as context. Always exits 0 | [protocol](../../skills/merge-coordinator/references/protocol.md), "Registration" |
| `scripts/vendor-status.sh` | Session start; after EnterWorktree | Compares each pinned copy's tag, and the installed plugin's version, with the newest release tag. Silent when current | [README](../../README.md#releases-and-copies-in-other-repositories) |
| `scripts/lib/hook-repo.sh`, `scripts/lib/cmd_target.py` | (shared) | Which repository a hook call acts on: one leading `cd`, `-R`, a pull request URL, `GH_REPO`, the REST merge path; anything else that retargets is refused | [README](../../README.md#hooks-that-keep-sessions-on-the-path) |

## Talks to

- **In:** Claude Code, with the tool call's JSON payload on stdin.
- **Out:** the [commands](commands.md) part's scripts (`register.sh`, `overlap.sh`, `claims.sh`, `deps-open.sh`, `request-ci.sh --mode`); GitHub through `gh` (labels, pull requests, the target repository's config); this repository's release tags through `git ls-remote`.

## Owns

- **Data:** none. It reads labels, pull requests and the config.
- **Interfaces:** the hook table in `hooks/hooks.json`; the break-glass prefix `MERGE_COORDINATOR_OVERRIDE=1` for the merge and ready guards; the timeouts `MC_GH_TIMEOUT`, `MC_DEPS_TIMEOUT`, `MC_OVERLAP_TIMEOUT`, `MC_VENDOR_BUDGET`.

## Decisions

None recorded in the repository. The reasons are in each script's header comment.
