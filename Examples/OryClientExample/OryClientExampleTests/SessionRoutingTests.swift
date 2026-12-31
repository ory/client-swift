import Foundation
import Ory
import OryTestDoubles
import Testing
@testable import OryClientExample

/// Where the root sends the user for the session's strength, and how settings retries a change
/// once the user confirmed it is them.
@MainActor
struct SessionRoutingTests {

    private static func session(_ aal: OryAuthenticatorAssuranceLevel) -> OrySession {
        OrySession(
            id: "session-1",
            isActive: true,
            expiresAt: nil,
            authenticatedAt: nil,
            authenticatorAssuranceLevel: aal,
            identity: nil
        )
    }

    @Test("Launch asks for the second factor when the stored session needs one")
    func launchNeedsSecondFactor() async {
        let stub = OryClientStub(authenticationState: .signedIn(OrySignedInState()), currentSessionResult: .failure(.secondFactorRequired))
        let viewModel = RootViewModel(client: stub)

        await viewModel.handle(.signedIn(OrySignedInState()))

        guard case .needsSecondFactor = viewModel.state else {
            Issue.record("Expected the second-factor step")
            return
        }
    }

    @Test("Signing in asks for the second factor when the project requires it")
    func signInNeedsSecondFactor() async {
        // Given a first-factor sign-in that told the client a second factor is pending
        let stub = OryClientStub(authenticationState: .signedIn(OrySignedInState(pendingStep: .secondFactor)))
        let viewModel = RootViewModel(client: stub)

        // When the login reports its session
        await viewModel.didAuthenticate(Self.session(.aal1))

        // Then the root asks for the second factor without asking the server again
        guard case .needsSecondFactor = viewModel.state else {
            Issue.record("Expected the second-factor step")
            return
        }
        #expect(await stub.currentSessionCallCount == 0)
    }

    @Test("Signing in without a pending step enters the app with the login's session")
    func signInEntersApp() async {
        let stub = OryClientStub(authenticationState: .signedIn(OrySignedInState()))
        let viewModel = RootViewModel(client: stub)

        await viewModel.didAuthenticate(Self.session(.aal1))

        guard case .signedIn = viewModel.state else {
            Issue.record("Expected the app with the login's session")
            return
        }
        #expect(await stub.currentSessionCallCount == 0)
    }

    @Test("Signing in routes a locked PIN to the guided recovery")
    func signInWithLockedPINGoesToRecovery() async {
        // Given a password sign-in on a device whose PIN key is locked
        let locked = OryEnrolledDevice(
            clientKeyID: "key-1",
            name: "iPhone",
            enrolledAt: Date(),
            platform: .iOS,
            userVerification: .pin,
            isLocked: true,
            isCurrentDevice: true
        )
        let stub = OryClientStub(
            authenticationState: .signedIn(OrySignedInState()),
            enrolledDevicesResult: .success([locked])
        )
        let viewModel = RootViewModel(client: stub)

        // When the login reports its session
        await viewModel.didAuthenticate(Self.session(.aal1))

        // Then the root offers a new PIN first
        guard case .pinLockedRecovery = viewModel.state else {
            Issue.record("Expected the PIN recovery step")
            return
        }
    }

    @Test("Refreshing after settings shows the upgraded session")
    func refreshShowsUpgradedSession() async {
        // Given a signed-in user who linked TOTP in settings
        let stub = OryClientStub(authenticationState: .signedIn(OrySignedInState()), currentSessionResult: .success(Self.session(.aal1)))
        let viewModel = RootViewModel(client: stub)
        await viewModel.handle(.signedIn(OrySignedInState()))
        await stub.setCurrentSessionResult(.success(Self.session(.aal2)))

        // When settings closes and the session is read again
        await viewModel.refreshSession()

        // Then the app shows the AAL2 session
        guard case let .signedIn(session) = viewModel.state else {
            Issue.record("Expected the signed-in state")
            return
        }
        #expect(session.authenticatorAssuranceLevel == .aal2)
    }

    @Test("Refreshing keeps the user in the app when the session cannot be read")
    func refreshKeepsSessionOnNetworkError() async {
        // Given a signed-in user
        let stub = OryClientStub(authenticationState: .signedIn(OrySignedInState()), currentSessionResult: .success(Self.session(.aal1)))
        let viewModel = RootViewModel(client: stub)
        await viewModel.handle(.signedIn(OrySignedInState()))

        // When settings closes while Ory cannot be reached
        await stub.setCurrentSessionResult(.failure(.network(underlying: URLError(.notConnectedToInternet))))
        await viewModel.refreshSession()

        // Then the user stays signed in
        guard case .signedIn = viewModel.state else {
            Issue.record("Expected the signed-in state")
            return
        }
    }

    @Test("Refreshing a rejected session signs out, even when its token could not be cleared")
    func refreshSignsOutWithoutSession() async {
        // Given a signed-in user, and a stub that keeps the authentication state as set
        let stub = OryClientStub(authenticationState: .signedIn(OrySignedInState()), currentSessionResult: .success(Self.session(.aal1)))
        let viewModel = RootViewModel(client: stub)
        await viewModel.handle(.signedIn(OrySignedInState()))

        // When the server rejects the session
        await stub.setCurrentSessionResult(.failure(.sessionExpired))
        await viewModel.refreshSession()

        // Then the root returns to sign-in without waiting for the state
        guard case .signedOut = viewModel.state else {
            Issue.record("Expected the signed-out state")
            return
        }
    }

    @Test("A launch check that answers after a sign-out stays at sign-in")
    func launchAnswerAfterSignOutStaysSignedOut() async {
        // Given a stored session whose check answers after the token was cleared
        let stub = OryClientStub(authenticationState: .signedOut, currentSessionResult: .success(Self.session(.aal1)))
        let viewModel = RootViewModel(client: stub)

        // When the launch routes on the stored session
        await viewModel.handle(.signedIn(OrySignedInState()))

        // Then the late answer does not enter the app
        guard case .signedOut = viewModel.state else {
            Issue.record("Expected the signed-out state")
            return
        }
    }

    @Test("A refresh that answers after a sign-out does not re-enter the app")
    func refreshAnswerAfterSignOutStaysSignedOut() async {
        for answer: Result<OrySession, OryClientError> in [.success(Self.session(.aal2)), .failure(.secondFactorRequired)] {
            // Given a signed-in app
            let stub = OryClientStub(authenticationState: .signedIn(OrySignedInState()), currentSessionResult: .success(Self.session(.aal1)))
            let viewModel = RootViewModel(client: stub)
            await viewModel.handle(.signedIn(OrySignedInState()))

            // When the token is cleared before the refresh answer is routed
            await stub.setAuthenticationState(.signedOut)
            await stub.setCurrentSessionResult(answer)
            await viewModel.refreshSession()

            // Then the app stays at sign-in
            guard case .signedOut = viewModel.state else {
                Issue.record("Expected the signed-out state after \(answer)")
                continue
            }
        }
    }

    @Test("Signing out leaves the app when the token could not be cleared")
    func signOutWithStorageFailureLeavesApp() async {
        // Given a signed-in user whose token storage fails
        let stub = OryClientStub(
            authenticationState: .signedIn(OrySignedInState()),
            currentSessionResult: .success(Self.session(.aal1)),
            logoutResult: .failure(.storage(underlying: URLError(.cannotWriteToFile)))
        )
        let viewModel = RootViewModel(client: stub)
        await viewModel.handle(.signedIn(OrySignedInState()))

        // When the user signs out
        await viewModel.signOut()

        // Then the root returns to sign-in although the client still reports signed in
        guard case .signedOut = viewModel.state else {
            Issue.record("Expected the signed-out state")
            return
        }
    }

    @Test("Signing out leaves routing to the authentication state when only the revoke fails")
    func signOutWithServerFailureWaitsForState() async {
        // Given a signed-in user, and a stub that keeps the authentication state as set
        let stub = OryClientStub(
            authenticationState: .signedIn(OrySignedInState()),
            currentSessionResult: .success(Self.session(.aal1)),
            logoutResult: .failure(.network(underlying: URLError(.notConnectedToInternet)))
        )
        let viewModel = RootViewModel(client: stub)
        await viewModel.handle(.signedIn(OrySignedInState()))

        // When the revoke fails after the token was cleared
        await viewModel.signOut()

        // Then the root does not route on its own; the cleared token signs out through the state
        guard case .signedIn = viewModel.state else {
            Issue.record("Expected the signed-in state until the authentication state changes")
            return
        }
        #expect(await stub.logoutCallCount == 1)
    }

    @Test("A change that needs re-authentication is retried after it")
    func changeRetriedAfterReauthentication() async {
        // Given a password change on a session too old for it
        let action = OryInputField(name: .method, kind: .submit, value: "password")
        let saved = OrySettingsResult(
            identity: OryIdentity(id: "identity-1", schemaID: "default"),
            changedMethod: .password
        )
        let stub = OryClientStub(
            createSettingsFlowResult: .success(OryFlow(id: "settings-1", kind: .settings, actions: [action])),
            submitSettingsFlowResult: .failure(.reauthenticationRequired)
        )
        let viewModel = SettingsViewModel(client: stub)
        await viewModel.start()
        await viewModel.submit(pressing: action)
        guard let confirmation = viewModel.confirmation else {
            Issue.record("Expected the re-authentication login")
            return
        }
        await confirmation.start()
        #expect(await stub.requestedLoginFlowOptions?.refresh == true)

        // When the user confirmed it is them
        await stub.setSubmitSettingsFlowResult(.success(.success(saved)))
        await viewModel.confirmed(attempt: viewModel.confirmationAttempt)

        // Then the same change was submitted again and saved
        #expect(await stub.submitSettingsFlowCallCount == 2)
        guard case .saved = viewModel.state else {
            Issue.record("Expected the saved state")
            return
        }
    }
}
