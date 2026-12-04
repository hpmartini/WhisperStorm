import Foundation
import WhisperKit

/// Default model when the caller names none.
public let defaultWhisperKitVariant = "openai_whisper-small"

/// Local CoreML transcription via WhisperKit. Keeps the loaded pipeline
/// cached across dictations and reloads only when the model variant changes.
public actor WhisperKitProvider: TranscriptionProvider {
    public nonisolated var displayName: String { "WhisperKit" }

    private var pipeline: WhisperKit?
    private var loadedVariant: String?
    /// The load in progress. The actor is reentrant while WhisperKit loads, so
    /// without this a dictation during the launch warm-up started a second load
    /// of the same model next to it (2026-11-25: both stalled, dictation hung).
    private var loading: (variant: String, task: Task<WhisperKit, Error>)?
    private var desiredVariant: String
    /// Receives per-run diagnostics (levels, segment counts); the macOS app writes them to its file log.
    private let diagnostics: (@Sendable (String) -> Void)?
    /// Where to write the exact buffer sent to the model, or nil to skip.
    private let recordingDumpURL: URL?

    public init(
        variant: String = defaultWhisperKitVariant,
        diagnostics: (@Sendable (String) -> Void)? = nil,
        recordingDumpURL: URL? = nil
    ) {
        desiredVariant = variant
        self.diagnostics = diagnostics
        self.recordingDumpURL = recordingDumpURL
    }

    public func setVariant(_ variant: String) {
        desiredVariant = variant
    }

    /// Whether the pipeline for the desired variant is already in memory.
    public var isReady: Bool {
        pipeline != nil && loadedVariant == desiredVariant
    }

    /// Loads the pipeline. The first load of a model triggers CoreML/ANE
    /// specialization, which can take several minutes for large models.
    public func prepare() async throws {
        _ = try await loadPipelineIfNeeded()
    }

    /// Preloads the pipeline (CoreML specialization + tokenizer fetch) so the
    /// first dictation is fast. Errors are ignored; they resurface on use.
    public func warmUp() async {
        _ = try? await loadPipelineIfNeeded()
    }

    public func transcribe(_ request: TranscriptionRequest) async throws -> String {
        guard request.duration >= 0.35 else {
            throw TranscriptionError.recordingTooShort
        }
        let pipe = try await loadPipelineIfNeeded()

        dumpRecording(request.samples)
        diagnostics?("  WHISPER in: \(Self.levelDescription(request.samples)) lang=\(request.languageCode ?? "auto")")

        let text = try await run(pipe, request: request, chunking: .vad, label: "vad")
        if !text.isEmpty {
            return text
        }

        // VAD chunking drops audio it does not consider speech — which happens
        // with quiet input (a distant built-in mic). Retry once on the raw
        // buffer before giving up, so a usable recording is not thrown away.
        let unchunked = try await run(pipe, request: request, chunking: nil, label: "no-vad")
        guard !unchunked.isEmpty else {
            throw TranscriptionError.emptyResult
        }
        return unchunked
    }

    private func decode(
        _ pipe: WhisperKit,
        request: TranscriptionRequest,
        chunking: ChunkingStrategy?,
        label: String
    ) async throws -> [TranscriptionResult] {
        // A leading space makes the prompt tokenize like running text; special tokens never belong in a prompt.
        let promptTokens = request.prompt.flatMap { prompt in
            pipe.tokenizer.map { tokenizer in
                tokenizer.encode(text: " " + prompt).filter { $0 < tokenizer.specialTokens.specialTokenBegin }
            }
        }
        let options = DecodingOptions(
            task: .transcribe,
            language: request.languageCode,
            detectLanguage: request.languageCode == nil,
            skipSpecialTokens: true,
            withoutTimestamps: true,
            promptTokens: promptTokens,
            chunkingStrategy: chunking
        )

        let results: [TranscriptionResult]
        do {
            results = try await pipe.transcribe(audioArray: request.samples, decodeOptions: options)
        } catch {
            diagnostics?("  WHISPER \(label) threw: \(error.localizedDescription)")
            throw TranscriptionError.modelLoadFailed(error.localizedDescription)
        }
        return results
    }

    /// One WhisperKit pass, unfiltered: the language and `text` of every window result. For scripts/dictation-bench,
    /// which re-applies earlier builds' final-text steps on top; the app never calls it.
    public func rawResults(_ request: TranscriptionRequest, vad: Bool) async throws -> [(language: String, text: String)] {
        let pipe = try await loadPipelineIfNeeded()
        return try await decode(pipe, request: request, chunking: vad ? .vad : nil, label: vad ? "raw-vad" : "raw-no-vad")
            .map { ($0.language, $0.text) }
    }

    private func run(
        _ pipe: WhisperKit,
        request: TranscriptionRequest,
        chunking: ChunkingStrategy?,
        label: String
    ) async throws -> String {
        let results = try await decode(pipe, request: request, chunking: chunking, label: label)
        // Noise makes auto-detection pick languages nobody dictates in (Japanese "thanks for watching"),
        // so with auto language only German and English results count.
        let accepted = results.filter { request.languageCode != nil || ["de", "en"].contains($0.language) }
        if accepted.count != results.count {
            diagnostics?("  WHISPER \(label): dropped \(results.count - accepted.count) segment(s) of language \(results.map(\.language))")
        }
        let text = Self.cleanedText(segments: accepted.flatMap { $0.segments.map(\.text) }, prompt: request.prompt)
        diagnostics?("  WHISPER \(label): segments=\(results.count) chars=\(text.count)")
        return text
    }

    /// Joins Whisper's segments, dropping what it invents:
    /// - Echoes of a prompt. Bench-only: the app sets no prompt (`TranscriptionRequest.prompt` is nil), so this path runs
    ///   only for scripts/dictation-bench modes that replay the #11/#12 vocabulary prompt. With a prompt such as
    ///   "Glossar: DATEV, ADDISON." a silent stretch came back as "Glossar: Thank you." or "Glossar: DATEV." (Hape's
    ///   dictations, 2026-11-30). A segment loses a leading prompt label ("Glossar:") and is dropped when only prompt
    ///   words remain after a label or as a list of three or more (a single dictated term such as "DATEV." stays).
    ///   "Glossar: Thank you." thus becomes "Thank you."; the stock-phrase rule below then catches it only when it is
    ///   the whole result.
    /// - Segments without a letter or digit, or only sound annotations ("[Music]", "*clap*").
    /// - A whole result that is nothing but one of Whisper's stock noise phrases ("Thank you.", "you"), as since
    ///   c246717. Not per segment: measured 2026-11-30, WhisperKit reports these with no_speech 0.00 and
    ///   avg_logprob ≈ −0.15 on pure noise, so its confidence cannot tell them from speech. Known gap: a dictation
    ///   that is only a spoken "Thank you." is dropped too; replace with a per-segment audio-energy gate.
    public static func cleanedText(segments: [String], prompt: String?) -> String {
        let label = prompt.flatMap { prompt -> String? in
            guard let colon = prompt.firstIndex(of: ":") else { return nil }
            return String(prompt[...colon])
        }
        let promptWords = Set(words(prompt ?? ""))
        let kept = segments.compactMap { raw -> String? in
            var text = raw.replacingOccurrences(of: #"<\|[^|]*\|>"#, with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            var hadLabel = false
            if let label, text.lowercased().hasPrefix(label.lowercased()) {
                text = String(text.dropFirst(label.count)).trimmingCharacters(in: .whitespaces)
                hadLabel = true
            }
            let textWords = words(text)
            let onlyPromptWords = !promptWords.isEmpty && !textWords.isEmpty && textWords.allSatisfy(promptWords.contains)
            if onlyPromptWords, hadLabel || textWords.count >= 3 { return nil }
            return isAnnotationOnly(text) ? nil : text
        }
        let text = kept.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        return isNoisePhrase(text) ? "" : text
    }

    private static func words(_ text: String) -> [String] {
        text.lowercased().split { !($0.isLetter || $0.isNumber) }.map(String.init)
    }

    /// Nothing but punctuation or sound annotations ("*clap*", "[Music]"): never dictated text. Round brackets do not
    /// count: "(siehe Anhang)" is dictated.
    static func isAnnotationOnly(_ text: String) -> Bool {
        let stripped = text.replacingOccurrences(of: #"\[[^\]]*\]|\*[^*]*\*"#, with: "", options: .regularExpression)
        return !stripped.contains { $0.isLetter || $0.isNumber }
    }

    /// Whisper's subtitle-credit phrases, which it produces for room noise.
    static func isNoisePhrase(_ text: String) -> Bool {
        let phrase = text.filter { $0.isLetter || $0.isNumber }.lowercased()
        return ["you", "thank", "thankyou", "thanksforwatching", "thankyouforwatching", "vielendankfürszuschauen", "untertitelderamaraorg"]
            .contains(phrase)
    }
}

extension WhisperKitProvider {
    /// Peak and RMS of the buffer actually handed to the model, in dBFS.
    nonisolated private static func levelDescription(_ samples: [Float]) -> String {
        guard !samples.isEmpty else { return "empty" }
        let peak = samples.reduce(Float(0)) { max($0, abs($1)) }
        let rms = (samples.reduce(Float(0)) { $0 + $1 * $1 } / Float(samples.count)).squareRoot()
        func dB(_ value: Float) -> String {
            value <= 0 ? "-inf" : String(format: "%.1f", 20 * log10(value))
        }
        return "\(samples.count) samples peak=\(dB(peak))dBFS rms=\(dB(rms))dBFS"
    }

    /// Writes the exact 16 kHz buffer sent to the model next to the log, so a
    /// failed transcription can be listened to instead of guessed about.
    private func dumpRecording(_ samples: [Float]) {
        guard let url = recordingDumpURL else { return }
        try? WAVEncoder.encode(samples: samples).write(to: url)
    }

    private func loadPipelineIfNeeded() async throws -> WhisperKit {
        let variant = desiredVariant
        if let pipeline, loadedVariant == variant {
            return pipeline
        }
        if let loading, loading.variant == variant {
            diagnostics?("  WHISPER model \(variant): waiting for the load in progress")
            return try await loading.task.value
        }
        guard WhisperModelManager.isDownloaded(variant) else {
            throw TranscriptionError.modelNotDownloaded(variant)
        }

        pipeline = nil
        loadedVariant = nil
        let loadStart = Date()
        Log.transcription.notice("Loading WhisperKit model \(variant)")
        diagnostics?("WHISPER model \(variant): loading")

        let config = WhisperKitConfig(
            model: variant,
            downloadBase: WhisperModelManager.downloadBase,
            modelFolder: WhisperModelManager.modelFolderURL(for: variant).path,
            tokenizerFolder: WhisperModelManager.tokenizerFolder,
            verbose: false,
            logLevel: .error,
            prewarm: false,
            load: true,
            download: false
        )
        let task = Task { try await WhisperKit(config) }
        loading = (variant, task)
        defer {
            if loading?.variant == variant { loading = nil }
        }
        do {
            let pipe = try await task.value
            if desiredVariant == variant {
                pipeline = pipe
                loadedVariant = variant
            }
            let seconds = Int(Date().timeIntervalSince(loadStart))
            Log.transcription.notice("WhisperKit model \(variant) loaded in \(seconds)s")
            diagnostics?("WHISPER model \(variant): loaded in \(seconds) s")
            return pipe
        } catch {
            diagnostics?("WHISPER model \(variant): load failed: \(error.localizedDescription)")
            throw TranscriptionError.modelLoadFailed(error.localizedDescription)
        }
    }
}
