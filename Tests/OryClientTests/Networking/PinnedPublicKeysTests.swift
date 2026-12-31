import Foundation
import OryTestDoubles
import Testing
@testable import Ory

/// `pinning-server.der` is signed by `pinning-intermediate.der`, which is signed by
/// `pinning-root.der`. `pinning-stranger.der` signed none of them. The keys cover every supported
/// algorithm: the server has P-256, the intermediate RSA, the root P-384 and the stranger P-521.
@Suite("Pinned public keys")
struct PinnedPublicKeysTests {

    /// The pins, printed by the command in the README.
    private enum Pin {
        static let root = "WxHQ42z+oVC2Fn54e/zLzU0EZesxbT2X1k2u0H1+eZo="
        static let intermediate = "UXDQc3gs+mgD1wCOsPQlcpD/YDW6ib1VPCREO+BuP6g="
        static let server = "FYugrHLtwpCxr0Y8yhJMeIz/dCBLfUoo4EQtpIhnIw8="
        static let stranger = "drGiXIhQVT60SgBTgdN+g7PiX+0xGs7L3d2smxWKxtM="
    }

    private static let projectURL = URL(string: "https://example.ory")!

    private static func certificate(_ name: String) -> SecCertificate {
        SecCertificateCreateWithData(nil, Fixture.load("pinning-\(name)", extension: "der") as CFData)!
    }

    /// What a server presents that sends `certificates`, on a device that trusts `anchors`.
    private static func trust(_ certificates: [String], anchors: [String]) -> SecTrust {
        var trust: SecTrust?
        SecTrustCreateWithCertificates(
            certificates.map(certificate) as CFArray, SecPolicyCreateBasicX509(), &trust
        )
        SecTrustSetAnchorCertificates(trust!, anchors.map(certificate) as CFArray)
        return trust!
    }

    @Test("The pin of a key is what openssl prints for it", arguments: [
        ("root", Pin.root), ("intermediate", Pin.intermediate), ("server", Pin.server), ("stranger", Pin.stranger),
    ])
    func pinMatchesOpenSSL(name: String, pin: String) {
        #expect(PinnedPublicKeys.hash(of: Self.certificate(name)) == Data(base64Encoded: pin))
    }

    @Test("Any key of the validated chain can be pinned, next to pins that do not match", arguments: [
        [Pin.server], [Pin.intermediate], [Pin.root], [Pin.stranger, Pin.root],
    ])
    func acceptsPinnedChain(pins: [String]) {
        let trust = Self.trust(["server", "intermediate"], anchors: ["root"])

        #expect(PinnedPublicKeys(pins).accept(trust))
    }

    @Test("A chain without a pinned key is refused")
    func refusesOtherChain() {
        let trust = Self.trust(["server", "intermediate"], anchors: ["root"])

        #expect(!PinnedPublicKeys([Pin.stranger]).accept(trust))
    }

    @Test("A pinned certificate that the server only sends along does not count")
    func refusesCertificateOutsideTheChain() {
        let trust = Self.trust(["server", "intermediate", "stranger"], anchors: ["root"])

        #expect(!PinnedPublicKeys([Pin.stranger]).accept(trust))
    }

    @Test("A pinned key does not make an untrusted chain acceptable")
    func refusesUntrustedChain() {
        let trust = Self.trust(["server", "intermediate"], anchors: ["stranger"])

        #expect(!PinnedPublicKeys([Pin.server, Pin.intermediate]).accept(trust))
    }

    // MARK: - The session

    private final class ServerTrustSpace: URLProtectionSpace, @unchecked Sendable {
        private let trust: SecTrust

        init(_ trust: SecTrust) {
            self.trust = trust
            super.init(
                host: "example.ory", port: 443, protocol: "https", realm: nil,
                authenticationMethod: NSURLAuthenticationMethodServerTrust
            )
        }

        required init?(coder: NSCoder) { nil }

        override var serverTrust: SecTrust? { trust }
    }

    private final class ChallengeSender: NSObject, URLAuthenticationChallengeSender {
        func use(_ credential: URLCredential, for challenge: URLAuthenticationChallenge) {}
        func continueWithoutCredential(for challenge: URLAuthenticationChallenge) {}
        func cancel(_ challenge: URLAuthenticationChallenge) {}
    }

    @Test("The session leaves an accepted server to the system and cancels any other", arguments: [
        ([], URLSession.AuthChallengeDisposition.performDefaultHandling),
        ([Pin.root], .performDefaultHandling),
        ([Pin.stranger], .cancelAuthenticationChallenge),
    ])
    func sessionChecksPins(pins: [String], expected: URLSession.AuthChallengeDisposition) async throws {
        // Given
        let session = await URLSessionHTTPClient(baseURL: Self.projectURL, pinnedPublicKeys: pins).urlSession
        let delegate = try #require(session.delegate)
        let challenge = URLAuthenticationChallenge(
            protectionSpace: ServerTrustSpace(Self.trust(["server", "intermediate"], anchors: ["root"])),
            proposedCredential: nil, previousFailureCount: 0, failureResponse: nil, error: nil,
            sender: ChallengeSender()
        )

        // When
        let (disposition, hasCredential) = await withCheckedContinuation { continuation in
            delegate.urlSession?(session, didReceive: challenge) { continuation.resume(returning: ($0, $1 != nil)) }
        }

        // Then
        #expect(disposition == expected)
        #expect(!hasCredential)
    }

    // MARK: - The client

    @Test("A malformed pin fails every request before it is sent", arguments: [
        "", "sha256/\(Pin.root)", "WxHQ42z+oVC2Fn54e/zLzU0EZesxbT2X1k2u0H1+eQ==", "PIN_OF_THE_CA",
    ])
    func malformedPin(pin: String) async {
        // Given
        let client = OryClient(configuration: OryClientConfiguration(
            projectURL: Self.projectURL,
            sessionStorage: InMemorySessionStorage(),
            deviceKeyStore: InMemoryDeviceKeyStore(),
            pinnedPublicKeys: [Pin.root, pin],
            sendsInstallationID: false
        ))

        // When / Then
        await #expect {
            _ = try await client.createLoginFlow()
        } throws: { error in
            guard case let OryClientError.unexpectedResponse(underlying) = error else { return false }
            return underlying.localizedDescription.contains("\"\(pin)\" in pinnedPublicKeys")
        }
    }

    @Test("With pins the project URL must use https, also on this machine", arguments: [
        ("https://example.ory", true), ("HTTPS://example.ory", true),
        ("http://localhost:1234", false), ("http://127.0.0.1:1234", false),
    ])
    func requiresHTTPS(projectURL: String, isAccepted: Bool) async throws {
        // Given
        let url = URL(string: projectURL)!
        let client = URLSessionHTTPClient(baseURL: url, pinnedPublicKeys: [Pin.root])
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
