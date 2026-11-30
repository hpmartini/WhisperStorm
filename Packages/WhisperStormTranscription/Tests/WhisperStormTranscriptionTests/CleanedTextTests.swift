import XCTest
@testable import WhisperStormTranscription

final class CleanedTextTests: XCTestCase {
    private let prompt = "Glossar: DATEV, ADDISON, Belegfreigabe, Mandant, Codex, Claude."

    /// Clearly spoken speech, as Whisper reports it.
    private func spoken(_ text: String) -> WhisperSegment { WhisperSegment(text: text, noSpeechProb: 0.02, avgLogprob: -0.25) }
    /// A window the model itself thinks held no speech.
    private func silent(_ text: String) -> WhisperSegment { WhisperSegment(text: text, noSpeechProb: 0.85, avgLogprob: -0.6) }
    /// Low-confidence decoding (the model guesses).
    private func guessed(_ text: String) -> WhisperSegment { WhisperSegment(text: text, noSpeechProb: 0.3, avgLogprob: -1.4) }

    private func clean(_ segments: [WhisperSegment], prompt: String? = nil) -> String {
        WhisperKitProvider.cleanedText(segments: segments, prompt: prompt)
    }

    // Regression 2026-11-30: what Hape got from a dictation with thinking pauses.
    func testPromptLabelAndSilentNoisePhrasesAreDropped() {
        let segments = [
            spoken("Wir brauchen ja nicht nur ein..."),
            spoken("Glossar: Büro bzw. eine Mockup-Szene."),
            silent("Glossar: Thank you."),
            guessed("Glossar: Thank you."),
            spoken("Zum Beispiel auch ein fancy Startup-Büro."),
        ]
        XCTAssertEqual(
            clean(segments, prompt: prompt),
            "Wir brauchen ja nicht nur ein... Büro bzw. eine Mockup-Szene. Zum Beispiel auch ein fancy Startup-Büro."
        )
    }

    func testSpokenThankYouStays() {
        XCTAssertEqual(clean([spoken("Thank you.")]), "Thank you.", "a dictated thank-you is not noise")
        XCTAssertEqual(clean([spoken("Okay."), spoken("Thank you.")], prompt: prompt), "Okay. Thank you.")
    }

    func testThankYouInSilenceIsDropped() {
        XCTAssertEqual(clean([spoken("Hallo Martin."), silent("Thank you."), guessed("Thanks for watching!")]), "Hallo Martin.")
        XCTAssertEqual(clean([silent("Thank you.")]), "", "a recording of pure room noise yields nothing")
    }

    func testUncertainRealTextStays() {
        XCTAssertEqual(clean([guessed("Die Belegfreigabe hängt.")]), "Die Belegfreigabe hängt.", "only stock phrases are judged")
    }

    func testPromptEchoesAreDropped() {
        let segments = [spoken("Glossar: DATEV, ADDISON."), spoken("Bitte prüfen."), spoken("DATEV, ADDISON, Belegfreigabe, Mandant.")]
        XCTAssertEqual(clean(segments, prompt: prompt), "Bitte prüfen.")
    }

    func testDictatedTermsAndSentencesStay() {
        XCTAssertEqual(clean([spoken("DATEV.")], prompt: prompt), "DATEV.")
        XCTAssertEqual(clean([spoken("Claude, mach weiter.")], prompt: prompt), "Claude, mach weiter.")
        XCTAssertEqual(clean([spoken("Das Glossar: ist fertig.")], prompt: prompt), "Das Glossar: ist fertig.", "only a leading label is an echo")
    }

    func testAnnotationsAndSpecialTokensGo() {
        XCTAssertEqual(clean([spoken("[Music]"), spoken("*clap*"), spoken("<|de|><|transcribe|> Hallo.")]), "Hallo.")
    }
}
