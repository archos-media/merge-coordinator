# merge-coordinator

**[SPEC.md](../SPEC.md) is where to start.** It says what merge-coordinator is, which parts run and how they connect, the rules that must not break, and where every doc is. Each running part has a page in [spec/parts/](../spec/parts/). Read the top page, and the pages for the parts your work touches, before you plan.

How to make a change (tests, the version, the CHANGELOG, line endings) is in [CONTRIBUTING.md](../CONTRIBUTING.md).

## Before you open a pull request

- **New or changed part:** a PR that adds, removes or re-homes a running part or one of its components, or changes what a part owns or talks to, updates SPEC.md and the part's page in spec/parts/ in the same PR. A PR that changes nothing the spec describes needs no edit. If you find the spec wrong, fix it in that PR, or raise it if the fix is not small.
