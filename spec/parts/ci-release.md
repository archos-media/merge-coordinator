# ci-release: this repository's tests and releases

Part of the [spec](../../SPEC.md). Starts at [.github/workflows/test.yml](../../.github/workflows/test.yml) (the "Tests" workflow). Runs in this repository's GitHub Actions on every pull request, every push to `main`, and every `v*` tag.

## Does / does not

**Does:** proves a change before it lands and releases it after. On a pull request: no carriage returns, the plugin validates and installs with the hooks and skills it declares, every offline suite passes, a change that ships raises the version, and the CHANGELOG has a section for it. On `main`: tags the commit that set the version and publishes its GitHub Release.

**Does not:**
- reach the network in the suites: every `gh` call goes to the stand-in `scripts/lib/fixture-gh.sh`; `probe-live.sh` is the only live check, and it is run by hand ([README](../../README.md#tests));
- release a version twice, or tag a commit other than the one that set the version ([release-tag.sh](../../scripts/release-tag.sh)).

## Components

| Code | What it does | Detail |
|---|---|---|
| job `suites` | Carriage-return check; `claude plugin validate --strict` and install; every `scripts/test-*.sh`; `check-version-bump.sh` (pull requests); `release-notes.sh`; tag matches `plugin.json` (tags) | [CONTRIBUTING](../../CONTRIBUTING.md) |
| job `ci-passed` | "CI passed": the one required check, green only when every job it needs succeeded | |
| job `release` | On `main` after CI passed: `release-tag.sh` then `release-publish.sh` | [README](../../README.md#releases-and-copies-in-other-repositories) |
| `scripts/check-version-bump.sh` | A change outside the top-level `README.md`, `SPEC.md`, `spec/` and `.github/` needs a higher version | |
| `scripts/release-notes.sh` | Prints the `## [vN.N.N]` CHANGELOG section for a version | |
| `scripts/release-tag.sh` | Tags `v<version>` on the commit that set it, after checking nothing shipped since | |
| `scripts/release-publish.sh` | Creates the GitHub Release from the CHANGELOG section, if absent | |
| `scripts/test-*.sh`, `scripts/lib/fixture-gh.sh` | The offline suites and the `gh` stand-in (`MC_FIXTURES` routes) | [protocol](../../skills/merge-coordinator/references/protocol.md), "Testing seams" |

## Talks to

- **In:** GitHub Actions events on this repository.
- **Out:** npm (the pinned Claude Code CLI, for validation); git and `gh` with the workflow's token, for the tag and the GitHub Release.

## Owns

- **Data:** the `vN.N.N` tags and GitHub Releases, which `vendor.sh` and `vendor-status.sh` read.
- **Interfaces:** the required check "CI passed".

## Decisions

None recorded in the repository.
