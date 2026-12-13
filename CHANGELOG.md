# Changelog

All notable changes to [`spmx`](https://github.com/macitch/spmx) are documented here. Format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), versioning follows [SemVer](https://semver.org/).

## [Unreleased]

## [0.3.1] — 2026-12-13

### Fixed

- A failed `swift package resolve` after `add` or `remove` now restores `Package.resolved` together with `Package.swift`. SwiftPM saves the pin file before it downloads binary artifacts and validates traits, so a late failure or a timeout could leave pins for an edit that had been rolled back. A pin file that did not exist before the command is removed again.

### Changed

- Core types no longer default to the real user cache. `GitVersionFetcher`, `DiskCachedManifestLoader`, and `PackageListResolver` take their cache location as a required argument, and `OutdatedRunner`, `GraphBuilder`, `WhyRunner`, and `SearchRunner` take their collaborators explicitly. The commands pass the real locations. CLI behaviour is unchanged.
- `AddRunner.defaultResolveURL` is replaced by `AddRunner.catalogResolveURL(cacheFile:)`. An `AddRunner` built without a resolver adds by URL and fails on a bare name.
- `Scripts/smoke-test.sh` asserts on the parsed `outdated --json` output instead of matching the table row, and now needs `python3`.
- CI fails if `swift test` writes to `~/Library/Caches/spmx`.
- `XcodeCheckoutLocator` guards its cache with `OSAllocatedUnfairLock` instead of an `os_unfair_lock` stored property, and is now checked `Sendable`.
- `Package.resolved` is committed so builds of the executable are reproducible.

## [0.3.0] — 2026-12-04

### Changed

- `add` resolves a name shared by several repositories to the one owned by `apple` or `swiftlang` instead of prompting. Names with no such owner still prompt or need `--url`.
- `add` prints the repository a bare name resolved to before editing the manifest.
- `add` reports that the product list could not be read statically when `--product` is given and discovery finds nothing, instead of printing "0 product(s) found".
- `outdated` labels same-major drift as `behind (minor)` or `behind (patch)`, matching `behind (major)`. JSON status values are unchanged.

### Fixed

- The version-fetcher tests wrote fixture tags into the real `~/Library/Caches/spmx/versions`. For five minutes after `swift test`, `spmx outdated` on the same machine could report a fixture version as the latest. Tests now use an isolated cache directory.

### Added

- `Scripts/smoke-test.sh`, a first-run check against an installed binary.
- `Scripts/package-release.sh`, which builds the universal binary and packages it with LICENSE, README, and CHANGELOG.

## [0.2.1] — 2026-12-03

### Fixed

- Bound subprocess shutdown on timeout and task cancellation: signal an isolated process group, escalate to SIGKILL after one second, and limit final output drainage to 250 ms.
- Report an output-drain timeout when descendants keep pipes open after the command exits, instead of hanging or returning incomplete output as success.

### Changed

- Allow 10 minutes for dependency resolution in `add` and `remove`; metadata subprocesses retain their 30-second limit.

## [0.2.0] — 2026-09-18

### Fixed

- Drain subprocess stdout and stderr during execution to prevent pipe-buffer deadlocks; use termination callbacks for asynchronous completion.
- Wire added products with the repository identity, including packages whose manifest name differs from the repository name.
- Discover products at the requested tag, branch, or revision. Version ranges select the newest matching tag, including `v`-prefixed tags.
- Remove product references using explicit package aliases as well as repository identities.
- Follow local dependency paths through SwiftPM and Xcode graphs, report missing local manifests, and support local-only graphs without a lockfile. Refresh older manifest caches that omitted local paths.
- Preserve resolution and rollback failure details in both `add` and `remove` errors.
- Honor subprocess cancellation and stop scheduling version lookups after cancellation.
- Remove local `.package(path:)` dependencies consistently with dependency inspection.
- Synchronize Xcode checkout-cache access for concurrent lookups.

### Changed

- **Breaking (SPMXCore):** `AddRunner`'s injected `fetchMetadata` closure now receives the version requirement as its second argument: `(url, requirement)`. Update custom closures to accept both arguments. CLI flags are unchanged.
- Correct README and CLI help descriptions of native SwiftPM commands, supported flags, JSON filtering, exit statuses, graph limits, and manifest rollback behavior. Make source installation independent of SwiftPM's build-directory layout.

## [0.1.1] — 2026-04-16

### Changed
- Internal refactor: split `ManifestEditor.swift` (1,368 LOC) into focused extension files — `ManifestEditor+Inspection.swift`, `ManifestEditor+Add.swift`, `ManifestEditor+Remove.swift`. Main file reduced 43%. No public API or behavior change; all 360 tests still pass.

## [0.1.0] — 2026-04-10

### Added
- `spmx add <package>` — name resolution via SPI catalog, version auto-detection, product/target auto-pick, SwiftSyntax AST-preserving manifest editing, interactive picker for ambiguous names, `--dry-run`, `--url`, `--from`, `--exact`, `--branch`, `--revision`, `--product`, `--target`, `--no-resolve`
- `spmx remove <package>` — atomic removal from top-level deps and all target product references, identity normalization (URL/SSH/bare name), `--dry-run`, `--no-resolve`
- `spmx outdated` — concurrent `git ls-remote` for latest tags, ANSI table with color, TTY-aware progress indicator, `--json`, `--all`, `--direct`, `--exit-code`, `--ignore`, `--refresh`, `NO_COLOR` support
- `spmx why <package>` — full dependency graph walk, BFS path-finding, Xcode project support (.xcodeproj/.xcworkspace), partial-graph warnings, Levenshtein did-you-mean, `--json`, `--exit-code`
- `spmx search <term>` — search the SPI catalog, `--json`, `--limit`
- `spmx completions <shell>` — bash, zsh, and fish shell completions
- `Package.resolved` parser supporting v2 and v3 formats
- `Semver` value type with full semver.org ordering and `Drift` classifier
- SwiftSyntax 600.x manifest editor — AST-preserving edits, no `swift package dump-package`
- `ProjectDetector` for SwiftPM / Xcode auto-discovery
- Custom DerivedData location support via `XcodePreferences`
- Conditional compilation detection (`#if` around dependency/target arrays)
- Multiple `Package(...)` call detection (refuses cleanly)
- `git ls-remote` caching — SHA-256 keyed, 5-minute TTL, `--refresh` to bypass
- Network timeouts — 30s default per subprocess, 15s/30s on URLSession
- Revert on resolve failure — `add`/`remove` back up manifest, run `swift package resolve`, restore on failure
- Git-on-PATH pre-flight check with clear error message
- 360 tests across 51 suites
- CI via GitHub Actions (macOS 14, Xcode 16)
