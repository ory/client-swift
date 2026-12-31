import Foundation

/// The result of an accepted settings submission.
///
/// Returned by ``OrySettingsFlow/submitSettingsFlow(_:values:pressing:)`` when the server
/// accepted the change. Always check ``verification`` before showing a plain saved
/// confirmation: when it is present, the user still has to verify a changed address.
/// ``changedMethod`` tells what was changed, for example that recovery is complete because the
/// user set a new password.
///
/// ```swift
/// switch try await client.submitSettingsFlow(flow, values: values, pressing: action) {
/// case let .success(result):
///     if let verification = result.verification {
///         let next = try await client.getVerificationFlow(id: verification.flowID)
///         renderVerification(next) // submit the emailed code with submitVerificationFlow
///     } else if result.changedMethod == .password {
///         showPasswordChanged()
///     } else {
///         showSaved(result.identity)
///     }
/// case let .pending(next):
///     renderSettings(next)
/// @unknown default:
///     showUnsupportedStep()
/// }
/// ```
public struct OrySettingsResult: Sendable, Hashable {

    /// The identity as the server stored it after this submission.
    ///
    /// When ``verification`` is present, what this contains depends on the project's
    /// settings hooks. With `verify_new_address`, the change waits for verification, so this
    /// still has the current traits. With `show_verification_ui`, the change is already saved,
    /// so this has the new traits and the new address is unverified.
    public let identity: OryIdentity

    /// The settings section the user changed: ``OryNodeGroup/password`` for a new password,
    /// ``OryNodeGroup/profile`` for the identity's traits, ``OryNodeGroup/totp`` for an
    /// authenticator app, and so on.
    ///
    /// It is the ``OryInputField/group`` of the action you submitted, one of
    /// ``OryFlow/availableMethods``. Use it instead of checking which button the user pressed.
    /// After ``OryRecoveryFlow/submitRecoveryFlow(_:values:pressing:)``, recovery is complete once
    /// a settings submission reports ``OryNodeGroup/password``; saving another section does not
    /// set a new password.
    ///
    /// When ``verification`` is present, the change can still wait for that verification; see
    /// ``identity``.
    public let changedMethod: OryNodeGroup

    /// The verification the user should complete next for a changed address, when the server names
    /// it, as the `verify_new_address` and `show_verification_ui` settings hooks ask it to. Without
    /// them this is `nil`, also when Ory sends a code to the new address because the project
    /// verifies addresses with a code. Let the user verify the address in a flow from
    /// ``OryVerificationFlow/createVerificationFlow(options:)``, which sends a code of its own when
    /// they submit the address.
    ///
    /// Fetch it with ``OryVerificationFlow/getVerificationFlow(id:)`` and complete it with
    /// ``OryVerificationFlow/submitVerificationFlow(_:values:pressing:)``. After successful
    /// verification, call ``OrySessionManagement/currentSession()`` to read the identity with
    /// the change applied and the address verified.
    public let verification: OryVerificationHandle?

    /// Creates a settings result. Provided for tests and previews.
    public init(identity: OryIdentity, changedMethod: OryNodeGroup, verification: OryVerificationHandle? = nil) {
        self.identity = identity
        self.changedMethod = changedMethod
        self.verification = verification
    }
}
