/// Whether the client holds a session token, and what it knows is still missing, as reported by
/// ``OrySessionManagement/authenticationState``.
///
/// The state follows the stored token, not the server: ``signedIn(_:)`` means a token is stored,
/// not that the server still accepts it and not that the user finished the journey. Recovery
/// stores the token before the user sets a new password, and a sign-in can still need a
/// verification. Decide when to show your app from the result of the journey (for example
/// ``OryLoginResult``) or from ``OrySessionManagement/currentSession()``.
///
/// ```swift
/// for await state in client.authenticationState {
///     switch state {
///     case .signedOut:
///         showSignIn()
///     case let .signedIn(signedIn) where signedIn.pendingStep == .secondFactor:
///         showSecondFactor()
///     case .signedIn:
///         break  // The journey that stored the token decides what comes next.
///     }
/// }
/// ```
public enum OryAuthenticationState: Sendable, Hashable {

    /// No session token is stored. Calls that need a session throw
    /// ``OryClientError/notAuthenticated``.
    case signedOut

    /// A session token is stored, so calls that need a session send it. The value says what the
    /// client has learned is still missing.
    case signedIn(OrySignedInState)
}

/// What the client knows about a stored session beyond the token itself.
///
/// The client learns this from responses it already receives and sends no request to keep the
/// values current. The one exception: a sign-in that falls short of the assurance level without
/// naming the missing step makes one session check to tell a step-up from an enrollment. A value
/// is therefore what the client last saw, and `nil` or `false` means "nothing the client knows
/// of", not a confirmation from the server.
public struct OrySignedInState: Sendable, Hashable {

    /// The step the project still requires before the session is complete, or `nil` when the
    /// client knows of none.
    ///
    /// The client sets it from:
    /// - a sign-in whose session does not meet the project's assurance level (the response then
    ///   has no ``OrySession/identity``);
    /// - ``OryClientError/secondFactorRequired`` and ``OryClientError/secondFactorEnrollmentRequired``
    ///   thrown by ``OrySessionManagement/currentSession()``, a settings flow call, or
    ///   ``OryDeviceManagement/enrolledDevices()``.
    ///
    /// It clears it when ``OrySessionManagement/currentSession()`` succeeds, when a sign-in returns
    /// a complete session, and when a device step-up reaches AAL2.
    public let pendingStep: OryPendingStep?

    /// Whether this device's PIN key is locked after too many wrong PINs, as of the last time the
    /// client read the device list.
    ///
    /// The server never reveals a lock in a sign-in response, so the client learns it only from
    /// ``OryDeviceManagement/enrolledDevices()``. Call it after a sign-in without the PIN, for
    /// example with a password, to offer ``OryDeviceManagement/resetDevicePIN(newPin:)``. A PIN
    /// sign-in, a PIN reset, and enrolling, removing or forgetting this device's key set it back
    /// to `false`.
    public let isDevicePINLocked: Bool

    /// Creates a signed-in state. Provided for tests and previews.
    ///
    /// - Parameters:
    ///   - pendingStep: The step still required, or `nil` for none.
    ///   - isDevicePINLocked: Whether this device's PIN key is locked.
    public init(pendingStep: OryPendingStep? = nil, isDevicePINLocked: Bool = false) {
        self.pendingStep = pendingStep
        self.isDevicePINLocked = isDevicePINLocked
    }
}

/// A step the project requires before a signed-in session is complete.
///
/// - Important: New cases are added in minor releases. End a `switch` that lists every case with
///   `@unknown default:`, so a new case raises a warning instead of a build error.
public enum OryPendingStep: Sendable, Hashable {

    /// The user has a second factor and must use it: complete a login flow created with
    /// `OryLoginFlowOptions(aal: .aal2)`, or call ``OryDeviceStepUp/authenticateWithDevice(pin:)``
    /// on a device with an enrolled key.
    case secondFactor

    /// The user has no second factor and must add one in a settings flow.
    ///
    /// The handle names a settings flow the server already created, when it sent one with the
    /// sign-in (projects with the `use_continue_with_transitions` feature flag). Without it, call
    /// ``OrySettingsFlow/createSettingsFlow(options:)``.
    case secondFactorEnrollment(OrySettingsHandle?)
}
