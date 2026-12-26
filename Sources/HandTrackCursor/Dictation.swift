@preconcurrency import AVFoundation
import Speech

enum DictationError: LocalizedError {
    case microphoneOff, unavailable

    var errorDescription: String? {
        switch self {
        case .microphoneOff: "Dictation needs the microphone. Turn it on in System Settings > Privacy & Security > Microphone."
        case .unavailable: "Dictation isn't available on this Mac."
        }
    }
}

/// On-device speech to text with Apple's dictation model.
@MainActor
final class Dictation {
    private let engine = AVAudioEngine()
    private var input: AsyncStream<AnalyzerInput>.Continuation?
    private var analyzer: SpeechAnalyzer?
    private var isStopping = false

    /// Listens until `stop()`, passing on each finished phrase.
    func run(onListening: () -> Void, onText: (String) -> Void) async throws {
        isStopping = false
        guard await AVCaptureDevice.requestAccess(for: .audio) else { throw DictationError.microphoneOff }

        let transcriber = try await Self.makeTranscriber()
        // Downloads Apple's speech model the first time a language is used.
        if let install = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
            try await install.downloadAndInstall()
        }
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else {
            throw DictationError.unavailable
        }
        guard !isStopping else { return }

        let (stream, input) = AsyncStream.makeStream(of: AnalyzerInput.self)
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        self.input = input
        self.analyzer = analyzer
        defer { stop() }
        try await analyzer.start(inputSequence: stream)
        try Self.listen(with: engine, format: format, into: input)
        onListening()

        for try await result in transcriber.results where result.isFinal {
            onText(String(result.text.characters))
        }
    }

    func stop() {
        isStopping = true
        guard let input, let analyzer else { return }
        self.input = nil
        self.analyzer = nil
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        input.finish()
        Task {
            // Flush the last phrase; if that fails, end anyway so run() returns.
            do { try await analyzer.finalizeAndFinishThroughEndOfInput() } catch { await analyzer.cancelAndFinishNow() }
        }
    }

    static func makeTranscriber() async throws -> DictationTranscriber {
        var locale = await DictationTranscriber.supportedLocale(equivalentTo: .current)
        if locale == nil, let language = Locale.preferredLanguages.first {
            locale = await DictationTranscriber.supportedLocale(equivalentTo: Locale(identifier: language))
        }
        guard let locale else { throw DictationError.unavailable }
        return DictationTranscriber(locale: locale, preset: .longDictation)
    }

    // Nonisolated because the tap runs on the audio thread.
    private nonisolated static func listen(with engine: AVAudioEngine, format: AVAudioFormat,
                                           into input: AsyncStream<AnalyzerInput>.Continuation) throws {
        let source = engine.inputNode.outputFormat(forBus: 0)
        guard source.sampleRate > 0, let converter = AVAudioConverter(from: source, to: format) else {
            throw DictationError.unavailable
        }
        engine.inputNode.installTap(onBus: 0, bufferSize: 4096, format: source) { buffer, _ in
            let capacity = AVAudioFrameCount(Double(buffer.frameLength) * format.sampleRate / source.sampleRate) + 1
            guard let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { return }
            nonisolated(unsafe) var pending: AVAudioPCMBuffer? = buffer
            converter.convert(to: output, error: nil) { _, status in
                defer { pending = nil }
                status.pointee = pending == nil ? .noDataNow : .haveData
                return pending
            }
            if output.frameLength > 0 { input.yield(AnalyzerInput(buffer: output)) }
        }
        engine.prepare()
        try engine.start()
    }
}
