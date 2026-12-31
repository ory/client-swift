import Foundation

/// The production repository for the session, login, registration, verification, recovery,
/// and settings flows.
///
/// Sends typed ``FrontendRequest``s through a ``FrontendGateway`` and maps the resulting
/// DTOs to domain models, so status handling and mapping can be unit tested with a client
/// that returns canned responses. Per-flow operations live in the `LiveFrontendRepository+*`
/// files. Device authentication is a separate repository (``LiveDeviceAuthnRepository``).
struct LiveFrontendRepository: ElementsConfigurationRepository, SessionRepository, LoginRepository, RegistrationRepository, VerificationRepository, RecoveryRepository, SettingsRepository {
    let gateway: FrontendGateway
}

extension LiveFrontendRepository {

    /// Kratos answers a submit without a solved captcha with HTTP 400 and the flow carrying
    /// message 4000038, so returning it as pending would let the user retry forever.
    func rejectingCaptcha(_ flow: OryFlow) throws -> OryFlow {
        if flow.messages.contains(where: { $0.id == .captchaFailed }) {
            throw OryClientError.captchaRequired
        }
        return flow
    }
}
