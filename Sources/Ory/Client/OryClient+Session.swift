import Foundation

extension OryClient: OrySessionManagement {

    public var authenticationState: AsyncStream<OryAuthenticationState> {
        tokens.authenticationStates()
    }

    public var currentAuthenticationState: OryAuthenticationState {
        get async { await tokens.loadedState() }
    }

    public func currentSession() async throws -> OrySession {
        let token = try await requireSessionToken()
        do {
            let current = try await observingPendingStep(of: token) {
                try await session.currentSession(sessionToken: token)
            }
            await tokens.setPendingStep(nil, ifStillStoring: token)
            return current
        } catch OryClientError.sessionExpired {
            // The server rejected the token outright, so keeping it would leave a dead
            // credential at rest and make every later call report an expired session where
            // "not signed in" is the truth. A second-factor demand is not a rejection —
            // that token is valid and must survive the step-up. Only the rejected token is
            // cleared, so a sign-in that finished meanwhile keeps its own.
            try? await tokens.clear(ifStillStoring: token)
            throw OryClientError.sessionExpired
        }
    }

    public func logout() async throws {
        let token: String?
        do {
            token = try await tokens.token()
        } catch {
            try await clearToken()
            throw Self.storageError(error)
        }
        guard let token, !token.isEmpty else {
            // Not signed in — nothing to revoke or clear.
            return
        }

        // Revoke on the server so a leaked token cannot outlive sign-out. A token already
        // invalid server-side (sessionExpired) is treated as an already-completed
        // logout, not a failure. Any other failure is surfaced *after* the local token is
        // cleared, so the user is always signed out on this device.
        var revokeError: (any Error)?
        do {
            try await session.revokeSession(sessionToken: token)
        } catch OryClientError.sessionExpired {
        } catch {
            revokeError = error
        }

        try await clearToken()

        if let revokeError {
            throw revokeError
        }
    }

    private func clearToken() async throws {
        do {
            try await tokens.clear()
        } catch {
            throw Self.storageError(error)
        }
    }
}
