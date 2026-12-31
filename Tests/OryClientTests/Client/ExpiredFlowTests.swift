import OryTestDoubles
import Testing
@testable import Ory

@Suite("Continue an expired flow")
struct ExpiredFlowTests {

    private static let replacement = Sample.flow(id: "replacement-1")
    private static let newFlow = Sample.flow(id: "new-1")

    private static func client(
        get: Result<OryFlow, OryClientError>,
        create: Result<OryFlow, OryClientError> = .success(newFlow)
    ) -> OryClientStub {
        OryClientStub(
            createLoginFlowResult: create,
            getLoginFlowResult: get,
            createRegistrationFlowResult: create,
            getRegistrationFlowResult: get,
            createVerificationFlowResult: create,
            getVerificationFlowResult: get,
            createRecoveryFlowResult: create,
            getRecoveryFlowResult: get,
            createSettingsFlowResult: create,
            getSettingsFlowResult: get
        )
    }

    @Test("The replacement the server named is returned, without creating a flow", arguments: FlowCalls.all)
    func replacement(calls: FlowCalls) async throws {
        // Given the server prepared a replacement.
        let client = Self.client(get: .success(Self.replacement))

        // When the app continues the expired flow.
        let flow = try await calls.continueExpired(client, "replacement-1")

        // Then it gets that replacement.
        #expect(flow.id == "replacement-1")
        #expect(await calls.createCount(client) == 0)
    }

    @Test("Without a replacement a new flow is created", arguments: FlowCalls.all)
    func missingID(calls: FlowCalls) async throws {
        // Given the server named no replacement.
        let client = Self.client(get: .failure(.notAuthenticated))

        // When the app continues the expired flow.
        let flow = try await calls.continueExpired(client, nil)

        // Then it gets a new flow.
        #expect(flow.id == "new-1")
        #expect(await calls.createCount(client) == 1)
    }

    @Test("A replacement that is gone is replaced by a new flow", arguments: FlowCalls.all, [
        OryClientError.flowExpired(replacementFlowID: nil),
        .server(status: 404, id: nil, messages: []),
    ])
    func unusableReplacement(calls: FlowCalls, error: OryClientError) async throws {
        // Given the replacement cannot be used any more.
        let client = Self.client(get: .failure(error))

        // When the app continues the expired flow.
        let flow = try await calls.continueExpired(client, "replacement-1")

        // Then it gets a new flow.
        #expect(flow.id == "new-1")
        #expect(await calls.createCount(client) == 1)
    }

    @Test("A failure that a new flow would hit too is thrown, without a second request", arguments: FlowCalls.all, [
        OryClientError.network(underlying: UnderlyingError(CancellationError())),
        .rateLimited(retryAfter: 30),
        .notAuthenticated,
        .secondFactorRequired,
        .server(status: 302, id: nil, messages: []),
        .server(status: 503, id: nil, messages: []),
    ])
    func failingFetch(calls: FlowCalls, error: OryClientError) async {
        // Given the replacement cannot be fetched right now.
        let client = Self.client(get: .failure(error))

        // When the app continues the expired flow.
        // Then the failure is thrown.
        await #expect(throws: error) {
            _ = try await calls.continueExpired(client, "replacement-1")
        }
        #expect(await calls.createCount(client) == 0)
    }

    @Test("A new flow that cannot be created throws", arguments: FlowCalls.all)
    func failingCreate(calls: FlowCalls) async {
        let error = OryClientError.rateLimited(retryAfter: nil)
        let client = Self.client(get: .failure(.flowExpired(replacementFlowID: nil)), create: .failure(error))

        await #expect(throws: error) {
            _ = try await calls.continueExpired(client, "replacement-1")
        }
    }

    @Test("A login replacement that is not the re-authentication the app asked for is not used")
    func replacementWithoutRefresh() async throws {
        // Given a replacement that would sign the user in instead of re-authenticating them.
        let client = Self.client(get: .success(Self.replacement))
        let options = OryLoginFlowOptions(refresh: true, aal: .aal2)

        // When the app continues an expired re-authentication.
        let flow = try await client.continueExpiredLoginFlow(replacementFlowID: "replacement-1", options: options)

        // Then a new flow starts with the original options.
        #expect(flow.id == "new-1")
        #expect(await client.requestedLoginFlowOptions == options)
    }

    @Test("A login replacement that still re-authenticates is used")
    func replacementWithRefresh() async throws {
        let replacement = OryFlow(id: "replacement-1", kind: .login, expiresAt: .distantFuture, isRefresh: true)
        let client = Self.client(get: .success(replacement))

        let flow = try await client.continueExpiredLoginFlow(
            replacementFlowID: "replacement-1",
            options: OryLoginFlowOptions(refresh: true)
        )

        #expect(flow.id == "replacement-1")
        #expect(await client.createLoginFlowCallCount == 0)
    }
}

/// The calls of one flow kind, so a test runs for every kind.
struct FlowCalls: Sendable, CustomTestStringConvertible {
    let testDescription: String
    let continueExpired: @Sendable (OryClientStub, String?) async throws -> OryFlow
    let createCount: @Sendable (OryClientStub) async -> Int

    static let all = [
        FlowCalls(
            testDescription: "login",
            continueExpired: { try await $0.continueExpiredLoginFlow(replacementFlowID: $1) },
            createCount: { await $0.createLoginFlowCallCount }
        ),
        FlowCalls(
            testDescription: "registration",
            continueExpired: { try await $0.continueExpiredRegistrationFlow(replacementFlowID: $1) },
            createCount: { await $0.createRegistrationFlowCallCount }
        ),
        FlowCalls(
            testDescription: "verification",
            continueExpired: { try await $0.continueExpiredVerificationFlow(replacementFlowID: $1) },
            createCount: { await $0.createVerificationFlowCallCount }
        ),
        FlowCalls(
            testDescription: "recovery",
            continueExpired: { try await $0.continueExpiredRecoveryFlow(replacementFlowID: $1) },
            createCount: { await $0.createRecoveryFlowCallCount }
        ),
        FlowCalls(
            testDescription: "settings",
            continueExpired: { try await $0.continueExpiredSettingsFlow(replacementFlowID: $1) },
            createCount: { await $0.createSettingsFlowCallCount }
        ),
    ]
}
