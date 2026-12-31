import Foundation
import Ory
import OryTestDoubles
import Testing
@testable import OryClientExample

/// Typed entries survive the next step, and an expired flow continues on its replacement or
/// starts over with a note why.
@MainActor
struct FlowContinuityTests {

    private static let identifier = OryInputField(name: .identifier, kind: .text)
    private static let password = OryInputField(name: .password, kind: .password)
    private static let email = OryInputField(name: OryFieldName(rawValue: "email"), kind: .email)
    private static let traitsEmail = OryInputField(name: OryFieldName(rawValue: "traits.email"), kind: .email)
    private static let submit = OryInputField(name: .method, kind: .submit, value: "password")

    private static func flow(_ id: String, _ kind: OryFlowKind, _ fields: [OryInputField]) -> OryFlow {
        OryFlow(
            id: id,
            kind: kind,
            nodes: fields.map { OryNode(id: $0.name.rawValue, group: .default, content: .input($0)) },
            actions: [submit]
        )
    }

    // MARK: - Typed entries

    @Test("The next login step keeps the identifier and clears the password")
    func loginKeepsIdentifier() async {
        // Given a login whose submit returns the form again
        let login = Self.flow("login-1", .login, [Self.identifier, Self.password])
        let stub = OryClientStub(createLoginFlowResult: .success(login), submitLoginFlowResult: .success(.pending(login)))
        let viewModel = LoginViewModel(client: stub, onSignedIn: { _ in }, onForgotPassword: {}, onDismiss: {})
        await viewModel.start()
        viewModel.values[Self.identifier] = "user@example.com"
        viewModel.values[Self.password] = "wrong"

        // When the submit returns the next step
        await viewModel.submit(pressing: Self.submit)

        // Then the identifier stays and the password must be typed again
        #expect(viewModel.values[Self.identifier] == "user@example.com")
        #expect(viewModel.values[Self.password] == "")
    }

    @Test("The next registration step keeps the entered traits")
    func registrationKeepsTraits() async {
        let registration = Self.flow("registration-1", .registration, [Self.traitsEmail, Self.password])
        let stub = OryClientStub(
            createRegistrationFlowResult: .success(registration),
            submitRegistrationFlowResult: .success(.pending(registration))
        )
        let viewModel = RegistrationViewModel(
            client: stub, onSignedIn: { _ in }, onVerificationNeeded: { _, _ in }, onAccountCreated: {}, onDismiss: {}
        )
        await viewModel.start()
        viewModel.values[Self.traitsEmail] = "new@example.com"

        await viewModel.submit(pressing: Self.submit)

        #expect(viewModel.values[Self.traitsEmail] == "new@example.com")
    }

    @Test("The next recovery step keeps the address")
    func recoveryKeepsAddress() async {
        let recovery = Self.flow("recovery-1", .recovery, [Self.email])
        let stub = OryClientStub(
            createRecoveryFlowResult: .success(recovery),
            submitRecoveryFlowResult: .success(.pending(recovery))
        )
        let viewModel = RecoveryViewModel(client: stub, onFinished: {})
        await viewModel.start()
        viewModel.values[Self.email] = "user@example.com"

        await viewModel.submit(pressing: Self.submit)

        #expect(viewModel.values[Self.email] == "user@example.com")
    }

    @Test("Recovery shows each step Ory returns, and the way back from the code to the address choice")
    func recoveryFollowsTheReturnedSteps() async throws {
        // Given a recovery whose account has a second address
        let choose = OryInputField(name: .recoverySelectAddress, kind: .submit, value: "token", group: .code)
        let back = OryInputField(name: .screen, kind: .submit, value: "previous", group: .code)
        let resend = OryInputField(name: .recoveryConfirmAddress, kind: .submit, value: "b@example.org", group: .code)
        let code = OryInputField(name: .code, kind: .text, group: .code)
        let choice = OryFlow(id: "recovery-1", kind: .recovery, actions: [choose], state: .recoveryAwaitingAddressChoice)
        let codeStep = OryFlow(
            id: "recovery-1",
            kind: .recovery,
            nodes: [OryNode(id: "code", group: .code, content: .input(code))],
            actions: [Self.submit, resend, back],
            state: .recoveryAwaitingCode
        )
        let address = Self.flow("recovery-1", .recovery, [OryInputField(name: .recoveryAddress, kind: .text)])
        let stub = OryClientStub(createRecoveryFlowResult: .success(address), submitRecoveryFlowResult: .success(.pending(choice)))
        let viewModel = RecoveryViewModel(client: stub, onFinished: {})
        func shownFlow() throws -> OryFlow {
            guard case let .form(flow) = viewModel.state else { throw OryClientError.notAuthenticated }
            return flow
        }
        await viewModel.start()

        // When the address is entered, then the choice is shown
        await viewModel.submit(pressing: Self.submit)
        #expect(try shownFlow().recoveryAddressActions == [choose])

        // When an address is chosen that needs no confirmation, then the code step follows
        await stub.setSubmitRecoveryFlowResult(.success(.pending(codeStep)))
        await viewModel.submit(pressing: choose)
        #expect(try shownFlow().resendCodeAction == resend)

        // When a new code is requested, then the typed one is cleared
        viewModel.values[.code] = "123456"
        await viewModel.submit(pressing: resend)
        #expect(viewModel.values[.code] == "")

        // When the user goes back, then the choice is shown again
        await stub.setSubmitRecoveryFlowResult(.success(.pending(choice)))
        await viewModel.submit(pressing: try #require(try shownFlow().previousStepAction))
        #expect(try shownFlow() == choice)
    }

    @Test("The next verification step keeps the address")
    func verificationKeepsAddress() async {
        let verification = Self.flow("verify-1", .verification, [Self.email])
        let stub = OryClientStub(
            createVerificationFlowResult: .success(verification),
            submitVerificationFlowResult: .success(.pending(verification))
        )
        let viewModel = VerificationViewModel(client: stub, onVerified: {})
        await viewModel.start()
        viewModel.values[Self.email] = "user@example.com"

        await viewModel.submit(pressing: Self.submit)

        #expect(viewModel.values[Self.email] == "user@example.com")
    }

    @Test("A rejected settings change keeps the entered profile")
    func settingsKeepsProfile() async {
        let settings = Self.flow("settings-1", .settings, [Self.traitsEmail])
        let stub = OryClientStub(
            createSettingsFlowResult: .success(settings),
            submitSettingsFlowResult: .success(.pending(settings))
        )
        let viewModel = SettingsViewModel(client: stub)
        await viewModel.start()
        viewModel.values[Self.traitsEmail] = "changed@example.com"

        await viewModel.submit(pressing: Self.submit)

        #expect(viewModel.values[Self.traitsEmail] == "changed@example.com")
    }

    // MARK: - Expired flows

    @Test("An expired login without a replacement starts a new one, says why and keeps the identifier")
    func expiredLoginSaysWhy() async {
        let stub = OryClientStub(
            createLoginFlowResult: .success(Self.flow("login-1", .login, [Self.identifier])),
            submitLoginFlowResult: .failure(.flowExpired(replacementFlowID: nil))
        )
        let viewModel = LoginViewModel(client: stub, onSignedIn: { _ in }, onForgotPassword: {}, onDismiss: {})
        await viewModel.start()
        viewModel.values[Self.identifier] = "user@example.com"

        await viewModel.submit(pressing: Self.submit)

        #expect(await stub.createLoginFlowCallCount == 2)
        #expect(viewModel.submitError != nil)
        #expect(viewModel.values[Self.identifier] == "user@example.com")
    }

    @Test("An expired login whose replacement needs a captcha explains itself instead of showing a form")
    func expiredLoginWithCaptcha() async {
        // Given the project turned on the captcha while the form was open.
        let stub = OryClientStub(
            createLoginFlowResult: .success(Self.flow("login-1", .login, [Self.identifier])),
            getLoginFlowResult: .success(
                OryFlow(id: "login-2", kind: .login, actions: [Self.submit], requiresCaptcha: true)
            ),
            submitLoginFlowResult: .failure(.flowExpired(replacementFlowID: "login-2"))
        )
        let viewModel = LoginViewModel(client: stub, onSignedIn: { _ in }, onForgotPassword: {}, onDismiss: {})
        await viewModel.start()

        // When the user submits the expired form.
        await viewModel.submit(pressing: Self.submit)

        // Then the screen says why, without asking for another flow.
        guard case let .failed(message) = viewModel.state else {
            Issue.record("Expected the failure")
            return
        }
        #expect(message == OryClientError.captchaRequired.localizedDescription)
        #expect(await stub.createLoginFlowCallCount == 1)
    }

    @Test("An expired registration without a replacement starts a new one and says why")
    func expiredRegistrationSaysWhy() async {
        let stub = OryClientStub(
            createRegistrationFlowResult: .success(Self.flow("registration-1", .registration, [Self.traitsEmail])),
            submitRegistrationFlowResult: .failure(.flowExpired(replacementFlowID: nil))
        )
        let viewModel = RegistrationViewModel(
            client: stub, onSignedIn: { _ in }, onVerificationNeeded: { _, _ in }, onAccountCreated: {}, onDismiss: {}
        )
        await viewModel.start()

        await viewModel.submit(pressing: Self.submit)

        guard case .form = viewModel.state else {
            Issue.record("Expected a new registration form")
            return
        }
        #expect(viewModel.submitError != nil)
    }

    @Test("An expired recovery without a replacement starts a new one and says why")
    func expiredRecoverySaysWhy() async {
        let stub = OryClientStub(
            createRecoveryFlowResult: .success(Self.flow("recovery-1", .recovery, [Self.email])),
            submitRecoveryFlowResult: .failure(.flowExpired(replacementFlowID: nil))
        )
        let viewModel = RecoveryViewModel(client: stub, onFinished: {})
        await viewModel.start()

        await viewModel.submit(pressing: Self.submit)

        guard case .form = viewModel.state else {
            Issue.record("Expected a new recovery form")
            return
        }
        #expect(viewModel.submitError != nil)
    }

    @Test("An expired verification flow from another screen starts a new one and says why")
    func expiredVerificationHandOff() async {
        // Given the verification flow that registration handed over expired
        let stub = OryClientStub(
            createVerificationFlowResult: .success(Self.flow("verify-new", .verification, [Self.email])),
            getVerificationFlowResult: .failure(.flowExpired(replacementFlowID: nil))
        )
        let viewModel = VerificationViewModel(client: stub, existingFlowID: "verify-1", onVerified: {})

        // When it is loaded
        await viewModel.start()

        // Then a new verification starts, with a note why
        guard case let .form(flow) = viewModel.state else {
            Issue.record("Expected a new verification form")
            return
        }
        #expect(flow.id == "verify-new")
        #expect(viewModel.submitError != nil)
    }

    @Test("An expired verification flow that continues behind a captcha is not shown")
    func expiredVerificationWithCaptcha() async {
        // Given the handed over flow expired and the project now protects verification with a captcha.
        let stub = OryClientStub(
            createVerificationFlowResult: .success(
                OryFlow(id: "verify-new", kind: .verification, actions: [Self.submit], requiresCaptcha: true)
            ),
            getVerificationFlowResult: .failure(.flowExpired(replacementFlowID: nil))
        )
        let viewModel = VerificationViewModel(client: stub, existingFlowID: "verify-1", onVerified: {})

        // When it is loaded.
        await viewModel.start()

        // Then the screen says why, instead of showing a form that cannot be submitted.
        guard case let .failed(message) = viewModel.state else {
            Issue.record("Expected the failure")
            return
        }
        #expect(message == OryClientError.captchaRequired.localizedDescription)
    }

    @Test("An expired verification submit continues on the replacement")
    func expiredVerificationReplacement() async {
        let stub = OryClientStub(
            createVerificationFlowResult: .success(Self.flow("verify-1", .verification, [Self.email])),
            getVerificationFlowResult: .success(Self.flow("verify-2", .verification, [Self.email])),
            submitVerificationFlowResult: .failure(.flowExpired(replacementFlowID: "verify-2"))
        )
        let viewModel = VerificationViewModel(client: stub, onVerified: {})
        await viewModel.start()

        await viewModel.submit(pressing: Self.submit)

        guard case let .form(flow) = viewModel.state else {
            Issue.record("Expected the replacement form")
            return
        }
        #expect(flow.id == "verify-2")
        #expect(await stub.getVerificationFlowCallCount == 1)
    }

    @Test("An expired settings submit continues on the replacement")
    func expiredSettingsReplacement() async {
        let stub = OryClientStub(
            createSettingsFlowResult: .success(Self.flow("settings-1", .settings, [Self.traitsEmail])),
            getSettingsFlowResult: .success(Self.flow("settings-2", .settings, [Self.traitsEmail])),
            submitSettingsFlowResult: .failure(.flowExpired(replacementFlowID: "settings-2"))
        )
        let viewModel = SettingsViewModel(client: stub)
        await viewModel.start()

        await viewModel.submit(pressing: Self.submit)

        guard case let .form(flow) = viewModel.state else {
            Issue.record("Expected the replacement form")
            return
        }
        #expect(flow.id == "settings-2")
        #expect(viewModel.submitError == nil)
        #expect(await stub.requestedSettingsFlowID == "settings-2")
    }

    @Test("An expired settings flow that cannot continue shows why in place of the form")
    func expiredSettingsFailure() async {
        let stub = OryClientStub(
            createSettingsFlowResult: .failure(.rateLimited(retryAfter: 30)),
            getSettingsFlowResult: .failure(.flowExpired(replacementFlowID: nil))
        )
        let viewModel = SettingsViewModel(client: stub, existingFlowID: "recovery-settings-1")

        await viewModel.start()

        guard case let .failed(message) = viewModel.state else {
            Issue.record("Expected the failure")
            return
        }
        #expect(message == OryClientError.rateLimited(retryAfter: 30).localizedDescription)
    }

    @Test("An expired settings flow that needs the second factor continues after it")
    func expiredSettingsSecondFactor() async {
        // Given recovery handed over an expired flow and a new one needs the second factor.
        let stub = OryClientStub(
            createSettingsFlowResult: .failure(.secondFactorRequired),
            getSettingsFlowResult: .failure(.flowExpired(replacementFlowID: nil))
        )
        let viewModel = SettingsViewModel(client: stub, existingFlowID: "recovery-settings-1")
        await viewModel.start()
        #expect(viewModel.confirmation != nil)

        // When the second factor is completed.
        await stub.setCreateSettingsFlowResult(.success(Self.flow("settings-new", .settings, [Self.password])))
        await viewModel.confirmed(attempt: viewModel.confirmationAttempt)

        // Then the new settings flow is shown.
        guard case let .form(flow) = viewModel.state else {
            Issue.record("Expected a new settings form")
            return
        }
        #expect(flow.id == "settings-new")
    }

    @Test("An expired settings flow from recovery starts a new one and says why")
    func expiredRecoverySettings() async {
        let stub = OryClientStub(
            createSettingsFlowResult: .success(Self.flow("settings-new", .settings, [Self.password])),
            getSettingsFlowResult: .failure(.flowExpired(replacementFlowID: nil))
        )
        let viewModel = SettingsViewModel(client: stub, existingFlowID: "recovery-settings-1")

        await viewModel.start()

        guard case let .form(flow) = viewModel.state else {
            Issue.record("Expected a new settings form")
            return
        }
        #expect(flow.id == "settings-new")
        #expect(viewModel.submitError != nil)
    }
}
