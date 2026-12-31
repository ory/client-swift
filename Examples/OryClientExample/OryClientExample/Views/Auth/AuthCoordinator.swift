import Combine
import Ory
import SwiftUI

nonisolated enum AuthPage: Hashable, Sendable {
    case login
    case pinLogin
    case biometricLogin
    case register
    case recovery
    /// `signedIn` is `true` when registration already signed the user in, so the app opens
    /// after the verification instead of the sign-in screen.
    case verification(OryVerificationHandle, signedIn: Bool)
    case accountCreated
}

@MainActor
final class AuthCoordinator: CoordinatorProtocol {

    typealias Page = AuthPage

    @Published var path = RouterPath<AuthPage>()

    /// Shared with every flow the coordinator builds.
    let client: OryClientProtocol

    private let onAuthenticated: (OrySession) -> Void
    private let onSessionStored: () -> Void

    init(
        client: OryClientProtocol,
        onAuthenticated: @escaping (OrySession) -> Void,
        onSessionStored: @escaping () -> Void
    ) {
        self.client = client
        self.onAuthenticated = onAuthenticated
        self.onSessionStored = onSessionStored
    }

    // MARK: - Routing

    func showLogin() {
        presentCover(.login, withNavigation: true)
    }

    func startSignIn() async {
        // A key that verifies its holder can sign in passwordlessly; anything else uses the password.
        switch try? await client.deviceEnrollment() {
        case .enrolled(.platform):
            presentCover(.biometricLogin, withNavigation: true)
        case .enrolled(.pin):
            presentCover(.pinLogin, withNavigation: true)
        default:
            presentCover(.login, withNavigation: true)
        }
    }

    func switchToPasswordLogin() {
        dismiss()
        presentCover(.login, withNavigation: true)
    }

    func showRegister() {
        presentCover(.register, withNavigation: true)
    }

    func showRecovery() {
        push(.recovery)
    }

    func didAuthenticate(_ session: OrySession) {
        onAuthenticated(session)
    }

    /// Recovery, and a registration that signs in before verification, store a token without
    /// a session the app shows. Let the root re-evaluate that session, including any
    /// second-factor requirement.
    func didStoreSession() {
        onSessionStored()
    }

    func showVerification(_ handle: OryVerificationHandle, signedIn: Bool = false) {
        push(.verification(handle, signedIn: signedIn))
    }

    func showAccountCreated() {
        push(.accountCreated)
    }

    func continueToLogin() {
        push(.login)
    }
}
