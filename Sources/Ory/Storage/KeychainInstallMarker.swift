import CryptoKit
import Foundation
import Security

/// Detects a fresh install so state the previous install left in the Keychain can be cleared.
///
/// Keychain items survive app deletion; the app container does not. A marker in the container
/// therefore answers "has this install run before?", and a missing marker means the Keychain holds
/// state belonging to an install that is gone — a device key whose Secure Enclave key was destroyed
/// with the app, and a session token nobody signed in for.
///
/// There are two markers, and an install is fresh only when both are missing:
/// - A key in `UserDefaults`. It reads as missing before the first unlock after a reboot, and up to
///   iOS 17 until the process ends.
/// - An empty file without file protection, which is visible before the first unlock too.
///
/// The markers live in the app's own container, so they can only speak for the app that wrote them.
/// That is why cleanup is skipped entirely when the caller shares state through a Keychain
/// access group: a second process (an app extension, or another app in the group) has its own
/// empty container and would read "fresh install" on its first launch, destroying a live
/// enrollment it did not create. When state is shared, its lifecycle is the app's to manage.
enum KeychainInstallMarker {

    /// Runs `clear` once per install, unless state is shared through an access group.
    ///
    /// The markers are persisted only after `clear` reports success, so a Keychain that was
    /// unavailable at launch (for example on a locked device) is retried next time instead of
    /// leaving stale state behind for good.
    ///
    /// `clear` must read the item before it deletes it, and delete nothing when the read fails.
    /// An install that has only the `UserDefaults` marker looks fresh before the first unlock. The
    /// Keychain refuses the read then, so live state is kept.
    static func clearStaleStateOnFreshInstall(
        markerKey: String,
        accessGroup: String?,
        defaults: UserDefaults = .standard,
        directory: URL = InstallationIDStore.defaultDirectory,
        clear: () -> OSStatus
    ) {
        guard accessGroup == nil else { return }
        let file = directory.appendingPathComponent(fileName(markerKey: markerKey))
        do {
            if try file.checkResourceIsReachable() { return }
        } catch CocoaError.fileReadNoSuchFile {
            // This install has not written the file yet.
        } catch {
            return
        }

        if !defaults.bool(forKey: markerKey) {
            let status = clear()
            guard status == errSecSuccess || status == errSecItemNotFound else { return }
            defaults.set(true, forKey: markerKey)
        }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? Data().write(to: file, options: .noFileProtection)
    }

    /// A hash, because the key can contain the project URL, whose characters and length a file name
    /// does not allow.
    private static func fileName(markerKey: String) -> String {
        "install-marker-" + SHA256.hash(data: Data(markerKey.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}
