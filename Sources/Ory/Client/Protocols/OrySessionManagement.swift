import Foundation

/// Reading, observing and ending the current session.
public protocol OrySessionManagement: Sendable {

    /// The client's authentication state: first the current state, then every change.
    ///
    /// The state changes whenever the client stores or clears the session token: a sign-in,
    /// registration, recovery or device sign-in stores one; ``logout()`` clears it, and so does
    /// ``currentSession()`` when the server rejects the token. While signed in, it also changes
    /// when the client learns that a second factor is pending or that this device's PIN is locked;
    /// see ``OrySignedInState``. Use it to leave your app on sign-out from anywhere, and to pick
    /// the first screen on launch, without polling.
    ///
    /// ```swift
    /// // In a SwiftUI view. The loop ends when the view disappears.
    /// .task {
    ///     for await state in client.authenticationState {
    ///         switch state {
    ///         case .signedOut:
    ///             route = .signIn
    ///         case .signedIn:
    ///             if route == .launch { route = await routeForStoredSession() }
    ///         }
    ///     }
    /// }
    /// ```
    ///
    /// Semantics:
    /// - Every access returns a new, independent stream, so several parts of an app can observe
    ///   the state at once. Cancelling the task that iterates a stream ends it.
    /// - The first value is the current state. On first use the client reads the stored token;
    ///   if that read fails, for example because the Keychain is not available yet, the state is
    ///   ``OryAuthenticationState/signedOut`` until a later read or write succeeds.
    /// - A value is sent only when the state changes. Replacing the token alone, without a change
    ///   to ``OrySignedInState``, sends nothing.
    /// - A consumer that falls behind receives the latest state, not every intermediate one.
    /// - The state reflects changes made through this client. Clients that share one
    ///   ``OrySessionStorage`` do not see each other's changes, so create one client and share it.
    ///
    /// - Important: ``OryAuthenticationState/signedIn(_:)`` means a token is stored, not that the
    ///   journey is complete. Recovery stores the token before the user sets a new password, and a
    ///   sign-in can still need a verification. Let the journey's own result decide when to show
    ///   your app.
    var authenticationState: AsyncStream<OryAuthenticationState> { get }

    /// The client's authentication state right now: the value ``authenticationState`` sent last.
    ///
    /// Read it when a journey ends, to route on what the client learned from it without waiting
    /// for a stream to deliver. A sign-in updates the state before it returns, so the value already
    /// reflects that sign-in:
    ///
    /// ```swift
    /// case let .success(result):
    ///     guard case let .signedIn(signedIn) = await client.currentAuthenticationState else {
    ///         showSignIn()
    ///         return
    ///     }
    ///     switch signedIn.pendingStep {
    ///     case nil:
    ///         showApp(result.session)
    ///     case let .secondFactorEnrollment(settings):
    ///         showEnrollment(settings)
    ///     default:
    ///         showSecondFactor()
    ///     }
    /// ```
    ///
    /// On first use the client reads the stored token, as for ``authenticationState``. A failed
    /// read counts as ``OryAuthenticationState/signedOut``; reading the state never throws.
    var currentAuthenticationState: OryAuthenticationState { get async }

    /// Returns the current session for the stored session token.
    ///
    /// Use this on launch to decide whether the user is signed in.
    ///
    /// ```swift
    /// do {
    ///     let session = try await client.currentSession()
    ///     // Signed in — show the app.
    /// } catch OryClientError.notAuthenticated, OryClientError.sessionExpired {
    ///     // Show sign-in.
    /// }
    /// ```
    ///
    /// - Returns: The active ``OrySession``.
    /// - Throws: ``OryClientError/notAuthenticated`` if no token is stored,
    ///   ``OryClientError/sessionExpired`` if the session no longer exists, which also clears the
    ///   stored token, or another ``OryClientError`` on network, storage, or decoding failure. A
    ///   403 such as ``OryErrorID/sessionCredentialRequired`` throws
    ///   ``OryClientError/server(status:id:messages:)`` and keeps the token.
    func currentSession() async throws -> OrySession

    /// Signs the user out: revokes the session on the server, then clears the stored token.
    ///
    /// Revoking server-side means a token that leaked earlier cannot outlive sign-out — it is
    /// invalidated immediately rather than remaining valid until it expires. The local token is
    /// **always** cleared, so the user is signed out on this device even if the server cannot be
    /// reached or the token cannot be read; in both cases the call still throws, because the
    /// session may still be valid on the server. A token the server already considers invalid is
    /// treated as an already-completed logout, not an error. If no token is stored, this does
    /// nothing.
    ///
    /// The enrolled device credential (PIN or biometric) is left intact, so the user can sign
    /// back in with it. Use ``OryDeviceManagement/removeDevice()`` or
    /// ``OryDeviceManagement/forgetDevice()`` to remove that separately.
    ///
    /// ```swift
    /// do {
    ///     try await client.logout()
    /// } catch {
    ///     // Signed out locally, but the session may still be valid on the server.
    /// }
    /// ```
    ///
    /// - Throws: ``OryClientError/network(underlying:)`` or ``OryClientError/server(status:messages:)``
    ///   if the server revoke failed (the local token is cleared regardless),
    ///   ``OryClientError/unexpectedResponse(underlying:)`` if the server answers with another
    ///   success status than 204, for example after a redirect (the token is cleared, but not
    ///   revoked), or ``OryClientError/storage(underlying:)`` if the token could not be read (it is
    ///   cleared, but not revoked) or could not be cleared. A task cancelled during the revoke throws
    ///   `CancellationError` after the token is cleared.
    func logout() async throws
}
