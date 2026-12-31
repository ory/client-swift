import Foundation
import Testing
@testable import Ory

@Suite("Backup codes (lookup secrets)")
struct LookupSecretTests {

    private func settingsFlow() async throws -> OryFlow {
        let client = MockHTTPClient(data: Fixture.settingsFlowLookupSecrets, statusCode: 200)
        return try await LiveFrontendRepository(gateway: FrontendGateway(client: client))
            .createSettingsFlow(sessionToken: "token")
    }

    @Test("Revealed codes list unused codes with their value and used codes with their time")
    func revealedCodes() async throws {
        // Given a settings flow that shows the codes, as Kratos sends it
        let flow = try await settingsFlow()

        // When the codes are read
        let secrets = flow.lookupSecrets

        // Then every code is listed in order, used ones without a value
        #expect(secrets.count == 12)
        #expect(secrets[0] == OryLookupSecret(code: "key-0"))
        #expect(secrets[1].isUsed)
        #expect(secrets[1].code == nil)
        #expect(secrets[1].usedAt == Date(timeIntervalSince1970: 1_629_199_959))
        #expect(secrets.filter(\.isUsed).count == 4)
    }

    @Test("A settings flow with codes offers regenerate and disable, not reveal or confirm")
    func actionsWithCodes() async throws {
        let flow = try await settingsFlow()

        #expect(flow.lookupSecretRegenerateAction?.name == .lookupSecretRegenerate)
        #expect(flow.lookupSecretDisableAction?.name == .lookupSecretDisable)
        #expect(flow.lookupSecretRevealAction == nil)
        #expect(flow.lookupSecretConfirmAction == nil)
        #expect(flow.availableMethods.contains(.lookupSecret))
    }

    @Test("Each action is found by its name in the lookup_secret group")
    func actionsByName() {
        let flow = OryFlow(id: "f", kind: .settings, actions: [
            OryInputField(name: .lookupSecretReveal, kind: .submit, value: "true", group: .lookupSecret),
            OryInputField(name: .lookupSecretConfirm, kind: .submit, value: "true", group: .lookupSecret),
            OryInputField(name: .lookupSecretDisable, kind: .submit, value: "true", group: .default),
        ])

        #expect(flow.lookupSecretRevealAction?.name == .lookupSecretReveal)
        #expect(flow.lookupSecretConfirmAction?.name == .lookupSecretConfirm)
        #expect(flow.lookupSecretDisableAction == nil)
    }

    @Test("A flow without the codes node has no codes")
    func noCodes() {
        let flow = OryFlow(id: "f", kind: .settings, nodes: [
            OryNode(id: "lookup_secret_remaining", group: .lookupSecret, content: .text(OryUIMessage(id: 1050025, text: "You have 8 of 12 backup recovery codes left.", kind: .info))),
        ])

        #expect(flow.lookupSecrets.isEmpty)
    }

    @Test("Printing or dumping a backup code leaves out the code")
    func descriptions() {
        let secret = OryLookupSecret(code: "abcd1234")
        var dumped = ""
        dump(secret, to: &dumped)

        for text in [String(describing: secret), String(reflecting: secret), "\(secret)", dumped] {
            #expect(!text.contains("abcd1234"), "\(text)")
        }
    }

    @Test("Printing or dumping a flow with codes leaves out every code")
    func flowDescriptions() async throws {
        // Given a settings flow that shows the codes
        let flow = try await settingsFlow()

        // When it is printed and dumped
        var dumped = ""
        dump(flow, to: &dumped)

        // Then no code appears, in the text or in the message context
        for text in [String(describing: flow), String(reflecting: flow), "\(flow.nodes)", dumped] {
            #expect(!text.contains("key-0"))
            #expect(!text.contains("key-11"))
        }
    }

    @Test("A typed backup code is cleared on the next step, like other one-time codes")
    func clearedOnNextStep() {
        let field = OryInputField(name: .lookupSecret, kind: .text, group: .lookupSecret)
        let flow = OryFlow(id: "f", kind: .login, nodes: [OryNode(id: "lookup_secret", group: .lookupSecret, content: .input(field))])
        var typed = flow.makeValues()
        typed[.lookupSecret] = "abcd1234"

        #expect(flow.makeValues(keeping: typed)[.lookupSecret] == "")
    }
}
