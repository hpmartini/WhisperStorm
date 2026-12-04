import XCTest

final class DeadlineTests: XCTestCase {
    // Regression 2026-11-25 17:44:58Z: the final Whisper pass waited forever for a model that was still
    // loading; the app stayed "transcribing" and ignored every new dictation.
    func testAnOperationThatNeverReturnsIsAbandonedAtTheDeadline() async {
        let started = Date()
        let result: String? = await withDeadline(seconds: 0.3) {
            // Ignores cancellation, like an actor that is busy loading a CoreML model.
            await withUnsafeContinuation { (_: UnsafeContinuation<Void, Never>) in }
            return "too late"
        }
        XCTAssertNil(result)
        XCTAssertLessThan(Date().timeIntervalSince(started), 2)
    }

    func testAFastOperationKeepsItsResult() async {
        let result = await withDeadline(seconds: 5) { "final text" }
        XCTAssertEqual(result, "final text")
    }

    func testMainActorWorkCanFinishInTime() async {
        let result = await withDeadline(seconds: 5) { @MainActor in "on main" }
        XCTAssertEqual(result, "on main")
    }

    // Review 3 minor 2: a result that arrives after the deadline was dropped, so the dictation was lost.
    func testALateResultIsHandedToOnLateExactlyOnce() async {
        let late = expectation(description: "late result delivered")
        let lock = NSLock()
        var received: [String] = []
        let result: String? = await withDeadline(seconds: 0.2, onLate: { value in
            lock.withLock { received.append(value) }
            late.fulfill()
        }) {
            try? await Task.sleep(for: .seconds(0.5))
            return "late text"
        }
        XCTAssertNil(result)
        await fulfillment(of: [late], timeout: 3)
        XCTAssertEqual(lock.withLock { received }, ["late text"])
    }

    func testOnLateIsNotCalledWhenTheResultIsInTime() async {
        let result: String? = await withDeadline(seconds: 5, onLate: { _ in XCTFail("in time") }) { "in time" }
        XCTAssertEqual(result, "in time")
        try? await Task.sleep(for: .seconds(0.1))
    }

    func testFinalPassDeadlineLeavesRoomForSlowPasses() {
        // A pass takes a few percent of the audio; the deadline only ends a stalled one.
        XCTAssertEqual(finalPassDeadline(recordingDuration: 5), 62.5, accuracy: 0.01)
        XCTAssertEqual(finalPassDeadline(recordingDuration: 90), 105, accuracy: 0.01)
    }
}

final class VocabularyFileTests: XCTestCase {
    private var url: URL!

    override func setUp() {
        url = FileManager.default.temporaryDirectory
            .appending(path: "VocabularyFileTests-\(UUID().uuidString)/vocabulary.txt")
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: url.deletingLastPathComponent())
    }

    // The first dictation after installing PR #11 created the file; that path must work with and without it.
    func testFirstUseWritesTheDefaultList() throws {
        let vocabulary = Vocabulary.load(from: url)
        XCTAssertTrue(vocabulary.terms.contains("DATEV"))
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), Vocabulary.defaultText)
    }

    func testAnExistingFileIsReadAsIs() throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try "Orkumo\nFoo → Bar\n".write(to: url, atomically: true, encoding: .utf8)
        let vocabulary = Vocabulary.load(from: url)
        XCTAssertEqual(vocabulary.terms, ["Orkumo", "Bar"])
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "Orkumo\nFoo → Bar\n", "never overwritten")
    }
}

final class TranscriptDeliveryTests: XCTestCase {
    func testALateHotkeyResultGoesToTheClipboardNeverIntoTheForegroundApp() {
        XCTAssertEqual(lateTranscriptAction(text: "Hallo Welt", delivery: .hotkey, newerDictationStarted: false), .copyToClipboard("Hallo Welt"))
    }

    // The socket client has given up by then; it must not get a Cmd+V into whatever app is in front, nor a clipboard write.
    func testALateSocketResultIsOnlyRemembered() {
        XCTAssertEqual(lateTranscriptAction(text: "Hallo Welt", delivery: .socket, newerDictationStarted: false), .rememberOnly("Hallo Welt"))
    }

    // Review 4 minor 1: the clipboard and lastTranscript of a newer dictation must survive a stale result.
    func testALateResultNeverOverwritesANewerDictation() {
        XCTAssertEqual(lateTranscriptAction(text: "alt", delivery: .hotkey, newerDictationStarted: true), .notifyOnly("alt"))
        XCTAssertEqual(lateTranscriptAction(text: "alt", delivery: .socket, newerDictationStarted: true), .discard)
    }

    func testNothingLateIsDiscarded() {
        XCTAssertEqual(lateTranscriptAction(text: nil, delivery: .hotkey, newerDictationStarted: false), .discard)
        XCTAssertEqual(lateTranscriptAction(text: "  \n", delivery: .hotkey, newerDictationStarted: false), .discard)
    }

    func testOnlyHotkeyDictationsPasteTheFinalText() {
        XCTAssertTrue(pastesFinalText(delivery: .hotkey))
        XCTAssertFalse(pastesFinalText(delivery: .socket))
    }
}
