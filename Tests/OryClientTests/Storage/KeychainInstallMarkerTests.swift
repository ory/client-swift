import Foundation
import Testing
@testable import Ory

@Suite("KeychainInstallMarker")
struct KeychainInstallMarkerTests {

    /// A defaults suite of its own per test, so the marker never leaks between them or into
    /// the host's real defaults.
    private func makeDefaults() -> UserDefaults {
        UserDefaults(suiteName: "ory.tests.\(UUID().uuidString)")!
    }

    @Test("clears once on a fresh install, then never again")
    func clearsOnceThenMarks() {
        let defaults = makeDefaults()
        let directory = URL.temporaryTestDirectory()
        var clearCount = 0
        let clear = { clearCount += 1; return errSecSuccess }

        KeychainInstallMarker.clearStaleStateOnFreshInstall(markerKey: "m", accessGroup: nil, defaults: defaults, directory: directory, clear: clear)
        KeychainInstallMarker.clearStaleStateOnFreshInstall(markerKey: "m", accessGroup: nil, defaults: defaults, directory: directory, clear: clear)

        #expect(clearCount == 1)
    }

    @Test("never clears state shared through an access group")
    func skipsWhenSharedThroughAnAccessGroup() {
        // An app extension has its own empty container, so it would read "fresh install" on
        // first launch and destroy the live key the host app enrolled.
        let defaults = makeDefaults()
        let directory = URL.temporaryTestDirectory()
        var clearCount = 0

        KeychainInstallMarker.clearStaleStateOnFreshInstall(
            markerKey: "m",
            accessGroup: "group.com.acme.shared",
            defaults: defaults,
            directory: directory
        ) { clearCount += 1; return errSecSuccess }

        #expect(clearCount == 0)
        #expect(defaults.bool(forKey: "m") == false)
    }

    @Test("a Keychain that was unavailable is retried on the next launch")
    func retriesWhenTheKeychainFails() {
        // Reading the Keychain can fail at launch (a locked device, for example). Marking the
        // install as handled anyway would leave the stale state behind permanently.
        let defaults = makeDefaults()
        let directory = URL.temporaryTestDirectory()
        var clearCount = 0

        KeychainInstallMarker.clearStaleStateOnFreshInstall(markerKey: "m", accessGroup: nil, defaults: defaults, directory: directory) {
            clearCount += 1
            return errSecInteractionNotAllowed
        }
        KeychainInstallMarker.clearStaleStateOnFreshInstall(markerKey: "m", accessGroup: nil, defaults: defaults, directory: directory) {
            clearCount += 1
            return errSecSuccess
        }

        #expect(clearCount == 2)
        #expect(defaults.bool(forKey: "m"))
    }

    @Test("nothing to delete still counts as handled")
    func treatsNotFoundAsSuccess() {
        let defaults = makeDefaults()
        let directory = URL.temporaryTestDirectory()

        KeychainInstallMarker.clearStaleStateOnFreshInstall(markerKey: "m", accessGroup: nil, defaults: defaults, directory: directory) {
            errSecItemNotFound
        }

        #expect(defaults.bool(forKey: "m"))
    }

    @Test("an app that ran before keeps its state when UserDefaults reads as empty")
    func keepsStateWhenDefaultsReadAsEmpty() {
        // Given an app that ran before
        let markerKey = "com.ory.client.https://project.example.com/path.session_token.install-marker"
        let directory = URL.temporaryTestDirectory()
        KeychainInstallMarker.clearStaleStateOnFreshInstall(
            markerKey: markerKey, accessGroup: nil, defaults: makeDefaults(), directory: directory
        ) { errSecItemNotFound }

        // When it starts and UserDefaults cannot be read yet
        var clearCount = 0
        KeychainInstallMarker.clearStaleStateOnFreshInstall(
            markerKey: markerKey, accessGroup: nil, defaults: makeDefaults(), directory: directory
        ) { clearCount += 1; return errSecSuccess }

        // Then
        #expect(clearCount == 0)
    }

    @Test("an app updated from a version with only the UserDefaults marker keeps its state")
    func updateKeepsStateAndWritesTheFile() {
        // Given
        let defaults = makeDefaults()
        let directory = URL.temporaryTestDirectory()
        defaults.set(true, forKey: "m")
        var clearCount = 0
        let clear = { clearCount += 1; return errSecSuccess }

        // When the first start after the update can read UserDefaults, and a later one cannot
        KeychainInstallMarker.clearStaleStateOnFreshInstall(markerKey: "m", accessGroup: nil, defaults: defaults, directory: directory, clear: clear)
        KeychainInstallMarker.clearStaleStateOnFreshInstall(markerKey: "m", accessGroup: nil, defaults: makeDefaults(), directory: directory, clear: clear)

        // Then
        #expect(clearCount == 0)
    }

    @Test("two stores have markers of their own")
    func separateMarkersPerStore() {
        let directory = URL.temporaryTestDirectory()
        var cleared: [String] = []

        for markerKey in ["https://a.example.com.device_key", "https://b.example.com.device_key"] {
            KeychainInstallMarker.clearStaleStateOnFreshInstall(
                markerKey: markerKey, accessGroup: nil, defaults: makeDefaults(), directory: directory
            ) { cleared.append(markerKey); return errSecSuccess }
        }

        #expect(cleared.count == 2)
    }

    @Test("a marker file that cannot be checked deletes nothing")
    func keepsStateWhenTheFileCannotBeChecked() throws {
        // Given a directory that cannot be searched
        let defaults = makeDefaults()
        let directory = URL.temporaryTestDirectory()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0])
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path) }
        var clearCount = 0

        // When
        KeychainInstallMarker.clearStaleStateOnFreshInstall(markerKey: "m", accessGroup: nil, defaults: defaults, directory: directory) {
            clearCount += 1
            return errSecSuccess
        }

        // Then
        #expect(clearCount == 0)
        #expect(!defaults.bool(forKey: "m"))
    }
}
