#!/usr/bin/env bash
# Tests request-ci.sh, and ready.sh where it hands over to it: CI that starts
# only when a session asks.
#
# The proof is the call log. A request is one POST to a run's rerun endpoint, so
# each refusal is checked by that call being ABSENT, and each request by it being
# there for the right run. An exit status alone would pass for the wrong reason.
#
# gh is the routed fixture (lib/fixture-gh.sh), and overlap.sh and deps-open.sh
# are fakes beside a copy of the scripts. The fixture does not run --jq, so
# mc_ci_run's filter is checked by probe-live.sh instead.
set -euo pipefail

contains() {
	case "$1" in
	*"$2"*) return 0 ;;
	esac
	return 1
}

cd "$(dirname "$0")"
WORK=$(mktemp -d)
trap 'rm -rf "$WORK"' EXIT

pass=0
fail=0
ok() { echo "ok: $1"; pass=$((pass + 1)); }
bad() { echo "FAIL: $1"; shift; printf '%s\n' "$*" | sed 's/^/    /'; fail=$((fail + 1)); }

mkdir -p "$WORK/scripts/lib" "$WORK/fix" "$WORK/checkout"
cp ./request-ci.sh ./ready.sh "$WORK/scripts/"
cp ./lib/gh.sh ./lib/fixture-gh.sh ./lib/claims.py "$WORK/scripts/lib/"
printf '#!/usr/bin/env bash\n[ -z "${FAKE_AHEAD:-}" ] || { printf "%%s\\n" "$FAKE_AHEAD"; exit 1; }\n' >"$WORK/scripts/overlap.sh"
printf '#!/usr/bin/env bash\n[ -z "${FAKE_DEPS:-}" ] || printf "90\\twaiting\\t3\\tpassed\\t-\\tBump x\\n"\n' >"$WORK/scripts/deps-open.sh"

# The checkout the session stands in: its branch is "mine".
git init -q "$WORK/checkout"
git -C "$WORK/checkout" symbolic-ref HEAD refs/heads/mine
cd "$WORK/checkout"

config() {
	printf '{ "repo": "example/repo", "defaultBranch": "main", "ciWorkflow": "ci.yml"%s,\n  "labels": { "landing": "merge:landing", "blocked": "merge:blocked", "needsRebase": "merge:needs-rebase" } }\n' "$1"
}
config ', "ciStart": "request"' >"$WORK/request.json"
config ', "ciStart": "sometimes"' >"$WORK/bad.json"
config '' >"$WORK/silent.json"

FIX="$WORK/fix"
export MC_GH="$WORK/scripts/lib/fixture-gh.sh"
export MC_FIXTURES="$FIX"
export MC_REQUEST_SLEEP=0 MC_REQUEST_TRIES=3 MC_MERGEABLE_SLEEP=0
TAB=$(printf '\t')

# line <name> <id> <status> <conclusion> <attempt> — one mc_ci_run line.
line() { printf '%s\t%s\t%s\t%s\n' "$2" "$3" "$4" "$5" >"$FIX/$1"; }

# setup [<ci.yml response>] — ready pull request #7 on the branch "mine". By
# default its push's short run has finished and nobody asked for CI.
setup() {
	rm -rf "$FIX"
	mkdir -p "$FIX"
	export MC_CONFIG="$WORK/request.json"
	unset FAKE_AHEAD FAKE_DEPS
	: >"$FIX/calls.log"
	pr open false mine example/repo
	line asleep 501 completed failure 1
	line first 501 in_progress - 1
	line running 501 queued - 2
	line green 501 completed success 2
	line red 501 completed failure 2
	printf 'alice\n' >"$FIX/author"
	printf 'dependabot[bot]\n' >"$FIX/bot"
	line scan 502 completed failure 1
	printf 'null\n' >"$FIX/unknown"
	printf 'false\n' >"$FIX/conflict"
	printf 'true\n' >"$FIX/clean"
	printf 'true\n' >"$FIX/isdraft"
	printf 'false\n' >"$FIX/notdraft"
	printf 'A real title\tmine\n' >"$FIX/title"
	printf '7\n' >"$FIX/number"
	cat >"$FIX/routes" <<EOF
api repos/example/repo/pulls/7 --jq .mergeable${TAB}clean
api repos/example/repo/pulls/7 --jq .user.login${TAB}author
api repos/example/repo/pulls/7 --jq*${TAB}pr
api repos/example/repo/actions/workflows/ci.yml/runs *head_sha=abcdef1234*${TAB}${1:-asleep}
api repos/example/repo/actions/workflows/scan.yml/runs *${TAB}scan
api --method POST repos/example/repo/actions/runs/*/rerun${TAB}EMPTY
pr view 7 --json isDraft *${TAB}isdraft
pr view 7 --json title,headRefName *${TAB}title
pr view --json number *${TAB}number
api repos/example/repo/issues/7/labels *${TAB}EMPTY
pr ready 7${TAB}EMPTY
api graphql *${TAB}FAIL
EOF
}
pr() { printf '%s\t%s\tabcdef1234567\t%s\t%s\n' "$@" >"$FIX/pr"; }
first_route() {
	printf '%s\t%s\n' "$1" "$2" | cat - "$FIX/routes" >"$FIX/routes.new"
	mv "$FIX/routes.new" "$FIX/routes"
}

# run <script> <args...> — sets $out and $status.
run() {
	local script="$1"
	shift
	status=0
	out=$(bash "$WORK/scripts/$script" "$@" 2>&1) || status=$?
}

asked() { contains "$(cat "$FIX/calls.log")" "POST repos/example/repo/actions/runs/$1/rerun"; }
asked_any() { contains "$(cat "$FIX/calls.log")" "/rerun"; }

requests() {
	if [ "$status" -eq 0 ] && asked 501; then ok "$1"; else bad "$1: status $status" "$out" "$(cat "$FIX/calls.log")"; fi
}
# refuses <name> <wanted text>... — exit 1, no request, and every text said.
refuses() {
	local name="$1" want
	shift
	if [ "$status" -ne 1 ] || asked_any; then
		bad "$name: status $status" "$out" "$(cat "$FIX/calls.log")"
		return
	fi
	for want in "$@"; do
		contains "$out" "$want" || { bad "$name: did not say: $want" "$out"; return; }
	done
	ok "$name"
}
# idle <name> <wanted text> — exit 0 and no request.
idle() {
	if [ "$status" -eq 0 ] && ! asked_any && contains "$out" "$2"; then ok "$1"; else bad "$1: status $status" "$out"; fi
}

# --- how CI starts here ----------------------------------------------------
mode_is() {
	run request-ci.sh --mode
	if [ "$status" -eq 0 ] && [ "$out" = "$2" ]; then ok "$1"; else bad "$1: status $status" "$out"; fi
}
setup
mode_is "a checkout that says request is believed" request
contains "$(cat "$FIX/calls.log")" "contents/" && bad "and the default branch is not asked" "$(cat "$FIX/calls.log")" || ok "and the default branch is not asked"

setup
export MC_CONFIG="$WORK/silent.json"
cp "$WORK/request.json" "$FIX/remote"
first_route "api repos/example/repo/contents/.github/merge-coordinator.json?ref=main *" remote
mode_is "a branch cut before the switch follows the default branch" request
cp "$WORK/silent.json" "$FIX/remote"
mode_is "neither says: ready" ready

# The fixture's own failure text has no HTTP 404 in it, so this is "could not
# look", and a guess either way would start CI unasked or never start it.
setup
export MC_CONFIG="$WORK/silent.json"
first_route "api repos/example/repo/contents/*" FAIL
run request-ci.sh --mode
refuses "an unreadable default branch is not an answer" "could not read on main how CI starts"

setup
export MC_CONFIG="$WORK/silent.json"
printf '#!/usr/bin/env bash\necho "gh: Not Found (HTTP 404)" >&2\nexit 1\n' >"$WORK/gh404"
MC_GH="$WORK/gh404" mode_is "no config on the default branch yet: ready" ready

# A branch cut before the switch has an old config in every respect, not only in
# the key that names the switch.
config ', "ciStart": "request", "requestWorkflows": ["ci.yml", "scan.yml"]' >"$WORK/two.json"
printf '{ "repo": "example/repo", "defaultBranch": "main",\n  "labels": { "landing": "merge:landing", "blocked": "merge:blocked", "needsRebase": "merge:needs-rebase" } }\n' >"$WORK/old.json"
setup
export MC_CONFIG="$WORK/old.json"
cp "$WORK/two.json" "$FIX/remote"
first_route "api repos/example/repo/contents/.github/merge-coordinator.json?ref=main *" remote
run request-ci.sh 7
if [ "$status" -eq 0 ] && asked 501 && asked 502; then
	ok "an old branch requests every workflow the default branch lists"
else
	bad "an old branch requests every workflow the default branch lists: status $status" "$out" "$(cat "$FIX/calls.log")"
fi

printf '{ "repo": "example/repo", "defaultBranch": "main", "ciStart": "request" }\n' >"$WORK/noworkflow.json"
setup
export MC_CONFIG="$WORK/noworkflow.json"
run request-ci.sh 7
refuses "request with no workflow named is refused" "names no ciWorkflow"

setup
export MC_CONFIG="$WORK/bad.json"
run request-ci.sh --mode
refuses "a misspelt ciStart is refused" "ciStart is 'sometimes'"

setup
export MC_CONFIG="$WORK/silent.json"
cp "$WORK/silent.json" "$FIX/remote"
first_route "api repos/example/repo/contents/*" remote
run request-ci.sh 7
refuses "nothing to request where ready starts CI" "starts by itself"

# --- a request ---------------------------------------------------------------
setup
run request-ci.sh 7
requests "it re-runs the push's own run, whole"
contains "$(cat "$FIX/calls.log")" "rerun-failed-jobs" && bad "never only the failed jobs" "$(cat "$FIX/calls.log")" || ok "never only the failed jobs"

setup
run request-ci.sh
requests "with no number it takes this branch's pull request"

setup red
run request-ci.sh 7
requests "a red requested run can be requested again"

setup SEQ:first,first,asleep
run request-ci.sh 7
requests "it waits for the push's short run to finish"

setup SEQ:none,none,asleep
: >"$FIX/none"
run request-ci.sh 7
requests "it waits for a run GitHub has not registered yet"

setup running
run request-ci.sh 7
idle "a requested run in progress is not requested twice" "already running"
setup green
run request-ci.sh 7
idle "a green head is not requested again" "already green"
# Whoever pushed last: the workflow goes by who OPENED the pull request, so a
# person's push to Dependabot's branch starts real CI on the first attempt.
setup first
first_route "api repos/example/repo/pulls/7 --jq .user.login" bot
run request-ci.sh 7
idle "a first attempt on a Dependabot pull request is real CI" "already running"

setup first
first_route "api repos/example/repo/pulls/7 --jq .user.login" FAIL
run request-ci.sh 7
refuses "an author that cannot be read is not 'not Dependabot'" "could not read who opened #7"

setup first
run request-ci.sh 7
refuses "a short run that never finishes ends in a refusal, not a wait" "has not finished"

setup none
: >"$FIX/none"
run request-ci.sh 7
refuses "no run at all says to push" "Push a commit"
setup none
: >"$FIX/none"
first_route "api repos/example/repo/pulls/7 --jq .mergeable" conflict
run request-ci.sh 7
refuses "no run on a conflicting one says to rebase" "conflicts with the default branch"

setup FAIL
run request-ci.sh 7
refuses "runs that cannot be read are not 'no runs'" "could not read the runs of ci.yml"

setup
first_route "api --method POST *" FAIL
run request-ci.sh 7
if [ "$status" -eq 1 ] && contains "$out" "GitHub refused to re-run ci.yml" && ! contains "$out" "requested ci.yml on"; then
	ok "a refused re-run is not reported as requested"
else
	bad "a refused re-run is not reported as requested: status $status" "$out"
fi
setup SEQ:asleep,asleep,running
first_route "api --method POST *" FAIL
run request-ci.sh 7
if [ "$status" -eq 0 ] && contains "$out" "requested ci.yml on #7"; then
	ok "an error on a re-run that did start is read back"
else
	bad "an error on a re-run that did start is read back: status $status" "$out"
fi

setup green
export MC_CONFIG="$WORK/two.json"
run request-ci.sh 7
if [ "$status" -eq 0 ] && asked 502 && ! asked 501; then
	ok "each listed workflow is judged by itself"
else
	bad "each listed workflow is judged by itself: status $status" "$out" "$(cat "$FIX/calls.log")"
fi
setup
export MC_CONFIG="$WORK/two.json"
: >"$FIX/none"
first_route "api repos/example/repo/actions/workflows/scan.yml/runs *" none
run request-ci.sh 7
requests "another workflow with no run on this head does not stop the request"

# --- whose pull request, and in what state -----------------------------------
setup
pr open false theirs example/repo
run request-ci.sh 7
refuses "another branch's pull request needs the user" "ask whether to run CI on it" "--user-approved"
setup
pr open false theirs example/repo
run request-ci.sh 7 --user-approved
requests "--user-approved is that yes"
setup
pr open false mine someone/repo
run request-ci.sh 7
refuses "a fork's branch of the same name is not this branch" "not the branch this session is on"
setup
pr open true mine example/repo
run request-ci.sh 7 --user-approved
refuses "a draft is refused" "is a draft"
setup
pr closed false mine example/repo
run request-ci.sh 7
refuses "a closed one is refused" "#7 is closed"

setup
export FAKE_AHEAD=12
run request-ci.sh 7
refuses "a pull request ahead holds the request back" "shares ground with pull request(s) that are out of draft: 12" "stays ready and runs no CI"
setup
export FAKE_AHEAD=12
run request-ci.sh 7 --force
requests "--force goes past it"
setup
export FAKE_DEPS=1
run request-ci.sh 7 --force
refuses "a waiting Dependabot pull request stops it, --force or not" "#90"
setup
export FAKE_DEPS=1
run request-ci.sh 7 --skip-deps
requests "--skip-deps goes past it"

# --- ready.sh ----------------------------------------------------------------
readied() { contains "$(cat "$FIX/calls.log")" "pr ready 7"; }
setup
run ready.sh 7
readied && ok "ready.sh marks it ready" || bad "ready.sh marks it ready" "$out"
requests "and then requests its CI"
setup
export FAKE_AHEAD=12
run ready.sh 7
readied && ok "somebody ahead does not hold back ready" || bad "somebody ahead does not hold back ready" "$out"
refuses "only the request" "out of draft: 12"
setup
first_route "pr view 7 --json isDraft *" notdraft
run ready.sh 7
if ! readied; then requests "one that is already ready goes straight to the request"; else bad "one that is already ready is not marked again" "$out"; fi
setup
run ready.sh 7 --no-ci
readied && ok "--no-ci marks it ready" || bad "--no-ci marks it ready" "$out"
idle "and requests nothing" "its CI was not requested"
setup
pr open false theirs example/repo
run ready.sh 7 --user-approved
requests "ready.sh passes --user-approved on"
setup
pr open false theirs example/repo
run ready.sh 7
refuses "ready.sh does not approve another branch's pull request" "not the branch this session is on" "--user-approved"
setup
export FAKE_AHEAD=12
run ready.sh 7 --force
requests "ready.sh passes --force on"

echo
echo "test-request-ci: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
