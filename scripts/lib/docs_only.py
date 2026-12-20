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
hotspot is that case). A rename counts on both sides: a file the pull request
renamed is listed under its old name too, or git's rename detection would carry
the base's edit into a file CI never saw. Such a head is stale and gets the
usual rebase.

ONLY MARKDOWN COUNTS (.md, case aside), whatever a line reaches: a docs
folder also holds the docs build's config and scripts, and a change there can
change a check. A review tool and a CI docs lane that read the same list take
only Markdown too, so the one list means the same thing to all three.

HOTSPOTS STILL SERIALIZE. When a path the base changed and one of the pull
request's files fall in the same hotspot, the head is stale even though they
share no file: a hotspot is where two changes that never touch the same line
still merge wrong, and before this rule a head behind such a change was always
sent back to rebase.

FAILS CLOSED. An empty list, a line the matcher does not read, a compare that
lists no file or may be cut short, a pull request file list that may be cut
short, or anything that cannot be parsed is stale, never docs-only.

Arguments: <docs list file> <compare JSON file> <pr files file> <hotspots file>

  docs list    the repository's list, as read from the default branch: one glob
               a line, `#` starts a comment. Each line matches a whole path from
               the top of the repository. `*` matches within one folder and `**`
               across any number of them (`**/*.md` reaches a file at the top
               too). That is all it reads: unlike gitignore, `*.md` matches only
               at the top and there is no `!`. A line starting with `!` answers
               stale rather than being read as a path, because it was meant to
               narrow the list and reading it any other way would widen it. This
               is NOT the hotspot dialect, where `*` crosses folders.
  compare      {"count": N, "paths": [...]} from compare/<head>...<base>: the
               files the base changed since the merge base, each renamed file's
               old name included.
  pr files     the pull request's files, one a line, old names of renamed files
               included, with mc_pr_files' truncation sentinel when the list was
               cut short.
  hotspots     the config's hotspot paths, one a line, in the hotspot dialect:
               a shell glob in which `*` crosses folders and `**` means `*`.
"""

import fnmatch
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


def hotspot_match(pattern, path):
    """The hotspot dialect, as mc_hotspot_match reads it: `**` folds to `*`, and `*` crosses folders."""
    while "**" in pattern:
        pattern = pattern.replace("**", "*")
    return fnmatch.fnmatchcase(path, pattern)


def read_lines(text):
    """The list's lines that are globs: comments and blank lines left out."""
    lines = (line.strip() for line in text.splitlines())
    return [line for line in lines if line and not line.startswith("#")]


def decide(lines, compare, pr_files, hotspots):
    """The answer line, without its newline."""
    if not lines:
        return "stale\tthe docs list names no paths"
    for line in lines:
        if line.startswith("!"):
            return "stale\tthe docs list has a line starting with ! (%s), which this rule does not read" % line
    globs = [glob_pattern(line) for line in lines]
    count, paths = compare.get("count"), compare.get("paths")
    if not isinstance(count, int) or not isinstance(paths, list) or not all(isinstance(p, str) for p in paths):
        return "stale\tGitHub's compare answer had no file list"
    if count >= COMPARE_FILE_CAP:
        return "stale\tthe default branch changed %d or more files, more than GitHub lists" % COMPARE_FILE_CAP
    if not paths:
        # Behind, yet GitHub listed no file. The one fresh answer that would rest
        # on nothing coming back, so it is not given: a rebase costs less than
        # trusting an empty list.
        return "stale\tGitHub listed no file the default branch changed"
    for path in paths:
        if not any(g.fullmatch(path) for g in globs):
            return "stale\tthe default branch changed %s, which is not in the docs list" % path
        if not path.lower().endswith(".md"):
            return "stale\tthe default branch changed %s, which is not Markdown" % path
    if TRUNCATED in pr_files:
        return "stale\tthis pull request changes more files than GitHub lists"
    shared = sorted(set(paths) & set(pr_files))
    if shared:
        return "stale\tthis pull request and the default branch both changed %s" % shared[0]
    for spot in hotspots:
        if any(hotspot_match(spot, p) for p in paths) and any(hotspot_match(spot, f) for f in pr_files):
            return "stale\tthis pull request and the default branch both changed files in the hotspot %s" % spot
    unique = sorted(set(paths))
    return "docs-only\t%d\t%s" % (len(unique), " ".join(unique[:3]))


def main(argv):
    if len(argv) != 5:
        sys.exit("usage: docs_only.py <docs list> <compare json> <pr files> <hotspots>")
    with open(argv[1], encoding="utf-8") as fh:
        lines = read_lines(fh.read())
    with open(argv[2], encoding="utf-8") as fh:
        compare = json.load(fh)
    if not isinstance(compare, dict):
        sys.exit("docs_only.py: the compare answer is not a JSON object")
    with open(argv[3], encoding="utf-8") as fh:
        pr_files = [line.strip() for line in fh.read().splitlines() if line.strip()]
    with open(argv[4], encoding="utf-8") as fh:
        hotspots = [line.strip() for line in fh.read().splitlines() if line.strip()]
    print(decide(lines, compare, pr_files, hotspots))


if __name__ == "__main__":
    main(sys.argv)
