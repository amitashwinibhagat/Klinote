import XCTest

/// A Quire failure is shown to the clinician as one fixed sentence. The
/// helper's raw text is never shown: `scribe-llm` quotes up to 180 characters
/// of what the model produced in a parse error, and that comes from the
/// session.
final class QuireFailureTests: XCTestCase {
    func testHelperErrorsMapByPrefix() {
        XCTAssertEqual(QuireFailure.from(helperError: "load model: bad magic"), .couldNotLoadModel)
        XCTAssertEqual(QuireFailure.from(helperError: "transcript is empty"), .nothingToWorkFrom)
        XCTAssertEqual(QuireFailure.from(helperError: "model returned no statements"), .unreadableDraft)
        XCTAssertEqual(QuireFailure.from(helperError: "decode: ggml failure"), .couldNotRun)
        XCTAssertEqual(QuireFailure.from(helperError: nil), .stoppedUnexpectedly)
    }

    func testTheModelsOwnWordsNeverReachTheSentence() {
        let leaked = "Client reports low mood since the funeral"
        let raw = "model json: expected `,` at line 1; preview=\"\(leaked)\""
        let failure = QuireFailure.from(helperError: raw)

        XCTAssertEqual(failure, .unreadableDraft)
        XCTAssertFalse(failure.sentence.contains(leaked))
        XCTAssertFalse(failure.sentence.contains("preview"))
    }

    func testEverySentenceNamesQuireAndSaysItDidNotWriteThisOne() {
        let all: [QuireFailure] = [
            .missingHelper, .notDownloaded, .failedIntegrityCheck, .timedOut,
            .couldNotLoadModel, .nothingToWorkFrom, .unreadableDraft, .couldNotRun,
            .stoppedUnexpectedly,
        ]
        for failure in all {
            XCTAssertTrue(
                failure.sentence.hasPrefix("Quire could not write this one: "),
                "\(failure) reads: \(failure.sentence)"
            )
        }
    }
}
