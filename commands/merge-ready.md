---
argument-hint: "[pull request number] [--skip-deps] [--no-ci] [--user-approved]"
description: Mark a pull request ready for review and start its CI, once nothing sharing its files is already running CI. Also requests CI again after a push, where CI starts only on request.
---

Take pull request **$ARGUMENTS** out of draft.

1. Run:

   ```
   bash "${CLAUDE_PLUGIN_ROOT}/scripts/ready.sh" <number>
   ```

   With no number it uses the pull request for the branch checked out here.

2. **It may refuse, and a refusal is the useful answer.** It refuses when
   another pull request that is already ready touches ground this one touches.
   Do not work around that — leave this one a draft and land the other first.

   A draft runs no CI and cannot go stale, so waiting costs nothing. Two ready
   pull requests over the same files cost a whole extra suite between them:
   whichever lands second has main move underneath it, so its merge group
   builds a tree nothing has tested and a CI cache keyed on the tree cannot
   avoid it.

   **Three stops come before that check, and `--force` gets past none of
   them.** In order:

   - A title that is only the branch name. The squash commit takes the title,
     so set a real one with `gh pr edit <number> --title "..."` and run this
     again.
   - The `merge:duplicate-claim` label. Another open pull request already
     claims this one's issue: resolve the claim first.
   - A waiting Dependabot pull request. Ask the user, naming each one it
     lists: "Dependabot PR #N (what it bumps, how old, its CI) is waiting.
     Land it first?" Yes: `/merge-deps N`, then run this again. Later: run
     this again with `--skip-deps`. That lasts one run. Do not reach for
     `--force` here.

3. It also refuses when it could not work out what is ahead. That is not the
   same answer as "nothing is ahead" and is never treated as one. Run
   `scripts/overlap.sh <number>` to see what it can read.

4. `--force` marks it ready anyway and says so in the output. Use it when the
   two pull requests genuinely do not interact and the file overlap is
   incidental — and say in the pull request why.

5. Report to the user whether it went ready, or who it is waiting on.

**Where CI starts on request** (`"ciStart": "request"` in
`.github/merge-coordinator.json`), marking ready starts no CI, and neither does
a push. The script then marks the pull request ready whoever is ahead of it,
and requests its CI. The Dependabot stop, and the refusals about what is ahead,
hold back only the request: the pull request is ready. The title and
duplicate-claim stops still leave it a draft.

- **After every push**, request CI again when the head should be tested:
  `bash "${CLAUDE_PLUGIN_ROOT}/scripts/request-ci.sh" <number>`.
- **A pull request that is not this session's own branch** is refused. Name it
  to the user and ask whether to run CI on it. Only on their yes for that one:
  add `--user-approved`. Never request it silently because it looked ready.
- **The user said not to start CI:** `--no-ci` marks it ready and stops there.
- **A red "CI passed" on a head nobody requested** is not a failure. Nothing ran.

Nothing here is about whether the work is finished. That is your call. This
only answers whether *now* is the cheap moment to start spending CI on it.
