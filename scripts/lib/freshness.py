"""Is a head that is behind the default branch still fresh, because main changed nothing it touches?

land.sh (step 3) and queue-state.sh run this through mc_fresh_behind in gh.sh.
It answers one line on standard output:

  unrelated<TAB><how many paths main changed><TAB><up to three of them>
  docs-only<TAB><how many paths main changed><TAB><up to three of them>
  stale<TAB><the reason>

and exits 0 for any answer. A non-zero exit means the input could not be read,
and the caller treats it as stale. Nothing here talks to GitHub.

THE RULE. On serialized-claim a head the default branch has moved past is
still fresh when the default branch changed, since the head's merge base, no
path the pull request changes and no path in a hotspot the pull request also
has a path in. The merge then puts the pull request's files, exactly as CI
tested them, beside main's newer files, and no file holds a combination CI
never saw. ready.sh and the notify step in land.sh already judge two pull
requests by the same overlap, so a landing no longer makes every other ready
pull request rebase and run its CI again for a change it shares nothing with.

WHAT IT DOES NOT SEE. A change in one file can break code in another: main
renames a function in a file this pull request does not touch, and this pull
request calls it. Files alone cannot see that; the CI run on the default branch
after the landing is what catches it. The adopter narrows the gap with
hotspots: two changes anywhere under one hotspot are ordered.

SHARED FILES ARE STALE. When both sides changed the same file, the merge result
in that file is one CI never saw, and a clean merge of two edits to one document
is how an entry is lost without a conflict (the CHANGELOG hotspot is that case).
A rename counts on both sides: a file the pull request renamed is listed under
its old name too, or git's rename detection would carry the base's edit into a
file CI never saw.

HOTSPOTS STILL SERIALIZE. When a path the base changed and one of the pull
request's files fall in the same hotspot, the head is stale even though they
share no file: a hotspot is where two changes that never touch the same line
still merge wrong. A `rule: alone` hotspot entangles a change with everything,
as overlap.sh orders it: when either side changed a file in one (a workflow
edit changes what every other run means), the head is stale whatever the other
side changed.

AN EMPTY LIST IS STALE ON EITHER SIDE. A compare that lists no file, or a pull
request that lists none, would make every change look unrelated.

THE DOCS LIST ONLY NAMES THE CASE. When the config names a docs list and every
path the base changed is listed Markdown, the answer is docs-only rather than
unrelated, so the reader is told why. It never makes a head stale that the rule
above would call fresh, with one exception that fails closed: a list that names
no paths, or has a line starting with `!`, is a broken config and is stale.

FAILS CLOSED. A compare that lists no file or may be cut short, a pull request
file list that may be cut short, or anything that cannot be parsed is stale,
never fresh.

Arguments: <compare JSON file> <pr files file> <hotspots file> [<docs list file>]

  compare      {"count": N, "paths": [...]} from compare/<head>...<base>: the
               files the base changed since the merge base, each renamed file's
               old name included.
  pr files     the pull request's files, one a line, old names of renamed files
               included, with mc_pr_files' truncation sentinel when the list was
               cut short.
  hotspots     the config's hotspots, one `path<TAB>rule` a line. The path is
               in the hotspot dialect: a shell glob in which `*` crosses folders
               and `**` means `*`. A rule other than `serialize` reads as
               `alone`, the stricter one.
  docs list    optional: the repository's list, as read from the default branch:
               one glob a line, `#` starts a comment. Each line matches a whole
               path from the top of the repository. `*` matches within one
               folder and `**` across any number of them (`**/*.md` reaches a
               file at the top too). That is all it reads: unlike gitignore,
               `*.md` matches only at the top and there is no `!`. This is NOT
               the hotspot dialect, where `*` crosses folders.
"""

import fnmatch
import json
import re
import sys

# GitHub's compare endpoint lists at most 300 files. A list that long may be
# missing the one path this pull request also changed.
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


def all_listed_docs(lines, paths):
    """True when every path matches a list line and is Markdown (.md, case aside)."""
    globs = [glob_pattern(line) for line in lines]
    return all(any(g.fullmatch(p) for g in globs) and p.lower().endswith(".md") for p in paths)


def decide(compare, pr_files, hotspots, lines=None):
    """The answer line, without its newline. `lines` is None when the config names no docs list."""
    if lines is not None:
        if not lines:
            return "stale\tthe docs list names no paths"
        for line in lines:
            if line.startswith("!"):
                return "stale\tthe docs list has a line starting with ! (%s), which this rule does not read" % line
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
    if not pr_files:
        # The same reasoning from the pull request's side: no file to compare
        # would make every base change look unrelated.
        return "stale\tGitHub listed no file this pull request changes"
    if TRUNCATED in pr_files:
        return "stale\tthis pull request changes more files than GitHub lists"
    shared = sorted(set(paths) & set(pr_files))
    if shared:
        return "stale\tthis pull request and the default branch both changed %s" % shared[0]
    for spot, rule in hotspots:
        main_in = any(hotspot_match(spot, p) for p in paths)
        pr_in = any(hotspot_match(spot, f) for f in pr_files)
        if main_in and pr_in:
            return "stale\tthis pull request and the default branch both changed files in the hotspot %s" % spot
        if rule == "alone" and (main_in or pr_in):
            side = "the default branch" if main_in else "this pull request"
            return "stale\t%s changed files in the hotspot %s, which lands alone" % (side, spot)
    unique = sorted(set(paths))
    kind = "docs-only" if lines is not None and all_listed_docs(lines, unique) else "unrelated"
    return "%s\t%d\t%s" % (kind, len(unique), " ".join(unique[:3]))


def read_hotspot(line):
    """One `path<TAB>rule` line. A rule this does not know reads as alone, the stricter one."""
    path, _, rule = line.partition("\t")
    return path, rule if rule == "serialize" else "alone"


def read_list(path):
    with open(path, encoding="utf-8") as fh:
        return [line.strip() for line in fh.read().splitlines() if line.strip()]


def main(argv):
    if len(argv) not in (4, 5):
        sys.exit("usage: freshness.py <compare json> <pr files> <hotspots> [<docs list>]")
    with open(argv[1], encoding="utf-8") as fh:
        compare = json.load(fh)
    if not isinstance(compare, dict):
        sys.exit("freshness.py: the compare answer is not a JSON object")
    pr_files = read_list(argv[2])
    hotspots = [read_hotspot(line) for line in read_list(argv[3])]
    lines = None
    if len(argv) == 5:
        with open(argv[4], encoding="utf-8") as fh:
            lines = read_lines(fh.read())
    print(decide(compare, pr_files, hotspots, lines))


if __name__ == "__main__":
    main(sys.argv)
