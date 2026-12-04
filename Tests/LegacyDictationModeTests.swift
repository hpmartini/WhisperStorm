import XCTest

final class LegacyDictationModeTests: XCTestCase {
    // Regression 2026-11-30: the setting "When recording stops" (key dictationMode = atEnd) was deleted on every
    // launch by the old hotkey-mode migration, so WhisperStorm came back in live mode after each restart.
    func testCurrentDictationModesAreNotLegacy() {
        XCTAssertFalse(LegacyDictationMode.isLegacy("atEnd"))
        XCTAssertFalse(LegacyDictationMode.isLegacy("live"))
    }

    func testOldHotkeyModesAreLegacy() {
        XCTAssertTrue(LegacyDictationMode.isLegacy("pushToTalk"))
        XCTAssertTrue(LegacyDictationMode.isLegacy("toggle"))
    }

    private func makeDefaults(_ value: String?) -> UserDefaults {
        let suite = "LegacyDictationModeTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        addTeardownBlock { defaults.removePersistentDomain(forName: suite) }
        if let value { defaults.set(value, forKey: "dictationMode") }
        return defaults
    }

    // The migration itself, not just its predicate: dropping the guard must turn these red.
    @MainActor
    func testCurrentModesSurviveTheMigrationAndAreReadBack() {
        for (raw, mode) in [("atEnd", DictationMode.atEnd), ("live", .live)] {
            let defaults = makeDefaults(raw)
            var pushToTalkCalls = 0
            LegacyDictationMode.migrate(defaults: defaults, onPushToTalk: { pushToTalkCalls += 1 })
            XCTAssertEqual(defaults.string(forKey: "dictationMode"), raw)
            XCTAssertEqual(pushToTalkCalls, 0)
            XCTAssertEqual(AppSettings(defaults: defaults).dictationMode, mode)
        }
    }

    @MainActor
    func testToggleIsRemovedWithoutCallback() {
        let defaults = makeDefaults("toggle")
        var pushToTalkCalls = 0
        LegacyDictationMode.migrate(defaults: defaults, onPushToTalk: { pushToTalkCalls += 1 })
        XCTAssertNil(defaults.object(forKey: "dictationMode"))
        XCTAssertEqual(pushToTalkCalls, 0)
        XCTAssertEqual(AppSettings(defaults: defaults).dictationMode, .live)
    }

    @MainActor
    func testPushToTalkCallsBackOnceAndIsRemoved() {
        let defaults = makeDefaults("pushToTalk")
        var pushToTalkCalls = 0
        LegacyDictationMode.migrate(defaults: defaults, onPushToTalk: { pushToTalkCalls += 1 })
        XCTAssertNil(defaults.object(forKey: "dictationMode"))
        XCTAssertEqual(pushToTalkCalls, 1)
        XCTAssertEqual(AppSettings(defaults: defaults).dictationMode, .live)
    }

    @MainActor
    func testNoStoredValueStaysUntouched() {
        let defaults = makeDefaults(nil)
        LegacyDictationMode.migrate(defaults: defaults, onPushToTalk: { XCTFail("no legacy value") })
        XCTAssertNil(defaults.object(forKey: "dictationMode"))
    }
}
