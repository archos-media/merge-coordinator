# Changelog

Every release of merge-coordinator, newest first. A release is a tag
`vN.N.N` matching `version` in `.claude-plugin/plugin.json`, and its heading
here is `## [vN.N.N]`, the form this repository's own release guard looks for.
The section under it is published as that tag's GitHub Release, and CI
fails a pull request whose version has no section.

## [v0.7.0]

- **Added:** `"ciStart": "request"`, an optional config key for a repository
  whose CI runs only when somebody asks for it, not when a pull request is
  pushed or marked ready. `scripts/request-ci.sh` asks: it re-runs the pull
  request's own run, whole. It refuses a pull request that is not the branch
  the session is on unless given `--user-approved`, and it makes the overlap
  and Dependabot stops that `ready.sh` makes elsewhere. `requestWorkflows`
  lists the workflow files when there is more than one. The workflow has to
  match: see section 5b of the adoption guide. Without the key,
  CI starts as before; `ready.sh` and the ready hook read the default branch's
  config to know that, and `ready.sh` stops when it cannot.
- **Changed, only where `ciStart` is `request`:** `ready.sh` marks a pull
  request ready whoever is ahead of it, then runs `request-ci.sh` (`--no-ci`
  stops before that). The ready hook lets a bare `gh pr ready` and a
  non-draft `gh pr create` through, since neither starts CI. A ready pull
  request holds up others only while its CI is running or green. `land.sh`
  says when a red required check means CI was never requested, or was
  requested by an account the workflow does not list, and `--update-branch`
  requests CI on the updated head (with `--user-approved` for a pull request
  that is not the session's branch). `/merge-status` shows a head whose CI was
  not requested as `no CI`, not `FAILED`.
- **Fixed:** the cost report timed a re-run from the first attempt's creation,
  so a run re-run hours later was reported as hours long.

## [v0.6.0]

- **Changed:** on `serialized-claim`, a pull request the default branch has
  moved past is stale only when the default branch changed one of its files
  (a file it renamed counts under both names) or a file in a hotspot it is in,
  or either side changed a file in a `rule: alone` hotspot. Otherwise `land.sh` lands it without a rebase, and `/merge-status` shows it
  as `current (+N)`. Before, any commit on the default branch made every other
  ready pull request rebase and run its CI again, though `ready.sh` had let
  them run side by side because they share no ground; with many landings a
  day on a busy runner, most CI runs were those repeats. Anything that cannot
  be read or may be cut short still counts as stale. What file names cannot
  show, a change in one file breaking code in another, is caught by the CI run
  on the default branch after the land; put such paths in a hotspot to order
  them.
- **Changed:** `docsOnlyPathsFile` now only names the case: a fresh head
  behind only by listed Markdown reads `current (docs +N)`. A list that cannot
  be read, names nothing or has a `!` line still answers stale.

## [v0.5.7]

- **Added:** `docsOnlyPathsFile`, an optional config key naming a docs list in
  the repository (one glob a line, `*` within a folder, `**` across). On
  `serialized-claim`, a pull request behind the default branch only by
  Markdown files on that list, none of which it changes itself (renames count
  under both names) and none sharing a hotspot with its own files, is still
  fresh: `land.sh`
  lands it without a rebase and `/merge-status` shows it as
  `current (docs +N)`. The list is read from the default branch, and anything
  that cannot be read or may be cut short counts as stale. Without the key,
  nothing changes.

## [v0.5.6]

- **Added:** `SPEC.md` and `spec/parts/`, an architecture spec: what the
  plugin is, its running parts and how they connect, the rules that must not
  break, and where every doc is. `.claude/CLAUDE.md` points agents at it.
- **Changed:** the top-level `SPEC.md` and `spec/**` no longer need a version
  bump, like `README.md` and `.github/**`.
- **Fixed:** docs that disagreed with the code. The protocol now gives the
  merge-queue behaviour of steps 3 and 7, says the branch is deleted by the
  merge in step 5 (not step 6), and lists every test seam. The adoption guide
  names the hooks that act without a config and the duplicate-claim label, and
  the skill names the merge and ready guards' exception. `/merge-ready` names the title and
  duplicate-claim stops, and `config.example.json` names the optional
  `labels.duplicateClaim`.

## [v0.5.5]

- **Added:** a branch or worktree name can mark its issue number with the
  word `issue`: `fix-issue-12-nav`, `issue_7` and `issue12` claim #12, #7 and
  #12. A marked number may have 1 to 5 digits, so a repository whose issues are
  still below #100 no longer needs `--issue` when its branch names mark the
  number this way. It wins over a bare number in the same name. Bare numbers
  keep the old rule (one segment of 3 to 5 digits), so `nav-phase-2` and
  `upgrade-node-20` still give nothing.

## [v0.5.4]

- **Fixed:** without a merge queue, `/merge-status` showed a pull request that
  was behind and conflicted with the base as "behind N", with its old green
  beside it. A conflicting branch runs no CI, so that green meant nothing. The
  column now reads `CONFLICT`, and the footer says it needs a rebase by hand.
  If GitHub has not yet worked out whether it conflicts, the report asks once
  more; a pull request it still cannot read is named in the footer.
- **Changed:** on a `CONFLICT` row, with or without a merge queue, CHECKS
  reads `stale` instead of the last result.

## [v0.5.3]

- **Docs:** the README opens with a short demo: two pull requests write the
  same changelog block, one lands as a release, and the plugin stops the other
  until its entry is re-added by hand.

## [v0.5.2]

- **Tests:** all three usage-error cases for `claim-gate.sh --reconcile` in
  `test-claims.sh` now check that nothing is re-run. Only the first checked it
  before.

## [v0.5.1]

- **Fixed:** `config.example.json` and the adoption guide now include
  `ciWorkflow`, the file name of the workflow that runs CI on pull requests.
  `/merge-ready` and the report after a land both read it, and a config copied
  from the example used to lack it. A new suite, `test-config-keys.sh`, fails
  when a script requires a key the example leaves out.
- **Changed:** the report after a land (`queue-cost.sh`) no longer reads a job
  named "Already proven" for cache lines. That job belonged to one repository's
  CI; everywhere else the report printed "could not read" for every merge
  group. It still reports the minutes on the pull request and on the queue.
- **Changed:** `actions/checkout` is pinned to v7.0.1 (Node 24) in this
  repository's workflow and in both example workflows.
- **Docs:** the adoption guide no longer says "here" about measurements taken on
  another repository; the test loop in the README and CONTRIBUTING now exits
  non-zero when a suite fails; small corrections in the skill and commands.

## [v0.5.0]

The first public release, under the Apache License 2.0.

- **Register:** a draft pull request opened when work starts, declaring the
  paths it expects to touch, so other sessions see it before any code exists
  (`/merge-register`, and by itself on entering a worktree).
- **Order:** `/merge-ready` takes a pull request out of draft only once no
  other ready one touches the same files or hotspots. `/merge-status` shows
  everything in flight, whose checks really passed, and who holds the claim.
- **Land:** `/merge-land` runs an idempotent sequence: preflight, claim,
  freshness, verify on the exact head commit, land through GitHub's merge
  queue or by squash, check the newest release heading survived, and tell
  every open pull request the landing affected, with the reason.
- **Dependabot:** a waiting Dependabot pull request stops other readies and
  landings until the session asks; `/merge-deps` reviews one and acts on it.
- **Hooks:** a bare `gh pr merge`, a non-draft `gh pr create` and a bare
  `gh pr ready` are refused in a repository that has opted in; a worktree for
  an issue another pull request has claimed is refused; a pinned copy of the
  plugin in another repository cannot be edited, and a session is told when
  one is behind the latest release.
- **Issue claims:** example workflows that fail a second pull request for an
  issue another one already claims.
- **Pinned copies:** `vendor.sh` and `check-vendored.sh`, for repositories
  whose CI or other agents need the scripts.
- **Checks:** offline test suites for every script, `probe-live.sh` for the
  GitHub API reads, and CI that validates the plugin and installs it clean.
