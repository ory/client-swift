import Foundation

/// The `URLSession` delegate of the client's session. It follows redirects, but a
/// redirected request that leaves the project origin goes without the session token and the
/// installation ID, and is not sent at all when it carries a body. The caller then gets the
/// redirect response itself. With pinned public keys it also refuses a server without one of them
/// and a redirect to `http`, where no key is checked.
final class SessionTokenRedirectGuard: NSObject, URLSessionTaskDelegate, Sendable {

    private let projectURL: URL
    private let pinnedPublicKeys: PinnedPublicKeys?

    /// - Parameter pinnedPublicKeys: The keys a server must have one of, or `nil` to accept every
    ///   server the system trusts.
    init(projectURL: URL, pinnedPublicKeys: PinnedPublicKeys?) {
        self.projectURL = projectURL
        self.pinnedPublicKeys = pinnedPublicKeys
    }

    func urlSession(
        _ session: URLSession,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        let space = challenge.protectionSpace
        if let pinnedPublicKeys, space.authenticationMethod == NSURLAuthenticationMethodServerTrust {
            guard let trust = space.serverTrust, pinnedPublicKeys.accept(trust) else {
                completionHandler(.cancelAuthenticationChallenge, nil)
                return
            }
        }
        // Never a credential made from the trust: the system still validates the certificate, so a
        // mistake in the pin check cannot turn that off.
        completionHandler(.performDefaultHandling, nil)
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        guard pinnedPublicKeys == nil || request.url?.isHTTPS == true else {
            completionHandler(nil)
            return
        }
        guard let url = request.url, !url.isSameOrigin(as: projectURL) else {
            completionHandler(request)
            return
        }
        // The body decides, not the status: URLSession also repeats a `DELETE` with its body for
        // 301 and 302. It hands the body over as a stream.
        guard request.httpBody == nil, request.httpBodyStream == nil else {
            completionHandler(nil)
            return
        }
        var redirected = request
        redirected.setValue(nil, forHTTPHeaderField: HTTPHeader.sessionToken)
        redirected.setValue(nil, forHTTPHeaderField: HTTPHeader.installationID)
        completionHandler(redirected)
    }
}

extension URL {

    /// Whether both URLs share scheme, host, and port (RFC 6454 origin), treating an
    /// omitted port as the scheme's default.
    func isSameOrigin(as other: URL) -> Bool {
        guard let scheme = scheme?.lowercased(), scheme == other.scheme?.lowercased(),
              let host = host?.lowercased(), host == other.host?.lowercased()
        else { return false }
        return effectivePort(scheme: scheme) == other.effectivePort(scheme: scheme)
    }

    var isHTTPS: Bool { scheme?.lowercased() == "https" }

    /// Whether requests to the URL are encrypted or never leave this device.
    var isHTTPSOrLoopback: Bool {
        switch scheme?.lowercased() {
        case "https": return true
        case "http": return ["localhost", "127.0.0.1", "::1"].contains(host?.lowercased())
        default: return false
        }
    }

    /// Scheme, host, and port for an error message, without the path and query.
    var origin: String {
        "\(scheme ?? "")://\(host ?? "")\(port.map { ":\($0)" } ?? "")"
    }

    private func effectivePort(scheme: String) -> Int? {
        if let port { return port }
        switch scheme {
        case "https": return 443
        case "http": return 80
        default: return nil
        }
    }
}
