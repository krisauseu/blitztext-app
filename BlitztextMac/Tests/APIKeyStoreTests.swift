import LocalAuthentication
import Security
import XCTest

final class APIKeyStoreTests: XCTestCase {
    func testReadDisablesBothModernAndLegacyKeychainDialogsAndRestoresInteraction() {
        var interactionBefore = DarwinBoolean(true)
        XCTAssertEqual(SecKeychainGetUserInteractionAllowed(&interactionBefore), errSecSuccess)
        var didLookUp = false

        let key = APIKeyStore.key(for: .gemini) { query, result in
            didLookUp = true
            let fields = query as NSDictionary
            let context = fields[kSecUseAuthenticationContext as String] as? LAContext
            XCTAssertEqual(context?.interactionNotAllowed, true)
            XCTAssertEqual(fields[kSecAttrAccount as String] as? String, AIProvider.gemini.rawValue)
            var interactionDuring = DarwinBoolean(true)
            XCTAssertEqual(SecKeychainGetUserInteractionAllowed(&interactionDuring), errSecSuccess)
            XCTAssertFalse(interactionDuring.boolValue)
            result?.pointee = Data("fixture-key".utf8) as CFData
            return errSecSuccess
        }

        XCTAssertTrue(didLookUp)
        XCTAssertEqual(key, "fixture-key")
        var interactionAfter = DarwinBoolean(!interactionBefore.boolValue)
        XCTAssertEqual(SecKeychainGetUserInteractionAllowed(&interactionAfter), errSecSuccess)
        XCTAssertEqual(interactionAfter.boolValue, interactionBefore.boolValue)
    }

    func testPassiveReadReturnsWithoutStartingAnotherLookupDuringAuthorization() {
        let status = LegacyKeychainAccess.perform(interactive: true) {
            let key = APIKeyStore.key(for: .gemini) { _, _ in
                XCTFail("A passive read must not start a second keychain lookup.")
                return errSecSuccess
            }
            XCTAssertNil(key)
            return errSecSuccess
        }
        XCTAssertEqual(status, errSecSuccess)
    }
}
