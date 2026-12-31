import Ory
import OryTestDoubles
import Testing
@testable import OryClientExample

@MainActor
struct RecoverySettingsTests {

    private static let recoveryAction = OryInputField(name: .method, kind: .submit, value: "code")
    private static let passwordAction = OryInputField(name: .method, kind: .submit, value: "password")
    private static let profileAction = OryInputField(name: .method, kind: .submit, value: "profile")
    private static let settingsFlow = OryFlow(
        id: "recovery-settings-1", kind: .settings, actions: [passwordAction, profileAction]
    )
    private static let identity = OryIdentity(id: "identity-1", schemaID: "default")
    private static let savedPassword = OrySettingsResult(identity: identity, changedMethod: .password)

    @Test("Recovery cannot finish before the required password change")
    func recoveryWaitsForPasswordChange() async {
        // Given recovery will return an existing settings flow
        var finished = false
        let client = OryClientStub(
            createRecoveryFlowResult: .success(OryFlow(id: "recovery-1", kind: .recovery)),
            submitRecoveryFlowResult: .success(.success(OryRecoveryResult(
                settings: OrySettingsHandle(flowID: "recovery-settings-1")
            )))
        )
        let viewModel = RecoveryViewModel(client: client, onFinished: { finished = true })

        // When the email challenge succeeds and completion is attempted
        await viewModel.start()
        await viewModel.submit(pressing: OryInputField(name: .method, kind: .submit, value: "code"))
        viewModel.finish()

        // Then recovery still needs the password step
        #expect(!finished)
    }

    @Test("Recovery loads its exact settings flow and finishes after a password save")
    func recoveryCompletesAfterPasswordSave() async throws {
        // Given a recovered account with an existing settings flow
        var finished = false
        let client = makeClient()
        let recovery = RecoveryViewModel(client: client, onFinished: { finished = true })
        await recovery.start()
        await recovery.submit(pressing: Self.recoveryAction)
        guard case let .settings(settings) = recovery.state else {
            Issue.record("Expected the recovery settings screen")
            return
        }

        // When the exact flow is loaded and a password is successfully saved
        await settings.start()
        #expect(await client.requestedSettingsFlowID == "recovery-settings-1")
        #expect(await client.createSettingsFlowCallCount == 0)
        settings.values[.password] = "A-new-password-123!"
        await settings.submit(pressing: Self.passwordAction)

        // Then the success screen waits for Continue before leaving recovery
        guard case .recovered = recovery.state else {
            Issue.record("Expected completed recovery after the password save")
            return
        }
        #expect(!finished)
        recovery.finish()
        #expect(finished)
    }

    @Test("Saving a profile does not finish password recovery", arguments: [false, true])
    func profileSaveDoesNotCompleteRecovery(requiresVerification: Bool) async {
        // Given a profile save, optionally followed by address verification
        var finished = false
        let client = makeClient()
        await client.setSubmitSettingsFlowResult(.success(.success(OrySettingsResult(
            identity: Self.identity,
            changedMethod: .profile,
            verification: requiresVerification
                ? OryVerificationHandle(flowID: "verification-1", address: "new@example.com")
                : nil
        ))))
        if requiresVerification {
            await client.setGetVerificationFlowResult(.success(OryFlow(id: "verification-1", kind: .verification)))
            await client.setSubmitVerificationFlowResult(.success(.success(OryVerificationResult())))
        }
        let recovery = RecoveryViewModel(client: client, onFinished: { finished = true })
        await recovery.start()
        await recovery.submit(pressing: Self.recoveryAction)
        guard case let .settings(settings) = recovery.state else {
            Issue.record("Expected recovery settings")
            return
        }

        // When the profile change is saved, including its verification when required
        await settings.start()
        await settings.submit(pressing: Self.profileAction)
        if requiresVerification {
            guard case let .verification(verification) = settings.state else {
                Issue.record("Expected address verification")
                return
            }
            await verification.start()
            await verification.submit(pressing: Self.recoveryAction)
            verification.finish()
        }
        recovery.finish()

        // Then recovery still requires a password change
        #expect(!finished)
        guard case .settings = recovery.state else {
            Issue.record("A profile save must not complete password recovery")
            return
        }
    }

    @Test("Rejected password changes keep recovery open", arguments: [false, true])
    func rejectedPasswordKeepsRecoveryOpen(reauthenticationRequired: Bool) async {
        // Given a password submission the backend rejects
        var finished = false
        let client = makeClient()
        await client.setSubmitSettingsFlowResult(reauthenticationRequired
            ? .failure(.reauthenticationRequired)
            : .success(.pending(Self.settingsFlow)))
        let recovery = RecoveryViewModel(client: client, onFinished: { finished = true })
        await recovery.start()
        await recovery.submit(pressing: Self.recoveryAction)
        guard case let .settings(settings) = recovery.state else {
            Issue.record("Expected recovery settings")
            return
        }

        // When the rejected password is submitted
        await settings.start()
        await settings.submit(pressing: Self.passwordAction)
        recovery.finish()

        // Then the form remains available and recovery cannot finish
        #expect(!finished)
        guard case .form = settings.state else {
            Issue.record("Expected the form to remain available after rejection")
            return
        }
        #expect((settings.confirmation != nil) == reauthenticationRequired)
    }

    @Test("Recovery of an account with a second factor asks for it, then sets the password on the same flow")
    func recoveryAsksForSecondFactor() async {
        // Given a recovery session without the second factor the project requires for settings
        var finished = false
        let client = makeClient()
        await client.setGetSettingsFlowResult(.failure(.secondFactorRequired))
        let recovery = RecoveryViewModel(client: client, onFinished: { finished = true })
        await recovery.start()
        await recovery.submit(pressing: Self.recoveryAction)
        guard case let .settings(settings) = recovery.state else {
            Issue.record("Expected recovery settings")
            return
        }

        // When the settings flow is loaded
        await settings.start()

        // Then an AAL2 login is shown instead of an error
        guard let confirmation = settings.confirmation else {
            Issue.record("Expected the second-factor login")
            return
        }
        await confirmation.start()
        #expect(await client.requestedLoginFlowOptions?.aal == .aal2)

        // When the second factor is completed and the new password saved
        await client.setGetSettingsFlowResult(.success(Self.settingsFlow))
        await settings.confirmed(attempt: settings.confirmationAttempt)
        settings.values[.password] = "A-new-password-123!"
        await settings.submit(pressing: Self.passwordAction)

        // Then the same flow was loaded again and recovery completes
        #expect(settings.confirmation == nil)
        #expect(await client.requestedSettingsFlowID == "recovery-settings-1")
        guard case .recovered = recovery.state else {
            Issue.record("Expected completed recovery after the password save")
            return
        }
        recovery.finish()
        #expect(finished)
    }

    @Test("A change that needs the second factor is retried after it")
    func changeRetriedAfterSecondFactor() async {
        // Given a password change rejected for a missing second factor
        var passwordChanged = false
        let client = makeClient()
        await client.setSubmitSettingsFlowResult(.failure(.secondFactorRequired))
        let settings = SettingsViewModel(
            client: client,
            existingFlowID: "recovery-settings-1",
            onPasswordChanged: { passwordChanged = true }
        )
        await settings.start()
        await settings.submit(pressing: Self.passwordAction)
        #expect(settings.confirmation != nil)

        // When the second factor is completed
        await client.setSubmitSettingsFlowResult(.success(.success(Self.savedPassword)))
        await settings.confirmed(attempt: settings.confirmationAttempt)

        // Then the same change was submitted again and saved
        #expect(await client.submitSettingsFlowCallCount == 2)
        guard case .saved = settings.state else {
            Issue.record("Expected the saved state")
            return
        }
        #expect(passwordChanged)
    }

    @Test("Cancelling the second factor before the settings flow loads explains the failure")
    func cancelledSecondFactorFails() async {
        let client = makeClient()
        await client.setGetSettingsFlowResult(.failure(.secondFactorRequired))
        let settings = SettingsViewModel(client: client, existingFlowID: "recovery-settings-1")
        await settings.start()
        #expect(settings.confirmation != nil)

        settings.cancelConfirmation()

        #expect(settings.confirmation == nil)
        guard case .failed = settings.state else {
            Issue.record("Expected the failed state")
            return
        }
    }

    @Test("A sign-in from a dismissed confirmation does not complete a later one")
    func dismissedConfirmationIsIgnored() async {
        // Given a confirmation the user dismissed, and a second one for the next attempt
        let client = makeClient()
        await client.setSubmitSettingsFlowResult(.failure(.reauthenticationRequired))
        let settings = SettingsViewModel(client: client, existingFlowID: "recovery-settings-1")
        await settings.start()
        await settings.submit(pressing: Self.passwordAction)
        let dismissed = settings.confirmationAttempt
        settings.cancelConfirmation()
        await settings.submit(pressing: Self.passwordAction)

        // When the dismissed attempt's sign-in finishes late
        await client.setSubmitSettingsFlowResult(.success(.success(Self.savedPassword)))
        await settings.confirmed(attempt: dismissed)

        // Then the second attempt still waits for its own sign-in
        #expect(settings.confirmation != nil)
        #expect(await client.submitSettingsFlowCallCount == 2)
    }

    @Test("Retrying a failed settings fetch preserves the recovery handle")
    func retryLoadsTheSameFlow() async {
        // Given recovery settings could not be loaded
        let client = makeClient()
        await client.setGetSettingsFlowResult(.failure(.server(status: 503, id: nil, messages: [])))
        let recovery = RecoveryViewModel(client: client, onFinished: {})
        await recovery.start()
        await recovery.submit(pressing: Self.recoveryAction)
        guard case let .settings(settings) = recovery.state else {
            Issue.record("Expected recovery settings")
            return
        }
        await settings.start()
        guard case .failed = settings.state else {
            Issue.record("Expected the fetch error to be shown")
            return
        }

        // When the user retries after connectivity is restored
        await client.setGetSettingsFlowResult(.success(Self.settingsFlow))
        await settings.start()

        // Then the same flow is fetched, rather than creating a replacement
        #expect(await client.requestedSettingsFlowID == "recovery-settings-1")
        #expect(await client.getSettingsFlowCallCount == 2)
        #expect(await client.createSettingsFlowCallCount == 0)
        guard case let .form(flow) = settings.state else {
            Issue.record("Expected the recovered settings form")
            return
        }
        #expect(flow.id == "recovery-settings-1")
    }

    @Test("Recovery can finish directly when the backend skips settings")
    func recoveryWithoutSettings() async {
        // Given a project that does not require settings after recovery
        var finished = false
        let client = makeClient()
        await client.setSubmitRecoveryFlowResult(.success(.success(OryRecoveryResult(settings: nil))))
        let recovery = RecoveryViewModel(client: client, onFinished: { finished = true })

        // When recovery succeeds and the user continues
        await recovery.start()
        await recovery.submit(pressing: Self.recoveryAction)
        recovery.finish()

        // Then completion requires no settings request
        #expect(finished)
        #expect(await client.getSettingsFlowCallCount == 0)
        #expect(await client.createSettingsFlowCallCount == 0)
    }

    @Test("Ordinary account settings still create a new flow")
    func ordinarySettingsStartFresh() async {
        // Given settings opened independently of recovery
        let client = OryClientStub(createSettingsFlowResult: .success(Self.settingsFlow))
        let settings = SettingsViewModel(client: client)

        // When the screen starts
        await settings.start()

        // Then it creates a flow instead of fetching a recovery handle
        #expect(await client.createSettingsFlowCallCount == 1)
        #expect(await client.getSettingsFlowCallCount == 0)
        guard case .form = settings.state else {
            Issue.record("Expected the account settings form")
            return
        }
    }

    private func makeClient() -> OryClientStub {
        OryClientStub(
            createRecoveryFlowResult: .success(OryFlow(id: "recovery-1", kind: .recovery)),
            submitRecoveryFlowResult: .success(.success(OryRecoveryResult(
                settings: OrySettingsHandle(flowID: "recovery-settings-1")
            ))),
            getSettingsFlowResult: .success(Self.settingsFlow),
            submitSettingsFlowResult: .success(.success(Self.savedPassword))
        )
    }
}
