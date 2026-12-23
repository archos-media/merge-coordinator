#!/usr/bin/env bash
# Mark a pull request ready for review, once the CI line is clear.
#
# This is the sanctioned counterpart to guard-ready.sh, the way land.sh is to
# guard-merge.sh: the hook refuses the shortcut, and this is the path it points
# at. Before it acts it checks the title, the issue claim and the Dependabot
# stop, then asks the main question — is any pull request out of draft on
# ground this one shares — and marks it ready only when the answer is no. Out of
# draft means its CI is paid for or running. On a refusal it says where each of
# those pull requests stands, so the reader can tell a live one from an idle one.
#
# WHY WAITING IS CHEAPER THAN NOT WAITING. A draft runs no CI,
# so a pull request that waits spends nothing and cannot go stale. Two ready
# pull requests touching the same files cost a full extra suite between them:
# whichever lands second has main move underneath it, so its merge group builds
# a tree nothing has tested and a CI cache keyed on the tree cannot avoid it.
# Waiting turns two-and-a-bit suites into two.
#
# Usage:  ready.sh                 the pull request for the current branch
#         ready.sh 42              that one
#         ready.sh 42 --force      say it anyway, and say why in the output
#         ready.sh 42 --skip-deps
#                                  the user said "later" to the Dependabot pull
#                                  requests waiting; go on without landing them
#
# WHERE CI STARTS ON REQUEST ("ciStart": "request" in the config), marking ready
# starts nothing, so this marks it ready whoever is ahead and then runs
# request-ci.sh, which asks the main question instead. There it also takes:
#         ready.sh 42 --no-ci      mark it ready and request nothing
#         ready.sh 42 --user-approved
#                                  the user said yes to running CI on #42, which
#                                  is not this checkout's branch
set -euo pipefail

here=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
# shellcheck source=lib/gh.sh
. "$here/lib/gh.sh"

# Before anything else, and in THIS shell rather than in a subshell that cannot
# stop the script. See mc_require_config in lib/gh.sh.
mc_require_config

pr=""
force=0
skip_deps=0
no_ci=0
pass=()
for arg in "$@"; do
	case "$arg" in
	--force)
		force=1
		pass+=("$arg")
		;;
	--skip-deps)
		skip_deps=1
		pass+=("$arg")
		;;
	--user-approved) pass+=("$arg") ;;
	--no-ci) no_ci=1 ;;
	-*) mc_die "unknown option $arg" ;;
	*) pr="$arg" ;;
	esac
done

mc_ci_config || exit 1
if [ "$no_ci" -eq 1 ] && [ "$MC_CI_START" != request ]; then
	mc_die "--no-ci: marking a pull request ready is what starts CI in this repository, so leave it a draft instead."
fi

if [ -z "$pr" ]; then
	pr=$(mc_gh pr view --json number --jq '.number' 2>/dev/null || true)
fi
[ -n "$pr" ] || mc_die "could not tell which pull request. Give the number: ready.sh <number>"

draft=$(mc_gh pr view "$pr" --json isDraft --jq '.isDraft' 2>/dev/null || true)
if [ "$draft" = "false" ] && { [ "$MC_CI_START" != request ] || [ "$no_ci" -eq 1 ]; }; then
	echo "merge-coordinator: #$pr is already ready for review. Nothing to do."
	exit 0
fi
[ "$draft" = "true" ] || [ "$draft" = "false" ] || mc_die "could not read whether #$pr is a draft, so it stays one."

# The squash commit on main takes the pull request TITLE, and a title cannot be
# changed on main after the merge. register.sh uses the branch name as the title
# when it gets no --title, and it has dropped a --title that it was given. So a
# title that is only the branch name stops here. --force does not step over it:
# the fix is one command, and --force is for the CI line.
#
# The comparison ignores case, "-", "_" and "/", a leading "#<issue> " (the form
# register.sh writes) and a leading "worktree-" (the prefix EnterWorktree adds).
title_line=$(mc_gh pr view "$pr" --json title,headRefName --jq '[.title, .headRefName] | @tsv' 2>/dev/null) ||
	mc_die "could not read the title of #$pr, so it stays a draft."
title=${title_line%%$'\t'*}
head_ref=${title_line#*$'\t'}
plain() {
	printf '%s' "$1" | tr 'A-Z_/-' 'a-z   ' | sed -E 's/^#[0-9]+ +//; s/^worktree +//; s/  +/ /g; s/^ +//; s/ +$//'
}
if [ -z "$(plain "$title")" ] || [ "$(plain "$title")" = "$(plain "$head_ref")" ]; then
	mc_die "#$pr has no real title: '$title' is the branch name.
  The squash commit on main takes the title, and main cannot be changed after the merge.
  Set it:        gh pr edit $pr --title \"<one sentence that says what changed>\"
  Read it back:  gh pr view $pr --json title
  It stays a draft."
fi

# A refused issue claim stops this before CI, and --force does not step over it.
# --force is for the CI line. A duplicate claim is a different problem, and the
# required issue claim check would block the merge anyway.
repo=$(mc_repo)
labels=$(mc_gh api "repos/$repo/issues/$pr/labels" --jq '[.[].name] | join(",")' 2>/dev/null) ||
	mc_die "could not read the labels of #$pr, so it stays a draft."
dup_label=$(mc_dup_label)
case ",$labels," in
*",$dup_label,"*) mc_die "#$pr carries $dup_label: another open pull request already claims its issue.
  Read the issue claim comment on #$pr and resolve the claim first. It stays a draft." ;;
esac

if [ "$MC_CI_START" = request ]; then
	# Marking ready starts nothing here, so nobody ahead can make it wait. The
	# request is what starts CI, and request-ci.sh makes both checks.
	if [ "$draft" = true ]; then
		mc_gh pr ready "$pr"
		echo "merge-coordinator: #$pr is ready for review."
	fi
	if [ "$no_ci" -eq 1 ]; then
		echo "  --no-ci: its CI was not requested. When it should run: request-ci.sh $pr"
		exit 0
	fi
	exec bash "$here/request-ci.sh" "$pr" ${pass[@]+"${pass[@]}"}
fi

# A Dependabot pull request waiting stops this, and --force does not step over
# it: the question is the user's, land the bump first or later.
# mc_deps_gate in lib/gh.sh.
mc_deps_gate "$pr" "$skip_deps" 0 || exit 1
mc_ci_line "$pr" "$force" "Leaving #$pr a draft costs nothing." || exit 1

echo "merge-coordinator: marking #$pr ready."
mc_gh pr ready "$pr"
echo "  #$pr is ready for review. CI starts now, and it should be the only pass it needs."
