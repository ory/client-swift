import Foundation

extension OryClient: OrySettingsFlow {

    public func createSettingsFlow(options: OrySettingsFlowOptions) async throws -> OryFlow {
        let token = try await requireSessionToken()
        return try await observingPendingStep(of: token) {
            try await settings.createSettingsFlow(sessionToken: token)
        }
    }

    public func getSettingsFlow(id: String) async throws -> OryFlow {
        let token = try await requireSessionToken()
        return try await observingPendingStep(of: token) {
            try await settings.getSettingsFlow(id: id, sessionToken: token)
        }
    }

    public func submitSettingsFlow(
        _ flow: OryFlow,
        values: OryFormValues,
        pressing action: OryInputField
    ) async throws -> OryFlowResult<OrySettingsResult> {
        let token = try await requireSessionToken()
        let body = flow.makeBody(values: values, pressing: action)
        let outcome = try await observingPendingStep(of: token) {
            try await settings.submitSettings(url: body.url, fields: body.fields, sessionToken: token)
        }

        switch outcome {
        case let .completed(identity, verification):
            return .success(OrySettingsResult(
                identity: identity,
                changedMethod: action.group,
                verification: verification
            ))
        case let .pending(flow):
            return .pending(flow)
        }
    }
}
