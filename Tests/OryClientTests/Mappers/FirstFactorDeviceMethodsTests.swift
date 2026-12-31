import Foundation
import Testing
@testable import Ory

@Suite("OryFlow first-factor device methods")
struct FirstFactorDeviceMethodsTests {

    private func loginFlow(from data: Data) async throws -> OryFlow {
        let network = MockHTTPClient(data: data, statusCode: 200)
        let repository = LiveFrontendRepository(gateway: FrontendGateway(client: network))
        return try await repository.createLoginFlow(options: OryLoginFlowOptions(), sessionToken: nil)
    }

    @Test("Given an options node that lists PIN and platform keys for iOS, when the flow is mapped, then PIN and biometric sign-in are first factors")
    func mapsIOSList() async throws {
        let flow = try await loginFlow(from: Fixture.loginFlowDeviceAuthnFirstFactor)

        #expect(flow.firstFactorDeviceMethods == [.pin, .biometric])
    }

    @Test("Given a device flow without the options node, when the flow is mapped, then no device method is a first factor")
    func missingListMeansNone() async throws {
        let flow = try await loginFlow(from: Fixture.loginFlowDeviceAuthn)

        #expect(flow.firstFactorDeviceMethods.isEmpty)
    }

    @Test("Given a flow without device authentication, when it is mapped, then no device method is a first factor")
    func noDeviceAuthn() async throws {
        let flow = try await loginFlow(from: Fixture.loginFlow)

        #expect(flow.firstFactorDeviceMethods.isEmpty)
    }

    @Test("Given an options node without a list, when it is read, then there is no list", arguments: [
        nil,
        "{}",
        "{\"first_factor_user_verification\":null}",
        "not json",
    ] as [String?])
    func noList(options: String?) {
        #expect(DeviceAuthnOptionsMapper.firstFactorMethods(options: options) == nil)
    }

    @Test("Given a list that admits no iOS key, when it is read, then it is an empty list", arguments: [
        "{\"first_factor_user_verification\":{\"iOS\":[],\"Android\":[]}}",
        "{\"first_factor_user_verification\":{\"Android\":[\"pin\",\"platform\"]}}",
        "{\"first_factor_user_verification\":{\"iOS\":[\"some_future_verification\"]}}",
    ])
    func emptyList(options: String) {
        #expect(DeviceAuthnOptionsMapper.firstFactorMethods(options: options) == [])
    }

    @Test("Given a list with the iOS PIN only, when it is read, then only PIN keys are first factors")
    func pinOnlyList() {
        let options = "{\"first_factor_user_verification\":{\"iOS\":[\"pin\"],\"Android\":[\"pin\",\"platform\"]}}"

        #expect(DeviceAuthnOptionsMapper.firstFactorMethods(options: options) == [.pin])
    }

    @Test("Given a flow built for previews, when it lists methods, then it keeps them")
    func publicInitializer() {
        let flow = OryFlow(id: "preview", kind: .login, firstFactorDeviceMethods: [.pin])

        #expect(flow.firstFactorDeviceMethods == [.pin])
    }
}
