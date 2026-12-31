import Ory
import SwiftUI

struct AuthCoordinatorView: View {

    @StateObject private var coordinator: AuthCoordinator

    init(coordinator: @autoclosure @escaping () -> AuthCoordinator) {
        _coordinator = StateObject(wrappedValue: coordinator())
    }

    var body: some View {
        Router(
            $coordinator.path,
            withNavigation: false,
            root: {
                WelcomeView(
                    onSignIn: {
                        Task {
                            await coordinator.startSignIn()
                        }
                    },
                    onCreateAccount: { coordinator.showRegister() }
                )
            },
            destination: { page in
                switch page {
                case .login:
                    loginView
                case .pinLogin:
                    pinLoginView
                case .biometricLogin:
                    biometricLoginView
                case .register:
                    registerView
                case .recovery:
                    recoveryView
                case let .verification(handle, signedIn):
                    verificationView(handle, signedIn: signedIn)
                case .accountCreated:
                    AccountCreatedView(onSignIn: { coordinator.continueToLogin() })
                }
            }
        )
    }

    // MARK: - Flows

    private var loginView: some View {
        LoginView(
            viewModel: LoginViewModel(
                client: coordinator.client,
                onSignedIn: { session in coordinator.didAuthenticate(session) },
                onVerificationNeeded: { handle in coordinator.showVerification(handle) },
                onForgotPassword: { coordinator.showRecovery() },
                onDismiss: { coordinator.dismiss() }
            )
        )
    }

    private var recoveryView: some View {
        RecoveryView(
            viewModel: RecoveryViewModel(
                client: coordinator.client,
                onFinished: { coordinator.didStoreSession() }
            )
        )
    }

    private var pinLoginView: some View {
        PINLoginView(
            viewModel: PINLoginViewModel(
                client: coordinator.client,
                onSignedIn: { session in coordinator.didAuthenticate(session) }
            ),
            onDismiss: { coordinator.dismiss() },
            onUseDifferentAccount: { coordinator.switchToPasswordLogin() }
        )
    }

    private var biometricLoginView: some View {
        BiometricLoginView(
            viewModel: BiometricLoginViewModel(
                client: coordinator.client,
                onSignedIn: { session in coordinator.didAuthenticate(session) }
            ),
            onDismiss: { coordinator.dismiss() },
            onUseDifferentAccount: { coordinator.switchToPasswordLogin() }
        )
    }

    private var registerView: some View {
        RegistrationView(
            viewModel: RegistrationViewModel(
                client: coordinator.client,
                onSignedIn: { session in coordinator.didAuthenticate(session) },
                onVerificationNeeded: { handle, signedIn in coordinator.showVerification(handle, signedIn: signedIn) },
                onAccountCreated: { coordinator.showAccountCreated() },
                onDismiss: { coordinator.dismiss() }
            )
        )
    }

    /// A user who registered with a session enters the app after verification, or skips it;
    /// everyone else signs in.
    @ViewBuilder
    private func verificationView(_ handle: OryVerificationHandle, signedIn: Bool) -> some View {
        if signedIn {
            VerificationView(
                viewModel: VerificationViewModel(
                    client: coordinator.client,
                    existingFlowID: handle.flowID,
                    onVerified: { coordinator.didStoreSession() }
                ),
                successMessage: "Your address has been verified.",
                continueTitle: "Continue",
                onSkip: { coordinator.didStoreSession() }
            )
        } else {
            VerificationView(
                viewModel: VerificationViewModel(
                    client: coordinator.client,
                    existingFlowID: handle.flowID,
                    onVerified: { coordinator.continueToLogin() }
                )
            )
        }
    }
}

#if DEBUG
#Preview {
    AuthCoordinatorView(coordinator: AuthCoordinator(client: PreviewOryClient(), onAuthenticated: { _ in }, onSessionStored: {}))
}
#endif
