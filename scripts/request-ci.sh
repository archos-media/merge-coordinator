#!/usr/bin/env bash
# Start CI on a ready pull request, in a repository where nothing else does.
#
# WHAT THIS IS FOR. With "ciStart": "request" in the config, pushing to a pull
# request or marking it ready runs no real job: the workflow's jobs wait for a
# full re-run by a listed account (references/adopting.md, section 5b). So the
# runner's time goes to the pull request somebody decided to land, not to every
# one somebody marked ready. This is that decision, as a command.
#
# IT RE-RUNS THE PULL REQUEST'S OWN RUN. GitHub judges a pull request by the
# checks of its own pull_request runs, so a workflow_dispatch run on the same
# commit proves nothing to it. And it re-runs ALL of the run: "re-run failed
# jobs" reuses the base commit an earlier attempt recorded.
#
# WHOSE PULL REQUEST. A session may start CI for the branch it is working on.
# Any other pull request is somebody else's turn on the runner, so it takes
# --user-approved, which says the user was asked about THAT pull request and
# said yes. Asking is the session's job; this only refuses to guess.
#
# Usage:  request-ci.sh                 the pull request for the current branch
#         request-ci.sh 42              that one
#         request-ci.sh 42 --user-approved
#                                       the user said yes to running CI on #42,
#                                       which is not this checkout's branch
#         request-ci.sh 42 --force      go past the pull requests ahead of it
#         request-ci.sh 42 --skip-deps  the user said "later" to the Dependabot
#                                       pull requests waiting
#         request-ci.sh --mode          print how CI starts here, "ready" or
#                                       "request", and do nothing (the ready
#                                       hook asks this)
#
# Exit 0: CI was requested, or was already running or green on this head.
# Exit 1: nothing was requested, and the reason is printed.
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=lib/gh.sh
. "$here/lib/gh.sh"

mc_require_config

pr=""
approved=0
force=0
skip_deps=0
mode_only=0
for arg in "$@"; do
	case "$arg" in
	--user-approved) approved=1 ;;
	--force) force=1 ;;
	--skip-deps) skip_deps=1 ;;
	--mode) mode_only=1 ;;
	-*) mc_die "unknown option $arg" ;;
	*) pr="$arg" ;;
	esac
done

mc_ci_config || exit 1
if [ "$mode_only" -eq 1 ]; then
	printf '%s\n' "$MC_CI_START"
	exit 0
fi
[ "$MC_CI_START" = request ] || mc_die "CI starts by itself in this repository when a pull request is marked ready, so there is nothing to request. Use ready.sh."

if [ -z "$pr" ]; then
	pr=$(mc_gh pr view --json number --jq '.number' 2>/dev/null || true)
fi
case "$pr" in
'' | *[!0-9]*) mc_die "could not tell which pull request. Give the number: request-ci.sh <number>" ;;
esac

repo=$(mc_repo)
row=$(mc_gh api "repos/$repo/pulls/$pr" \
	--jq '[.state, (.draft | tostring), .head.sha, .head.ref, (.head.repo.full_name // "-")] | @tsv' 2>/dev/null) ||
	mc_die "could not read #$pr, so its CI was not requested."
IFS=$'\t' read -r state draft sha head_ref head_repo <<<"$row"
[ "$state" = open ] || mc_die "#$pr is $state, so there is no CI to request."
[ "$draft" = false ] || mc_die "#$pr is a draft. Mark it ready first: ready.sh $pr does that, then requests its CI."

if [ "$approved" -eq 0 ]; then
	branch=$(git branch --show-current 2>/dev/null || true)
	if [ "$head_ref" != "$branch" ] || [ "$head_repo" != "$repo" ]; then
		mc_die "#$pr is not the branch this session is on ('$head_ref', and this is '${branch:-no branch}').
  Its CI was not requested. Name #$pr to the user and ask whether to run CI on it.
  If they say yes:  request-ci.sh $pr --user-approved"
	fi
fi

# One word for where a workflow's newest run on this head stands, in $phase,
# with its id in $run_id. "none" is an answer; a failed read stops the script.
read_run() {
	local line
	line=$(mc_ci_run "$sha" "$1") || mc_die "could not read the runs of $1 on ${sha:0:8}, so CI was not requested."
	run_id=${line%%$'\t'*}
	phase=$(mc_ci_phase "$line" "$pr") || mc_die "could not read who opened #$pr, so CI was not requested."
}

todo=""
while IFS= read -r workflow; do
	read_run "$workflow"
	case "$phase" in
	green) echo "merge-coordinator: $workflow is already green on ${sha:0:8}." ;;
	running) echo "merge-coordinator: $workflow is already running on ${sha:0:8}." ;;
	*) todo="$todo$workflow
" ;;
	esac
done <<EOF
$MC_CI_WORKFLOWS
EOF
if [ -z "$todo" ]; then
	echo "  Nothing to request for #$pr."
	exit 0
fi

# The two stops ready.sh makes where marking ready is what starts CI. Here the
# request starts it, so they are made here.
mc_deps_gate "$pr" "$skip_deps" 0 || exit 1
mc_ci_line "$pr" "$force" "Waiting costs #$pr nothing: it stays ready and runs no CI." || exit 1

# GitHub refuses to re-run a run that is still going, and a push's own short run
# goes first. It is also registered a few seconds after the push. So wait for
# it, with a limit: on a busy runner it can queue behind other work.
tries=${MC_REQUEST_TRIES:-15}
pause=${MC_REQUEST_SLEEP:-3}
failed=0
requested=0
while IFS= read -r workflow; do
	[ -n "$workflow" ] || continue
	i=0
	while :; do
		read_run "$workflow"
		case "$phase" in
		none | first) ;;
		*) break ;;
		esac
		i=$((i + 1))
		[ "$i" -lt "$tries" ] || break
		sleep "$pause"
	done
	case "$phase" in
	green | running)
		echo "merge-coordinator: $workflow is $phase on ${sha:0:8}."
		continue
		;;
	first)
		echo "merge-coordinator: the push's own run of $workflow has not finished, and GitHub cannot re-run it until it does. Run this again in a minute." >&2
		failed=1
		continue
		;;
	none)
		# Another listed workflow may have a path filter that skipped it.
		if [ "$workflow" != "$MC_CI_WORKFLOW" ]; then
			echo "merge-coordinator: $workflow has no run on ${sha:0:8}, so there is nothing of it to request."
			continue
		fi
		if [ "$(mc_mergeable_settled "$pr")" = CONFLICTING ]; then
			echo "merge-coordinator: #$pr conflicts with the default branch, and GitHub starts no run on a conflicting pull request. Rebase it, push, and run this again." >&2
		else
			echo "merge-coordinator: $workflow has no run on ${sha:0:8}, so there is nothing to re-run. Push a commit, then run this again." >&2
		fi
		failed=1
		continue
		;;
	esac
	if ! mc_gh api --method POST "repos/$repo/actions/runs/$run_id/rerun" >/dev/null; then
		# An error on a write does not say the write failed: read it back.
		read_run "$workflow"
		if [ "$phase" != running ]; then
			echo "merge-coordinator: GitHub refused to re-run $workflow (run $run_id). CI was not requested. A run older than 30 days cannot be re-run: push a commit." >&2
			failed=1
			continue
		fi
	fi
	echo "merge-coordinator: requested $workflow on #$pr at ${sha:0:8} (run $run_id)."
	requested=1
done <<EOF
$todo
EOF
# GitHub takes the re-run from anybody who can push. The workflow then runs its
# jobs only for a listed account, and nothing here can see that list.
if [ "$requested" -eq 1 ]; then
	echo "  If every job but the last is skipped, the workflow does not list this account."
fi
exit "$failed"
