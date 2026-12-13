# spmx Roadmap

> Dependency tools for Swift Package Manager.

spmx keeps five commands focused: `add`, `remove`, `outdated`, `why`, and `search`, with shell completions as supporting tooling. The order of work is: a smooth first run, then safe edits and accurate results, then stable contracts for scripts. New commands come last.

Last checked against the source and published releases on **2026-12-04**. Items under Now and Next describe intent, not commitments or dates.

## Where spmx fits

Other tools cover parts of this space. spmx should be honest about the overlap.

| Tool | What it covers | How spmx differs |
|------|----------------|------------------|
| SwiftPM built-ins (`add-dependency`, `add-target-dependency`, `add-target`, `add-product`) | Manifest edits when you already know the URL, version, and product name | spmx looks the package up by name, picks a version and product, and wires the target in one step. It also removes. |
| [swift-add](https://github.com/subdigital/swift-add) | Adds a package by GitHub short name or by a name searched in the Swift Package Index, with product selection | Direct overlap with `spmx add`. spmx also removes, and rolls the manifest back when resolution fails. |
| [swift-outdated](https://github.com/kiliankoe/swift-outdated) | Outdated checks for SwiftPM and Xcode projects, available in Homebrew core | Direct overlap with `spmx outdated`. That command alone is not a reason to choose spmx. |
| [swift-package-dependencies-check](https://github.com/MarcoEidinger/swift-package-dependencies-check) | A GitHub Action that fails CI when dependencies are outdated | spmx is a local CLI. `outdated --exit-code` covers the CI case without an action. |
| Graph and audit tools such as spmgraph and Swift Package Audit | Dependency graph rules and health checks | `spmx why` answers one narrow question: which paths lead to this package. |

The reason to use spmx is the combination: name-based `add` with target wiring, `remove`, and `why`, in one small tool with consistent output.

## Current baseline

| Area | Verified status |
|------|-----------------|
| Published version | [v0.3.1](https://github.com/macitch/spmx/releases/tag/v0.3.1), with a universal macOS archive and SHA-256 checksum |
| Source | Tag `v0.3.1`. 398 tests in 52 suites pass locally. |
| Installation | Homebrew tap at 0.3.1. Mint and source builds also work. |
| CI | One `macos-15` job for source. Tap CI smoke-tests the packaged binary on Apple Silicon and Intel. |

Known limits are listed in the [README](README.md). History is in the [CHANGELOG](CHANGELOG.md).

## Released in v0.3.0: first-run experience

A new user gets through `add`, `outdated`, `why`, and `remove` on a fresh package without a surprise.

- `add` prefers the repository owned by `apple` or `swiftlang` when forks share its name, and prints what a name resolved to.
- `add` explains an unreadable product list instead of printing "0 product(s) found".
- `outdated` labels minor and patch drift the same way as major drift.
- `Scripts/smoke-test.sh` checks the first-run commands against an installed binary before each release.
- `Scripts/package-release.sh` builds the archive with the binary, LICENSE, README, and CHANGELOG.

Still open from this theme: confirm the shortest `add` example for the README, and decide whether more owners belong on the canonical list.

## Released in v0.3.1: reader feedback

Three fixes that came out of a review comment on the launch article.

- A failed resolve restores `Package.resolved` together with `Package.swift`.
- Core types take their cache location as a required argument, so a test cannot write to the user cache by leaving it out.
- The smoke test asserts on parsed `outdated --json` output.

## Now: close reliability gaps

In this order. Each item needs a fixture that shows the failure and the fix.

1. **Protect concurrent manifest edits.** Detect changes to `Package.swift` between read, write, and revert. A failed resolve must not overwrite another editor's changes.
2. **Report incomplete graphs honestly.** Handle nested workspace group paths, surface unreadable projects, and expose path truncation in `why --json`. Registry edges are traversed or reported as unsupported.
3. **Match the active manifest.** Account for `Package@swift-*.swift` variants in discovery and editing, or reject them clearly. Include the toolchain in graph-cache validity.
4. **Consistent project selection.** Align path handling across commands, report ambiguous Xcode lockfiles, and support or reject `outdated --direct` for Xcode projects.
5. **Verify edits before writing.** Re-parse the edited manifest and confirm that only the edited arrays changed, so "everything else is untouched" is checked at run time and not only by tests.

## Next: contracts and release verification

Decide these before promising a stable 1.x interface.

- **JSON contract:** documented schemas with a schema version for `outdated`, `why`, and `search`.
- **Exit-status contract:** defined outcomes for outdated, unknown, incomplete, and no-match results.
- **Range-aware `outdated`:** separate updates the declared requirement allows from updates outside it, and define which of them `--exit-code` fails on.
- **Library contract:** which parts of SPMXCore are supported API.
- **Supported environments:** a tested matrix of Swift toolchains and macOS versions. Decide how long to ship an Intel slice, since current toolchains warn that x86_64 is deprecated. Verify macOS 13 at runtime or raise the minimum.
- **Release automation:** tagged builds, checksums, version checks, and the Homebrew update in one workflow.
- **Contributor docs:** a contributing guide and a page of unsupported manifest and project shapes.

## v1.0

Release 1.0 when the Now and Next sections are complete for the documented scope: no known silent manifest overwrite, no unbounded shutdown, no falsely complete graph, and CLI, JSON, and exit statuses covered by compatibility tests.

## Not planned

These do not advance the five-command scope. They can be reconsidered with a concrete use case.

- Full registry dependency management and rewriting of dynamic manifests.
- Editing Xcode project files.
- `spmx update`. Use `swift package update`.
- `list`, `tree`, and `init` wrappers, a GUI, or an Xcode extension.
- Publishing to Homebrew core. The tap stays the supported route.

## Ideas

New ideas go to GitHub issues with the `idea` label, not into this file. An idea moves onto the roadmap when it has a concrete workflow behind it and a place in the order above.

## Versioning

spmx follows [Semantic Versioning](https://semver.org/).

- **0.x:** the interface is still being designed. Patch releases stay compatible. Intentional CLI, JSON, exit-status, and library breaks are grouped into minor releases with migration notes.
- **1.x:** documented CLI arguments, JSON semantics, exit statuses, and the supported SPMXCore API are preserved within a major version.
- Human-readable tables and diagnostic wording are not a stable scripting interface.
