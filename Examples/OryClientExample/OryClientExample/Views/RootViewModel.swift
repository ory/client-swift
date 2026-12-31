import Foundation
import Observation
import Ory

@MainActor
@Observable
final class RootViewModel {

    enum State {
        case loading
        case signedIn(OrySession)
        case needsSecondFactor
        case pinLockedRecovery(OrySession)
        case signedOut
    }

    private(set) var state: State = .loading
    private var hasRoutedLaunch = false

    /// Shared with the auth coordinator so every flow uses one configured client.
    let client: OryClientProtocol

    init(client: OryClientProtocol) {
        self.client = client
    }

    /// Follows the client's authentication state for as long as the root view is on screen.
    /// `.task` cancels the loop when the view disappears, which also ends the stream.
    func onTask() async {
        for await authenticationState in client.authenticationState {
            await handle(authenticationState)
        }
    }

    /// Routes on one authentication state.
    ///
    /// `signedOut` always returns to the sign-in journey, wherever the token was cleared: a sign-out,
    /// or a `currentSession()` call that found the session revoked.
    ///
    /// `signedIn` only decides the first screen on launch. While a journey runs, the token is
    /// stored before the journey ends (recovery stores it before the new password is set), so the
    /// journey itself reports when it is done through `didAuthenticate(_:)` or `didStoreSession()`.
    func handle(_ authenticationState: OryAuthenticationState) async {
        let isLaunch = !hasRoutedLaunch
        hasRoutedLaunch = true
        switch authenticationState {
        case .signedOut:
            state = .signedOut
        case .signedIn:
            if isLaunch {
                await evaluateSession()
            }
        }
    }

    /// Called by a journey that stored a token without handing over a session the app shows:
    /// recovery, or a registration that signs in before verification. Evaluates that session,
    /// including any second-factor requirement.
    func didStoreSession() async {
        await evaluateSession()
    }

    /// Called by the auth journey once a sign-in produces a session. The sign-in already told
    /// the client whether the project wants a second factor, so the root routes on the client's
    /// state without asking the server again.
    func didAuthenticate(_ session: OrySession) async {
        guard case let .signedIn(signedIn) = await client.currentAuthenticationState else {
            return
        }
        switch signedIn.pendingStep {
        case .secondFactor:
            state = .needsSecondFactor
        case .secondFactorEnrollment, nil:
            // This example has no enrollment screen; the user adds a second factor in settings.
            await routeWhileSignedIn(resolveSignedIn(session))
        @unknown default:
            await routeWhileSignedIn(resolveSignedIn(session))
        }
    }

    /// Called once the second factor completes, producing an AAL2 session.
    func didCompleteSecondFactor(_ session: OrySession) {
        state = .signedIn(session)
    }

    /// Called when the guided PIN recovery finishes — the user reset the PIN, or chose to defer.
    /// Enter the app directly without re-checking the locked state, so a user who deferred is not
    /// bounced straight back into recovery.
    func didFinishRecovery(_ session: OrySession) {
        state = .signedIn(session)
    }

    /// Re-checks the current session with the server and re-routes on the result. Use it to
    /// reflect changes made elsewhere (e.g. after a device PIN reset) or to confirm the session
    /// is still valid. Unlike the launch check it does not flash the loading state, so the caller
    /// can show an inline spinner and stay on screen. A session that is gone clears the token, and
    /// the authentication state sends the user to sign-in; a network or server failure says
    /// nothing about the session, so the user stays in.
    func refreshSession() async {
        do {
            await routeWhileSignedIn(.signedIn(try await client.currentSession()))
        } catch OryClientError.secondFactorRequired {
            await routeWhileSignedIn(.needsSecondFactor)
        } catch OryClientError.sessionExpired {
            // The client clears the rejected token, which signs out through the authentication
            // state. Route here too, so a token the Keychain failed to delete cannot keep the user in.
            state = .signedOut
        } catch {
            return
        }
    }

    /// Asks the server what the current session is worth. `secondFactorRequired` means the
    /// token is valid but the project wants a second factor — route to step-up, not to
    /// sign-in.
    private func evaluateSession() async {
        state = .loading
        do {
            await routeWhileSignedIn(resolveSignedIn(try await client.currentSession()))
        } catch OryClientError.secondFactorRequired {
            await routeWhileSignedIn(.needsSecondFactor)
        } catch {
            state = .signedOut
        }
    }

    /// Routes into a signed-in screen, or to sign-in when a sign-out cleared the token while the
    /// server answered. Without this check a late answer would re-enter the app after the
    /// authentication state already returned it to sign-in.
    private func routeWhileSignedIn(_ signedInState: State) async {
        guard case .signedIn = await client.currentAuthenticationState else {
            state = .signedOut
            return
        }
        state = signedInState
    }

    /// A valid first-factor session normally enters the app. But when this device's PIN is
    /// locked, route to the guided recovery step first so the user can set a new PIN. The locked
    /// state is read from the authoritative server-side device list, not from any client-side
    /// attempt counter — the login response cannot reveal it (anti-enumeration).
    private func resolveSignedIn(_ session: OrySession) async -> State {
        await currentDevicePINLocked() ? .pinLockedRecovery(session) : .signedIn(session)
    }

    /// Whether this device's key is locked after too many wrong PIN attempts. Best-effort: if the
    /// device list cannot be read (offline, or the project requires a second factor to read
    /// settings), treat the device as not locked and enter the app rather than blocking sign-in.
    private func currentDevicePINLocked() async -> Bool {
        guard let devices = try? await client.enrolledDevices() else { return false }
        return devices.contains { $0.isCurrentDevice && $0.isLocked }
    }

    /// Revokes the session server-side and clears the local token. `logout()` always clears
    /// locally, so a server failure still signs the user out on this device, and the
    /// authentication state returns the app to the sign-in journey. The example ignores the
    /// server error. When the token itself could not be cleared, the authentication state stays
    /// signed in, so the root leaves the signed-in screens on its own.
    func signOut() async {
        do {
            try await client.logout()
        } catch OryClientError.storage {
            state = .signedOut
        } catch {
            return
        }
    }
}

#if DEBUG
extension RootViewModel {
    /// A view-only fixture: `.task` follows the authentication state and routes on the configured
    /// session. A stored token is assumed unless the session is `notAuthenticated`. Set
    /// `lockedCurrentDevice` to route a signed-in session into the PIN recovery step.
    static func preview(
        _ currentSession: Result<OrySession, OryClientError>,
        lockedCurrentDevice: Bool = false
    ) -> RootViewModel {
        var client = PreviewOryClient()
        client.currentSessionResult = currentSession
        if case .failure(.notAuthenticated) = currentSession {
            client.storedAuthenticationState = .signedOut
        }
        if lockedCurrentDevice {
            client.enrolledDevicesList = [PreviewData.lockedCurrentDevice()]
        }
        return RootViewModel(client: client)
    }
}
#endif
