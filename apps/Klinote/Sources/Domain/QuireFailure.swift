//
// QuireFailure.swift
//
// Why Quire did not write a draft. Pure: no FFI, no process, no UI, so the
// test bundle compiles it with the rest of Domain.
//

/// Why Quire did not write a draft, in words a clinician can act on.
///
/// The helper's own error strings are never shown or logged: some of them
/// quote what the model produced (`scribe-llm` puts a 180-character preview of
/// its output into a parse error), and that is derived from the session. Each
/// raw message is reduced to one of these by its fixed prefix instead.
enum QuireFailure: Error, Equatable {
    case missingHelper
    case notDownloaded
    case failedIntegrityCheck
    case timedOut
    case couldNotLoadModel
    case nothingToWorkFrom
    case unreadableDraft
    case couldNotRun
    case stoppedUnexpectedly

    var sentence: String {
        switch self {
        case .missingHelper:
            "Quire could not write this one: its helper is missing from the app. Reinstall Klinote."
        case .notDownloaded:
            "Quire could not write this one: it is not downloaded. Download it in Settings."
        case .failedIntegrityCheck:
            "Quire could not write this one: the model on this Mac did not match the published file, so it was removed. Download it again in Settings."
        case .timedOut:
            "Quire could not write this one: it took longer than three minutes and was stopped."
        case .couldNotLoadModel:
            "Quire could not write this one: it could not load its model. Download it again in Settings."
        case .nothingToWorkFrom:
            "Quire could not write this one: there were no words to work from."
        case .unreadableDraft:
            "Quire could not write this one: its draft could not be read."
        case .couldNotRun:
            "Quire could not write this one: it could not run on this session."
        case .stoppedUnexpectedly:
            "Quire could not write this one: it stopped unexpectedly."
        }
    }

    /// Classify a `scribe-llm` error by prefix only. The rest of the string is
    /// discarded unread.
    static func from(helperError message: String?) -> QuireFailure {
        guard let message else { return .stoppedUnexpectedly }
        if message.hasPrefix("load model") { return .couldNotLoadModel }
        if message.hasPrefix("transcript is empty") { return .nothingToWorkFrom }
        if message.hasPrefix("model json") || message.hasPrefix("model returned no statements") {
            return .unreadableDraft
        }
        return .couldNotRun
    }
}
