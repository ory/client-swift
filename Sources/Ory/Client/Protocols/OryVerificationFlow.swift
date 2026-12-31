import Foundation

/// Starting, fetching, and submitting verification flows.
public protocol OryVerificationFlow: Sendable {

    /// Starts a verification flow (to verify an email or phone).
    ///
    /// - Parameter options: How the flow starts. Call ``createVerificationFlow()`` for the defaults.
    /// - Returns: A renderable verification ``OryFlow``.
    /// - Throws: An ``OryClientError`` on network or server failure.
    func createVerificationFlow(options: OryVerificationFlowOptions) async throws -> OryFlow

    /// Fetches an existing verification flow by id — for example the one a registration
    /// surfaced in ``OryRegistrationResult/verification``.
    ///
    /// - Parameter id: The ``OryVerificationHandle/flowID``.
    /// - Returns: The renderable verification ``OryFlow``.
    /// - Throws: ``OryClientError/flowExpired(replacementFlowID:)`` when the flow expired — continue
    ///   with ``continueExpiredVerificationFlow(replacementFlowID:options:)`` — or another
    ///   ``OryClientError`` on network or server failure.
    func getVerificationFlow(id: String) async throws -> OryFlow

    /// Submits the user's input to a verification flow.
    ///
    /// Verification is multi-step: submitting the address sends a code, and submitting
    /// the code verifies it. Each step returns ``OryFlowResult/pending(_:)`` to
    /// re-render (now showing the code field, or messages); a completed verification
    /// returns ``OryFlowResult/success(_:)``.
    ///
    /// - Parameters:
    ///   - flow: The flow from ``createVerificationFlow()`` / ``getVerificationFlow(id:)``
    ///     (or a prior `.pending`).
    ///   - values: The user's entries, from ``OryFlow/makeValues()``.
    ///   - action: The submit button the user pressed, from ``OryFlow/actions``.
    /// - Returns: ``OryFlowResult/success(_:)`` when verified, or
    ///   ``OryFlowResult/pending(_:)`` for the next step.
    /// - Throws: An ``OryClientError`` on network or server failure.
    func submitVerificationFlow(
        _ flow: OryFlow,
        values: OryFormValues,
        pressing action: OryInputField
    ) async throws -> OryFlowResult<OryVerificationResult>
}

extension OryVerificationFlow {

    /// Starts a verification flow with default options.
    ///
    /// See ``createVerificationFlow(options:)``.
    public func createVerificationFlow() async throws -> OryFlow {
        try await createVerificationFlow(options: OryVerificationFlowOptions())
    }

    /// Continues a verification flow that expired, with the flow to show next.
    ///
    /// Returns the replacement the server prepared. When it named none, or that replacement is gone
    /// as well, it creates a new flow with `options`.
    ///
    /// ```swift
    /// do {
    ///     flow = try await client.getVerificationFlow(id: verification.flowID)
    /// } catch OryClientError.flowExpired(let replacementFlowID) {
    ///     // The user opened the verification too late.
    ///     flow = try await client.continueExpiredVerificationFlow(replacementFlowID: replacementFlowID)
    /// }
    /// ```
    ///
    /// The replacement says in its ``OryFlow/messages`` that the previous attempt took too long. A
    /// new flow does not: when the returned ``OryFlow/id`` is not `replacementFlowID`, show the
    /// error's `localizedDescription` yourself.
    ///
    /// - Parameters:
    ///   - replacementFlowID: The id from ``OryClientError/flowExpired(replacementFlowID:)``.
    ///   - options: The options you created the expired flow with.
    /// - Returns: The verification ``OryFlow`` to render next.
    /// - Throws: An ``OryClientError`` on network or server failure.
    public func continueExpiredVerificationFlow(
        replacementFlowID: String?,
        options: OryVerificationFlowOptions = OryVerificationFlowOptions()
    ) async throws -> OryFlow {
        try await successorOfExpiredFlow(
            replacementFlowID: replacementFlowID,
            get: getVerificationFlow(id:),
            create: { try await createVerificationFlow(options: options) }
        )
    }
}
