import Foundation

/// The result of a successful registration.
///
/// What comes next depends on your project's configuration:
///
/// - **Sign in after registration on:** ``session`` is present and its token has already been
///   stored in the configured ``OrySessionStorage``.
/// - **Verification on:** when the server names the verification flow, which the
///   `show_verification_ui` registration hook asks it to do, ``verification`` carries the address
///   the server sent a code to. Fetch the flow with ``OryClientProtocol/getVerificationFlow(id:)``
///   and render it. When the server sends a code without naming its flow, ``verification`` is
///   `nil`.
/// - **When both are present:** show the verification first, then your app's content. A project
///   that requires a verified address to sign in rejects the next sign-in until the address is
///   verified.
/// - **When neither is present:** the account exists, but the user still has to sign in.
///
/// ```swift
/// switch try await client.submitRegistrationFlow(flow, values: values, pressing: action) {
/// case let .success(result):
///     if let verification = result.verification {
///         showVerification(verification, signedIn: result.session != nil)
///     } else if result.session != nil {
///         showApp()
///     } else {
///         showSignIn()
///     }
/// case let .pending(nextFlow):
///     render(nextFlow)
/// @unknown default:
///     showUnsupportedStep()
/// }
/// ```
public struct OryRegistrationResult: Sendable, Hashable {

    /// The identity that was created.
    public let identity: OryIdentity

    /// The session, if the project signs the user in right after registration. When
    /// present, its token is already stored in the configured ``OrySessionStorage``.
    public let session: OryAuthenticatedSession?

    /// The verification the user should complete next, when the server names it, as the
    /// `show_verification_ui` registration hook asks it to. It can be set together with
    /// ``session``. Render it via
    /// ``OryClientProtocol/getVerificationFlow(id:)``.
    public let verification: OryVerificationHandle?

    /// Creates a registration result. Provided for tests and previews.
    public init(identity: OryIdentity, session: OryAuthenticatedSession?, verification: OryVerificationHandle? = nil) {
        self.identity = identity
        self.session = session
        self.verification = verification
    }
}
