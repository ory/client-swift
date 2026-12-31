/// The flow that continues an expired one: the replacement the server named, or a new flow when it
/// named none, the replacement is gone, or `keepsOptions` rejects it.
///
/// A failure that a new flow would hit as well, such as no connection, a rate limit or a server
/// outage, is thrown without a second request.
func successorOfExpiredFlow(
    replacementFlowID: String?,
    get: (String) async throws -> OryFlow,
    create: () async throws -> OryFlow,
    keepsOptions: (OryFlow) -> Bool = { _ in true }
) async throws -> OryFlow {
    guard let replacementFlowID else { return try await create() }
    do {
        let replacement = try await get(replacementFlowID)
        if keepsOptions(replacement) { return replacement }
    } catch OryClientError.flowExpired {
    } catch let OryClientError.server(status, _, _) where (400..<500).contains(status) {}
    return try await create()
}
