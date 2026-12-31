import Foundation

/// Passwordless first-factor sign-in with this device (PIN or biometrics).
///
/// `OryClient` rejects overlapping device operations sharing a key-store scope with
/// ``OryDeviceAuthenticationError/operationInProgress``. Offer a retry after the
/// active operation finishes; the rejected call has no side effects.
public protocol OryDeviceLogin: Sendable {

    /// Signs in passwordlessly with this device (first factor).
    ///
    /// Use this on the sign-in screen when the device was enrolled with
    /// ``OryDeviceProtection/pin(_:)`` or ``OryDeviceProtection/biometrics``. The enrolled key
    /// decides how the user is verified:
    ///
    /// - A PIN key needs `pin`. The device signs the server challenge and proves the PIN.
    /// - A biometric key prompts for Face ID, Touch ID, or Optic ID; `pin` is ignored.
    ///
    /// Read ``OryDeviceEnrollment/deviceEnrollment()`` first to show a PIN pad or a biometric
    /// button. No prior session is needed; on success the session token is stored for you.
    ///
    /// ```swift
    /// do {
    ///     let session: OryAuthenticatedSession
    ///     switch try await client.deviceEnrollment() {
    ///     case .enrolled(.pin):
    ///         session = try await client.loginWithDevice(pin: enteredPIN)
    ///     case .enrolled(.platform):
    ///         session = try await client.loginWithDevice()
    ///     default:
    ///         return // Fall back to password sign-in.
    ///     }
    /// } catch OryClientError.deviceAuthentication(.invalidPIN) {
    ///     // Wrong PIN — let the user try again.
    /// } catch OryClientError.deviceAuthentication(.cancelled) {
    ///     // The user declined the biometric prompt.
    /// }
    /// ```
    ///
    /// The call creates the login flow first and reads which kinds of device key it lets sign
    /// in without a password. When the flow lists them and this key's kind is not among them, the
    /// call throws ``OryDeviceAuthenticationError/firstFactorNotAllowed`` before it unlocks the
    /// PIN or shows the biometric prompt, so the user never confirms a sign-in the server would
    /// reject. A server that sends no list decides when the signature is submitted.
    ///
    /// Signed out, Ory answers every failed device sign-in the same way, so a key that was
    /// removed from the account, for example on another device, fails like a wrong PIN with
    /// ``OryDeviceAuthenticationError/invalidPIN``, or with ``OryClientError/server(status:id:messages:)``
    /// for a biometric key. Let the user sign in another way, then call
    /// ``OryDeviceManagement/enrolledDevices()``, which forgets a key the account no longer has.
    ///
    /// - Important: Biometric sign-in requires the project's `ios_biometric_first_factor`
    ///   setting; without it the call throws ``OryDeviceAuthenticationError/firstFactorNotAllowed``.
    ///   A biometric key still steps up with ``OryDeviceStepUp/authenticateWithDevice(pin:)``.
    ///
    /// - Parameter pin: The PIN set at enrollment or with
    ///   ``OryDeviceManagement/resetDevicePIN(newPin:)``. Required for a PIN key, ignored for a
    ///   biometric key.
    /// - Returns: The signed-in ``OryAuthenticatedSession``.
    /// - Throws: ``OryDeviceAuthenticationError/pinRequired`` if the key is
    ///   PIN-protected and `pin` is `nil` or empty, before any request is sent;
    ///   ``OryDeviceAuthenticationError/invalidPIN`` when the server rejects the PIN — every
    ///   wrong attempt counts toward `pin_max_attempts` and the key locks at the limit (recover with
    ///   ``OryDeviceManagement/resetDevicePIN(newPin:)``);
    ///   ``OryDeviceAuthenticationError/cancelled`` if the user declines the biometric
    ///   prompt; ``OryDeviceAuthenticationError/biometricsUnavailable`` when a biometric
    ///   key cannot prompt; ``OryDeviceAuthenticationError/biometricsChanged`` when the
    ///   device's biometrics changed since enrollment (the key is forgotten);
    ///   ``OryDeviceAuthenticationError/firstFactorNotAllowed`` when the project does not let
    ///   this kind of key sign in without a password (nothing is sent and the key stays);
    ///   ``OryDeviceAuthenticationError/notEnrolled`` if this device has no key, only a key
    ///   enrolled with ``OryDeviceProtection/none``, or a key that can never sign again (the
    ///   key is forgotten);
    ///   ``OryDeviceAuthenticationError/unavailable`` on the Simulator or an unsupported
    ///   device; or another ``OryClientError`` on signing, network, or server failure.
    func loginWithDevice(pin: String?) async throws -> OryAuthenticatedSession
}

extension OryDeviceLogin {

    /// Signs in passwordlessly with this device's biometric key.
    ///
    /// See ``loginWithDevice(pin:)``.
    public func loginWithDevice() async throws -> OryAuthenticatedSession {
        try await loginWithDevice(pin: nil)
    }
}
