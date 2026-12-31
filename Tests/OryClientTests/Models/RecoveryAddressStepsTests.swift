import Foundation
import Testing
@testable import Ory

@Suite("Recovery with a choice of address")
struct RecoveryAddressStepsTests {

    private func flow(_ fixture: Data) async throws -> OryFlow {
        let network = MockHTTPClient(data: fixture, statusCode: 200)
        return try await LiveFrontendRepository(gateway: FrontendGateway(client: network)).createRecoveryFlow()
    }

    private func submitAction(of flow: OryFlow) throws -> OryInputField {
        try #require(flow.actions.first { $0.name == .method })
    }

    // MARK: - Steps

    @Test("The address step asks for a recovery address and offers nothing to go back to")
    func addressStep() async throws {
        let flow = try await flow(Fixture.recoveryV2AwaitingAddress)

        #expect(flow.state == .recoveryAwaitingAddress)
        #expect(flow.nodes.map(\.id) == [OryFieldName.recoveryAddress.rawValue])
        #expect(flow.recoveryAddressActions.isEmpty)
        #expect(flow.previousStepAction == nil)
        #expect(flow.resendCodeAction == nil)
    }

    @Test("The choice step lists every masked address in server order and nothing else to press")
    func choiceStep() async throws {
        let flow = try await flow(Fixture.recoveryV2AwaitingAddressChoice)

        #expect(flow.state == .recoveryAwaitingAddressChoice)
        #expect(flow.nodes.isEmpty)
        #expect(flow.recoveryAddressActions.map { $0.label?.localizedText } == ["al****@example.com", "ba****@example.org"])
        #expect(flow.recoveryAddressActions == flow.actions)
        #expect(flow.previousStepAction == nil)
        #expect(flow.resendCodeAction == nil)
    }

    @Test("The confirmation step asks for the address in full, with a way back and no resend")
    func confirmationStep() async throws {
        let flow = try await flow(Fixture.recoveryV2ConfirmingAddress)

        #expect(flow.state == .recoveryConfirmingAddress)
        #expect(flow.nodes.map(\.id) == [OryFieldName.recoveryConfirmAddress.rawValue])
        #expect(flow.recoveryAddressActions.isEmpty)
        #expect(flow.previousStepAction?.value == "previous")
        #expect(flow.resendCodeAction == nil)
    }

    @Test("The code step names the masked address and offers a new code and a way back")
    func codeStep() async throws {
        let flow = try await flow(Fixture.recoveryV2AwaitingCode)

        #expect(flow.state == .recoveryAwaitingCode)
        #expect(flow.nodes.map(\.id) == [OryFieldName.code.rawValue])
        #expect(flow.messages.map(\.id) == [.recoveryCodeSentToMaskedAddress])
        #expect(flow.messages.first?.context["masked_address"] == .string("ba****@example.org"))
        #expect(flow.recoveryAddressActions.isEmpty)
        #expect(flow.previousStepAction?.value == "previous")
        #expect(flow.resendCodeAction?.name == .recoveryConfirmAddress)
    }

    @Test("The code step tells how long a code is and which characters it has", arguments: [
        ("numeric", 6, OryInputField.InputMode.numeric),
        ("text", 8, .text),
    ])
    func codeFormat(wireMode: String, length: Int, inputMode: OryInputField.InputMode) async throws {
        // Given a project with codes of this length and these characters
        let fixture = String(decoding: Fixture.recoveryV2AwaitingCode, as: UTF8.self)
            .replacingOccurrences(of: #""inputmode": "numeric""#, with: #""inputmode": "\#(wireMode)""#)
            .replacingOccurrences(of: #""maxlength": 6"#, with: #""maxlength": \#(length)"#)

        // When
        let flow = try await flow(Data(fixture.utf8))

        // Then
        guard case let .input(code) = try #require(flow.nodes.first).content else {
            Issue.record("expected an input node")
            return
        }
        #expect(code.maxLength == length)
        #expect(code.inputMode == inputMode)
    }

    @Test(
        "A confirmation button is a resend only on the code step",
        arguments: [nil, .recoveryAwaitingAddress, .recoveryAwaitingAddressChoice, .recoveryConfirmingAddress, .sentEmail] as [OryFlowState?]
    )
    func resendOnlyOnCodeStep(state: OryFlowState?) {
        let button = OryInputField(name: .recoveryConfirmAddress, kind: .submit, value: "backup@example.org", group: .code)

        #expect(OryFlow(id: "f", kind: .recovery, actions: [button], state: state).resendCodeAction == nil)
        #expect(OryFlow(id: "f", kind: .recovery, actions: [button], state: .recoveryAwaitingCode).resendCodeAction == button)
    }

    @Test("The steps' texts are translated, and the masked addresses are shown as Ory sent them")
    func translatedTexts() async throws {
        let polish = OryLocalizer(localization: "pl")
        let choice = try await flow(Fixture.recoveryV2AwaitingAddressChoice)
        let codeStep = try await flow(Fixture.recoveryV2AwaitingCode)

        #expect(choice.messages.first?.localizedText(in: polish) == "Jak chcesz odzyskać swoje konto?")
        #expect(choice.recoveryAddressActions.first?.label?.localizedText(in: polish) == "al****@example.com")
        let sent = try #require(codeStep.messages.first?.localizedText(in: polish))
        #expect(sent.hasPrefix("Kod odzyskiwania został wysłany na adres \"ba****@example.org\"."))
    }

    // MARK: - Submissions

    @Test("The entered address is sent without the spaces around it")
    func addressIsTrimmed() async throws {
        // Given the address step, whose field Ory sends as plain text
        let flow = try await flow(Fixture.recoveryV2AwaitingAddress)
        var values = flow.makeValues()
        values[.recoveryAddress] = " alex@example.com\n"

        // When the user continues
        let body = flow.makeBody(values: values, pressing: try submitAction(of: flow))

        // Then
        #expect(body.fields == ["csrf_token": "csrf-rec", "recovery_address": "alex@example.com", "method": "code"])
    }

    @Test("Choosing an address sends the server's token unchanged, with the address entered before")
    func chosenAddress() async throws {
        // Given two addresses to choose from
        let flow = try await flow(Fixture.recoveryV2AwaitingAddressChoice)
        let chosen = try #require(flow.recoveryAddressActions.last)

        // When the user picks the second one
        let body = flow.makeBody(values: flow.makeValues(), pressing: chosen)

        // Then
        #expect(body.fields == [
            "csrf_token": "csrf-rec",
            "method": "code",
            "recovery_address": "alex@example.com",
            "recovery_select_address": try #require(chosen.value),
        ])
    }

    @Test(
        "Confirming sends the full address without the spaces around it",
        arguments: [("email", "backup@example.org "), ("tel", " +4915112345678\n")]
    )
    func confirmedAddress(kind: String, typed: String) async throws {
        // Given the confirmation of an email address or of a phone number
        let fixture = String(decoding: Fixture.recoveryV2ConfirmingAddress, as: UTF8.self)
            .replacingOccurrences(of: #""type": "email""#, with: #""type": "\#(kind)""#)
        let flow = try await flow(Data(fixture.utf8))
        var values = flow.makeValues()
        values[.recoveryConfirmAddress] = typed

        // When
        let body = flow.makeBody(values: values, pressing: try submitAction(of: flow))

        // Then
        #expect(body.fields == [
            "csrf_token": "csrf-rec",
            "method": "code",
            "recovery_address": "alex@example.com",
            "recovery_confirm_address": typed.trimmingCharacters(in: .whitespacesAndNewlines),
        ])
    }

    @Test("Going back names the previous screen", arguments: [Fixture.recoveryV2ConfirmingAddress, Fixture.recoveryV2AwaitingCode])
    func goingBack(step: Data) async throws {
        // Given a step after the choice
        let flow = try await flow(step)

        // When
        let body = flow.makeBody(values: flow.makeValues(), pressing: try #require(flow.previousStepAction))

        // Then the address entered first goes along, from which Ory builds the choice again
        #expect(body.fields["screen"] == "previous")
        #expect(body.fields["recovery_address"] == "alex@example.com")
    }

    @Test("Resending sends the typed code empty, with the address the code goes to")
    func resend() async throws {
        // Given a code step where the user typed a code
        let flow = try await flow(Fixture.recoveryV2AwaitingCode)
        var values = flow.makeValues()
        values[.code] = "123456"

        // When
        let body = flow.makeBody(values: values, pressing: try #require(flow.resendCodeAction))

        // Then
        #expect(body.fields["code"] == "")
        #expect(body.fields["recovery_confirm_address"] == "backup@example.org")
    }

    @Test("Submitting the code sends it, without asking for a new one")
    func submittedCode() async throws {
        // Given
        let flow = try await flow(Fixture.recoveryV2AwaitingCode)
        var values = flow.makeValues()
        values[.code] = "123456"

        // When
        let body = flow.makeBody(values: values, pressing: try submitAction(of: flow))

        // Then
        #expect(body.fields["code"] == "123456")
        #expect(body.fields["recovery_confirm_address"] == nil)
    }
}
