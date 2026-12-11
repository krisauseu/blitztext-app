import Foundation

enum DictationTranscription {
    case local(modelName: String)
    case gemini(GeminiTranscriptionService.Options)

    var providerName: String {
        switch self {
        case .local: return "Lokal auf diesem Mac"
        case .gemini: return GeminiTranscriptionService.displayName
        }
    }

    func transcribe(
        audioURL: URL,
        language: String,
        onSlowPreparation: @escaping @MainActor () -> Void
    ) async throws -> String {
        switch self {
        case .local(let modelName):
            return try await LocalTranscriptionService.transcribe(
                audioURL: audioURL,
                language: language,
                modelName: modelName,
                onSlowPreparation: onSlowPreparation
            )
        case .gemini(let options):
            if HallucinationFilter.isAccidentalRecording(audioURL) {
                throw LocalTranscriptionError.noSpeech
            }
            guard let apiKey = APIKeyStore.key(for: .gemini) else {
                throw GeminiTranscriptionService.Failure.missingKey
            }
            try Task.checkCancellation()
            let padded = AudioPadding.paddedCopy(of: audioURL)
            defer { if let padded { try? FileManager.default.removeItem(at: padded) } }
            return try await GeminiTranscriptionService.transcribe(
                audioURL: padded ?? audioURL,
                language: language,
                apiKey: apiKey,
                options: options
            )
        }
    }
}
