import Foundation
import XCTest

final class GeminiTranscriptionServiceTests: XCTestCase {
    func testSmartRequestIncludesLanguageAndDictionaryWithoutTextContext() throws {
        let request = try GeminiTranscriptionService.makeRequest(
            audio: Data([1, 2, 3]),
            mimeType: "audio/wav",
            language: "de",
            apiKey: "fixture-key",
            options: .init(mode: .smart, customVocabulary: [" Blitztext ", "Havelwerk", "blitztext", " "])
        )
        XCTAssertEqual(request.url?.host, "generativelanguage.googleapis.com")
        XCTAssertEqual(request.url?.path, "/v1beta/interactions")
        XCTAssertEqual(request.value(forHTTPHeaderField: "x-goog-api-key"), "fixture-key")
        let body = try requestBody(request)
        XCTAssertEqual(body["model"] as? String, "gemini-transcribe-1")
        XCTAssertEqual(body["store"] as? Bool, false)
        XCTAssertEqual(body["input"] as? [[String: String]], [
            ["type": "audio", "mime_type": "audio/wav", "data": "AQID"],
        ])
        let config = try transcriptionConfig(body)
        XCTAssertEqual(Set(config.keys), ["mode", "language_codes", "custom_vocabulary"])
        XCTAssertEqual(config["mode"] as? String, "smart")
        XCTAssertEqual(config["language_codes"] as? [String], ["de-DE"])
        XCTAssertEqual(config["custom_vocabulary"] as? [String], ["Blitztext", "Havelwerk"])
    }

    func testVerbatimDefaultsToLanguageDetectionAndOmitsEmptyVocabulary() throws {
        let request = try GeminiTranscriptionService.makeRequest(
            audio: Data([1]), mimeType: "audio/wav", language: "auto", apiKey: "fixture-key", options: .init()
        )
        let config = try transcriptionConfig(requestBody(request))
        XCTAssertEqual(config as? [String: String], ["mode": "verbatim"])
    }

    func testVocabularyKeepsAtMostOneThousandUniqueTermsInOrder() throws {
        let terms = (1...1_005).map { "Begriff \($0)" }
        let request = try GeminiTranscriptionService.makeRequest(
            audio: Data([1]), mimeType: "audio/wav", language: "de", apiKey: "fixture-key",
            options: .init(customVocabulary: [" BEGRIFF 1 "] + terms)
        )
        let config = try transcriptionConfig(requestBody(request))
        let vocabulary = try XCTUnwrap(config["custom_vocabulary"] as? [String])
        XCTAssertEqual(vocabulary.count, 1_000)
        XCTAssertEqual(vocabulary.first, "BEGRIFF 1")
        XCTAssertEqual(vocabulary.last, "Begriff 1000")
    }

    private func requestBody(_ request: URLRequest) throws -> [String: Any] {
        let data = try XCTUnwrap(request.httpBody)
        return try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    private func transcriptionConfig(_ body: [String: Any]) throws -> [String: Any] {
        let config = try XCTUnwrap(body["generation_config"] as? [String: Any])
        return try XCTUnwrap(config["transcription_config"] as? [String: Any])
    }
}
