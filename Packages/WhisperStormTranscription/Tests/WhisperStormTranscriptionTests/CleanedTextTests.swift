import XCTest
@testable import WhisperStormTranscription

final class CleanedTextTests: XCTestCase {
    private let prompt = "Glossar: DATEV, ADDISON, Belegfreigabe, Mandant, Codex, Claude."

    private func clean(_ segments: [String], prompt: String? = nil) -> String {
        WhisperKitProvider.cleanedText(segments: segments, prompt: prompt)
    }

    // Regression 2026-11-30: Hape's dictation with pauses, decoded with the vocabulary prompt.
    func testPromptLabelAndEchoesAreDropped() {
        let segments = [
            "Wir brauchen ja nicht nur ein...",
            "Glossar: Büro bzw. eine Mockup-Szene.",
            "Glossar: DATEV, ADDISON.",
            "Zum Beispiel auch ein fancy Startup-Büro.",
            "DATEV, ADDISON, Belegfreigabe, Mandant.",
        ]
        XCTAssertEqual(
            clean(segments, prompt: prompt),
            "Wir brauchen ja nicht nur ein... Büro bzw. eine Mockup-Szene. Zum Beispiel auch ein fancy Startup-Büro."
        )
    }

    func testDictatedTermsAndSentencesStay() {
        XCTAssertEqual(clean(["DATEV."], prompt: prompt), "DATEV.")
        XCTAssertEqual(clean(["Claude, mach weiter."], prompt: prompt), "Claude, mach weiter.")
        XCTAssertEqual(clean(["Das Glossar: ist fertig."], prompt: prompt), "Das Glossar: ist fertig.", "only a leading label is an echo")
    }

    // Measured on pure room noise (scripts/dictation-bench, n01/n03): "Thank" and "you" come back confidently.
    func testANoiseOnlyResultIsDropped() {
        XCTAssertEqual(clean(["Thank"]), "")
        XCTAssertEqual(clean(["you"]), "")
        XCTAssertEqual(clean(["Thank you."]), "")
    }

    // Review 3 minor 4: a dictated parenthetical is speech, only [..] and *..* are sound annotations.
    func testDictatedRoundBracketTextStays() {
        XCTAssertEqual(clean(["Das steht im Vertrag.", "(siehe Anhang)"]), "Das steht im Vertrag. (siehe Anhang)")
        XCTAssertEqual(clean(["(siehe Anhang)"]), "(siehe Anhang)")
    }

    func testSquareBracketAndStarAnnotationsAreStillDropped() {
        XCTAssertEqual(clean(["[Music]", "Hallo.", "*clap*"]), "Hallo.")
        XCTAssertEqual(clean(["(Applaus)"]), "(Applaus)")
    }

    func testNoisePhrasesInsideRealTextStay() {
        XCTAssertEqual(clean(["Danke, thank you."]), "Danke, thank you.")
        XCTAssertEqual(clean(["Hallo Martin.", "Thank you."]), "Hallo Martin. Thank you.")
    }

    func testAnnotationsAndSpecialTokensGo() {
        XCTAssertEqual(clean(["[Music]", "*clap*", "<|de|><|transcribe|> Hallo."]), "Hallo.")
    }
}
