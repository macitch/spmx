/*
 *  File: ManifestWriteGuardTests.swift
 *  Project: spmx
 *  Author: macitch (https://github.com/macitch)
 *  License: MIT - Copyright (c) 2026 macitch
 */

import Foundation
import Testing
@testable import SPMXCore

@Suite("ManifestWriteGuard")
struct ManifestWriteGuardTests {

    // MARK: - Fixture

    private let originalManifest = """
    // swift-tools-version: 5.9
    import PackageDescription

    let package = Package(
        name: "Original",
        dependencies: [],
        targets: [
            .target(name: "Original"),
        ]
    )
    """

    private let editedManifest = """
    // swift-tools-version: 5.9
    import PackageDescription

    let package = Package(
        name: "Original",
        dependencies: [
            .package(url: "https://github.com/Alamofire/Alamofire.git", from: "5.8.0"),
        ],
        targets: [
            .target(name: "Original"),
        ]
    )
    """

    private func stageManifest(_ source: String) throws -> URL {
        let fm = FileManager.default
        let root = fm.temporaryDirectory
            .appendingPathComponent("spmx-guard-\(UUID().uuidString)", isDirectory: true)
            .resolvingSymlinksInPath()
        try fm.createDirectory(at: root, withIntermediateDirectories: true)
        let url = root.appendingPathComponent("Package.swift")
        try Data(source.utf8).write(to: url)
        return url
    }

    private func cleanup(_ url: URL) {
        try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
    }

    // MARK: - Tests

    @Test("default dependency resolution can exceed the 30-second metadata budget")
    func slowResolution() async throws {
        let url = try stageManifest(originalManifest)
        defer { cleanup(url) }
        let resolver = url.deletingLastPathComponent().appendingPathComponent("slow-resolver")
        // This exercises the real default runner, not a fake that ignores deadlines.
        // exec makes the old 30-second policy terminate sleep and revert the edit.
        try "#!/bin/sh\nexec /bin/sleep 31\n".write(to: resolver, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: resolver.path)
        let editor = try ManifestEditor.parse(source: editedManifest)
        try await ManifestWriteGuard(envExecutable: resolver.path).writeAndResolve(editor: editor, to: url)
        let contents = try String(contentsOf: url, encoding: .utf8)
        #expect(contents == editor.serialize())
    }

    @Test("successful resolve keeps the edited manifest")
    func successfulResolve() async throws {
        let url = try stageManifest(originalManifest)
        defer { cleanup(url) }

        // Fake runner that always succeeds resolve.
        let fake = FakeGuardRunner(exitCode: 0)
        let guard_ = ManifestWriteGuard(runner: fake)
        let editor = try ManifestEditor.parse(source: editedManifest)

        try await guard_.writeAndResolve(editor: editor, to: url)

        // The file should contain the edited content.
        let contents = try String(contentsOf: url, encoding: .utf8)
        #expect(contents.contains("Alamofire"))
    }

    @Test("failed resolve reverts to original manifest")
    func failedResolveReverts() async throws {
        let url = try stageManifest(originalManifest)
        defer { cleanup(url) }

        // Fake runner that fails resolve.
        let fake = FakeGuardRunner(exitCode: 1, stderr: "error: dependency resolution failed")
        let guard_ = ManifestWriteGuard(runner: fake)
        let editor = try ManifestEditor.parse(source: editedManifest)

        do {
            try await guard_.writeAndResolve(editor: editor, to: url)
            Issue.record("expected ResolveFailure")
        } catch is ManifestWriteGuard.ResolveFailure {
            // Expected.
        }

        // The file should be reverted to the original.
        let contents = try String(contentsOf: url, encoding: .utf8)
        #expect(!contents.contains("Alamofire"))
        #expect(contents.contains("\"Original\""))
    }

    // MARK: - Package.resolved rollback

    private let originalPins = #"{"pins":[],"version":2}"# + "\n"
    private let editedPins = #"{"pins":[{"identity":"alamofire"}],"version":2}"# + "\n"

    private func pinURL(for manifest: URL) -> URL {
        manifest.deletingLastPathComponent().appendingPathComponent("Package.resolved")
    }

    @Test("failed resolve restores a Package.resolved that SwiftPM already rewrote")
    func failedResolveRestoresPins() async throws {
        let url = try stageManifest(originalManifest)
        defer { cleanup(url) }
        let pins = pinURL(for: url)
        try Data(originalPins.utf8).write(to: pins)

        // The resolver saves new pins, then fails (as a binary artifact download would).
        let edited = editedPins
        let fake = FakeGuardRunner(
            exitCode: 1,
            stderr: "error: failed downloading artifact",
            onRun: { try? Data(edited.utf8).write(to: pins) }
        )
        let editor = try ManifestEditor.parse(source: editedManifest)

        do {
            try await ManifestWriteGuard(runner: fake).writeAndResolve(editor: editor, to: url)
            Issue.record("expected ResolveFailure")
        } catch let err as ManifestWriteGuard.ResolveFailure {
            #expect(err.revertError == nil)
            #expect(err.pinRevertError == nil)
            #expect(err.description.contains("has been restored"))
        }

        #expect(try String(contentsOf: url, encoding: .utf8) == originalManifest)
        #expect(try String(contentsOf: pins, encoding: .utf8) == originalPins)
    }

    @Test("failed resolve removes a Package.resolved that did not exist before")
    func failedResolveRemovesNewPins() async throws {
        let url = try stageManifest(originalManifest)
        defer { cleanup(url) }
        let pins = pinURL(for: url)

        let edited = editedPins
        let fake = FakeGuardRunner(
            exitCode: 1,
            stderr: "error: failed downloading artifact",
            onRun: { try? Data(edited.utf8).write(to: pins) }
        )
        let editor = try ManifestEditor.parse(source: editedManifest)

        do {
            try await ManifestWriteGuard(runner: fake).writeAndResolve(editor: editor, to: url)
            Issue.record("expected ResolveFailure")
        } catch let err as ManifestWriteGuard.ResolveFailure {
            #expect(err.pinRevertError == nil)
        }

        #expect(!FileManager.default.fileExists(atPath: pins.path))
    }

    @Test("successful resolve keeps the Package.resolved SwiftPM wrote")
    func successfulResolveKeepsPins() async throws {
        let url = try stageManifest(originalManifest)
        defer { cleanup(url) }
        let pins = pinURL(for: url)
        try Data(originalPins.utf8).write(to: pins)

        let edited = editedPins
        let fake = FakeGuardRunner(exitCode: 0, onRun: { try? Data(edited.utf8).write(to: pins) })
        let editor = try ManifestEditor.parse(source: editedManifest)

        try await ManifestWriteGuard(runner: fake).writeAndResolve(editor: editor, to: url)

        #expect(try String(contentsOf: pins, encoding: .utf8) == editedPins)
    }

    @Test("a Package.resolved restore failure is reported and does not claim a full rollback")
    func pinRevertFailureMessage() {
        let err = ManifestWriteGuard.ResolveFailure(
            stderr: "something broke",
            revertError: nil,
            pinRevertError: "permission denied"
        )
        #expect(err.description.contains("Package.resolved could not be restored"))
        #expect(err.description.contains("permission denied"))
        #expect(err.description.contains("something broke"))
    }

    @Test("ResolveFailure error mentions restoration")
    func resolveFailureMessage() {
        let err = ManifestWriteGuard.ResolveFailure(stderr: "something broke")
        #expect(err.description.contains("restored"))
        #expect(err.description.contains("something broke"))
    }

    @Test("revert failure surfaces honestly — does not claim restoration that didn't happen")
    func revertFailureSurfaced() async throws {
        let url = try stageManifest(originalManifest)
        let parent = url.deletingLastPathComponent()
        defer {
            // Restore writability for cleanup, then nuke the staging dir.
            try? FileManager.default.setAttributes(
                [.posixPermissions: 0o755],
                ofItemAtPath: parent.path
            )
            cleanup(url)
        }

        // Fake runner returns failure AND, before returning, makes the parent
        // directory read-only so the subsequent atomic-revert write fails.
        // `String.write(to:, atomically: true, ...)` writes via a temp file in
        // the parent dir, so a read-only parent reliably breaks the revert.
        let fake = FakeGuardRunner(
            exitCode: 1,
            stderr: "error: dependency resolution failed",
            onRun: {
                try? FileManager.default.setAttributes(
                    [.posixPermissions: 0o555],
                    ofItemAtPath: parent.path
                )
            }
        )
        let guard_ = ManifestWriteGuard(runner: fake)
        let editor = try ManifestEditor.parse(source: editedManifest)

        do {
            try await guard_.writeAndResolve(editor: editor, to: url)
            Issue.record("expected ResolveFailure")
        } catch let err as ManifestWriteGuard.ResolveFailure {
            // The error must NOT claim restoration succeeded when it didn't.
            #expect(
                err.revertError != nil,
                "expected revertError to be populated when revert fails"
            )
            #expect(
                !err.description.contains("has been restored"),
                "description must not claim restoration when revert failed"
            )
            #expect(
                err.description.contains("Package.swift") ||
                err.description.contains("revert"),
                "description should mention the manifest is in the edited state or that revert failed"
            )
        }
    }
}

/// Test double for `ProcessRunning` used by ManifestWriteGuard tests.
private actor FakeGuardRunner: ProcessRunning {
    private let result: ProcessResult
    private let onRun: (@Sendable () -> Void)?

    init(
        exitCode: Int32 = 0,
        stdout: String = "",
        stderr: String = "",
        onRun: (@Sendable () -> Void)? = nil
    ) {
        self.result = ProcessResult(exitCode: exitCode, stdout: stdout, stderr: stderr)
        self.onRun = onRun
    }

    func run(_ executable: String, arguments: [String]) async throws -> ProcessResult {
        onRun?()
        return result
    }
}
