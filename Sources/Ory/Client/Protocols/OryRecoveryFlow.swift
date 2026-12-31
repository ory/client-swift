import Foundation

/// Starting and submitting recovery flows — recovering access to an account with a code sent to
/// an email address or a phone number.
public protocol OryRecoveryFlow: Sendable {

    /// Starts a recovery flow.
    ///
    /// - Parameter options: How the flow starts. Call ``createRecoveryFlow()`` for the defaults.
    /// - Returns: A renderable recovery ``OryFlow``.
    /// - Throws: An ``OryClientError`` on network or server failure.
    func createRecoveryFlow(options: OryRecoveryFlowOptions) async throws -> OryFlow

    /// Fetches an existing recovery flow by id.
    ///
    /// Use it to show a flow again whose ``OryFlow/id`` you kept. To continue after
    /// ``OryClientError/flowExpired(replacementFlowID:)``, call
    /// ``continueExpiredRecoveryFlow(replacementFlowID:options:)`` instead.
    ///
    /// - Parameter id: The flow's id.
    /// - Returns: The renderable recovery ``OryFlow``.
    /// - Throws: ``OryClientError/flowExpired(replacementFlowID:)`` when that flow expired as
    ///   well, or another ``OryClientError`` on network or server failure.
    func getRecoveryFlow(id: String) async throws -> OryFlow

    /// Submits the user's input to a recovery flow.
    ///
    /// Recovery is multi-step, and Ory decides the steps. Each one returns
    /// ``OryFlowResult/pending(_:)`` with the flow to render next, so follow
    /// ``OryFlow/state`` and do not assume that every step appears:
    ///
    /// 1. ``OryFlowState/recoveryAwaitingAddress``: the user enters a recovery address of the
    ///    account.
    /// 2. ``OryFlowState/recoveryAwaitingAddressChoice``: the user picks where to send the code
    ///    from the account's masked addresses, ``OryFlow/recoveryAddressActions``. Skipped when
    ///    the account has no other address than the one entered.
    /// 3. ``OryFlowState/recoveryConfirmingAddress``: the user enters the picked address in full.
    ///    Skipped when they picked the address they entered in step 1.
    /// 4. ``OryFlowState/recoveryAwaitingCode``: the user enters the code.
    ///    ``OryFlow/resendCodeAction`` sends a new one.
    ///
    /// ``OryFlow/previousStepAction`` goes back from steps 3 and 4. Ory does not tell whether an
    /// address is right: an unknown one in step 1, or a wrong one in step 3, leads to step 4 as
    /// well, and no code arrives. So keep the way back visible there.
    ///
    /// A project that does not let the user choose the address has two steps instead:
    /// ``OryFlowState/chooseMethod`` asks for the email address and ``OryFlowState/sentEmail``
    /// for the code. New Ory Network projects use the four steps above. Rendering
    /// ``OryFlow/nodes`` and ``OryFlow/actions`` covers both.
    ///
    /// A wrong code returns the same step with
    /// ``OryUIMessage/ID/recoveryCodeInvalidOrAlreadyUsed``. After too many wrong codes the
    /// returned flow is a new one that starts at the address and says why in its
    /// ``OryFlow/messages``. The same happens when the code of a completed flow is sent again
    /// more than a few seconds later. A new code, "Back" or another code in a completed flow
    /// returns that flow in ``OryFlowState/passedChallenge`` with
    /// ``OryUIMessage/ID/recoveryCodeInvalidOrAlreadyUsed``; it cannot complete again, so start a
    /// new recovery flow.
    ///
    /// On success the user is signed into a privileged session — its token is stored for you —
    /// and ``OryFlowResult/success(_:)`` carries an ``OryRecoveryResult`` whose
    /// ``OryRecoveryResult/settings`` handle points to the settings flow for setting a new
    /// password.
    ///
    /// The project must enable the `use_continue_with_transitions` feature flag. Without it
    /// the server cannot hand the session to a native app, and the final step throws
    /// ``OryClientError/server(status:id:messages:)`` with status 422.
    ///
    /// - Parameters:
    ///   - flow: The flow from ``createRecoveryFlow()`` (or a prior `.pending`).
    ///   - values: The user's entries, from ``OryFlow/makeValues()``.
    ///   - action: The submit button the user pressed, from ``OryFlow/actions``.
    /// - Returns: ``OryFlowResult/success(_:)`` when recovered, or
    ///   ``OryFlowResult/pending(_:)`` for the next step.
    /// - Throws: An ``OryClientError`` on network or server failure.
    func submitRecoveryFlow(
        _ flow: OryFlow,
        values: OryFormValues,
        pressing action: OryInputField
    ) async throws -> OryFlowResult<OryRecoveryResult>
}

extension OryRecoveryFlow {

    /// Starts a recovery flow with default options.
    ///
    /// See ``createRecoveryFlow(options:)``.
    public func createRecoveryFlow() async throws -> OryFlow {
        try await createRecoveryFlow(options: OryRecoveryFlowOptions())
    }

    /// Continues a recovery flow that expired, with the flow to show next.
    ///
    /// Returns the replacement the server prepared. When it named none, or that replacement is gone
    /// as well, it creates a new flow with `options`.
    ///
    /// ```swift
    /// do {
    ///     result = try await client.submitRecoveryFlow(flow, values: values, pressing: action)
    /// } catch OryClientError.flowExpired(let replacementFlowID) {
    ///     flow = try await client.continueExpiredRecoveryFlow(replacementFlowID: replacementFlowID)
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
    ///   - options: The options you created the expired flow with.
    /// - Returns: The recovery ``OryFlow`` to render next.
    /// - Throws: An ``OryClientError`` on network or server failure.
    public func continueExpiredRecoveryFlow(
        replacementFlowID: String?,
        options: OryRecoveryFlowOptions = OryRecoveryFlowOptions()
    ) async throws -> OryFlow {
        try await successorOfExpiredFlow(
            replacementFlowID: replacementFlowID,
            get: getRecoveryFlow(id:),
            create: { try await createRecoveryFlow(options: options) }
        )
    }
}
