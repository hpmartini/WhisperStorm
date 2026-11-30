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
}
