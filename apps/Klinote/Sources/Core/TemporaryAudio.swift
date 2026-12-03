//
// TemporaryAudio.swift
//
// The plaintext audio files the app writes to the temporary directory, and the
// launch sweep that removes any a previous run left behind.
//
// Pure Foundation, so the test bundle compiles it directly (like
// CaptureVault.swift): no FFI, no UI, no Keychain.
//

import Foundation

enum TemporaryAudio {
    /// A live capture, written by `Recorder.start()`.
    static let recordingPrefix = "klinote-recording-"
    /// A recovery unsealed from the vault for a retry, by `AppModel.retryRecovery`.
    static let retryPrefix = "klinote-retry-"

    static func isSessionAudio(_ url: URL) -> Bool {
        let name = url.lastPathComponent
        return url.pathExtension == "wav"
            && (name.hasPrefix(recordingPrefix) || name.hasPrefix(retryPrefix))
    }

    /// Delete plaintext session audio left by a previous run. Call once at
    /// launch, before anything can record.
    ///
    /// `Recorder.cleanup()` covers a normal stop and a normal quit. It cannot
    /// cover a crash, a force-quit, a Rust abort or a power cut, and those
    /// left a full, unencrypted session in `tmp/` until macOS happened to purge
    /// it. At launch nothing is recording, so every such file is an orphan: a
    /// capture that never reached the vault, or a retry copy the vault still
    /// holds sealed. Neither is usable from here, and neither should be on disk.
    ///
    /// Returns how many files were removed. Failures are logged as a count
    /// only: logs carry nothing about a session.
    @discardableResult
    static func sweepLeftovers(
        in directory: URL = FileManager.default.temporaryDirectory
    ) -> Int {
        let urls = (try? FileManager.default.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: nil
        )) ?? []
        var removed = 0
        var failed = 0
        for url in urls where isSessionAudio(url) {
            do {
                try FileManager.default.removeItem(at: url)
                removed += 1
            } catch {
                failed += 1
            }
        }
        if failed > 0 {
            NSLog("Klinote: %d leftover temporary recording(s) could not be removed", failed)
        }
        return removed
    }
}
