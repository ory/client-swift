import Foundation

extension LiveFrontendRepository {

    func currentSession(sessionToken: String) async throws -> OrySession {
        let response = try await gateway.send(WhoamiRequest(sessionToken: sessionToken))
        return SessionMapper.flatMap(try gateway.decoded(response))
    }

    func revokeSession(sessionToken: String) async throws {
        let response = try await gateway.send(NativeLogoutRequest(sessionToken: sessionToken))
        switch response.status {
        case 204:
            return
        case 200..<300:
            // A redirect can end at a page that revoked nothing, for example a proxy's sign-in page.
            throw OryClientError.unexpectedResponse(
                underlying: UnderlyingError(URLError(.badServerResponse, userInfo: [
                    NSLocalizedDescriptionKey: "Expected status 204 for a logout, got \(response.status).",
                ]))
            )
        case 403 where ErrorMapper.reason(from: response.data) == Self.unknownTokenReason:
            throw OryClientError.sessionExpired
        default:
            throw gateway.error(from: response)
        }
    }
}

private extension LiveFrontendRepository {
    // Native logout answers a token the server does not know with this reason and no error id.
    // Any other 403, such as a proxy's, means the session may not be revoked.
    static let unknownTokenReason =
        "The provided Ory Session Token could not be found, is invalid, or otherwise malformed."
}
