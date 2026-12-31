import DeviceCheck
import Foundation
import Testing
@testable import Ory

@Suite("App Attest error mapping")
struct AppAttestKeyAuthenticatorTests {

    @Test("an assertion with a key App Attest no longer has means this device is not enrolled")
    func invalidKeyAssertionIsNotEnrolled() {
        let error = OryAppAttestKeyAuthenticator.assertionError(DCError(.invalidKey))

        #expect(error == .deviceAuthentication(.notEnrolled))
    }

    @Test("an unavailable App Attest service is a retryable network error", arguments: [true, false])
    func serverUnavailableIsNetwork(duringAssertion: Bool) {
        let error = duringAssertion
            ? OryAppAttestKeyAuthenticator.assertionError(DCError(.serverUnavailable))
            : OryAppAttestKeyAuthenticator.attestationError(DCError(.serverUnavailable))

        guard case .network = error else {
            Issue.record("expected a network error, got \(error)")
            return
        }
    }

    @Test("an invalid new key during attestation is a failure, not a lost enrollment")
    func invalidKeyAttestationIsFailed() {
        let error = OryAppAttestKeyAuthenticator.attestationError(DCError(.invalidKey))

        guard case .deviceAuthentication(.failed) = error else {
            Issue.record("expected a device authentication failure, got \(error)")
            return
        }
    }

    @Test("other App Attest errors are failures", arguments: [DCError.Code.unknownSystemFailure, .featureUnsupported, .invalidInput])
    func otherErrorsAreFailed(code: DCError.Code) {
        let error = OryAppAttestKeyAuthenticator.assertionError(DCError(code))

        guard case .deviceAuthentication(.failed) = error else {
            Issue.record("expected a device authentication failure, got \(error)")
            return
        }
    }
}
