import Foundation
import Testing
@testable import Ory

/// Serialized because the stub's routes and captured requests are process-wide state.
@Suite("Session token origin", .serialized)
struct SessionTokenOriginTests {

    private struct Probe: Decodable, Sendable, Equatable {
        let a: Int
    }

    private struct ProbeRequest: FrontendRequest {
        let url: URL
        let sessionToken: String?
        var method: HTTPMethod { .get }
        var target: RequestTarget { .url(url) }
        var authorization: RequestAuthorization { sessionToken.map(RequestAuthorization.sessionToken) ?? .none }
        typealias Response = Probe
    }

    private let projectURL = URL(string: "https://example.ory")!

    private func makeClient(
        transport: HTTPTransport = .automatic,
        pinnedPublicKeys: [String] = [],
        requestInterceptors: [any OryRequestInterceptor] = [],
        installationIDStore: InstallationIDStore? = nil
    ) -> URLSessionHTTPClient {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [RedirectStubProtocol.self]
        return URLSessionHTTPClient(
            baseURL: projectURL,
            urlSession: URLSessionHTTPClient.makeSession(
                projectURL: projectURL, pinnedPublicKeys: pinnedPublicKeys, configuration: configuration
            ),
            transport: transport,
            requestInterceptors: requestInterceptors,
            installationIDStore: installationIDStore
        )
    }

    private func submitPassword(to url: String, sessionToken: String? = nil) -> SubmitLoginRequest {
        SubmitLoginRequest(
            actionURL: URL(string: url)!,
            fields: ["method": "password", "password": "hunter2"],
            sessionToken: sessionToken
        )
    }

    private actor InterceptorSpy: OryRequestInterceptor {
        private(set) var calls = 0
        func intercept(_ request: OryOutgoingRequest) async throws -> OryOutgoingRequest {
            calls += 1
            return request
        }
    }

    @Test(
        "A submit to another host, scheme or port is refused before it is built",
        arguments: ["https://elsewhere.example", "http://example.ory", "https://example.ory:8443"],
        [nil, "real"]
    )
    func refusesOtherOrigin(origin: String, sessionToken: String?) async {
        // Given
        RedirectStubProtocol.reset()
        let interceptor = InterceptorSpy()
        let client = makeClient(requestInterceptors: [interceptor])

        // When / Then
        await #expect {
            _ = try await client.send(submitPassword(to: "\(origin)/self-service/login?flow=f-1", sessionToken: sessionToken))
        } throws: { error in
            guard case let OryClientError.unexpectedResponse(underlying) = error else { return false }
            let message = underlying.localizedDescription
            return message.contains("\(origin) ") && message.contains("https://example.ory ")
                && !message.contains("self-service") && !message.contains("f-1")
        }
        #expect(await interceptor.calls == 0)
        #expect(RedirectStubProtocol.requests.isEmpty)
    }

    @Test("The project origin matches with an explicit default port and different host casing")
    func acceptsEquivalentProjectOrigin() async throws {
        // Given
        RedirectStubProtocol.reset()
        let client = makeClient()

        // When
        _ = try await client.send(ProbeRequest(url: URL(string: "https://EXAMPLE.ory:443/x")!, sessionToken: "real"))

        // Then
        #expect(RedirectStubProtocol.requests.first?.value(forHTTPHeaderField: "X-Session-Token") == "real")
    }

    @Test(
        "A redirect without a body to another origin is followed without the session token and the installation ID",
        arguments: [HTTPTransport.automatic, .legacyDataTask]
    )
    func dropsTokenOnCrossOriginRedirect(transport: HTTPTransport) async throws {
        // Given the project answers with a redirect to another origin
        RedirectStubProtocol.reset(redirects: ["https://example.ory/start": "https://elsewhere.example/landing"])
        let client = makeClient(
            transport: transport,
            installationIDStore: InstallationIDStore(directory: .temporaryTestDirectory())
        )

        // When
        _ = try await client.send(ProbeRequest(url: URL(string: "https://example.ory/start")!, sessionToken: "real"))

        // Then
        let requests = RedirectStubProtocol.requests
        #expect(requests.map(\.url?.host) == ["example.ory", "elsewhere.example"])
        #expect(requests.first?.value(forHTTPHeaderField: "X-Session-Token") == "real")
        #expect(requests.last?.value(forHTTPHeaderField: "X-Session-Token") == nil)
        #expect(requests.first?.value(forHTTPHeaderField: "Ory-Client-Installation-Id") != nil)
        #expect(requests.last?.value(forHTTPHeaderField: "Ory-Client-Installation-Id") == nil)
    }

    @Test("A redirect within the project origin keeps the session token")
    func keepsTokenOnSameOriginRedirect() async throws {
        // Given
        RedirectStubProtocol.reset(redirects: ["https://example.ory/start": "https://example.ory/landing"])
        let client = makeClient()

        // When
        _ = try await client.send(ProbeRequest(url: URL(string: "https://example.ory/start")!, sessionToken: "real"))

        // Then
        let requests = RedirectStubProtocol.requests
        #expect(requests.map(\.url?.path) == ["/start", "/landing"])
        #expect(requests.last?.value(forHTTPHeaderField: "X-Session-Token") == "real")
    }

    @Test(
        "A redirect that repeats the body of a submit is not followed to another origin",
        arguments: [307, 308], [HTTPTransport.automatic, .legacyDataTask]
    )
    func refusesCrossOriginRedirectOfSubmit(status: Int, transport: HTTPTransport) async throws {
        // Given
        RedirectStubProtocol.reset(
            redirects: ["https://example.ory/start": "https://elsewhere.example/landing"], status: status
        )
        let repository = LiveFrontendRepository(gateway: FrontendGateway(client: makeClient(transport: transport)))

        // When / Then the app gets the redirect itself, not a network error
        await #expect(throws: OryClientError.server(status: status, id: nil, messages: [])) {
            _ = try await repository.submitLogin(
                url: URL(string: "https://example.ory/start")!, fields: ["password": "hunter2"], sessionToken: nil
            )
        }
        #expect(RedirectStubProtocol.requests.map(\.url?.host) == ["example.ory"])
    }

    /// URLSession repeats the method and the body of a `DELETE` for 301 and 302 too.
    @Test(
        "A redirect that repeats the session token of a logout is not followed to another origin",
        arguments: [301, 302, 307, 308], [HTTPTransport.automatic, .legacyDataTask]
    )
    func refusesCrossOriginRedirectOfLogout(status: Int, transport: HTTPTransport) async throws {
        // Given
        RedirectStubProtocol.reset(
            redirects: ["https://example.ory/self-service/logout/api": "https://elsewhere.example/landing"], status: status
        )
        let repository = LiveFrontendRepository(gateway: FrontendGateway(client: makeClient(transport: transport)))

        // When / Then
        await #expect(throws: OryClientError.server(status: status, id: nil, messages: [])) {
            try await repository.revokeSession(sessionToken: "real")
        }
        #expect(RedirectStubProtocol.requests.map(\.url?.host) == ["example.ory"])
    }

    @Test(
        "A redirect within the project origin still delivers the body",
        arguments: [HTTPTransport.automatic, .legacyDataTask]
    )
    func keepsBodyOnSameOriginRedirect(transport: HTTPTransport) async throws {
        // Given
        RedirectStubProtocol.reset(redirects: ["https://example.ory/start": "https://example.ory/landing"], status: 307)
        let client = makeClient(transport: transport)

        // When
        _ = try await client.send(submitPassword(to: "https://example.ory/start"))

        // Then
        let requests = RedirectStubProtocol.requests
        #expect(requests.map(\.url?.path) == ["/start", "/landing"])
        let body = try JSONDecoder().decode([String: String].self, from: try #require(requests.last?.httpBody))
        #expect(body == ["method": "password", "password": "hunter2"])
    }

    @Test(
        "With pinned public keys a redirect to http is not followed",
        arguments: [HTTPTransport.automatic, .legacyDataTask]
    )
    func refusesUnencryptedRedirectWithPins(transport: HTTPTransport) async throws {
        // Given
        RedirectStubProtocol.reset(redirects: [
            "https://example.ory/https": "https://elsewhere.example/landing",
            "https://example.ory/http": "http://elsewhere.example/landing",
        ])
        let client = makeClient(
            transport: transport, pinnedPublicKeys: ["WxHQ42z+oVC2Fn54e/zLzU0EZesxbT2X1k2u0H1+eZo="]
        )

        // When
        _ = try await client.send(ProbeRequest(url: URL(string: "https://example.ory/https")!, sessionToken: nil))
        let refused = try await client.send(ProbeRequest(url: URL(string: "https://example.ory/http")!, sessionToken: nil))

        // Then
        #expect(refused.status == 302)
        #expect(RedirectStubProtocol.requests.map(\.url?.absoluteString) == [
            "https://example.ory/https", "https://elsewhere.example/landing", "https://example.ory/http",
        ])
    }

    @Test("The default session keeps the redirect guard and the cookie hardening")
    func defaultSessionConfiguration() {
        // Given / When
        let session = URLSessionHTTPClient.makeSession(projectURL: projectURL)

        // Then
        #expect(session.delegate is SessionTokenRedirectGuard)
        #expect(session.configuration.httpShouldSetCookies == false)
        #expect(session.configuration.httpCookieStorage == nil)
    }
}

/// Answers each request with `{"a":1}`, or with a redirect for URLs listed in `redirects`.
/// The redirected request carries the method, body and every header of the original, as
/// URLSession builds it for a status that keeps the body, so the session delegate is what
/// decides whether they survive.
final class RedirectStubProtocol: URLProtocol, @unchecked Sendable {

    private static let lock = NSLock()
    private nonisolated(unsafe) static var redirects: [String: String] = [:]
    private nonisolated(unsafe) static var status = 302
    private nonisolated(unsafe) static var captured: [URLRequest] = []

    static func reset(redirects: [String: String] = [:], status: Int = 302) {
        lock.withLock {
            Self.redirects = redirects
            Self.status = status
            Self.captured = []
        }
    }

    static var requests: [URLRequest] { lock.withLock { captured } }

    override class func canInit(with request: URLRequest) -> Bool { true }

    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let url = request.url!
        // URLSession hands the body over as a stream, which can be read only once.
        var received = request
        if let stream = request.httpBodyStream {
            received.httpBody = Self.read(stream)
        }
        let (target, status) = Self.lock.withLock { () -> (String?, Int) in
            Self.captured.append(received)
            return (Self.redirects[url.absoluteString], Self.status)
        }
        if let target, let targetURL = URL(string: target) {
            let response = HTTPURLResponse(
                url: url,
                statusCode: status,
                httpVersion: "HTTP/1.1",
                headerFields: ["Location": target]
            )!
            var redirected = received
            redirected.url = targetURL
            client?.urlProtocol(self, wasRedirectedTo: redirected, redirectResponse: response)
            // URLSession ignores these when it follows the redirect, and hands them to the
            // caller when the delegate refuses it, as it does with a real server.
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocolDidFinishLoading(self)
            return
        }
        let response = HTTPURLResponse(url: url, statusCode: 200, httpVersion: "HTTP/1.1", headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(#"{"a":1}"#.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}

    private static func read(_ stream: InputStream) -> Data {
        stream.open()
        defer { stream.close() }
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 1024)
        while case let count = stream.read(&buffer, maxLength: buffer.count), count > 0 {
            data.append(contentsOf: buffer[..<count])
        }
        return data
    }
}
