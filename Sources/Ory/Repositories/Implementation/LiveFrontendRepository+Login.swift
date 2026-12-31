import Foundation
import _OryGeneratedAPI

extension LiveFrontendRepository {

    func createLoginFlow(options: OryLoginFlowOptions, sessionToken: String?) async throws -> OryFlow {
        let response = try await gateway.send(
            CreateLoginFlowRequest(refresh: options.refresh, aal: options.aal, sessionToken: sessionToken)
        )
        return FlowMapper.login(try gateway.decoded(response))
    }

    func getLoginFlow(id: String) async throws -> OryFlow {
        let response = try await gateway.send(GetLoginFlowRequest(id: id))
        return FlowMapper.login(try gateway.decoded(response))
    }

    func submitLogin(url submitURL: URL, fields: [String: String], sessionToken: String?) async throws -> LoginSubmissionOutcome {
        let response = try await gateway.send(
            SubmitLoginRequest(actionURL: submitURL, fields: fields, sessionToken: sessionToken)
        )

        switch response.status {
        case 200..<300:
            let dto = try response.success()
            return .success(
                session: SessionMapper.flatMap(dto.session),
                token: dto.sessionToken,
                continuation: ContinuationMapper.map(dto.continueWith)
            )
        case 400:
            let dto = try gateway.decodedFlow(response, as: OrySDKAPI.LoginFlow.self)
            return .pending(try rejectingCaptcha(FlowMapper.login(dto)))
        default:
            throw gateway.error(from: response)
        }
    }
}
