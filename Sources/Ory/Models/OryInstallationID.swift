import Foundation

/// The random ID of this app install, which ``OryClient`` sends to Ory in the
/// `Ory-Client-Installation-Id` header so Ory can tell whether a request comes from a new
/// install.
///
/// The ID is a random UUID created the first time a client sends a request or you read it. It
/// is the same for every ``OryClient`` in the app and does not change on sign-in or sign-out.
/// It is kept in a file in the app's container that is excluded from backups, so:
///
/// - Deleting and reinstalling the app creates a new ID.
/// - Another device, including one restored from a backup of this device, gets its own ID.
/// - An app extension has its own container, so it has its own ID.
///
/// The ID carries no information about the user or the hardware. Any client can send any value
/// in the header, so treat it as a hint, not as proof of a device. To prove a device, enroll a
/// device key with ``OryClientProtocol/enrollDevice(name:protection:)``.
///
/// - Important: Declare the ID as a "Device ID" used for app functionality in your app's
///   privacy details on the App Store. To stop sending it, set
///   ``OryClientConfiguration/sendsInstallationID`` to `false`.
///
/// ```swift
/// if let installationID = await OryInstallationID.current() {
///     logger.info("Ory installation ID: \(installationID)")
/// }
/// ```
public enum OryInstallationID {

    /// Returns this install's ID, creating it on first use.
    ///
    /// The header carries the same value as `uuidString.lowercased()`.
    ///
    /// - Returns: The ID, or `nil` when it can neither be read nor stored. That happens while
    ///   the device has not been unlocked since a restart; a later call tries again.
    public static func current() async -> UUID? {
        await InstallationIDStore.shared.id()
    }
}
