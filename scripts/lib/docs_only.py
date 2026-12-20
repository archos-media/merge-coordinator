"""Is a head that is behind the default branch still fresh, because main gained only docs?

land.sh (step 3) and queue-state.sh run this through mc_docs_only in gh.sh. It
answers one line on standard output:

  docs-only<TAB><how many paths main changed><TAB><up to three of them>
  stale<TAB><the reason>

and exits 0 for either answer. A non-zero exit means the input could not be
read, and the caller treats it as stale. Nothing here talks to GitHub.

THE RULE. A head the default branch has moved past was tested against a tree
that no longer exists, so on serialized-claim it is refused. The one exception:
every path the default branch changed since the head's merge base matches the
repository's docs list, and the pull request itself changes none of those
paths. The adopter promises, by listing a path, that a change to it cannot
change the result of a required check, so the green result still describes the
tree the merge would produce.

The second half is not optional. When both sides changed the same file, the
merge result in that file is one CI never saw, and a clean merge of two edits
to one document is how an entry is lost without a conflict (the CHANGELOG
hotspot is that case). Such a head is stale and gets the usual rebase.

FAILS CLOSED. An empty list, a compare that may be cut short, a pull request
file list that may be cut short, or anything that cannot be parsed is stale,
never docs-only.

Arguments: <docs list file> <compare JSON file> <pr files file>

  docs list    the repository's list, as read from the default branch: one glob
               a line, `#` starts a comment. `*` matches within one folder and
               `**` across any number of them, as gitignore does. This is NOT
               the hotspot dialect, where `*` crosses folders: the list is meant
               to be the same file a review tool or a CI docs lane reads.
  compare      {"count": N, "paths": [...]} from compare/<head>...<base>: the
               files the base changed since the merge base, each renamed file's
               old name included.
  pr files     the pull request's files, one a line, as mc_pr_files prints them
               (with its truncation sentinel when the list was cut short).
"""

import json
import re
import sys

# GitHub's compare endpoint lists at most 300 files. A list that long may be
# missing the one path that is not docs.
COMPARE_FILE_CAP = 300
# mc_pr_files appends this when the pull request's own list may be cut short.
TRUNCATED = "MERGE-COORDINATOR-TRUNCATED"


def glob_pattern(glob):
    """One list line as a regex for a whole path: `*` within one folder, `**` across any number."""
    parts = glob.split("/")
    out = ""
    for i, part in enumerate(parts):
        last = i == len(parts) - 1
        if part == "**":
            out += ".*" if last else "(?:[^/]+/)*"
        else:
            out += "[^/]*".join(re.escape(s) for s in part.split("*")) + ("" if last else "/")
    return re.compile(out)


def read_globs(text):
    lines = (line.strip() for line in text.splitlines())
    return [glob_pattern(line) for line in lines if line and not line.startswith("#")]


def decide(globs, compare, pr_files):
    """The answer line, without its newline."""
    if not globs:
        return "stale\tthe docs list names no paths"
    count, paths = compare.get("count"), compare.get("paths")
    if not isinstance(count, int) or not isinstance(paths, list) or not all(isinstance(p, str) for p in paths):
        return "stale\tGitHub's compare answer had no file list"
    if count >= COMPARE_FILE_CAP:
        return "stale\tthe default branch changed %d or more files, more than GitHub lists" % COMPARE_FILE_CAP
    if not paths:
        # Behind, yet no file differs: the commits main gained changed nothing
        # this head's tree lacks (an empty commit, or a change and its revert).
        return "docs-only\t0\t"
    for path in paths:
        if not any(g.fullmatch(path) for g in globs):
            return "stale\tthe default branch changed %s, which is not in the docs list" % path
    if TRUNCATED in pr_files:
        return "stale\tthis pull request changes more files than GitHub lists"
    shared = sorted(set(paths) & set(pr_files))
    if shared:
        return "stale\tthis pull request and the default branch both changed %s" % shared[0]
    unique = sorted(set(paths))
    return "docs-only\t%d\t%s" % (len(unique), " ".join(unique[:3]))


def main(argv):
    if len(argv) != 4:
        sys.exit("usage: docs_only.py <docs list> <compare json> <pr files>")
    with open(argv[1], encoding="utf-8") as fh:
        globs = read_globs(fh.read())
    with open(argv[2], encoding="utf-8") as fh:
        compare = json.load(fh)
    if not isinstance(compare, dict):
        sys.exit("docs_only.py: the compare answer is not a JSON object")
    with open(argv[3], encoding="utf-8") as fh:
        pr_files = [line.strip() for line in fh.read().splitlines() if line.strip()]
    print(decide(globs, compare, pr_files))


if __name__ == "__main__":
    main(sys.argv)
