# merge-coordinator spec

How merge-coordinator is built: what it is, which parts run and how they connect, the rules that must not break, and where every topic doc is. Read this page, and the pages for the parts your work touches, before you plan. A PR that changes a part updates its page here in the same PR.

## Direction

**A Claude Code plugin that orders concurrent pull requests, so that landing one never silently invalidates another session's green CI.** It is for repositories where several Claude Code sessions (or people) land pull requests on one default branch at once. It refuses a land on a green check that never saw what the current base changed in the pull request's files or hotspots, works out which pull requests may land in parallel, and tells the pull requests a landing has invalidated, with the reason. It is open source under Apache-2.0; the scope is kept narrow on purpose: GitHub, Claude Code, the landing sequence and what it needs ([CONTRIBUTING](CONTRIBUTING.md)).

## Context

```mermaid
flowchart LR
  s([Claude Code sessions]) --> P{{merge-coordinator}}
  m([Maintainer]) -->|vendor.sh, probe-live.sh| P
  P -->|gh, git: PRs, labels, comments, checks, merges| gh[GitHub: the adopting repository]
  P -->|git ls-remote, clone| rel[GitHub: this repository's release tags]
```

- **A developer's machine:** the hooks and the slash commands, inside Claude Code, installed as a plugin (`claude plugin install`). Every network call is `gh` or `git`, run as the user.
- **An adopting repository's GitHub Actions:** the issue claim check and the pinned-copy check, run from a pinned copy in `tools/merge-coordinator/`.
- **This repository's GitHub Actions:** the offline suites, then the release tag and GitHub Release on `main`.

All state is on GitHub (labels, a block in the pull request body, comments) plus, in each adopting repository, the config file `.github/merge-coordinator.json` and, where it keeps a pinned copy, the stamp `.github/merge-coordinator.vendor`. There is no database.

## Parts

```mermaid
flowchart LR
  hooks[hooks] -->|runs register.sh, overlap.sh, claims.sh, deps-open.sh, request-ci.sh| cmds[commands]
  cmds -->|labels, footprint block, comments, merges| GH[(GitHub)]
  hooks -->|reads labels, PRs| GH
  adopt[adopter-ci] -->|claim label, claim comment, re-runs| GH
  adopt -.->|reads the same claim rule as| cmds
  ci[ci-release] -->|tag, GitHub Release| GH
  ci -.->|tags a release that| adopt
```

| Part | What it is |
|---|---|
| [hooks](spec/parts/hooks.md) | Claude Code hooks that refuse a bare merge, a non-draft PR and an early ready (where ready starts CI), a claimed issue's worktree and edits to a pinned copy; register a branch on entering a worktree; report stale pinned copies |
| [commands](spec/parts/commands.md) | The five slash commands, the skill that tells a session when to use them, and the scripts that do the work: register, ready, request CI, status, land, Dependabot review |
| [adopter-ci](spec/parts/adopter-ci.md) | What an adopting repository runs in its own GitHub Actions from its pinned copy: the issue claim check and `check-vendored.sh` |
| [ci-release](spec/parts/ci-release.md) | This repository's "Tests" workflow: offline suites, plugin validation, version and CHANGELOG checks, then the release tag and GitHub Release |

**One-off tools, not parts:** `scripts/vendor.sh` (makes a pinned copy in another repository, run by hand from the installed plugin) and `scripts/probe-live.sh` (read-only check of every API read against a real repository, run by hand).

**Code layout:** `.claude-plugin/` the manifests; `hooks/hooks.json` the hook table; `commands/` and `skills/merge-coordinator/` what a session reads; `scripts/` every mechanism, with `scripts/lib/` shared by all of them (`gh.sh` the `gh` wrapper and config readers, `hook-repo.sh` and `cmd_target.py` which repository a hook call acts on, `claims.py` the issue claim rule, `freshness.py` the freshness rule for a head the base has moved past, `fixture-gh.sh` the tests' stand-in `gh`); `scripts/test-*.sh` the offline suites; `*.example.*` at the top the files an adopting repository copies.

## Rules that must not break

Each rule links to where it is decided or written in full.

1. **The merge guard and the landing checks fail closed.** The merge guard refuses when it cannot read the landing label, and a required check that cannot be found is a failure, never a pass. The exceptions are on purpose, and each says so: `guard-claim.sh` (the issue claim check on GitHub is the gate) and `guard-vendored-edit.sh` fail open, and the merge and ready guards let a command through on a machine with no Python, where they cannot read anything. ([guard-merge.sh](scripts/guard-merge.sh), header; [lib/gh.sh](scripts/lib/gh.sh), header; [guard-claim.sh](scripts/guard-claim.sh), header; [guard-merge.sh](scripts/guard-merge.sh), "No python")
2. **A merge goes through the landing sequence.** The merge hook refuses a merge of a pull request that does not hold the landing label, and refuses when it cannot read the label. ([guard-merge.sh](scripts/guard-merge.sh), header)
3. **`land.sh` does no local git work.** It only talks to GitHub; when a branch needs a rebase it prints the commands and stops. ([land.sh](scripts/land.sh), header)
4. **`land.sh` carries no state.** It reads the world each time, so every step can be re-run. ([protocol](skills/merge-coordinator/references/protocol.md), top)
5. **A declared footprint never removes a warning and never changes the landing order.** It unions with the real file list and never replaces it. ([SKILL.md](skills/merge-coordinator/SKILL.md), "Before you start work"; [protocol](skills/merge-coordinator/references/protocol.md), "Declared paths")
6. **A pinned copy is never edited.** Change it here, release, re-vendor. ([SKILL.md](skills/merge-coordinator/SKILL.md), top; [README](README.md#releases-and-copies-in-other-repositories))
7. **A change that ships raises the version**, because an installed plugin updates only when it changes. ([check-version-bump.sh](scripts/check-version-bump.sh), header; [CONTRIBUTING](CONTRIBUTING.md))
8. **The merge hook can be stepped over in an emergency**, because a control that cannot be gets deleted rather than respected. `MERGE_COORDINATOR_OVERRIDE=1` passes the merge and ready hooks; `land.sh --admin` steps over the review requirement and nothing else. ([guard-merge.sh](scripts/guard-merge.sh), header; [README](README.md#hooks-that-keep-sessions-on-the-path); [protocol](skills/merge-coordinator/references/protocol.md), "Step 1 — preflight")
9. **The hooks are guardrails for agents, not a security boundary.** They read the command Claude asked to run, not its subprocesses. ([SECURITY](SECURITY.md); [guard-merge.sh](scripts/guard-merge.sh), header)
10. **It reads no token itself and sends nothing anywhere but GitHub**, through `gh` and `git` run as the user. ([SECURITY](SECURITY.md); [README](README.md#faq))

## Map

**Parts:** each part's page links its topic docs.
- [SKILL.md](skills/merge-coordinator/SKILL.md): when and how a session coordinates.
- [protocol](skills/merge-coordinator/references/protocol.md): the landing sequence step by step, registration, issue claims, the Dependabot stop, ordering, test seams.
- [adopting](skills/merge-coordinator/references/adopting.md): install, pinned copies, config, labels, CI for drafts, CI on request, the probe.
- [commands/](commands/): one file per slash command.

**Cross-cutting:**
- Configuration: [config.example.json](config.example.json) (every key, with its reason), [probe.example.json](probe.example.json).
- Releases and pinned copies: [README](README.md#releases-and-copies-in-other-repositories), [CHANGELOG](CHANGELOG.md).
- Security: [SECURITY](SECURITY.md).

**Process:** [README](README.md), [CONTRIBUTING](CONTRIBUTING.md), [CHANGELOG](CHANGELOG.md), [SUPPORT](SUPPORT.md), [CODE_OF_CONDUCT](CODE_OF_CONDUCT.md), [.claude/CLAUDE.md](.claude/CLAUDE.md) (agent instructions).
