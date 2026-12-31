import Foundation
import Ory
import Security
import Testing

/// Exercises the real Keychain-backed storage that ships as `OryClient`'s default.
///
/// These live in the example app's test target because they need one: a test bundle without a
/// host application has no Keychain entitlement, and every `SecItem` call fails with `-34018`
/// (`errSecMissingEntitlement`) — on the Simulator *and* on the macOS host that runs
/// `swift test`. The package's own suites therefore substitute in-memory stores, which leaves
/// the code that actually protects the session token and the device key untested. This is the
/// cheapest place where it runs for real.
///
/// Every test uses a service of its own, so nothing leaks between tests or between runs.
@Suite("Keychain storage")
struct KeychainStorageTests {

    private func uniqueService() -> String { "com.ory.client.tests.\(UUID().uuidString)" }

    // MARK: - Session token

    @Test("stores, reads back, and clears a session token")
    func sessionTokenRoundTrip() async throws {
        let storage = OryKeychainSessionStorage(service: uniqueService())

        #expect(try await storage.sessionToken() == nil)

        try await storage.store(sessionToken: "ory_st_first")
        #expect(try await storage.sessionToken() == "ory_st_first")

        // Storing again must update in place rather than insert a duplicate the reads would
        // then pick between arbitrarily.
        try await storage.store(sessionToken: "ory_st_second")
        #expect(try await storage.sessionToken() == "ory_st_second")

        try await storage.clear()
        #expect(try await storage.sessionToken() == nil)
    }

    @Test("clearing an empty store is not an error")
    func clearingEmptyStorage() async throws {
        try await OryKeychainSessionStorage(service: uniqueService()).clear()
    }

    @Test("the session token is device-bound and readable in the background")
    func sessionTokenAccessibility() async throws {
        // The guarantee the docs make: readable after first unlock (so background work keeps
        // working after a reboot) but never restored onto another device from a backup.
        let service = uniqueService()
        let storage = OryKeychainSessionStorage(service: service)
        try await storage.store(sessionToken: "ory_st_attrs")
        defer { Task { try? await storage.clear() } }

        let accessible = try #require(accessibility(service: service, account: "session_token"))
        #expect(accessible == (kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String))
    }

    @Test("storing again raises an item with another protection class to the documented one")
    func updatesRaiseAccessibility() async throws {
        // Given items written with another class
        let service = uniqueService()
        let session = OryKeychainSessionStorage(service: service)
        let device = OryKeychainDeviceKeyStore(service: service)
        defer { Task { try? await session.clear(); try? await device.clear() } }
        for account in ["session_token", "device_key"] {
            try write(Data("old".utf8), service: service, account: account, accessible: kSecAttrAccessibleAfterFirstUnlock)
        }

        // When
        try await session.store(sessionToken: "ory_st_new")
        try await device.store(OryStoredDeviceKey(clientKeyID: "srv", localKeyID: "apple", userVerification: .pin, identityID: "identity-1"))

        // Then
        #expect(accessibility(service: service, account: "session_token") == (kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String))
        #expect(accessibility(service: service, account: "device_key") == (kSecAttrAccessibleWhenUnlockedThisDeviceOnly as String))
    }

    // MARK: - Device key

    @Test("stores, reads back, and clears a device key")
    func deviceKeyRoundTrip() async throws {
        let store = OryKeychainDeviceKeyStore(service: uniqueService())
        let key = OryStoredDeviceKey(clientKeyID: "srv-1", localKeyID: "apple-1", userVerification: .pin, identityID: "identity-1")

        #expect(try await store.enrolledKey() == nil)

        try await store.store(key)
        #expect(try await store.enrolledKey() == key)

        let replacement = OryStoredDeviceKey(clientKeyID: "srv-2", localKeyID: "apple-2", userVerification: .platform, identityID: "identity-1")
        try await store.store(replacement)
        #expect(try await store.enrolledKey() == replacement)

        try await store.clear()
        #expect(try await store.enrolledKey() == nil)
    }

    @Test("the device key never leaves this device and is unavailable while locked")
    func deviceKeyAccessibility() async throws {
        let service = uniqueService()
        let store = OryKeychainDeviceKeyStore(service: service)
        try await store.store(OryStoredDeviceKey(clientKeyID: "srv", localKeyID: "apple", userVerification: .pin, identityID: "identity-1"))
        defer { Task { try? await store.clear() } }

        let accessible = try #require(accessibility(service: service, account: "device_key"))
        #expect(accessible == (kSecAttrAccessibleWhenUnlockedThisDeviceOnly as String))
    }

    @Test("a record written by a newer build reads as not enrolled, not as a failure")
    func unreadableRecordReadsAsAbsent() async throws {
        // Writing a future schema version directly, as an SDK upgrade would leave behind after
        // a downgrade. The app must be able to enroll again rather than be stuck on an error.
        let service = uniqueService()
        let store = OryKeychainDeviceKeyStore(service: service)
        defer { Task { try? await store.clear() } }

        let future = Data(#"""
        {"schemaVersion":99,"clientKeyID":"srv","localKeyID":"apple","userVerification":"pin","identityID":"identity-1"}
        """#.utf8)
        try write(future, service: service, account: "device_key")

        #expect(try await store.enrolledKey() == nil)
    }

    @Test("the session and device stores do not collide on a shared service")
    func storesDoNotCollide() async throws {
        // Both default to the same service and are told apart only by their account, so a
        // collision here would have one silently overwrite the other.
        let service = uniqueService()
        let session = OryKeychainSessionStorage(service: service)
        let device = OryKeychainDeviceKeyStore(service: service)
        defer { Task { try? await session.clear(); try? await device.clear() } }

        try await session.store(sessionToken: "ory_st_shared")
        try await device.store(OryStoredDeviceKey(clientKeyID: "srv", localKeyID: "apple", userVerification: .none, identityID: "identity-1"))

        #expect(try await session.sessionToken() == "ory_st_shared")
        #expect(try await device.enrolledKey()?.clientKeyID == "srv")

        // Clearing one leaves the other intact — signing out must not un-enroll the device.
        try await session.clear()
        #expect(try await device.enrolledKey() != nil)
    }

    // MARK: - Fresh install

    @Test("a fresh install deletes the old session token, and later launches keep the new one")
    func freshInstallDeletesSessionToken() async throws {
        // Given a token left behind by the previous install
        let service = uniqueService()
        try write(Data("ory_st_old".utf8), service: service, account: "session_token")

        // When the app starts for the first time
        let storage = OryKeychainSessionStorage(service: service)
        defer { Task { try? await storage.clear() } }

        // Then
        #expect(try await storage.sessionToken() == nil)

        // When the user signs in and the app starts again
        try await storage.store(sessionToken: "ory_st_new")
        let nextLaunch = OryKeychainSessionStorage(service: service)

        // Then
        #expect(try await nextLaunch.sessionToken() == "ory_st_new")
    }

    @Test("a start that finds UserDefaults empty keeps the session token and the device key")
    func emptyDefaultsKeepStoredItems() async throws {
        // Given a signed-in user with an enrolled device
        let service = uniqueService()
        let session = OryKeychainSessionStorage(service: service)
        let device = OryKeychainDeviceKeyStore(service: service)
        defer { Task { try? await session.clear(); try? await device.clear() } }
        try await session.store(sessionToken: "ory_st_live")
        try await device.store(OryStoredDeviceKey(clientKeyID: "srv", localKeyID: "apple", userVerification: .pin, identityID: "identity-1"))

        // When the app starts and UserDefaults has lost the markers
        for account in ["session_token", "device_key"] {
            let marker = "\(service).\(account).install-marker"
            #expect(UserDefaults.standard.bool(forKey: marker))
            UserDefaults.standard.removeObject(forKey: marker)
        }
        let nextSession = OryKeychainSessionStorage(service: service)
        let nextDevice = OryKeychainDeviceKeyStore(service: service)

        // Then
        #expect(try await nextSession.sessionToken() == "ory_st_live")
        #expect(try await nextDevice.enrolledKey()?.clientKeyID == "srv")
    }

    @Test("a fresh install deletes the keys its old record names, and no other key")
    func freshInstallDeletesNamedKeys() async throws {
        // Given a PIN key and a biometric key left behind by the previous install
        let pin = StaleDeviceKey(service: uniqueService(), userVerification: "pin")
        let biometric = StaleDeviceKey(service: uniqueService(), userVerification: "platform")
        // and the PIN key of another project whose store this install already opened
        let live = StaleDeviceKey(service: uniqueService(), userVerification: "pin")
        _ = OryKeychainDeviceKeyStore(service: live.service)
        for key in [pin, biometric, live] {
            try addKey(tag: key.sealingKeyTag)
            try addKey(tag: key.bindingTag)
            try write(Data("biometric set".utf8), service: key.bindingTag, account: "")
            try write(key.record, service: key.service, account: "device_key")
        }
        defer {
            for key in [pin, biometric, live] {
                deleteItems(of: key)
            }
        }

        // When
        for key in [pin, biometric, live] {
            _ = OryKeychainDeviceKeyStore(service: key.service)
        }

        // Then
        #expect(accessibility(service: pin.service, account: "device_key") == nil)
        #expect(!hasKey(tag: pin.sealingKeyTag))

        #expect(accessibility(service: biometric.service, account: "device_key") == nil)
        #expect(!hasKey(tag: biometric.bindingTag))
        #expect(accessibility(service: biometric.bindingTag, account: "") == nil)

        #expect(accessibility(service: live.service, account: "device_key") != nil)
        #expect(hasKey(tag: live.sealingKeyTag))
        #expect(hasKey(tag: live.bindingTag))
        #expect(accessibility(service: live.bindingTag, account: "") != nil)
    }

    @Test("a fresh install deletes an old record that does not decode")
    func freshInstallDeletesUnreadableRecord() throws {
        let service = uniqueService()
        try write(Data("{}".utf8), service: service, account: "device_key")

        _ = OryKeychainDeviceKeyStore(service: service)

        #expect(accessibility(service: service, account: "device_key") == nil)
    }

    // MARK: - Project scope

    @Test("stores for different projects keep separate tokens and device keys")
    func projectsDoNotShareItems() async throws {
        // Given two projects on one host, as a self-hosted deployment may serve them
        let host = "https://\(UUID().uuidString.lowercased()).example.com"
        let alpha = URL(string: "\(host)/alpha")!
        let beta = URL(string: "\(host)/beta")!
        let alphaSession = OryKeychainSessionStorage(projectURL: alpha)
        let betaSession = OryKeychainSessionStorage(projectURL: beta)
        let alphaKeys = OryKeychainDeviceKeyStore(projectURL: alpha)
        let betaKeys = OryKeychainDeviceKeyStore(projectURL: beta)
        defer {
            Task {
                try? await alphaSession.clear(); try? await betaSession.clear()
                try? await alphaKeys.clear(); try? await betaKeys.clear()
            }
        }

        // When only the first project signs in and enrolls
        try await alphaSession.store(sessionToken: "ory_st_alpha")
        try await alphaKeys.store(OryStoredDeviceKey(clientKeyID: "srv-alpha", localKeyID: "apple", userVerification: .pin, identityID: "identity-1"))

        // Then the second project sees neither
        #expect(try await betaSession.sessionToken() == nil)
        #expect(try await betaKeys.enrolledKey() == nil)

        // When the second project signs in and its user signs out
        try await betaSession.store(sessionToken: "ory_st_beta")
        try await betaSession.clear()

        // Then the first project's token is untouched
        #expect(try await alphaSession.sessionToken() == "ory_st_alpha")
        #expect(try await alphaKeys.enrolledKey()?.clientKeyID == "srv-alpha")
    }

    @Test("a project-scoped store removes the items of the unscoped service")
    func unscopedItemsAreRemoved() async throws {
        // Given a session token and a device key stored by a version before project scoping
        try write(Data("ory_st_unscoped".utf8), service: "com.ory.client", account: "session_token")
        try write(Data("{}".utf8), service: "com.ory.client", account: "device_key")

        // When a store scoped to a project is created
        _ = OryKeychainSessionStorage(projectURL: URL(string: "https://\(UUID().uuidString.lowercased()).example.com")!)

        // Then neither item remains
        #expect(accessibility(service: "com.ory.client", account: "session_token") == nil)
        #expect(accessibility(service: "com.ory.client", account: "device_key") == nil)
    }

    // MARK: - Keychain helpers

    private func accessibility(service: String, account: String) -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecReturnAttributes as String: true,
            kSecUseDataProtectionKeychain as String: true,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let attributes = item as? [String: Any]
        else {
            return nil
        }
        return attributes[kSecAttrAccessible as String] as? String
    }

    private func write(
        _ data: Data,
        service: String,
        account: String,
        accessible: CFString = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
    ) throws {
        let attributes: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
            kSecValueData as String: data,
            kSecAttrAccessible as String: accessible,
            kSecUseDataProtectionKeychain as String: true,
        ]
        let status = SecItemAdd(attributes as CFDictionary, nil)
        #expect(status == errSecSuccess, "seeding the Keychain failed with \(status)")
    }

    private func addKey(tag: String) throws {
        let attributes: [String: Any] = [
            kSecAttrKeyType as String: kSecAttrKeyTypeECSECPrimeRandom,
            kSecAttrKeySizeInBits as String: 256,
            kSecPrivateKeyAttrs as String: [
                kSecAttrIsPermanent as String: true,
                kSecAttrApplicationTag as String: Data(tag.utf8),
            ] as [String: Any],
        ]
        _ = try #require(SecKeyCreateRandomKey(attributes as CFDictionary, nil))
    }

    private func hasKey(tag: String) -> Bool {
        SecItemCopyMatching(keyQuery(tag: tag) as CFDictionary, nil) == errSecSuccess
    }

    private func keyQuery(tag: String) -> [String: Any] {
        [kSecClass as String: kSecClassKey, kSecAttrApplicationTag as String: Data(tag.utf8)]
    }

    private func deleteItems(of key: StaleDeviceKey) {
        SecItemDelete(keyQuery(tag: key.sealingKeyTag) as CFDictionary)
        SecItemDelete(keyQuery(tag: key.bindingTag) as CFDictionary)
        for service in [key.service, key.bindingTag] {
            SecItemDelete([
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: service,
            ] as CFDictionary)
        }
    }
}

/// A device key record as the client stores it, and the Keychain tags of the keys it names.
private struct StaleDeviceKey {
    let service: String
    let userVerification: String
    let localKeyID = UUID().uuidString
    let sealingKeyTag = "com.ory.client.deviceauthn.pin-sealing.\(UUID().uuidString)"

    var bindingTag: String { "com.ory.client.deviceauthn.biometric-binding.\(localKeyID)" }

    var record: Data {
        let pinSecret = """
        ,"pinSecret":{"version":1,"salt":"","iv":"","opsLimit":2,"memLimit":1,"sealingKeyTag":"\(sealingKeyTag)","sealed":""}
        """
        return Data("""
        {"schemaVersion":2,"clientKeyID":"srv","localKeyID":"\(localKeyID)","userVerification":"\(userVerification)",\
        "identityID":"identity-1"\(userVerification == "pin" ? pinSecret : "")}
        """.utf8)
    }
}
