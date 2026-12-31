import Foundation
import Testing
@testable import Ory

@Suite("Private values stay out of descriptions and dumps")
struct PrivateValueDescriptionTests {

    // MARK: - Private values

    private static let password = "private-password"
    private static let code = "private-code"
    private static let csrfToken = "private-csrf-token"
    private static let trait = "private-trait"
    private static let address = "private-address"
    private static let pin = "private-pin"
    private static let sessionToken = "private-session-token"
    private static let sealedBytes = "private-sealed-bytes"
    private static let maskedAddress = "private-****@example.com"
    private static let addressToken = "private-address-token"

    // MARK: - Models that hold them

    private static let field = OryInputField(
        name: .code,
        kind: .text,
        label: OryUIMessage(id: 1_070_010, text: "Code", kind: .info),
        value: code,
        isRequired: true,
        group: .code
    )

    private static let flow = OryFlow(
        id: "flow-1",
        kind: .login,
        expiresAt: nil,
        messages: [codeSentMessage],
        nodes: [OryNode(id: "code", group: .code, messages: [codeSentMessage], content: .input(field))],
        actions: [recoveryAddressAction],
        activeMethod: .code,
        state: .sentEmail,
        submittedIdentifier: address,
        submission: OrySubmission(
            action: URL(string: "https://example.com/self-service/login?flow=flow-1")!,
            method: "POST",
            values: ["csrf_token": csrfToken]
        )
    )

    private static let codeSentMessage = OryUIMessage(
        id: .loginCodeSent,
        text: "A code was sent to \(address).",
        kind: .info,
        context: ["address": .string(address)]
    )

    /// Ory sends the masked address of this button without a context.
    private static let recoveryAddressAction = OryInputField(
        name: .recoverySelectAddress,
        kind: .submit,
        label: OryUIMessage(id: 1_070_000, text: maskedAddress, kind: .info),
        value: addressToken,
        group: .code
    )

    private static let identity = OryIdentity(
        id: "identity-1",
        schemaID: "default",
        traitsJSON: Data(#"{"email":"\#(trait)"}"#.utf8)
    )

    private static let session = Sample.session(identity: identity)

    private static let verification = OryVerificationHandle(flowID: "verification-1", address: address)

    private static let storedKey = OryStoredDeviceKey(
        clientKeyID: "client-key-1",
        localKeyID: "local-key-1",
        pinSecret: OryProtectedPINSecret(
            version: 1,
            salt: Data(sealedBytes.utf8),
            iv: Data(sealedBytes.utf8),
            opsLimit: 2,
            memLimit: 3,
            sealingKeyTag: "tag-1",
            sealed: Data(sealedBytes.utf8)
        ),
        userVerification: .pin,
        identityID: "identity-1"
    )

    // MARK: - Every type that can reach a log

    private static let values: [(name: String, value: any Sendable)] = [
        ("input field", field),
        ("recovery address button", recoveryAddressAction),
        ("flow", flow),
        ("pending result", OryFlowResult<OryLoginResult>.pending(flow)),
        ("message", codeSentMessage),
        ("identity", identity),
        ("session", session),
        ("authenticated session", OryAuthenticatedSession(session: session)),
        ("login result", OryFlowResult.success(OryLoginResult(session: session, verification: verification))),
        (
            "registration result",
            OryRegistrationResult(
                identity: identity,
                session: OryAuthenticatedSession(session: session),
                verification: verification
            )
        ),
        ("settings result", OrySettingsResult(identity: identity, changedMethod: .profile, verification: verification)),
        ("verification handle", verification),
        ("address verification error", OryClientError.addressVerificationRequired(verification)),
        ("server error", OryClientError.server(status: 400, id: nil, messages: [codeSentMessage])),
        ("PIN protection", OryDeviceProtection.pin(pin)),
        ("stored device key", storedKey),
    ]

    @Test("Given a value with private contents, when it is printed or dumped, then none of them appears", arguments: values.map(\.name))
    func descriptionsAndDumps(name: String) throws {
        let value = try #require(Self.values.first { $0.name == name }?.value)

        expectNoPrivateValue(in: value)
    }

    @Test("Given typed form values, when they are printed or dumped, then only the field names appear, in order")
    func formValues() {
        // Given
        var values = OryFormValues()
        values[.password] = Self.password
        values[.identifier] = Self.address
        values[.code] = Self.code

        // Then
        expectNoPrivateValue(in: values)
        #expect(String(describing: values) == "OryFormValues(fields: [code, identifier, password])")
    }

    // MARK: - What stays readable

    @Test("Given an input field, when it is printed, then the name and kind stay")
    func inputFieldKeepsNameAndKind() {
        let description = String(describing: Self.field)

        #expect(description.contains("name: code"))
        #expect(description.contains("kind: text"))
    }

    @Test("Given a flow, when it is printed, then its step and fields stay")
    func flowKeepsStepAndFields() {
        let description = String(describing: Self.flow)

        #expect(description.contains("id: flow-1"))
        #expect(description.contains("kind: login"))
        #expect(description.contains("sent_email"))
        #expect(description.contains("name: code"))
    }

    @Test("Given models with an id, when they are printed, then the id stays")
    func identifiersStay() {
        #expect(String(describing: Self.identity) == "OryIdentity(id: identity-1, schemaID: default)")
        #expect(String(describing: Self.verification) == "OryVerificationHandle(flowID: verification-1)")
    }

    @Test("Given a device protection, when it is printed, then the kind stays")
    func deviceProtectionKeepsKind() {
        #expect(String(describing: OryDeviceProtection.pin(Self.pin)) == "pin(<hidden>)")
        #expect(String(describing: OryDeviceProtection.none) == "none")
        #expect(String(describing: OryDeviceProtection.biometrics) == "biometrics")
    }

    @Test("Given messages with and without a context, when they are printed, then only the id and kind stay")
    func messageKeepsIDAndKind() {
        let wrongPassword = OryUIMessage(id: .invalidCredentials, text: "The credentials are invalid.", kind: .error)

        #expect(String(describing: wrongPassword) == "OryUIMessage(id: 4000006, kind: error)")
        #expect(String(describing: Self.codeSentMessage) == "OryUIMessage(id: 1010014, kind: info)")
    }

    // MARK: - Responses the client cannot decode

    @Test(
        "Given a login response the client cannot decode, when the submit throws, then the error does not quote the response",
        arguments: [
            #"{"session_token": "\#(sessionToken)", "session": "#,
            #"{"session_token": "\#(sessionToken)" "session": {}}"#,
            #"{"session_token": {"value": "\#(sessionToken)"}, "session": {}}"#,
            #"{"session_token": "\#(sessionToken)", "session": "\#(sessionToken)"}"#,
            #"{"session_token": "\#(sessionToken)", "session": {"id": "1", "authenticated_at": "\#(sessionToken)"}}"#,
            #"{"session_token": "\#(sessionToken)", "session": {"id": "1", "active": "\#(sessionToken)"}}"#,
            #"\#(sessionToken)"#,
        ]
    )
    func undecodableLoginResponse(body: String) async throws {
        // Given
        let client = MockHTTPClient(data: Data(body.utf8), statusCode: 200)
        let repository = LiveFrontendRepository(gateway: FrontendGateway(client: client))

        // When
        let error = await #expect(throws: OryClientError.self) {
            _ = try await repository.submitLogin(url: Self.flow.submission.action, fields: [:], sessionToken: nil)
        }

        // Then
        let thrown = try #require(error)
        guard case .unexpectedResponse = thrown else {
            Issue.record("Expected unexpectedResponse, got \(thrown)")
            return
        }
        expectNoPrivateValue(in: thrown)
        #expect(!thrown.localizedDescription.contains("private-"))
    }

    // MARK: - Assertions

    /// Checks the descriptions, the dump, and the children of every mirror. The children matter for
    /// `Data`, which a dump prints as numbers.
    private func expectNoPrivateValue(in value: Any, sourceLocation: SourceLocation = #_sourceLocation) {
        var dumped = ""
        dump(value, to: &dumped)
        let outputs = [
            "description": String(describing: value),
            "debug description": String(reflecting: value),
            "dump": dumped,
            "mirror": mirroredText(value),
        ]
        for (name, output) in outputs {
            #expect(!output.contains("private-"), "The \(name) shows a private value.", sourceLocation: sourceLocation)
        }
    }

    private func mirroredText(_ value: Any) -> String {
        switch value {
        case let data as Data: String(decoding: data, as: UTF8.self)
        case let text as String: text
        default: Mirror(reflecting: value).children.map { mirroredText($0.value) }.joined(separator: "\n")
        }
    }
}
