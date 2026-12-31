import Foundation
import OryTestDoubles
import Testing
@testable import Ory

@Suite("URLSessionHTTPClient")
struct URLSessionHTTPClientTests {

    // Ory's native (API-type) flows reject any request carrying a `Cookie` header
    // (error 4000001), so the transport must never store or send cookies. Otherwise
    // cookies set while creating a flow (e.g. Cloudflare's `__cf_bm`) would be replayed
    // on the submit request and break the flow.
    @Test("The default session neither stores nor sends cookies")
    func defaultSessionDisablesCookies() {
        // Given / When
        let session = URLSessionHTTPClient.makeSession(projectURL: URL(string: "https://example.ory")!)

        // Then
        #expect(session.configuration.httpShouldSetCookies == false)
        #expect(session.configuration.httpCookieAcceptPolicy == .never)
        #expect(session.configuration.httpCookieStorage == nil)
    }

    private struct ProbeRequest: FrontendRequest {
        struct Response: Decodable, Sendable {}
        let url: URL
        var method: HTTPMethod { .get }
        var target: RequestTarget { .url(url) }
        var authorization: RequestAuthorization { .none }
    }

    @Test("A response that the server allows to cache is not stored")
    func responsesAreNotCached() async throws {
        // Given
        let server = try await LoopbackServer(response: """
        HTTP/1.1 200 OK\r
        Content-Type: application/json\r
        Cache-Control: max-age=3600\r
        Content-Length: 2\r
        Connection: close\r
        \r
        {}
        """)
        let client = URLSessionHTTPClient(baseURL: server.url)
        let request = ProbeRequest(url: server.url)

        // When
        _ = try await client.send(request)
        _ = try await client.send(request)

        // Then
        #expect(server.requestCount == 2)
        #expect(URLCache.shared.cachedResponse(for: URLRequest(url: server.url)) == nil)
    }

    @Test(
        "A server that does not answer within the request timeout is a network error",
        arguments: [HTTPTransport.automatic, .legacyDataTask]
    )
    func requestTimeout(transport: HTTPTransport) async throws {
        // Given
        let server = try await LoopbackServer(response: nil)
        var configuration = OryClientConfiguration(
            projectURL: server.url,
            sessionStorage: InMemorySessionStorage(),
            deviceKeyStore: InMemoryDeviceKeyStore(),
            requestTimeout: 1,
            sendsInstallationID: false
        )
        configuration.transport = transport
        let client = OryClient(configuration: configuration)

        // When / Then
        let start = Date()
        await #expect {
            _ = try await client.createLoginFlow()
        } throws: { error in
            guard case let OryClientError.network(underlying) = error else { return false }
            return (underlying as? URLError)?.code == .timedOut
        }
        #expect(Date().timeIntervalSince(start) < 30)
    }

    @Test("Requests go only to an https project URL, or to http on this machine", arguments: [
        ("https://example.ory", true),
        ("HTTPS://example.ory", true),
        ("http://localhost:1234", true),
        ("http://LOCALHOST", true),
        ("http://127.0.0.1:1234", true),
        ("http://[::1]:1234", true),
        ("http://example.ory", false),
        ("http://192.168.0.10", false),
        ("http://localhost.example.com", false),
        ("http://127.0.0.1.example.com", false),
        ("http://localhost@example.com", false),
        ("ftp://localhost", false),
    ])
    func requiresHTTPSOutsideLoopback(projectURL: String, isAccepted: Bool) async throws {
        // Given
        let url = URL(string: projectURL)!
        let client = URLSessionHTTPClient(baseURL: url)
        let request = ResolvedHTTPRequest(method: .get, url: url, body: nil, sessionToken: nil)

        // When / Then
        guard !isAccepted else {
            _ = try await client.makeURLRequest(request)
            return
        }
        await #expect {
            _ = try await client.makeURLRequest(request)
        } throws: { error in
            guard case let OryClientError.unexpectedResponse(underlying) = error else { return false }
            return underlying.localizedDescription.contains("must use https")
        }
    }
}
