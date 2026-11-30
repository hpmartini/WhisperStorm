import AVFoundation
import Foundation
import WhisperStormTranscription

// Dictation benchmark: runs the final-text step of each WhisperStorm build on the corpus WAVs with the real
// WhisperKit model (large-v3 turbo, as installed) and prints one TSV line per dictation and mode.
// usage: dictation-bench <corpus dir> <mode>...
//   baseline   whole recording, no prompt                    (builds up to #6 incl. WhisperStorm-2026-11-24-1442, #10 live final)
//   chunked    chunks cut at pauses, joined                  (#7–#9 live final; #7–#12 live preview typed into the field)
//   chunkedPrompt  chunks with vocabulary prompt + rules     (#11, #12 live preview typed into the field)
//   current    whole recording + vocabulary prompt + rules   (#11, #12: live final and classic)
//   rules      whole recording, no prompt, vocabulary rules  (#13: the fix)
//   padded     like rules, 0.4 s silence before and after    (candidate)

func loadSamples(_ url: URL) throws -> [Float] {
    let file = try AVAudioFile(forReading: url)
    let target = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false)!
    let input = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length))!
    try file.read(into: input)
    let converter = AVAudioConverter(from: file.processingFormat, to: target)!
    let out = AVAudioPCMBuffer(
        pcmFormat: target, frameCapacity: AVAudioFrameCount(Double(file.length) * 16_000 / file.processingFormat.sampleRate) + 1024
    )!
    var fed = false
    _ = converter.convert(to: out, error: nil) { _, status in
        if fed { status.pointee = .endOfStream; return nil }
        fed = true
        status.pointee = .haveData
        return input
    }
    return Array(UnsafeBufferPointer(start: out.floatChannelData![0], count: Int(out.frameLength)))
}

@Sendable func logToStderr(_ line: String) {
    FileHandle.standardError.write((line + "\n").data(using: .utf8)!)
}

/// The prompt builds #11 and #12 sent to Whisper ("Glossar: A, B, …", at most 400 characters).
func legacyPrompt(_ vocabulary: Vocabulary) -> String? {
    var listed: [String] = []
    for term in vocabulary.terms where ("Glossar: " + (listed + [term]).joined(separator: ", ") + ".").count <= 400 {
        listed.append(term)
    }
    return listed.isEmpty ? nil : "Glossar: " + listed.joined(separator: ", ") + "."
}

func oneLine(_ text: String) -> String { text.split(whereSeparator: \.isWhitespace).joined(separator: " ") }

@main
struct Bench {
    static func main() async throws {
        let args = CommandLine.arguments
        let corpus = URL(fileURLWithPath: args[1])
        let modes = Array(args.dropFirst(2))
        let vocabulary = Vocabulary(text: Vocabulary.defaultText)
        // BENCH_DIAG=1 prints the provider's per-run diagnostics (segments, confidences) to stderr.
        let diagnostics: (@Sendable (String) -> Void)? = ProcessInfo.processInfo.environment["BENCH_DIAG"] == nil ? nil : logToStderr
        let provider = WhisperKitProvider(variant: "openai_whisper-large-v3-v20240930_turbo", diagnostics: diagnostics)
        try await provider.prepare()
        let files = try FileManager.default.contentsOfDirectory(at: corpus, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "wav" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        for file in files {
            let samples = try loadSamples(file)
            let id = file.deletingPathExtension().lastPathComponent
            for mode in modes {
                let started = Date()
                let text = await run(mode, samples: samples, provider: provider, vocabulary: vocabulary)
                print("\(id)\t\(mode)\t\(String(format: "%.1f", Date().timeIntervalSince(started)))\t\(oneLine(text))")
                fflush(stdout)
            }
        }
    }

    static func whole(_ samples: [Float], prompt: String?, provider: WhisperKitProvider) async -> String {
        (try? await provider.transcribe(TranscriptionRequest(samples: samples, languageCode: nil, prompt: prompt))) ?? ""
    }

    static func run(_ mode: String, samples: [Float], provider: WhisperKitProvider, vocabulary: Vocabulary) async -> String {
        let pad = [Float](repeating: 0, count: 6_400)
        switch mode {
        case "baseline":
            return await whole(samples, prompt: nil, provider: provider)
        case "current":
            return vocabulary.apply(to: await whole(samples, prompt: legacyPrompt(vocabulary), provider: provider))
        case "rules":
            return vocabulary.apply(to: await whole(samples, prompt: nil, provider: provider))
        case "padded":
            return vocabulary.apply(to: await whole(pad + samples + pad, prompt: nil, provider: provider))
        case "chunked", "chunkedPrompt":
            let prompt = mode == "chunkedPrompt" ? legacyPrompt(vocabulary) : nil
            var chunker = SpeechChunker()
            var chunks = chunker.append(samples)
            if let last = chunker.flush() { chunks.append(last) }
            var parts: [String] = []
            for chunk in chunks {
                let text = await whole(chunk.samples, prompt: prompt, provider: provider)
                parts.append(prompt == nil ? text : vocabulary.apply(to: text))
            }
            return parts.joined(separator: " ")
        default:
            return "<unknown mode \(mode)>"
        }
    }
}
