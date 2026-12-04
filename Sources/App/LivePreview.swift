import Foundation
import WhisperStormTranscription

/// Live preview of a running dictation: Apple's SpeechTranscriber recognizes
/// while the user speaks and its words appear in the overlay only.
///
/// The preview never touches the target field or the clipboard. The text the
/// user gets is always the classic one: one Whisper pass over the whole
/// recording, pasted once (2026-11-30: typing the preview into the field and
/// correcting it in place left cut-off and garbled text, see TASK.md).
@MainActor
final class LivePreview {
    let feeder = LiveFeeder()
    private let onLine: (String) -> Void
    private var text = LiveText()
    private var stopped = false
    private var recognizer: AnyObject?
    private var recognizerStart: Task<Void, Never>?

    init(onLine: @escaping (String) -> Void) {
        self.onLine = onLine
    }

    /// Starts the recognizer for an already prepared locale; nil shows no preview.
    func start(locale: Locale?) {
        guard let locale, #available(macOS 26, *) else { return }
        recognizerStart = Task { [weak self] in
            do {
                let recognizer = try await LiveSpeechRecognizer.start(locale: locale) { isFinal, words, through in
                    DispatchQueue.main.async { self?.result(isFinal: isFinal, words: words, through: through) }
                }
                guard let self, !stopped else {
                    await recognizer.cancel()
                    return
                }
                self.recognizer = recognizer
                feeder.attach(recognizer)
            } catch {
                FileLog.write("LIVE preview not started: \(error.localizedDescription)")
            }
        }
    }

    /// What the preview showed last: confirmed and provisional words.
    var lastLine: String {
        [text.confirmedText, text.provisionalText].filter { !$0.isEmpty }.joined(separator: " ")
    }

    /// Ends the preview right away; recognizer shutdown runs in the background.
    func stop() {
        guard !stopped else { return }
        stopped = true
        feeder.stop()
        onLine("")
        let start = recognizerStart
        let recognizer = recognizer
        Task {
            await start?.value
            if #available(macOS 26, *), let recognizer = recognizer as? LiveSpeechRecognizer {
                await recognizer.cancel()
            }
        }
    }

    private func result(isFinal: Bool, words: [LiveWord], through: TimeInterval) {
        guard !stopped else { return }
        if isFinal {
            text.confirm(words, through: through)
        } else {
            text.setProvisional(words)
        }
        onLine(lastLine)
    }
}

/// Runs on its own serial queue and feeds the live recognizer. Audio that
/// arrives before the recognizer is ready is kept and fed once it is.
final class LiveFeeder: @unchecked Sendable {
    private let queue = DispatchQueue(label: "whisperstorm.live.feed", qos: .userInitiated)
    private var recognizer: AnyObject?
    private var backlog: [Float] = []
    private var backlogOffset: Int?
    private var stopped = false

    /// At most this much audio waits for the recognizer (60 s at 16 kHz).
    private static let maxBacklog = 960_000

    func feed(_ samples: [Float], at offset: Int) {
        queue.async { [self] in
            guard !stopped else { return }
            if #available(macOS 26, *), let recognizer = recognizer as? LiveSpeechRecognizer {
                recognizer.feed(samples, at: offset)
            } else if backlog.count < Self.maxBacklog {
                if backlogOffset == nil { backlogOffset = offset }
                backlog += samples
            }
        }
    }

    @available(macOS 26, *)
    func attach(_ recognizer: LiveSpeechRecognizer) {
        queue.async { [self] in
            guard !stopped else { return }
            if let backlogOffset, !backlog.isEmpty { recognizer.feed(backlog, at: backlogOffset) }
            backlog = []
            self.recognizer = recognizer
        }
    }

    func stop() {
        queue.async { [self] in
            stopped = true
            backlog = []
            recognizer = nil
        }
    }
}

/// Hands the running preview's feeder to the capture queue.
final class LivePreviewSlot: @unchecked Sendable {
    private let lock = NSLock()
    private var feeder: LiveFeeder?

    func set(_ feeder: LiveFeeder?) {
        lock.withLock { self.feeder = feeder }
    }

    func feed(_ samples: [Float], at offset: Int) {
        lock.withLock { feeder }?.feed(samples, at: offset)
    }
}
