/*
 *  File: ManifestWriteGuard.swift
 *  Project: spmx
 *  Author: macitch (https://github.com/macitch)
 *  License: MIT - Copyright (c) 2026 macitch
 */

import Foundation

/// Writes a modified `ManifestEditor` to disk and runs `swift package resolve` to verify the
/// edit doesn't break resolution. If resolution fails, the original manifest is restored
/// automatically so the user never ends up with a corrupted Package.swift. `Package.resolved`
/// is restored with it, so a failed run never leaves pins for an edit that was rolled back.
///
/// Both `AddRunner` and `RemoveRunner` use this to ensure manifest edits are atomic with
/// respect to SPM resolution.
public struct ManifestWriteGuard: Sendable {
    private let runner: any ProcessRunning
    private let envExecutable: String

    public init(
        runner: any ProcessRunning = SystemProcessRunner(timeout: SystemProcessRunner.dependencyResolutionTimeout),
        envExecutable: String = "/usr/bin/env"
    ) {
        self.runner = runner
        self.envExecutable = envExecutable
    }

    public struct ResolveFailure: Error, LocalizedError, CustomStringConvertible, Equatable, Sendable {
        public let stderr: String
        /// `nil` when the post-failure revert succeeded; a description of why the
        /// revert failed otherwise. When non-nil, `Package.swift` is in the *edited*
        /// (unresolved) state on disk and the user has to restore it themselves.
        public let revertError: String?
        /// `nil` when `Package.resolved` is back in its pre-edit state (restored, removed
        /// again if it did not exist, or never touched); a description of why restoring
        /// it failed otherwise.
        public let pinRevertError: String?

        public init(stderr: String, revertError: String? = nil, pinRevertError: String? = nil) {
            self.stderr = stderr
            self.revertError = revertError
            self.pinRevertError = pinRevertError
        }

        public var description: String {
            if let revertError {
                return """
                `swift package resolve` failed after editing Package.swift, AND the \
                automatic revert also failed — Package.swift is currently in the \
                edited (unresolved) state on disk.

                Resolve failure:
                \(stderr)

                Revert failure: \(revertError)

                Restore Package.swift from version control (e.g. `git checkout -- Package.swift`) \
                before re-running spmx.\(Self.pinNote(pinRevertError))
                """
            }
            if let pinRevertError {
                return """
                `swift package resolve` failed after editing Package.swift. \
                The original manifest has been restored, but Package.resolved could not be \
                restored and may still describe the edit that was rolled back.

                Resolve failure:
                \(stderr)

                Package.resolved failure: \(pinRevertError)

                Restore Package.resolved from version control \
                (e.g. `git checkout -- Package.resolved`) or run `swift package resolve`.
                """
            }
            return """
            `swift package resolve` failed after editing Package.swift. \
            The original manifest has been restored.

            \(stderr)
            """
        }
        public var errorDescription: String? { description }

        private static func pinNote(_ pinRevertError: String?) -> String {
            guard let pinRevertError else { return "" }
            return "\n\nPackage.resolved could not be restored either: \(pinRevertError)"
        }
    }

    /// The state of `Package.resolved` before the edit.
    private enum PinFileSnapshot: Sendable {
        case absent
        case contents(Data)
    }

    /// Writes the edited manifest, runs `swift package resolve` to validate it, and
    /// attempts to revert to the original on failure.
    ///
    /// ## What "atomic" does and doesn't mean here
    ///
    /// The intent is *best-effort* atomicity at the SPM-resolution boundary: if the
    /// edit produces a manifest SPM can't resolve, the user should not be left with
    /// a broken Package.swift. We read the original first, write the edit, run
    /// resolve, and revert on failure. That covers the common case.
    ///
    /// `Package.resolved` is snapshotted with the manifest and restored with it.
    /// SwiftPM saves the pin file before it downloads binary artifacts and validates
    /// traits, so a resolve can fail (or hit our timeout) after the pins already
    /// describe the edit.
    ///
    /// It does **not** cover:
    /// - **Checkouts under `.build`.** Whatever SwiftPM fetched stays on disk.
    /// - **Concurrent editors** modifying Package.swift between our read and write.
    ///   We don't detect this and the last writer wins.
    /// - **Revert-time I/O failure.** If the revert write itself fails (disk full,
    ///   permissions changed, parent directory unwritable), we surface this honestly
    ///   via `ResolveFailure.revertError` rather than silently claiming the manifest
    ///   was restored. The user is then told to restore Package.swift manually.
    ///
    /// - Parameters:
    ///   - editor: The modified manifest editor to write.
    ///   - url: The URL of Package.swift to write to.
    /// - Throws: `ManifestEditor.Error.writeFailed` if the initial write fails;
    ///   `ResolveFailure` if resolve fails (revert state reported via
    ///   `ResolveFailure.revertError`).
    public func writeAndResolve(
        editor: ManifestEditor,
        to url: URL
    ) async throws {
        // 1. Read the original file contents for potential rollback, and snapshot
        //    Package.resolved next to it.
        let originalContents = try String(contentsOf: url, encoding: .utf8)
        let pinURL = url.deletingLastPathComponent().appendingPathComponent("Package.resolved")
        let originalPins: PinFileSnapshot
        if FileManager.default.fileExists(atPath: pinURL.path) {
            originalPins = .contents(try Data(contentsOf: pinURL))
        } else {
            originalPins = .absent
        }

        // 2. Write the edited manifest.
        try editor.write(to: url)

        // 3. Run `swift package resolve` in the package directory.
        let packageDir = url.deletingLastPathComponent().path
        let result: ProcessResult
        do {
            result = try await runner.run(
                envExecutable,
                arguments: ["swift", "package", "--package-path", packageDir, "resolve"]
            )
        } catch {
            // Process launch failure (e.g. timeout) → revert.
            let revertError = attemptRevert(originalContents, to: url)
            let pinRevertError = attemptPinRevert(originalPins, at: pinURL)
            throw ResolveFailure(
                stderr: error.localizedDescription,
                revertError: revertError,
                pinRevertError: pinRevertError
            )
        }

        // 4. If resolution failed, revert to the original manifest.
        if result.exitCode != 0 {
            let revertError = attemptRevert(originalContents, to: url)
            let pinRevertError = attemptPinRevert(originalPins, at: pinURL)
            let trimmed = result.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            throw ResolveFailure(stderr: trimmed, revertError: revertError, pinRevertError: pinRevertError)
        }
    }

    /// Try to restore the original manifest contents at `url`. Returns `nil` on
    /// success, or a human-readable description of the failure on error. We never
    /// throw out of this helper because the caller is already throwing a
    /// `ResolveFailure` and the revert outcome is reported via that error's
    /// `revertError` field.
    private func attemptRevert(_ originalContents: String, to url: URL) -> String? {
        do {
            try originalContents.write(to: url, atomically: true, encoding: .utf8)
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    /// Put `Package.resolved` back the way it was before the edit: rewrite the old
    /// contents if they changed, or remove a file that did not exist before. Returns
    /// `nil` on success or when there was nothing to do, a description otherwise.
    /// Like `attemptRevert`, this never throws.
    private func attemptPinRevert(_ snapshot: PinFileSnapshot, at url: URL) -> String? {
        let fm = FileManager.default
        do {
            switch snapshot {
            case .absent:
                if fm.fileExists(atPath: url.path) {
                    try fm.removeItem(at: url)
                }
            case .contents(let original):
                if (try? Data(contentsOf: url)) != original {
                    try original.write(to: url, options: .atomic)
                }
            }
            return nil
        } catch {
            return error.localizedDescription
        }
    }
}
