import Foundation
import Ory
import OryTestDoubles
import Testing
@testable import OryClientExample

/// Routing tests for the example's view models. They drive each view model with
/// `OryClientStub` — the same test double an integrator would use — and assert which
/// navigation callback fires. This doubles as documentation of the intended behavior.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct OryClientExampleTests {

    // MARK: - Login

    @Test("Login reports the session on success")
    func loginSuccessReportsSession() async {
        var signedIn: OrySession?
        let stub = OryClientStub(
            createLoginFlowResult: .success(Fixtures.flow(.login)),
            submitLoginFlowResult: .success(.success(OryLoginResult(session: Fixtures.session())))
        )
        let viewModel = LoginViewModel(client: stub, onSignedIn: { signedIn = $0 }, onForgotPassword: {}, onDismiss: {})

        await viewModel.start()
        await viewModel.submit(pressing: Fixtures.submitAction)

        #expect(signedIn?.id == "session-1")
    }

    @Test("Login opens verification when the project requires a verified address")
    func loginOpensVerification() async {
        var opened: OryVerificationHandle?
        let handle = OryVerificationHandle(flowID: "verification-1", address: "alice@example.com")
        let stub = OryClientStub(
            createLoginFlowResult: .success(Fixtures.flow(.login)),
            submitLoginFlowResult: .failure(.addressVerificationRequired(handle))
        )
        let viewModel = LoginViewModel(
            client: stub,
            onSignedIn: { _ in },
            onVerificationNeeded: { opened = $0 },
            onForgotPassword: {},
            onDismiss: {}
        )

        await viewModel.start()
        await viewModel.submit(pressing: Fixtures.submitAction)

        #expect(opened == handle)
        #expect(viewModel.submitError == nil)
    }

    @Test("Login surfaces an error message on failure")
    func loginFailureShowsError() async {
        let stub = OryClientStub(
            createLoginFlowResult: .success(Fixtures.flow(.login)),
            submitLoginFlowResult: .failure(.server(status: 400, id: nil, messages: [Fixtures.errorMessage]))
        )
        let viewModel = LoginViewModel(client: stub, onSignedIn: { _ in }, onForgotPassword: {}, onDismiss: {})

        await viewModel.start()
        await viewModel.submit(pressing: Fixtures.submitAction)

        #expect(viewModel.submitError != nil)
    }

    @Test("Login points at password recovery after wrong credentials")
    func loginWrongCredentialsEmphasizesRecovery() async {
        let rejected = OryFlow(id: "flow-1", kind: .login, messages: [Fixtures.errorMessage], actions: [Fixtures.submitAction])
        let stub = OryClientStub(
            createLoginFlowResult: .success(Fixtures.flow(.login)),
            submitLoginFlowResult: .success(.pending(rejected))
        )
        let viewModel = LoginViewModel(client: stub, onSignedIn: { _ in }, onForgotPassword: {}, onDismiss: {})

        await viewModel.start()
        #expect(viewModel.emphasizesForgotPassword == false)
        await viewModel.submit(pressing: Fixtures.submitAction)

        #expect(viewModel.emphasizesForgotPassword)
        #expect(viewModel.submitError == nil)
    }

    @Test("Login explains a captcha-protected project instead of showing a form that cannot be submitted")
    func loginCaptchaProtectedFails() async {
        let stub = OryClientStub(
            createLoginFlowResult: .success(OryFlow(id: "flow-1", kind: .login, actions: [Fixtures.submitAction], requiresCaptcha: true))
        )
        let viewModel = LoginViewModel(client: stub, onSignedIn: { _ in }, onForgotPassword: {}, onDismiss: {})

        await viewModel.start()

        #expect(viewModel.state.failureMessage == OryClientError.captchaRequired.localizedDescription)
    }

    @Test("Login hides password recovery when the project turns recovery off")
    func loginHidesRecoveryWhenDisabled() async {
        let stub = OryClientStub(
            elementsConfigurationResult: .success(OryElementsConfiguration(name: "Acme", recoveryEnabled: false)),
            createLoginFlowResult: .success(Fixtures.flow(.login))
        )
        let viewModel = LoginViewModel(client: stub, onSignedIn: { _ in }, onForgotPassword: {}, onDismiss: {})

        await viewModel.start()

        #expect(viewModel.showsForgotPassword == false)
    }

    @Test("Login keeps password recovery when the configuration cannot be loaded")
    func loginKeepsRecoveryWithoutConfiguration() async {
        let stub = OryClientStub(
            elementsConfigurationResult: .failure(.server(status: 404, id: nil, messages: [])),
            createLoginFlowResult: .success(Fixtures.flow(.login))
        )
        let viewModel = LoginViewModel(client: stub, onSignedIn: { _ in }, onForgotPassword: {}, onDismiss: {})

        await viewModel.start()

        #expect(viewModel.showsForgotPassword)
    }

    @Test("An expired login continues with the replacement flow")
    func loginExpiredContinuesWithReplacement() async {
        let stub = OryClientStub(
            createLoginFlowResult: .success(Fixtures.flow(.login)),
            getLoginFlowResult: .success(OryFlow(id: "replacement", kind: .login, actions: [Fixtures.submitAction])),
            submitLoginFlowResult: Fixtures.expired
        )
        let viewModel = LoginViewModel(client: stub, onSignedIn: { _ in }, onForgotPassword: {}, onDismiss: {})
        await viewModel.start()

        await viewModel.submit(pressing: Fixtures.submitAction)

        #expect(await stub.requestedLoginFlowID == "replacement")
        #expect(viewModel.state.flowID == "replacement")
        #expect(await stub.createLoginFlowCallCount == 1)
    }

    @Test("An expired re-authentication starts over, because the replacement is not a refresh")
    func loginExpiredRefreshStartsOver() async {
        let options = OryLoginFlowOptions(refresh: true, aal: .aal2)
        let stub = OryClientStub(
            createLoginFlowResult: .success(
                OryFlow(id: "flow-1", kind: .login, actions: [Fixtures.submitAction], requestedAAL: .aal2, isRefresh: true)
            ),
            getLoginFlowResult: .success(
                OryFlow(id: "replacement", kind: .login, actions: [Fixtures.submitAction], requestedAAL: .aal2)
            ),
            submitLoginFlowResult: Fixtures.expired
        )
        let viewModel = LoginViewModel(client: stub, options: options, onSignedIn: { _ in }, onForgotPassword: {}, onDismiss: {})
        await viewModel.start()

        await viewModel.submit(pressing: Fixtures.submitAction)

        #expect(await stub.createLoginFlowCallCount == 2)
        #expect(await stub.requestedLoginFlowOptions == options)
        #expect(viewModel.state.flowID == "flow-1")
    }

    @Test("An expired login starts over when its replacement expired as well")
    func loginExpiredReplacementStartsOver() async {
        let stub = OryClientStub(
            createLoginFlowResult: .success(Fixtures.flow(.login)),
            getLoginFlowResult: .failure(.flowExpired(replacementFlowID: nil)),
            submitLoginFlowResult: Fixtures.expired
        )
        let viewModel = LoginViewModel(client: stub, onSignedIn: { _ in }, onForgotPassword: {}, onDismiss: {})
        await viewModel.start()

        await viewModel.submit(pressing: Fixtures.submitAction)

        #expect(await stub.createLoginFlowCallCount == 2)
        #expect(viewModel.state.flowID == "flow-1")
    }

    @Test("An expired login that cannot continue shows why and stays on the form")
    func loginExpiredFailureStaysOnForm() async {
        let stub = OryClientStub(
            createLoginFlowResult: .success(Fixtures.flow(.login)),
            getLoginFlowResult: .failure(.rateLimited(retryAfter: 30)),
            submitLoginFlowResult: Fixtures.expired
        )
        let viewModel = LoginViewModel(client: stub, onSignedIn: { _ in }, onForgotPassword: {}, onDismiss: {})
        await viewModel.start()

        await viewModel.submit(pressing: Fixtures.submitAction)

        #expect(viewModel.submitError == OryClientError.rateLimited(retryAfter: 30).localizedDescription)
        #expect(viewModel.state.flowID == "flow-1")
        #expect(await stub.createLoginFlowCallCount == 1)
    }

    // MARK: - Registration

    @Test("Registration with a session signs the user in")
    func registrationSessionSignsIn() async {
        var signedIn: OrySession?
        let stub = registrationStub(
            outcome: OryRegistrationResult(
                identity: Fixtures.identity,
                session: OryAuthenticatedSession(session: Fixtures.session()),
                verification: nil
            )
        )
        let viewModel = makeRegistrationViewModel(client: stub, onSignedIn: { signedIn = $0 })

        await viewModel.start()
        await viewModel.submit(pressing: Fixtures.submitAction)

        #expect(signedIn != nil)
    }

    @Test("Registration hands off to verification when required")
    func registrationRequiresVerification() async {
        var handle: OryVerificationHandle?
        var signedIn: Bool?
        let stub = registrationStub(
            outcome: OryRegistrationResult(
                identity: Fixtures.identity,
                session: nil,
                verification: OryVerificationHandle(flowID: "verify-1", address: "user@example.com")
            )
        )
        let viewModel = makeRegistrationViewModel(client: stub, onVerificationNeeded: { handle = $0; signedIn = $1 })

        await viewModel.start()
        await viewModel.submit(pressing: Fixtures.submitAction)

        #expect(handle?.flowID == "verify-1")
        #expect(signedIn == false)
    }

    @Test("Registration that signs in and asks for verification verifies first")
    func registrationSessionAndVerificationVerifiesFirst() async {
        // Given a project that signs in after registration and verifies addresses
        var session: OrySession?
        var handle: OryVerificationHandle?
        var signedIn: Bool?
        let stub = registrationStub(
            outcome: OryRegistrationResult(
                identity: Fixtures.identity,
                session: OryAuthenticatedSession(session: Fixtures.session()),
                verification: OryVerificationHandle(flowID: "verify-1", address: "user@example.com")
            )
        )
        let viewModel = makeRegistrationViewModel(
            client: stub,
            onSignedIn: { session = $0 },
            onVerificationNeeded: { handle = $0; signedIn = $1 }
        )

        // When the registration is submitted
        await viewModel.start()
        await viewModel.submit(pressing: Fixtures.submitAction)

        // Then verification opens first, for a user who is already signed in
        #expect(handle?.flowID == "verify-1")
        #expect(signedIn == true)
        #expect(session == nil)
    }

    @Test("Registration reports account-created when there is no session or verification")
    func registrationAccountCreated() async {
        var accountCreated = false
        let stub = registrationStub(
            outcome: OryRegistrationResult(identity: Fixtures.identity, session: nil, verification: nil)
        )
        let viewModel = makeRegistrationViewModel(client: stub, onAccountCreated: { accountCreated = true })

        await viewModel.start()
        await viewModel.submit(pressing: Fixtures.submitAction)

        #expect(accountCreated)
    }

    @Test("Registration re-renders on a pending flow without navigating")
    func registrationPendingReRenders() async {
        var navigated = false
        let stub = OryClientStub(
            createRegistrationFlowResult: .success(Fixtures.flow(.registration)),
            submitRegistrationFlowResult: .success(.pending(Fixtures.flow(.registration)))
        )
        let viewModel = RegistrationViewModel(
            client: stub,
            onSignedIn: { _ in navigated = true },
            onVerificationNeeded: { _, _ in navigated = true },
            onAccountCreated: { navigated = true },
            onDismiss: {}
        )

        await viewModel.start()
        await viewModel.submit(pressing: Fixtures.submitAction)

        #expect(!navigated)
        #expect(viewModel.state.isForm)
    }

    // MARK: - Verification

    @Test("Verification moves to verified, then continues on finish")
    func verificationSuccessContinues() async {
        var continued = false
        let stub = OryClientStub(
            getVerificationFlowResult: .success(Fixtures.flow(.verification)),
            submitVerificationFlowResult: .success(.success(OryVerificationResult()))
        )
        let viewModel = VerificationViewModel(client: stub, existingFlowID: "verify-1", onVerified: { continued = true })

        await viewModel.start()
        await viewModel.submit(pressing: Fixtures.submitAction)
        #expect(viewModel.state.isVerified)

        viewModel.finish()
        #expect(continued)
    }

    // MARK: - Root

    @Test("Root starts signed in when a session is stored")
    func rootStartsSignedIn() async {
        let stub = OryClientStub(authenticationState: .signedIn(OrySignedInState()), currentSessionResult: .success(Fixtures.session()))
        let viewModel = RootViewModel(client: stub)

        await viewModel.handle(.signedIn(OrySignedInState()))

        #expect(viewModel.state.isSignedIn)
    }

    @Test("Root starts signed out when no token is stored")
    func rootStartsSignedOut() async {
        let stub = OryClientStub()
        let viewModel = RootViewModel(client: stub)

        await viewModel.handle(.signedOut)

        #expect(viewModel.state.isSignedOut)
        #expect(await stub.currentSessionCallCount == 0)
    }

    @Test("Root follows the authentication state back to sign-in")
    func rootFollowsAuthenticationState() async throws {
        // Given a signed-in user
        let stub = OryClientStub(authenticationState: .signedIn(OrySignedInState()), currentSessionResult: .success(Fixtures.session()))
        let viewModel = RootViewModel(client: stub)
        let observing = Task { await viewModel.onTask() }
        defer { observing.cancel() }
        try await waitUntil { viewModel.state.isSignedIn }

        // When the client clears the token, from any screen
        await stub.setAuthenticationState(.signedOut)

        // Then the root returns to the sign-in journey
        try await waitUntil { viewModel.state.isSignedOut }
    }

    @Test("A token stored during a journey keeps the journey on screen")
    func tokenStoredDuringJourneyKeepsJourney() async {
        // Given a user in the sign-in journey
        let stub = OryClientStub(currentSessionResult: .success(Fixtures.session()))
        let viewModel = RootViewModel(client: stub)
        await viewModel.handle(.signedOut)

        // When recovery stores a token before the new password is set
        await viewModel.handle(.signedIn(OrySignedInState()))

        // Then the journey stays until it reports that it is done
        #expect(viewModel.state.isSignedOut)
        #expect(await stub.currentSessionCallCount == 0)
    }

    @Test("Sign out logs out through the client")
    func signOutLogsOut() async {
        let stub = OryClientStub()
        let viewModel = RootViewModel(client: stub)

        await viewModel.signOut()

        #expect(await stub.logoutCallCount == 1)
    }

    // MARK: - Helpers

    private func registrationStub(outcome: OryRegistrationResult) -> OryClientStub {
        OryClientStub(
            createRegistrationFlowResult: .success(Fixtures.flow(.registration)),
            submitRegistrationFlowResult: .success(.success(outcome))
        )
    }

    private func makeRegistrationViewModel(
        client: OryClientProtocol,
        onSignedIn: @escaping (OrySession) -> Void = { _ in },
        onVerificationNeeded: @escaping (OryVerificationHandle, Bool) -> Void = { _, _ in },
        onAccountCreated: @escaping () -> Void = {}
    ) -> RegistrationViewModel {
        RegistrationViewModel(
            client: client,
            onSignedIn: onSignedIn,
            onVerificationNeeded: onVerificationNeeded,
            onAccountCreated: onAccountCreated,
            onDismiss: {}
        )
    }
}

// MARK: - Fixtures

private enum Fixtures {

    static let submitAction = OryInputField(name: .method, kind: .submit, value: "password")

    static let identity = OryIdentity(id: "identity-1", schemaID: "default")

    static let errorMessage = OryUIMessage(id: .invalidCredentials, text: "The credentials are invalid.", kind: .error)

    static let expired: Result<OryFlowResult<OryLoginResult>, OryClientError> =
        .failure(.flowExpired(replacementFlowID: "replacement"))

    static func session(id: String = "session-1") -> OrySession {
        OrySession(
            id: id,
            isActive: true,
            expiresAt: nil,
            authenticatedAt: nil,
            authenticatorAssuranceLevel: .aal1,
            identity: nil
        )
    }

    static func flow(_ kind: OryFlowKind) -> OryFlow {
        OryFlow(id: "flow-1", kind: kind, actions: [submitAction])
    }
}

// MARK: - State matchers

private extension LoginViewModel.State {
    var isForm: Bool { if case .form = self { true } else { false } }
    var failureMessage: String? { if case let .failed(message) = self { message } else { nil } }
    var flowID: String? { if case let .form(flow) = self { flow.id } else { nil } }
}

private extension RegistrationViewModel.State {
    var isForm: Bool { if case .form = self { true } else { false } }
}

private extension VerificationViewModel.State {
    var isVerified: Bool { if case .verified = self { true } else { false } }
}

/// Waits until the main actor observes `condition`. The suite's time limit cancels a wait that
/// never succeeds, and the wait then throws.
@MainActor
func waitUntil(_ condition: () -> Bool) async throws {
    while !condition() {
        try Task.checkCancellation()
        await Task.yield()
    }
}

private extension RootViewModel.State {
    var isSignedIn: Bool { if case .signedIn = self { true } else { false } }
    var isSignedOut: Bool { if case .signedOut = self { true } else { false } }
}
