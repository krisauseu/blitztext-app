import AVFoundation
import Foundation

enum GeminiTranscriptionService {
    static let model = "gemini-transcribe-1"
    static let displayName = "Gemini Transcribe 1"

    private static let endpoint = URL(string: "https://generativelanguage.googleapis.com/v1beta/interactions")!
    private static let session = URLSession(configuration: .ephemeral)
    // Leave room for base64 expansion and the rest of the 20 MB inline request.
    private static let maximumInlineAudioBytes = 14 * 1024 * 1024
    private static let maximumDuration: TimeInterval = 3600
    private static let maximumVocabularyTerms = 1_000
    private static let languageCodes = [
        "de": "de-DE", "en": "en-US", "fr": "fr-FR",
        "es": "es-419", "it": "it-IT", "nl": "nl-NL",
    ]

    enum Mode: String, Codable {
        case verbatim
        case smart
    }

    struct Options {
        var mode: Mode = .verbatim
        var customVocabulary: [String] = []
    }

    enum Failure: LocalizedError {
        case missingKey
        case unreadableAudio
        case tooLong
        case network(URLError.Code)
        case http(Int)
        case invalidResponse
        case noText

        var errorDescription: String? {
            switch self {
            case .missingKey:
                return "Blitztext kann den Gemini-API-Key nicht lesen. Öffne Einstellungen → Modelle und klicke auf „Gemini-Schlüssel freigeben“."
            case .unreadableAudio:
                return "Die Aufnahme konnte für Gemini nicht gelesen werden."
            case .tooLong:
                return "Gemini kann Aufnahmen bis zu 60 Minuten transkribieren. Diese Aufnahme ist zu lang oder zu groß."
            case .network(.notConnectedToInternet):
                return "Für die Spracherkennung mit Gemini ist eine Internetverbindung erforderlich."
            case .network(.timedOut):
                return "Gemini hat nicht rechtzeitig geantwortet."
            case .network:
                return "Die Verbindung zu Gemini ist fehlgeschlagen."
            case .http(401), .http(403):
                return "Gemini hat den Zugriff verweigert. Prüfe den API-Schlüssel und seine Berechtigungen."
            case .http(413):
                return "Die Aufnahme überschreitet die maximale Anfragegröße von Gemini."
            case .http(429):
                return "Das Nutzungslimit für Gemini ist erreicht. Im Menü kannst du lokal diktieren."
            case .http(500...599):
                return "Gemini ist gerade nicht erreichbar. Versuche es später erneut."
            case .http(let code):
                return "Gemini hat die Anfrage abgelehnt (HTTP \(code))."
            case .invalidResponse:
                return "Gemini hat keine vollständige Antwort zurückgegeben."
            case .noText:
                return "Gemini hat in der Aufnahme keinen Text erkannt."
            }
        }
    }

    static func transcribe(audioURL: URL, language: String, apiKey: String, options: Options = Options()) async throws -> String {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { throw Failure.missingKey }
        try Task.checkCancellation()
        let audio = try audioPayload(from: audioURL)
        let request = try makeRequest(
            audio: audio.data, mimeType: audio.mimeType, language: language, apiKey: key, options: options
        )
        do {
            let (data, response) = try await session.data(for: request)
            return try transcript(from: data, response: response)
        } catch let error as URLError {
            if error.code == .cancelled { throw CancellationError() }
            throw Failure.network(error.code)
        }
    }

    static func makeRequest(
        audio: Data, mimeType: String, language: String, apiKey: String, options: Options
    ) throws -> URLRequest {
        var transcriptionConfig: [String: Any] = ["mode": options.mode.rawValue]
        if let code = languageCodes[language] {
            transcriptionConfig["language_codes"] = [code]
        }
        let vocabulary = normalizedVocabulary(options.customVocabulary)
        if !vocabulary.isEmpty {
            transcriptionConfig["custom_vocabulary"] = vocabulary
        }

        let body: [String: Any] = [
            "model": model,
            "store": false,
            "input": [["type": "audio", "mime_type": mimeType, "data": audio.base64EncodedString()]],
            "generation_config": ["transcription_config": transcriptionConfig],
        ]
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.timeoutInterval = 120
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return request
    }

    private static func normalizedVocabulary(_ terms: [String]) -> [String] {
        var seen: Set<String> = []
        var vocabulary: [String] = []
        for entry in terms {
            let term = entry.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !term.isEmpty, seen.insert(term.lowercased()).inserted else { continue }
            vocabulary.append(term)
            if vocabulary.count == maximumVocabularyTerms { break }
        }
        return vocabulary
    }

    static func transcript(from data: Data, response: URLResponse) throws -> String {
        guard let http = response as? HTTPURLResponse else { throw Failure.invalidResponse }
        guard (200..<300).contains(http.statusCode) else { throw Failure.http(http.statusCode) }
        guard let result = try? JSONDecoder().decode(Interaction.self, from: data),
              result.status == "completed" else { throw Failure.invalidResponse }
        let text = (result.steps ?? [])
            .filter { $0.type == "model_output" }
            .flatMap { $0.content ?? [] }
            .filter { $0.type == "text" }
            .compactMap(\.text)
            .joined()
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw Failure.noText }
        return text
    }

    private struct Interaction: Decodable {
        struct Step: Decodable {
            struct Part: Decodable {
                let type: String
                let text: String?
            }

            let type: String
            let content: [Part]?
        }

        let status: String
        let steps: [Step]?
    }

    private static func audioPayload(from url: URL) throws -> (data: Data, mimeType: String) {
        do {
            let file = try AVAudioFile(forReading: url)
            let sampleRate = file.processingFormat.sampleRate
            guard sampleRate > 0, file.length > 0 else { throw Failure.unreadableAudio }
            guard Double(file.length) / sampleRate <= maximumDuration else { throw Failure.tooLong }
            let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            if size > 0, size <= maximumInlineAudioBytes {
                return (try Data(contentsOf: url), "audio/wav")
            }

            // The dictation recorder produces 16 kHz mono WAV. Encode longer dictations
            // as compact AAC to keep them inline and avoid a separate Files API upload.
            let compressed = FileManager.default.temporaryDirectory
                .appendingPathComponent("recording-gemini-\(UUID().uuidString).m4a")
            defer { try? FileManager.default.removeItem(at: compressed) }
            try writeAAC(from: file, to: compressed)
            let compressedSize = try compressed.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
            guard compressedSize > 0 else { throw Failure.unreadableAudio }
            guard compressedSize <= maximumInlineAudioBytes else { throw Failure.tooLong }
            return (try Data(contentsOf: compressed), "audio/m4a")
        } catch let error as Failure {
            throw error
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw Failure.unreadableAudio
        }
    }

    private static func writeAAC(from input: AVAudioFile, to url: URL) throws {
        let format = input.processingFormat
        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: format.sampleRate,
            AVNumberOfChannelsKey: format.channelCount,
            AVEncoderBitRateKey: 24_000,
        ]
        let output = try AVAudioFile(
            forWriting: url, settings: settings, commonFormat: format.commonFormat, interleaved: format.isInterleaved
        )
        guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 32_768) else {
            throw Failure.unreadableAudio
        }
        while input.framePosition < input.length {
            try Task.checkCancellation()
            try input.read(into: buffer)
            guard buffer.frameLength > 0 else { throw Failure.unreadableAudio }
            try output.write(from: buffer)
        }
    }
}
