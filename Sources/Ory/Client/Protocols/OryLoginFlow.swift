import Foundation

/// Starting and submitting login flows.
public protocol OryLoginFlow: Sendable {

    /// Starts a login flow.
    ///
    /// The returned ``OryFlow`` describes the fields Ory wants you to show — which
    /// depend on your project's configuration (password, one-time code, …). Render its
    /// ``OryFlow/nodes`` and ``OryFlow/actions``, then call
    /// ``submitLoginFlow(_:values:pressing:)``.
    ///
    /// - Parameter options: How the flow starts. Call ``createLoginFlow()`` for the defaults.
    /// - Returns: A renderable login ``OryFlow``.
    /// - Throws: An ``OryClientError`` on network or server failure.
    func createLoginFlow(options: OryLoginFlowOptions) async throws -> OryFlow

    /// Fetches an existing login flow by id.
    ///
    /// Use it to show a flow again whose ``OryFlow/id`` you kept. To continue after
    /// ``OryClientError/flowExpired(replacementFlowID:)``, call
    /// ``continueExpiredLoginFlow(replacementFlowID:options:)`` instead.
    ///
    /// - Parameter id: The flow's id.
    /// - Returns: The renderable login ``OryFlow``.
    /// - Throws: ``OryClientError/flowExpired(replacementFlowID:)`` when that flow expired as
    ///   well, or another ``OryClientError`` on network or server failure.
    func getLoginFlow(id: String) async throws -> OryFlow

    /// Submits the user's input to a login flow.
    ///
    /// Pass the ``OryFormValues`` the user filled in and the action button they
    /// pressed. Hidden fields (CSRF tokens, nonces, internal state) are included
    /// automatically.
    ///
    /// ```swift
    /// var values = flow.makeValues()
    /// values[.identifier] = email
    /// values[.password] = password
    /// let result = try await client.submitLoginFlow(flow, values: values, pressing: action)
    /// ```
    ///
    /// A wrong identifier or password is not an error. The call returns `.pending` with the
    /// reason in the flow's messages, so render the flow again:
    ///
    /// ```swift
    /// if case let .pending(next) = result,
    ///    let wrongCredentials = next.messages.first(where: { $0.id == .invalidCredentials }) {
    ///     passwordError = wrongCredentials.text
    /// }
    /// ```
    ///
    /// - Parameters:
    ///   - flow: The flow returned by ``createLoginFlow()`` (or a prior `.pending`).
    ///   - values: The user's entries, from ``OryFlow/makeValues()``.
    ///   - action: The submit button the user pressed, from ``OryFlow/actions``.
    /// - Returns: ``OryFlowResult/success(_:)`` with an ``OryLoginResult`` (the token is
    ///   stored for you; check it for a verification or second-factor step), or
    ///   ``OryFlowResult/pending(_:)`` to re-render, for example with message
    ///   ``OryUIMessage/ID/invalidCredentials`` after a wrong password.
    /// - Throws: ``OryClientError/addressVerificationRequired(_:)`` when the project requires a
    ///   verified address before sign-in, or another ``OryClientError`` on network, storage, or
    ///   server failure.
    func submitLoginFlow(
        _ flow: OryFlow,
        values: OryFormValues,
        pressing action: OryInputField
    ) async throws -> OryFlowResult<OryLoginResult>
}

extension OryLoginFlow {

    /// Starts a login flow with default options.
    ///
    /// See ``createLoginFlow(options:)``.
    public func createLoginFlow() async throws -> OryFlow {
        try await createLoginFlow(options: OryLoginFlowOptions())
    }

    /// Continues a login flow that expired, with the flow to show next.
    ///
    /// Returns the replacement the server prepared. When it named none, that replacement is gone as
    /// well, or it is not the re-authentication that `options` ask for, it creates a new flow with
    /// `options`.
    ///
    /// ```swift
    /// do {
    ///     result = try await client.submitLoginFlow(flow, values: values, pressing: action)
    /// } catch OryClientError.flowExpired(let replacementFlowID) {
    ///     flow = try await client.continueExpiredLoginFlow(
    ///         replacementFlowID: replacementFlowID,
    ///         options: options // The options you created the expired flow with.
    ///     )
    ///     values = flow.makeValues(keeping: values)
    /// }
    /// ```
    ///
    /// The replacement says in its ``OryFlow/messages`` that the previous attempt took too long. A
    /// new flow does not: when the returned ``OryFlow/id`` is not `replacementFlowID`, show the
    /// error's `localizedDescription` yourself.
    ///
    /// - Parameters:
    ///   - replacementFlowID: The id from ``OryClientError/flowExpired(replacementFlowID:)``.
    ///   - options: The options you created the expired flow with. Leave them out only for a
    ///     regular sign-in.
    /// - Returns: The login ``OryFlow`` to render next.
    /// - Throws: ``OryClientError/notAuthenticated`` when `options` belong to a signed-in user and
    ///   no session is stored, or another ``OryClientError`` on network or server failure.
    public func continueExpiredLoginFlow(
        replacementFlowID: String?,
        options: OryLoginFlowOptions = OryLoginFlowOptions()
    ) async throws -> OryFlow {
        try await successorOfExpiredFlow(
            replacementFlowID: replacementFlowID,
            get: getLoginFlow(id:),
            create: { try await createLoginFlow(options: options) },
            keepsOptions: { $0.isRefresh == options.refresh }
        )
    }
}
