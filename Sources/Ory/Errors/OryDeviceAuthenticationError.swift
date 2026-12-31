import Foundation

/// Why a device authentication call failed: enrolling a device key, signing in or stepping up
/// with it, or managing it.
///
/// It reaches your app inside ``OryClientError/deviceAuthentication(_:)``, never on its own, so
/// match it through that case:
///
/// ```swift
/// do {
///     _ = try await client.loginWithDevice(pin: nil)
/// } catch OryClientError.deviceAuthentication(.cancelled) {
///     // The user dismissed Face ID. Let them try again.
/// } catch OryClientError.deviceAuthentication(.invalidPIN) {
///     showWrongPINMessage()
/// } catch {
///     showError(error.localizedDescription)
/// }
/// ```
///
/// - Important: New cases are added in minor releases as device authentication grows. End a
///   `switch` that lists every case with `@unknown default:`, so a new case raises a warning
///   instead of a build error, or use `default:` when you handle only some cases.
public enum OryDeviceAuthenticationError: Sendable {

    /// This device cannot perform the requested device authentication.
    ///
    /// The Secure Enclave and App Attest are unavailable — typically because the code is
    /// running on the Simulator, on an unsupported device, or without the App Attest
    /// capability. Check
    /// ``OryClientProtocol/isDeviceAuthenticationAvailable`` and
    /// ``OryClientProtocol/availableDeviceAuthenticationMethods`` before offering device
    /// authentication so you never reach this case at runtime.
    case unavailable

    /// Another device operation using the same key store is still running in this process.
    ///
    /// This operation was rejected before reading the key, showing biometrics or sending
    /// a request. Wait for the active operation to finish before offering a retry. This
    /// is not an invalid PIN attempt and does not change the stored session or key.
    case operationInProgress

    /// The Ory project does not offer device authentication.
    ///
    /// The settings flow did not include a device authentication challenge, so the
    /// method is not enabled for your project. Enable the `deviceauthn` method in the
    /// Ory Console.
    case notEnabled

    /// No usable device key is enrolled on this device.
    ///
    /// Call ``OryClientProtocol/enrollDevice(name:protection:)`` first. Passwordless sign-in
    /// also throws this for a key enrolled with ``OryDeviceProtection/none``, which is a
    /// second factor only. This also happens after the
    /// app is reinstalled, because the Secure Enclave key is destroyed on uninstall — in
    /// that case enroll again.
    ///
    /// A call that signs with the key also throws this when the key can never sign again: its
    /// App Attest key is gone (App Attest keys do not survive restoring a backup on another
    /// device), or on the PIN paths the stored PIN material is unusable (its sealing key or blob
    /// is gone). The client then forgets the key, so
    /// ``OryDeviceEnrollment/deviceEnrollment()`` reports
    /// ``OryDeviceEnrollmentState/notEnrolled``; sign the user in another way and enroll again.
    /// The old credential stays listed in ``OryClientProtocol/enrolledDevices()`` until it is
    /// removed.
    case notEnrolled

    /// This device holds a key for a different account than the one signed in.
    ///
    /// A device holds a key for one account at a time. Enrolling would replace the other
    /// account's key and silently end its device sign-in, so ``OryClient`` refuses. Ask the user
    /// whether to move device sign-in to this account; if so, call
    /// ``OryClientProtocol/forgetDevice()`` and enroll again. Check ahead of time with
    /// ``OryClientProtocol/deviceEnrollment(for:)``.
    case enrolledForAnotherAccount

    /// A Secure Enclave or App Attest operation failed at runtime, for example while
    /// generating or attesting a key.
    ///
    /// - Parameter underlying: The platform error.
    case failed(underlying: any Error & Sendable)

    /// Biometric verification (Face ID / Touch ID / Optic ID) cannot be used on this device —
    /// no biometric hardware, none enrolled, or biometrics are locked out.
    ///
    /// Check ``OryClientProtocol/availableDeviceAuthenticationMethods`` (or
    /// ``OryClientProtocol/biometryType``) before offering biometric enrollment or sign-in so
    /// you never reach this case at runtime. When it does occur, fall back to PIN sign-in.
    case biometricsUnavailable

    /// The biometrics on this device changed since biometric sign-in was set up — a face or
    /// fingerprint was added or removed, Face ID was reset, or the passcode was removed — so
    /// the biometric device key can no longer be used.
    ///
    /// This protects the user when someone who knows the device passcode enrolls their own
    /// face or finger: the old enrollment stops working instead of accepting the new biometric.
    /// It does not recover, so the client forgets the key on this device before it throws:
    /// ``OryDeviceEnrollment/deviceEnrollment()`` then reports
    /// ``OryDeviceEnrollmentState/notEnrolled``. Sign the user in another way (for example with
    /// their password), then offer ``OryClientProtocol/enrollDevice(name:protection:)`` with
    /// ``OryDeviceProtection/biometrics`` again. The old credential stays listed in
    /// ``OryClientProtocol/enrolledDevices()`` until it is removed with
    /// ``OryClientProtocol/removeDevice(_:)``.
    case biometricsChanged

    /// The user cancelled the biometric (Face ID / Touch ID / Optic ID) prompt, or chose the
    /// fallback. Not an error to report loudly — the user simply declined; let them retry or
    /// offer PIN sign-in instead.
    case cancelled

    /// The server rejected the PIN proof: the PIN entered does not match the one set when
    /// the device was enrolled.
    ///
    /// The PIN is never validated on the device — the Kratos server is the only PIN
    /// oracle. Every wrong attempt counts toward the key's `pin_max_attempts`; at the
    /// limit the server locks the key, after which this same error is returned even for
    /// the correct PIN. Recover a locked or forgotten PIN with
    /// ``OryClientProtocol/resetDevicePIN(newPin:)``.
    ///
    /// Signed out, ``OryDeviceLogin/loginWithDevice(pin:)`` also throws this for a key that was
    /// removed from the account, for example on another device, because Ory answers every
    /// failed device sign-in the same way. When the PIN keeps failing, let the user sign in
    /// another way: ``OryClientProtocol/enrolledDevices()`` then forgets a key the account no
    /// longer has.
    case invalidPIN

    /// The signed-in account does not have this device's key, for example because it was
    /// removed on another device or by support.
    ///
    /// Thrown when the key steps a session up: by ``OryDeviceStepUp/authenticateWithDevice(pin:)``,
    /// and by calls that step up on the way, such as ``OryClientProtocol/removeDevice()``. Offer
    /// another second factor.
    ///
    /// When the device list of the key's account confirms that the key is gone, the client forgets
    /// the key before it throws. When Ory does not show the complete list, for example before
    /// the second factor, the key stays, because it may belong to another account than the
    /// signed-in one. Once the session has its second factor, call
    /// ``OryClientProtocol/enrolledDevices()``, which forgets a key the account no longer has, then
    /// read ``OryDeviceEnrollment/deviceEnrollment()`` to decide whether to offer
    /// ``OryClientProtocol/enrollDevice(name:protection:)``.
    case keyNotRegistered

    /// Ory no longer accepts this device's key, so the device has to be enrolled again.
    ///
    /// Thrown when the key steps a session up, like ``keyNotRegistered``, when the key was
    /// enrolled before Ory recorded how its user is verified, or with relaxed attestation that
    /// expired or that the project turned off. The key can never sign again, so the client
    /// forgets it before it throws: ``OryDeviceEnrollment/deviceEnrollment()`` then reports
    /// ``OryDeviceEnrollmentState/notEnrolled``. Offer another second factor, or enroll this
    /// device again with ``OryClientProtocol/enrollDevice(name:protection:)``. The old key stays
    /// listed in ``OryClientProtocol/enrolledDevices()`` until it is removed with
    /// ``OryClientProtocol/removeDevice(_:)``.
    case reenrollmentRequired

    /// The Ory project does not let this device's key sign in without a password.
    ///
    /// Thrown by ``OryDeviceLogin/loginWithDevice(pin:)`` before it asks for the PIN or shows
    /// the biometric prompt, when the login flow lists the device keys that may sign in without
    /// a password and this key's kind is not among them, for example a biometric key while the
    /// project does not allow biometric keys as a first factor. Nothing is sent and the key stays
    /// enrolled: it still steps a session up with
    /// ``OryDeviceStepUp/authenticateWithDevice(pin:)``. Sign the user in another way, for
    /// example with their password. Check ahead of time with ``OryFlow/firstFactorDeviceMethods``
    /// of a login flow.
    case firstFactorNotAllowed

    /// The enrolled key is PIN-protected and the call needs its PIN, but the PIN is `nil` or empty.
    /// The device signature alone cannot sign in or step up with a PIN key. No sign-in is submitted,
    /// so Ory does not count a wrong PIN.
    ///
    /// Prompt the user for their PIN and pass it to
    /// ``OryClientProtocol/loginWithDevice(pin:)`` or
    /// ``OryClientProtocol/authenticateWithDevice(pin:)``.
    case pinRequired

    /// The device was enrolled, but raising the session to AAL2 with the new key failed.
    ///
    /// Thrown by ``OryDeviceEnrollment/enrollDevice(name:protection:)`` after the key was
    /// registered with Ory and stored on this device. The session keeps its earlier assurance
    /// level. Read ``OryDeviceEnrollment/deviceEnrollment()`` to decide what to offer:
    ///
    /// - ``OryDeviceEnrollmentState/enrolled(_:)``: this device holds the new key. Do not enroll
    ///   again; retry only the step-up with ``OryDeviceStepUp/authenticateWithDevice(pin:)``.
    /// - ``OryDeviceEnrollmentState/notEnrolled``: the step-up found that the key cannot be used
    ///   and forgot it, for example when `underlying` is ``biometricsChanged``. Enroll again.
    ///
    /// - Parameter underlying: Why the step-up failed, for example a network error or
    ///   ``OryClientError/notAuthenticated`` when the user signed out meanwhile.
    indirect case stepUpAfterEnrollmentFailed(underlying: OryClientError)
}

extension OryDeviceAuthenticationError: Equatable {

    /// Two errors are equal when they are the same case with equal associated values.
    ///
    /// An `underlying` platform error is compared by its bridged `NSError` domain and code.
    public static func == (lhs: OryDeviceAuthenticationError, rhs: OryDeviceAuthenticationError) -> Bool {
        switch (lhs, rhs) {
        case (.unavailable, .unavailable),
             (.operationInProgress, .operationInProgress),
             (.notEnabled, .notEnabled),
             (.notEnrolled, .notEnrolled),
             (.enrolledForAnotherAccount, .enrolledForAnotherAccount),
             (.biometricsUnavailable, .biometricsUnavailable),
             (.biometricsChanged, .biometricsChanged),
             (.cancelled, .cancelled),
             (.invalidPIN, .invalidPIN),
             (.firstFactorNotAllowed, .firstFactorNotAllowed),
             (.keyNotRegistered, .keyNotRegistered),
             (.reenrollmentRequired, .reenrollmentRequired),
             (.pinRequired, .pinRequired):
            return true
        case let (.failed(lhs), .failed(rhs)):
            return OryClientError.isSameError(lhs, rhs)
        case let (.stepUpAfterEnrollmentFailed(lhs), .stepUpAfterEnrollmentFailed(rhs)):
            return lhs == rhs
        default:
            return false
        }
    }
}

extension OryDeviceAuthenticationError {

    func description(in localizer: OryLocalizer) -> String {
        switch self {
        case .unavailable:
            return localizer.text("client.device.unavailable")
        case .operationInProgress:
            return localizer.text("client.device.operation_in_progress")
        case .notEnabled:
            return localizer.text("client.device.not_enabled")
        case .notEnrolled:
            return localizer.text("client.device.not_enrolled")
        case .enrolledForAnotherAccount:
            return localizer.text("client.device.enrolled_for_another_account")
        case let .failed(underlying):
            return localizer.text("client.device.failed_details", ["details": .text(underlying.localizedDescription)])
        case .biometricsUnavailable:
            return localizer.text("client.device.biometrics_unavailable")
        case .biometricsChanged:
            return localizer.text("client.device.biometrics_changed")
        case .cancelled:
            return localizer.text("client.device.cancelled")
        case .invalidPIN:
            return localizer.text("client.device.invalid_pin")
        case .firstFactorNotAllowed:
            return localizer.text("client.device.first_factor_not_allowed")
        case .keyNotRegistered:
            return localizer.text("client.device.key_not_registered")
        case .reenrollmentRequired:
            return localizer.text("client.device.reenrollment_required")
        case .pinRequired:
            return localizer.text("client.device.pin_required")
        case let .stepUpAfterEnrollmentFailed(underlying):
            return localizer.text("client.device.step_up_after_enrollment_failed", ["details": .text(underlying.description(in: localizer))])
        }
    }
}
