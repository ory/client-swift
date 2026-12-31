@testable import Ory

extension OryClientError {
    var isNotAuthenticated: Bool { if case .notAuthenticated = self { true } else { false } }
    var isSessionExpired: Bool { if case .sessionExpired = self { true } else { false } }
    var serverStatus: Int? { if case let .server(status, _, _) = self { status } else { nil } }
    var serverID: OryErrorID? { if case let .server(_, id, _) = self { id } else { nil } }
    var isDeviceAuthenticationUnavailable: Bool { if case .deviceAuthentication(.unavailable) = self { true } else { false } }
    var isDeviceAuthenticationNotEnrolled: Bool { if case .deviceAuthentication(.notEnrolled) = self { true } else { false } }
    var isDeviceAuthenticationInvalidPIN: Bool { if case .deviceAuthentication(.invalidPIN) = self { true } else { false } }
    var isDeviceAuthenticationPINRequired: Bool { if case .deviceAuthentication(.pinRequired) = self { true } else { false } }
    var isDeviceAuthenticationBiometricsUnavailable: Bool { if case .deviceAuthentication(.biometricsUnavailable) = self { true } else { false } }
    var isDeviceAuthenticationBiometricsChanged: Bool { if case .deviceAuthentication(.biometricsChanged) = self { true } else { false } }
    var isDeviceAuthenticationFailed: Bool { if case .deviceAuthentication(.failed) = self { true } else { false } }
    var isDeviceAuthenticationCancelled: Bool { if case .deviceAuthentication(.cancelled) = self { true } else { false } }
    var isSecondFactorRequired: Bool { if case .secondFactorRequired = self { true } else { false } }
    var isReauthenticationRequired: Bool { if case .reauthenticationRequired = self { true } else { false } }
}
