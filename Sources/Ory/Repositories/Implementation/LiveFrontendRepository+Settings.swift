import Foundation
import _OryGeneratedAPI

extension LiveFrontendRepository {

    private static let updateSuccessMessage: Int64 = 1_050_001

    func createSettingsFlow(sessionToken: String) async throws -> OryFlow {
        let response = try await gateway.send(CreateSettingsFlowRequest(sessionToken: sessionToken))
        return FlowMapper.settings(try gateway.decoded(response))
    }

    func getSettingsFlow(id: String, sessionToken: String) async throws -> OryFlow {
        let response = try await gateway.send(GetSettingsFlowRequest(id: id, sessionToken: sessionToken))
        return FlowMapper.settings(try gateway.decoded(response))
    }

    func submitSettings(url submitURL: URL, fields: [String: String], sessionToken: String) async throws -> SettingsOutcome {
        let response = try await gateway.send(
            SubmitSettingsRequest(actionURL: submitURL, fields: fields, sessionToken: sessionToken)
        )

        switch response.status {
        case 200..<300:
            let dto = try response.decode(OrySDKAPI.SettingsFlow.self)
            if let verification = ContinuationMapper.map(dto.continueWith).verification {
                return .completed(IdentityMapper.flatMap(dto.identity), verification: verification)
            }
            // A flow keeps the success state after its first saved change, so only the success
            // message, which the server adds to the submit that saved, marks this one as saved.
            if dto.state == .success, dto.ui.messages?.contains(where: { $0.id == Self.updateSuccessMessage }) == true {
                return .completed(IdentityMapper.flatMap(dto.identity))
            }
            return .pending(FlowMapper.settings(dto))
        case 400:
            return .pending(FlowMapper.settings(try gateway.decodedFlow(response, as: OrySDKAPI.SettingsFlow.self)))
        default:
            // A change that needs a fresher session surfaces here as
            // ``OryClientError/reauthenticationRequired`` via the gateway's error mapping.
            throw gateway.error(from: response)
        }
    }
}
