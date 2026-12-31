import CryptoKit
import Foundation
import Security
import Testing
@testable import Ory

@Suite("OryStoredDeviceKey")
struct StoredDeviceKeyTests {

    // MARK: - Records on users' devices

    @Test("a stored PIN record decodes")
    func decodesStoredPINRecord() throws {
        let key = try JSONDecoder().decode(OryStoredDeviceKey.self, from: Fixture.storedDeviceKeyV2PIN)

        #expect(key.schemaVersion == 2)
        #expect(key.clientKeyID == "client-key-1")
        #expect(key.localKeyID == "local-key-1")
        #expect(key.userVerification == .pin)
        #expect(key.identityID == "identity-1")
        let pinSecret = try #require(key.pinSecret)
        #expect(pinSecret.version == 1)
        #expect(pinSecret.salt == Data(base64Encoded: "IlIocgVu9jnQxNCL9naNHQ=="))
        #expect(pinSecret.iv == Data(base64Encoded: "9jwOx+W2oOtO0tqZx99f1A=="))
        #expect(pinSecret.opsLimit == 2)
        #expect(pinSecret.memLimit == 67_108_864)
        #expect(pinSecret.sealingKeyTag == "com.ory.client.deviceauthn.pin-sealing.CCE1831E-7F63-4970-8748-187DBB6E9DCE")
        #expect(pinSecret.sealed.count == 113)
    }

    @Test("the PIN secret of a stored record unlocks")
    func unlocksStoredPINRecord() throws {
        // Given a stored record and the key that sealed it
        let key = try JSONDecoder().decode(OryStoredDeviceKey.self, from: Fixture.storedDeviceKeyV2PIN)
        let vault = DevicePINVault(sealingKeyProvider: FixtureSealingKeyProvider())

        // When the user enters the PIN
        let secret = try vault.unlock(try #require(key.pinSecret), pinString: "2580")

        // Then the secret sealed with the record is recovered
        #expect(secret == Data(0..<32))
    }

    @Test("a stored biometric record decodes")
    func decodesStoredBiometricRecord() throws {
        let key = try JSONDecoder().decode(OryStoredDeviceKey.self, from: Fixture.storedDeviceKeyV2Biometric)

        #expect(key == OryStoredDeviceKey(
            clientKeyID: "client-key-1",
            localKeyID: "local-key-1",
            userVerification: .platform,
            identityID: "identity-1"
        ))
    }

    @Test("a record with fields this build does not know decodes", arguments: ["record", "pinSecret"])
    func ignoresUnknownFields(location: String) throws {
        var record = try #require(JSONSerialization.jsonObject(with: Fixture.storedDeviceKeyV2PIN) as? [String: Any])
        if location == "record" {
            record["addedLater"] = true
        } else {
            var pinSecret = try #require(record["pinSecret"] as? [String: Any])
            pinSecret["addedLater"] = true
            record["pinSecret"] = pinSecret
        }

        let key = try JSONDecoder().decode(OryStoredDeviceKey.self, from: JSONSerialization.data(withJSONObject: record))

        #expect(try key == JSONDecoder().decode(OryStoredDeviceKey.self, from: Fixture.storedDeviceKeyV2PIN))
    }

    // MARK: - Records this build cannot read

    @Test("a record with an unknown schema version does not decode", arguments: [1, 3])
    func rejectsUnknownSchemaVersion(version: Int) throws {
        var record = try #require(JSONSerialization.jsonObject(with: Fixture.storedDeviceKeyV2PIN) as? [String: Any])
        record["schemaVersion"] = version
        let data = try JSONSerialization.data(withJSONObject: record)

        #expect(throws: DecodingError.self) {
            _ = try JSONDecoder().decode(OryStoredDeviceKey.self, from: data)
        }
    }

    @Test("a record without an owner does not decode")
    func rejectsRecordWithoutOwner() {
        let older = Data(#"""
        {"schemaVersion":2,"clientKeyID":"srv","localKeyID":"apple","userVerification":"pin"}
        """#.utf8)

        #expect(throws: DecodingError.self) {
            _ = try JSONDecoder().decode(OryStoredDeviceKey.self, from: older)
        }
    }

    // MARK: - Round trip

    @Test("a round trip preserves the record")
    func roundTrip() throws {
        let key = try JSONDecoder().decode(OryStoredDeviceKey.self, from: Fixture.storedDeviceKeyV2PIN)

        let decoded = try JSONDecoder().decode(
            OryStoredDeviceKey.self,
            from: try JSONEncoder().encode(key)
        )

        #expect(decoded == key)
        #expect(decoded.schemaVersion == OryStoredDeviceKey.currentSchemaVersion)
    }
}

/// Holds the software key that sealed the PIN secret in the stored-record fixtures.
private struct FixtureSealingKeyProvider: OryPINSealingKeyProvider {

    func key(tag: String) throws -> SecKey? {
        let key = try P256.KeyAgreement.PrivateKey(rawRepresentation: Data(repeating: 1, count: 32))
        let attributes: [CFString: Any] = [
            kSecAttrKeyType: kSecAttrKeyTypeECSECPrimeRandom,
            kSecAttrKeyClass: kSecAttrKeyClassPrivate,
        ]
        return SecKeyCreateWithData(key.x963Representation as CFData, attributes as CFDictionary, nil)
    }

    func createKey(tag: String) throws -> SecKey {
        throw OryClientError.deviceAuthentication(.unavailable)
    }

    func deleteKey(tag: String) {}
}
