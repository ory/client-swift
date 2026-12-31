import Foundation
import Testing
@testable import Ory

@Suite("LiveFrontendRepository")
struct LiveFrontendRepositoryTests {

    private func makeDataSource(data: Data, status: Int) -> (LiveFrontendRepository, MockHTTPClient) {
        let network = MockHTTPClient(data: data, statusCode: status)
        let dataSource = LiveFrontendRepository(gateway: FrontendGateway(client: network))
        return (dataSource, network)
    }

    @Test("currentSession decodes and maps a 200 session, and sends the token to whoami")
    func currentSession200() async throws {
        // Given a 200 whoami response
        let (dataSource, network) = makeDataSource(data: Fixture.session, status: 200)

        // When
        let session = try await dataSource.currentSession(sessionToken: "tok")

        // Then the DTO is collapsed into the domain model
        #expect(session.id == "session-1")
        #expect(session.isActive)
        #expect(session.authenticatorAssuranceLevel == .aal2)
        #expect(session.identity?.id == "identity-1")

        // And the request carried the token to the right endpoint
        let request = await network.lastRequest
        #expect(request?.sessionToken == "tok")
        #expect(request?.url.absoluteString == "https://example.com/sessions/whoami")
    }

    @Test("currentSession tolerates an unknown assurance level instead of throwing")
    func currentSessionUnknownAAL() async throws {
        // Given a session whose AAL value this build does not know
        let (dataSource, _) = makeDataSource(data: Fixture.sessionUnknownAAL, status: 200)

        // When / Then it decodes and maps to .unknown rather than failing
        let session = try await dataSource.currentSession(sessionToken: "tok")
        #expect(session.authenticatorAssuranceLevel == .unknown)
    }

    @Test("currentSession maps 401 to sessionExpired")
    func currentSession401() async throws {
        let (dataSource, _) = makeDataSource(data: Data("{}".utf8), status: 401)

        do {
            _ = try await dataSource.currentSession(sessionToken: "tok")
            Issue.record("expected to throw")
        } catch let error as OryClientError {
            #expect(error.isSessionExpired)
        }
    }

    @Test(
        "revokeSession accepts only 204, so a redirect that ends in a page is not a completed logout",
        arguments: ["<html>Sign in</html>", ""]
    )
    func revokeSessionOtherSuccess(body: String) async throws {
        // Given a 200 from a server that did not revoke the session
        let (dataSource, _) = makeDataSource(data: Data(body.utf8), status: 200)

        // When / Then
        await #expect {
            try await dataSource.revokeSession(sessionToken: "tok")
        } throws: { error in
            guard case OryClientError.unexpectedResponse = error else { return false }
            return true
        }
    }

    @Test("revokeSession completes on a 204")
    func revokeSession204() async throws {
        let (dataSource, _) = makeDataSource(data: Data(), status: 204)

        try await dataSource.revokeSession(sessionToken: "tok")
    }

    @Test("revokeSession maps a 403 without an id to sessionExpired")
    func revokeSessionUnknownToken() async throws {
        // Given the body native logout returns for a token the server does not know
        let body = Data(#"""
        {"error":{"code":403,"status":"Forbidden","reason":"The provided Ory Session Token could not be found, is invalid, or otherwise malformed.","message":"The requested action was forbidden"}}
        """#.utf8)
        let (dataSource, _) = makeDataSource(data: body, status: 403)

        // When / Then
        do {
            try await dataSource.revokeSession(sessionToken: "tok")
            Issue.record("expected to throw")
        } catch let error as OryClientError {
            #expect(error.isSessionExpired)
        }
    }

    @Test("revokeSession keeps a proxy's 403 as a server error, so the app learns the session may be valid")
    func revokeSessionForbiddenByProxy() async throws {
        let (dataSource, _) = makeDataSource(data: Data("<html>Forbidden</html>".utf8), status: 403)

        do {
            try await dataSource.revokeSession(sessionToken: "tok")
            Issue.record("expected to throw")
        } catch let error as OryClientError {
            #expect(error.serverStatus == 403)
        }
    }

    @Test("revokeSession keeps a proxy's JSON 403 as a server error")
    func revokeSessionJSONForbiddenByProxy() async throws {
        // Given an Ory Oathkeeper denial: an Ory error body, but not native logout's answer
        let body = Data(#"""
        {"error":{"code":403,"status":"Forbidden","message":"Access credentials are not sufficient to access this resource"}}
        """#.utf8)
        let (dataSource, _) = makeDataSource(data: body, status: 403)

        do {
            try await dataSource.revokeSession(sessionToken: "tok")
            Issue.record("expected to throw")
        } catch let error as OryClientError {
            #expect(error.serverStatus == 403)
        }
    }

    @Test("revokeSession keeps a 403 with an id as a server error")
    func revokeSessionForbiddenWithID() async throws {
        let (dataSource, _) = makeDataSource(
            data: Data(#"{"error":{"id":"some_future_condition","code":403}}"#.utf8),
            status: 403
        )

        do {
            try await dataSource.revokeSession(sessionToken: "tok")
            Issue.record("expected to throw")
        } catch let error as OryClientError {
            #expect(error.serverStatus == 403)
        }
    }

    @Test("createLoginFlow renders inputs and actions, and hides hidden fields")
    func createLoginFlow() async throws {
        // Given a password login flow
        let (dataSource, _) = makeDataSource(data: Fixture.loginFlow, status: 200)

        // When
        let flow = try await dataSource.createLoginFlow(options: OryLoginFlowOptions(), sessionToken: nil)

        // Then identifier and password are renderable inputs
        #expect(flow.id == "login-1")
        let inputs = flow.nodes.compactMap { node -> OryInputField? in
            if case let .input(field) = node.content { return field } else { return nil }
        }
        let inputNames = inputs.map(\.name)
        #expect(inputNames.contains(.identifier))
        #expect(inputNames.contains(.password))

        // And neither has a length or an input mode, which Ory does not send for them
        #expect(inputs.allSatisfy { $0.maxLength == nil && $0.inputMode == nil })

        // And the hidden csrf token is not rendered, but the submit is offered as an action
        #expect(!inputNames.contains(.csrfToken))
        #expect(flow.actions.contains { $0.value == "password" })
    }

    @Test("createLoginFlow keeps the server's group name")
    func createLoginFlowKnownGroup() async throws {
        // Given
        let (dataSource, _) = makeDataSource(data: Fixture.loginFlow, status: 200)

        // When
        let flow = try await dataSource.createLoginFlow(options: OryLoginFlowOptions(), sessionToken: nil)

        // Then
        let password = flow.nodes.first { $0.id == "password" }
        #expect(password?.group == .password)
        #expect(password?.group.rawValue == "password")
    }

    @Test("createLoginFlow keeps group, input type, autocomplete, and message type values this build does not know")
    func createLoginFlowUnknownValues() async throws {
        // Given a flow whose values all come from a backend newer than this build
        let (dataSource, _) = makeDataSource(data: Fixture.loginFlowUnknownValues, status: 200)

        // When
        let flow = try await dataSource.createLoginFlow(options: OryLoginFlowOptions(), sessionToken: nil)

        // Then each value keeps the wire string, so an app can match it without a client update
        let node = try #require(flow.nodes.first { $0.id == "future_field" })
        guard case let .input(field) = node.content else {
            Issue.record("expected an input node, got \(node.content)")
            return
        }
        #expect(node.group == OryNodeGroup(rawValue: "future_method"))
        #expect(field.kind == OryInputField.Kind(rawValue: "future_input_type"))
        #expect(field.autocomplete == OryInputField.Autocomplete(rawValue: "future-hint"))
        #expect(field.inputMode == OryInputField.InputMode(rawValue: "future-mode"))
        #expect(field.maxLength == nil)
        #expect(flow.messages.map(\.kind) == [OryUIMessage.Kind(rawValue: "future_message_type")])
    }

    @Test("createLoginFlow tolerates a node type this build does not know")
    func createLoginFlowUnknownNodeType() async throws {
        // Ory adds node types over time (`div` in 2025). An app built before one exists must
        // keep working: the unknown node is dropped, never the whole flow.
        let (dataSource, _) = makeDataSource(data: Fixture.loginFlowUnknownNodeType, status: 200)

        let flow = try await dataSource.createLoginFlow(options: OryLoginFlowOptions(), sessionToken: nil)

        #expect(flow.nodes.contains { node in
            if case let .input(field) = node.content { return field.name == .identifier }
            return false
        })
    }

    @Test("submitLogin tolerates an unknown continue_with action and still returns the token")
    func submitLoginUnknownContinueWith() async throws {
        // The session already exists by the time `continue_with` is read, so failing to decode
        // an action this build does not know would throw away a token the user has earned.
        let (dataSource, _) = makeDataSource(data: Fixture.successfulLoginUnknownContinueWith, status: 200)

        let outcome = try await dataSource.submitLogin(
            url: URL(string: "https://example.com/self-service/login?flow=x")!,
            fields: ["method": "password"],
            sessionToken: nil
        )

        guard case let .success(_, token, _) = outcome else {
            Issue.record("expected success, got \(outcome)")
            return
        }
        #expect(token == "ory_st_unknown_continue_with")
    }

    @Test("submitLogin carries the verification the login hooks ask for")
    func submitLoginVerification() async throws {
        let (dataSource, _) = makeDataSource(data: Fixture.successfulLoginVerification, status: 200)

        let outcome = try await dataSource.submitLogin(
            url: URL(string: "https://example.com/self-service/login?flow=x")!,
            fields: ["method": "password"],
            sessionToken: nil
        )

        guard case let .success(_, token, continuation) = outcome else {
            Issue.record("expected success, got \(outcome)")
            return
        }
        #expect(token == "ory_st_verify")
        #expect(continuation.verification == OryVerificationHandle(flowID: "verification-10", address: "alice@example.com"))
        #expect(continuation.settings == nil)
    }

    @Test("submitLogin carries the settings flow for second-factor enrollment")
    func submitLoginEnrollment() async throws {
        // Given a login to a project that requires AAL2 from an identity without a second factor
        let (dataSource, _) = makeDataSource(data: Fixture.successfulLoginEnrollment, status: 200)

        let outcome = try await dataSource.submitLogin(
            url: URL(string: "https://example.com/self-service/login?flow=x")!,
            fields: ["method": "password"],
            sessionToken: nil
        )

        guard case let .success(session, token, continuation) = outcome else {
            Issue.record("expected success, got \(outcome)")
            return
        }
        #expect(token == "ory_st_enroll")
        #expect(session.identity == nil)
        #expect(continuation.settings == OrySettingsHandle(flowID: "settings-11"))
    }

    @Test(
        "submitRecovery renders the replacement flow a retry error points to",
        arguments: [
            (Fixture.recoveryFlow, OryFlowState.chooseMethod),
            (Fixture.recoveryV2AwaitingAddress, .recoveryAwaitingAddress),
        ]
    )
    func submitRecoveryRetry(replacement: Data, state: OryFlowState) async throws {
        // Given a submission the server rejects with a new recovery flow
        let network = MockHTTPClient(responses: [
            (400, Fixture.errorRecoveryRetry),
            (200, replacement),
        ])
        let dataSource = LiveFrontendRepository(gateway: FrontendGateway(client: network))

        // When
        let outcome = try await dataSource.submitRecovery(url: URL(string: "https://example.com/r")!, fields: [:])

        // Then the replacement flow is fetched and returned to render
        guard case let .pending(flow) = outcome else {
            Issue.record("expected pending, got \(outcome)")
            return
        }
        #expect(flow.kind == .recovery)
        #expect(flow.state == state)
        let request = await network.lastRequest
        #expect(request?.url.absoluteString == "https://example.com/self-service/recovery/flows?id=recovery-2")
    }

    @Test("submitRegistration still finds the verification handle past an unknown action")
    func submitRegistrationUnknownContinueWith() async throws {
        // An unknown action must not shadow the known one behind it in the array.
        let (dataSource, _) = makeDataSource(data: Fixture.successfulRegistrationUnknownContinueWith, status: 200)

        let outcome = try await dataSource.submitRegistration(
            url: URL(string: "https://example.com/self-service/registration?flow=x")!,
            fields: ["method": "password"],
            sessionToken: nil
        )

        guard case let .success(_, _, _, verification) = outcome else {
            Issue.record("expected success, got \(outcome)")
            return
        }
        #expect(verification?.flowID == "verification-100")
    }

    @Test("submitLogin returns success with the token on 200 and posts to the action URL")
    func submitSuccess() async throws {
        let (dataSource, network) = makeDataSource(data: Fixture.successfulLogin, status: 200)
        let actionURL = URL(string: "https://example.com/self-service/login?flow=x")!

        let outcome = try await dataSource.submitLogin(url: actionURL, fields: ["method": "password"], sessionToken: nil)

        guard case let .success(session, token, _) = outcome else {
            Issue.record("expected success, got \(outcome)")
            return
        }
        #expect(session.id == "session-1")
        #expect(token == "ory_st_test")

        let request = await network.lastRequest
        #expect(request?.method == .post)
        #expect(request?.url == actionURL)
    }

    @Test("submitLogin returns pending on 400")
    func submitPending() async throws {
        let (dataSource, _) = makeDataSource(data: Fixture.loginFlow, status: 400)

        let outcome = try await dataSource.submitLogin(
            url: URL(string: "https://example.com/login")!,
            fields: [:],
            sessionToken: nil
        )

        guard case let .pending(flow) = outcome else {
            Issue.record("expected pending, got \(outcome)")
            return
        }
        #expect(flow.id == "login-1")
    }

    @Test("Given a flow with only non-renderable captcha nodes, when it is mapped, then it requires a captcha and renders none")
    func captchaFlowRequiresCaptcha() async throws {
        // Given
        let (captchaSource, _) = makeDataSource(data: Fixture.loginFlowCaptchaFailed, status: 200)
        let (plainSource, _) = makeDataSource(data: Fixture.loginFlow, status: 200)

        // When
        let captchaFlow = try await captchaSource.getLoginFlow(id: "login-captcha")
        let plainFlow = try await plainSource.getLoginFlow(id: "login-1")

        // Then
        #expect(captchaFlow.requiresCaptcha)
        #expect(!captchaFlow.nodes.contains { $0.group == .captcha })
        #expect(!captchaFlow.actions.contains { $0.group == .captcha })
        #expect(!plainFlow.requiresCaptcha)
    }

    @Test("Given a captcha-protected login, when the submit is rejected with message 4000038, then it throws captchaRequired")
    func submitLoginCaptchaRejected() async throws {
        // Given
        let (dataSource, _) = makeDataSource(data: Fixture.loginFlowCaptchaFailed, status: 400)

        // When / Then
        await #expect(throws: OryClientError.captchaRequired) {
            _ = try await dataSource.submitLogin(url: URL(string: "https://example.com/login")!, fields: [:], sessionToken: nil)
        }
    }

    @Test("Given a captcha-protected flow, when a submit is rejected with message 4000038, then every flow kind throws captchaRequired")
    func submitCaptchaRejectedOnEveryFlow() async throws {
        let submitURL = URL(string: "https://example.com/submit")!

        await #expect(throws: OryClientError.captchaRequired) {
            _ = try await makeDataSource(data: Self.captchaRejected(Fixture.registrationFlow), status: 400).0
                .submitRegistration(url: submitURL, fields: [:], sessionToken: nil)
        }
        await #expect(throws: OryClientError.captchaRequired) {
            _ = try await makeDataSource(data: Self.captchaRejected(Fixture.recoveryFlow), status: 400).0
                .submitRecovery(url: submitURL, fields: [:])
        }
        await #expect(throws: OryClientError.captchaRequired) {
            _ = try await makeDataSource(data: Self.captchaRejected(Fixture.verificationFlow), status: 400).0
                .submitVerification(url: submitURL, fields: [:])
        }
    }

    @Test("Given a captcha-protected login, when a submit fails another validation, then it stays pending")
    func submitLoginCaptchaFlowOtherValidation() async throws {
        // Given
        let invalidCredentials = Self.replacingMessages(
            of: Fixture.loginFlowCaptchaFailed,
            with: [["id": 4_000_006, "text": "The provided credentials are invalid.", "type": "error"]]
        )
        let (dataSource, _) = makeDataSource(data: invalidCredentials, status: 400)

        // When
        let outcome = try await dataSource.submitLogin(url: URL(string: "https://example.com/login")!, fields: [:], sessionToken: nil)

        // Then
        guard case let .pending(flow) = outcome else {
            Issue.record("expected pending, got \(outcome)")
            return
        }
        #expect(flow.requiresCaptcha)
        #expect(flow.messages.map(\.id) == [.invalidCredentials])
    }

    /// The flow Kratos returns with HTTP 400 when a submit carries no solved captcha.
    private static func captchaRejected(_ flow: Data) -> Data {
        replacingMessages(of: flow, with: [["id": 4_000_038, "text": "Captcha verification failed, please try again.", "type": "error"]])
    }

    private static func replacingMessages(of flow: Data, with messages: [[String: Any]]) -> Data {
        guard var object = (try? JSONSerialization.jsonObject(with: flow)) as? [String: Any],
              var ui = object["ui"] as? [String: Any]
        else { return flow }
        ui["messages"] = messages
        object["ui"] = ui
        return (try? JSONSerialization.data(withJSONObject: object)) ?? flow
    }

    @Test("createRegistrationFlow renders trait and password fields, hides hidden fields")
    func createRegistrationFlow() async throws {
        let (dataSource, _) = makeDataSource(data: Fixture.registrationFlow, status: 200)

        let flow = try await dataSource.createRegistrationFlow()

        #expect(flow.kind == .registration)
        let inputNames = flow.nodes.compactMap { node -> OryFieldName? in
            if case let .input(field) = node.content { return field.name } else { return nil }
        }
        // The schema-defined trait renders as a dynamic custom field.
        #expect(inputNames.contains(OryFieldName(rawValue: "traits.email")))
        #expect(inputNames.contains(.password))
        #expect(!inputNames.contains(.csrfToken))
        #expect(flow.actions.contains { $0.value == "password" })
    }

    @Test("submitRegistration returns identity, session, and token on 200")
    func submitRegistrationWithSession() async throws {
        let (dataSource, _) = makeDataSource(data: Fixture.successfulRegistration, status: 200)

        let outcome = try await dataSource.submitRegistration(
            url: URL(string: "https://example.com/registration")!, fields: [:], sessionToken: nil
        )

        guard case let .success(identity, session, token, _) = outcome else {
            Issue.record("expected success, got \(outcome)")
            return
        }
        #expect(identity.id == "identity-1")
        #expect(session?.id == "session-9")
        #expect(token == "ory_st_reg")
    }

    @Test("submitRegistration returns the identity only when there is no session")
    func submitRegistrationWithoutSession() async throws {
        let (dataSource, _) = makeDataSource(data: Fixture.successfulRegistrationNoSession, status: 200)

        let outcome = try await dataSource.submitRegistration(
            url: URL(string: "https://example.com/registration")!, fields: [:], sessionToken: nil
        )

        guard case let .success(identity, session, token, _) = outcome else {
            Issue.record("expected success, got \(outcome)")
            return
        }
        #expect(identity.id == "identity-2")
        #expect(session == nil)
        #expect(token == nil)
    }

    @Test("submitRegistration takes the identity from the session when the response omits it")
    func submitRegistrationIdentityInSession() async throws {
        // Given a 200 without a top-level identity, whose session carries one
        let (dataSource, _) = makeDataSource(data: Fixture.successfulRegistrationIdentityInSession, status: 200)

        // When
        let outcome = try await dataSource.submitRegistration(
            url: URL(string: "https://example.com/registration")!, fields: [:], sessionToken: nil
        )

        // Then
        guard case let .success(identity, session, token, _) = outcome else {
            Issue.record("expected success, got \(outcome)")
            return
        }
        #expect(identity.id == "identity-3")
        #expect(session?.id == "session-10")
        #expect(token == "ory_st_reg")
    }

    @Test("submitRegistration throws unexpectedResponse when no identity is returned at all")
    func submitRegistrationNoIdentity() async throws {
        // Given a 200 with neither an identity nor a session that carries one
        let (dataSource, _) = makeDataSource(data: Fixture.successfulRegistrationNoIdentity, status: 200)

        // When / Then
        do {
            _ = try await dataSource.submitRegistration(
                url: URL(string: "https://example.com/registration")!, fields: [:], sessionToken: nil
            )
            Issue.record("expected to throw")
        } catch let error as OryClientError {
            guard case .unexpectedResponse = error else {
                Issue.record("expected unexpectedResponse, got \(error)")
                return
            }
        }
    }

    @Test("submitRegistration returns pending on 400")
    func submitRegistrationPending() async throws {
        let (dataSource, _) = makeDataSource(data: Fixture.registrationFlow, status: 400)

        let outcome = try await dataSource.submitRegistration(
            url: URL(string: "https://example.com/registration")!, fields: [:], sessionToken: nil
        )

        guard case let .pending(flow) = outcome else {
            Issue.record("expected pending, got \(outcome)")
            return
        }
        #expect(flow.id == "registration-1")
    }

    // MARK: - Verification

    @Test("createVerificationFlow renders the verification flow")
    func createVerificationFlow() async throws {
        let (dataSource, _) = makeDataSource(data: Fixture.verificationFlow, status: 200)

        let flow = try await dataSource.createVerificationFlow()

        #expect(flow.kind == .verification)
        #expect(flow.actions.contains { $0.value == "code" })
    }

    @Test("getVerificationFlow fetches by id via the id query parameter")
    func getVerificationFlow() async throws {
        let (dataSource, network) = makeDataSource(data: Fixture.verificationFlow, status: 200)

        let flow = try await dataSource.getVerificationFlow(id: "verification-99")

        #expect(flow.kind == .verification)
        let request = await network.lastRequest
        #expect(request?.url.absoluteString.contains("/self-service/verification/flows?id=verification-99") == true)
    }

    @Test("submitVerification is pending until the flow passes the challenge")
    func submitVerificationPending() async throws {
        // Given a flow still in the choose_method state
        let (dataSource, _) = makeDataSource(data: Fixture.verificationFlow, status: 200)

        let outcome = try await dataSource.submitVerification(url: URL(string: "https://example.com/v")!, fields: [:])

        guard case .pending = outcome else {
            Issue.record("expected pending, got \(outcome)")
            return
        }
    }

    @Test("submitVerification completes when the flow reaches passed_challenge")
    func submitVerificationCompleted() async throws {
        let (dataSource, _) = makeDataSource(data: Fixture.verificationFlowVerified, status: 200)

        let outcome = try await dataSource.submitVerification(url: URL(string: "https://example.com/v")!, fields: [:])

        guard case .completed = outcome else {
            Issue.record("expected completed, got \(outcome)")
            return
        }
    }

    @Test("submitVerification returns pending on 400 (validation)")
    func submitVerification400() async throws {
        let (dataSource, _) = makeDataSource(data: Fixture.verificationFlow, status: 400)

        let outcome = try await dataSource.submitVerification(url: URL(string: "https://example.com/v")!, fields: [:])

        guard case .pending = outcome else {
            Issue.record("expected pending, got \(outcome)")
            return
        }
    }

    @Test("submitRegistration surfaces the verification continue_with as a handle")
    func submitRegistrationVerificationHandle() async throws {
        let (dataSource, _) = makeDataSource(data: Fixture.successfulRegistrationVerification, status: 200)

        let outcome = try await dataSource.submitRegistration(
            url: URL(string: "https://example.com/registration")!, fields: [:], sessionToken: nil
        )

        guard case let .success(_, session, _, verification) = outcome else {
            Issue.record("expected success, got \(outcome)")
            return
        }
        #expect(session == nil)
        #expect(verification?.flowID == "verification-99")
        #expect(verification?.address == "verify@example.com")
    }

    // MARK: - Recovery

    @Test("createRecoveryFlow renders the recovery flow and requests the native endpoint")
    func createRecoveryFlow() async throws {
        let (dataSource, network) = makeDataSource(data: Fixture.recoveryFlow, status: 200)

        let flow = try await dataSource.createRecoveryFlow()

        #expect(flow.kind == .recovery)
        #expect(flow.actions.contains { $0.value == "code" })
        let request = await network.lastRequest
        #expect(request?.url.absoluteString.contains("/self-service/recovery/api") == true)
    }

    @Test("submitRecovery is pending until the flow passes the challenge")
    func submitRecoveryPending() async throws {
        let (dataSource, _) = makeDataSource(data: Fixture.recoveryFlow, status: 200)

        let outcome = try await dataSource.submitRecovery(url: URL(string: "https://example.com/r")!, fields: [:])

        guard case .pending = outcome else {
            Issue.record("expected pending, got \(outcome)")
            return
        }
    }

    @Test("submitRecovery completes with the session token and settings flow on passed_challenge")
    func submitRecoveryCompleted() async throws {
        let (dataSource, _) = makeDataSource(data: Fixture.recoveryPassedChallenge, status: 200)

        let outcome = try await dataSource.submitRecovery(url: URL(string: "https://example.com/r")!, fields: [:])

        guard case let .completed(token, settingsFlowID) = outcome else {
            Issue.record("expected completed, got \(outcome)")
            return
        }
        #expect(token == "ory_st_recovered")
        #expect(settingsFlowID == "settings-77")
    }

    @Test("submitRecovery still finds the token and settings past an unknown continue_with")
    func submitRecoveryUnknownContinueWith() async throws {
        // An unknown action must not shadow the known ones behind it in the array.
        let (dataSource, _) = makeDataSource(data: Fixture.recoveryPassedChallengeUnknownContinueWith, status: 200)

        let outcome = try await dataSource.submitRecovery(url: URL(string: "https://example.com/r")!, fields: [:])

        guard case let .completed(token, settingsFlowID) = outcome else {
            Issue.record("expected completed, got \(outcome)")
            return
        }
        #expect(token == "ory_st_recovered")
        #expect(settingsFlowID == "settings-77")
    }

    @Test("submitRecovery stays pending when a completed flow is submitted again without a new session")
    func submitRecoveryCompletedFlowAgain() async throws {
        // Given the answer to "Resend code" on a flow the user already completed
        let (dataSource, _) = makeDataSource(data: Fixture.recoveryV2CompletedResubmitted, status: 200)

        // When it is submitted
        let outcome = try await dataSource.submitRecovery(url: URL(string: "https://example.com/r")!, fields: [:])

        // Then the server's error is shown instead of a recovery without a session
        guard case let .pending(flow) = outcome else {
            Issue.record("expected pending, got \(outcome)")
            return
        }
        #expect(flow.messages.map(\.id) == [.recoveryCodeInvalidOrAlreadyUsed])
    }

    @Test("submitRecovery returns pending on 400 (validation)")
    func submitRecovery400() async throws {
        let (dataSource, _) = makeDataSource(data: Fixture.recoveryFlow, status: 400)

        let outcome = try await dataSource.submitRecovery(url: URL(string: "https://example.com/r")!, fields: [:])

        guard case .pending = outcome else {
            Issue.record("expected pending, got \(outcome)")
            return
        }
    }

    // MARK: - Settings

    @Test("createSettingsFlow renders the flow and carries the session token to the native endpoint")
    func createSettingsFlow() async throws {
        let (dataSource, network) = makeDataSource(data: Fixture.settingsFlow, status: 200)

        let flow = try await dataSource.createSettingsFlow(sessionToken: "tok")

        #expect(flow.kind == .settings)
        let inputNames = flow.nodes.compactMap { node -> OryFieldName? in
            if case let .input(field) = node.content { return field.name } else { return nil }
        }
        #expect(inputNames.contains(.password))
        let request = await network.lastRequest
        #expect(request?.sessionToken == "tok")
        #expect(request?.url.absoluteString.contains("/self-service/settings/api") == true)
    }

    @Test("getSettingsFlow fetches by id via the id query parameter and carries the token")
    func getSettingsFlow() async throws {
        let (dataSource, network) = makeDataSource(data: Fixture.settingsFlow, status: 200)

        let flow = try await dataSource.getSettingsFlow(id: "settings-1", sessionToken: "tok")

        #expect(flow.kind == .settings)
        let request = await network.lastRequest
        #expect(request?.sessionToken == "tok")
        #expect(request?.url.absoluteString.contains("/self-service/settings/flows?id=settings-1") == true)
    }

    @Test("submitSettings is pending while the flow is still showing the form")
    func submitSettingsPending() async throws {
        let (dataSource, _) = makeDataSource(data: Fixture.settingsFlow, status: 200)

        let outcome = try await dataSource.submitSettings(url: URL(string: "https://example.com/s")!, fields: [:], sessionToken: "tok")

        guard case .pending = outcome else {
            Issue.record("expected pending, got \(outcome)")
            return
        }
    }

    @Test("submitSettings completes with the updated identity when the change is saved")
    func submitSettingsCompleted() async throws {
        let (dataSource, _) = makeDataSource(data: Fixture.settingsFlowSuccess, status: 200)

        let outcome = try await dataSource.submitSettings(url: URL(string: "https://example.com/s")!, fields: [:], sessionToken: "tok")

        guard case let .completed(identity, verification) = outcome else {
            Issue.record("expected completed, got \(outcome)")
            return
        }
        #expect(identity.id == "identity-1")
        #expect(verification == nil)
    }

    @Test("submitSettings returns pending for a reused flow that shows backup codes again")
    func submitSettingsReusedFlow() async throws {
        // Given a flow that saved an earlier change, so it keeps the success state, answering a regenerate
        let body = String(decoding: Fixture.settingsFlowLookupSecrets, as: UTF8.self)
            .replacingOccurrences(of: #""state": "show_form""#, with: #""state": "success""#)
        #expect(body.contains(#""state": "success""#))
        let (dataSource, _) = makeDataSource(data: Data(body.utf8), status: 200)

        // When
        let outcome = try await dataSource.submitSettings(url: URL(string: "https://example.com/s")!, fields: [:], sessionToken: "tok")

        // Then the codes come back to render instead of being reported as saved
        guard case let .pending(flow) = outcome else {
            Issue.record("expected pending, got \(outcome)")
            return
        }
        #expect(!flow.lookupSecrets.isEmpty)
    }

    @Test("submitSettings returns pending on 400 (validation)")
    func submitSettings400() async throws {
        let (dataSource, _) = makeDataSource(data: Fixture.settingsFlow, status: 400)

        let outcome = try await dataSource.submitSettings(url: URL(string: "https://example.com/s")!, fields: [:], sessionToken: "tok")

        guard case .pending = outcome else {
            Issue.record("expected pending, got \(outcome)")
            return
        }
    }

    @Test("submitSettings preserves validation errors on 400 even after a previous successful save")
    func submitSettings400AfterSuccess() async throws {
        // Given a reused flow whose state still reflects the previous successful save
        let (dataSource, _) = makeDataSource(data: Fixture.settingsFlowValidationAfterSuccess, status: 400)

        // When the next submission is rejected
        let outcome = try await dataSource.submitSettings(url: URL(string: "https://example.com/s")!, fields: [:], sessionToken: "tok")

        // Then the caller receives the errors instead of a false success
        guard case let .pending(flow) = outcome else {
            Issue.record("expected validation flow, got \(outcome)")
            return
        }
        #expect(flow.messages.contains { $0.text == "The password is too short." })
    }

    // MARK: - A generic error in place of the flow

    /// What Kratos answers, for example, when an AAL2 flow is submitted after the session already reached AAL2.
    private static let alreadySignedIn = Data(#"{"error":{"id":"session_already_available","message":"A valid session was detected."}}"#.utf8)

    private static func expectServerError(_ submit: () async throws -> Void) async {
        do {
            try await submit()
            Issue.record("expected the submit to throw")
        } catch let OryClientError.server(status, id, messages) {
            #expect(status == 400)
            #expect(id == .sessionAlreadyAvailable)
            #expect(messages.map(\.text) == ["A valid session was detected."])
        } catch {
            Issue.record("expected a server error, got \(error)")
        }
    }

    @Test("submitLogin throws a generic 400 error as a server error with its id")
    func submitLoginGenericError() async {
        let (dataSource, _) = makeDataSource(data: Self.alreadySignedIn, status: 400)

        await Self.expectServerError {
            _ = try await dataSource.submitLogin(url: URL(string: "https://example.com/l")!, fields: [:], sessionToken: "tok")
        }
    }

    @Test("submitRegistration throws a generic 400 error as a server error with its id")
    func submitRegistrationGenericError() async {
        let (dataSource, _) = makeDataSource(data: Self.alreadySignedIn, status: 400)

        await Self.expectServerError {
            _ = try await dataSource.submitRegistration(url: URL(string: "https://example.com/r")!, fields: [:], sessionToken: nil)
        }
    }

    @Test("submitSettings throws a generic 400 error as a server error with its id")
    func submitSettingsGenericError() async {
        let (dataSource, _) = makeDataSource(data: Self.alreadySignedIn, status: 400)

        await Self.expectServerError {
            _ = try await dataSource.submitSettings(url: URL(string: "https://example.com/s")!, fields: [:], sessionToken: "tok")
        }
    }

    @Test("submitVerification throws a generic 400 error as a server error with its id")
    func submitVerificationGenericError() async {
        let (dataSource, _) = makeDataSource(data: Self.alreadySignedIn, status: 400)

        await Self.expectServerError {
            _ = try await dataSource.submitVerification(url: URL(string: "https://example.com/v")!, fields: [:])
        }
    }

    @Test("submitRecovery throws a generic 400 error without a replacement flow as a server error")
    func submitRecoveryGenericError() async {
        let (dataSource, _) = makeDataSource(data: Self.alreadySignedIn, status: 400)

        await Self.expectServerError {
            _ = try await dataSource.submitRecovery(url: URL(string: "https://example.com/rc")!, fields: [:])
        }
    }

    @Test("getSettingsFlow maps a missing second factor to secondFactorRequired")
    func getSettingsFlowSecondFactor() async throws {
        // A recovery session is AAL1; a project that requires the highest level for settings refuses it.
        let (dataSource, _) = makeDataSource(data: Fixture.errorSessionAAL2Required, status: 403)

        do {
            _ = try await dataSource.getSettingsFlow(id: "settings-1", sessionToken: "tok")
            Issue.record("expected getSettingsFlow to throw")
        } catch let error as OryClientError {
            #expect(error.isSecondFactorRequired)
        }
    }

    @Test("submitSettings maps a missing second factor to secondFactorRequired")
    func submitSettingsSecondFactor() async throws {
        let (dataSource, _) = makeDataSource(data: Fixture.errorSessionAAL2Required, status: 403)

        do {
            _ = try await dataSource.submitSettings(url: URL(string: "https://example.com/s")!, fields: [:], sessionToken: "tok")
            Issue.record("expected submitSettings to throw")
        } catch let error as OryClientError {
            #expect(error.isSecondFactorRequired)
        }
    }

    @Test("submitSettings maps a privileged-session demand to reauthenticationRequired")
    func submitSettingsPrivileged() async throws {
        // A change to sensitive fields on a stale session returns session_refresh_required.
        let (dataSource, _) = makeDataSource(data: Fixture.settingsPrivilegedError, status: 403)

        do {
            _ = try await dataSource.submitSettings(url: URL(string: "https://example.com/s")!, fields: [:], sessionToken: "tok")
            Issue.record("expected submitSettings to throw")
        } catch let error as OryClientError {
            #expect(error.isReauthenticationRequired)
        }
    }
}
