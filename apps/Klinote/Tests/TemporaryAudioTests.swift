import XCTest

/// The launch sweep removes exactly the session audio a crashed run leaves in
/// tmp/, and nothing else that happens to share the directory.
final class TemporaryAudioTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("klinote-sweep-test-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private func touch(_ name: String) throws -> URL {
        let url = directory.appendingPathComponent(name)
        try Data("RIFF".utf8).write(to: url)
        return url
    }

    private func exists(_ url: URL) -> Bool {
        FileManager.default.fileExists(atPath: url.path)
    }

    func testRemovesLeftoverCapturesAndRetryCopies() throws {
        let capture = try touch("\(TemporaryAudio.recordingPrefix)\(UUID().uuidString).wav")
        let retry = try touch("\(TemporaryAudio.retryPrefix)enc-abc123.wav")

        let removed = TemporaryAudio.sweepLeftovers(in: directory)

        XCTAssertEqual(removed, 2)
        XCTAssertFalse(exists(capture), "a crashed capture must not survive a relaunch")
        XCTAssertFalse(exists(retry), "a retry copy must not survive a relaunch")
    }

    func testLeavesEverythingElseAlone() throws {
        let unrelated = try touch("someone-elses.wav")
        let sameStemOtherType = try touch("\(TemporaryAudio.recordingPrefix)notes.txt")
        let nearMiss = try touch("klinote-recordings.wav")

        let removed = TemporaryAudio.sweepLeftovers(in: directory)

        XCTAssertEqual(removed, 0)
        XCTAssertTrue(exists(unrelated))
        XCTAssertTrue(exists(sameStemOtherType))
        XCTAssertTrue(exists(nearMiss))
    }

    func testAMissingDirectoryIsNotAnError() {
        let missing = directory.appendingPathComponent("absent", isDirectory: true)
        XCTAssertEqual(TemporaryAudio.sweepLeftovers(in: missing), 0)
    }
}
