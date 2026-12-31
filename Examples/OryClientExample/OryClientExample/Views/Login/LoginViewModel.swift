import Foundation
import Observation
import Ory

@MainActor
@Observable
final class LoginViewModel {

    enum State {
        case loading
        case form(OryFlow)
        case failed(String)
    }

    private(set) var state: State = .loading
    private(set) var isSubmitting = false
    private(set) var submitError: String?
    private(set) var offersPasswordRecovery = true
    var values = OryFormValues()

    private let client: OryClientProtocol
    private let options: OryLoginFlowOptions
    private let onSignedIn: (OrySession) -> Void
    private let onVerificationNeeded: ((OryVerificationHandle) -> Void)?
    private let onForgotPassword: () -> Void
    private let onDismiss: () -> Void

    /// `options` selects the kind of login: the default signs a user in, while
    /// `OryLoginFlowOptions(refresh: true)` re-authenticates and `OryLoginFlowOptions(aal: .aal2)`
    /// asks for a second factor — both for the user who is already signed in.
    /// `onVerificationNeeded` opens address verification when the project refuses to sign in an
    /// unverified address.
    init(
        client: OryClientProtocol,
        options: OryLoginFlowOptions = OryLoginFlowOptions(),
        onSignedIn: @escaping (OrySession) -> Void,
        onVerificationNeeded: ((OryVerificationHandle) -> Void)? = nil,
        onForgotPassword: @escaping () -> Void,
        onDismiss: @escaping () -> Void
    ) {
        self.client = client
        self.options = options
        self.onSignedIn = onSignedIn
        self.onVerificationNeeded = onVerificationNeeded
        self.onForgotPassword = onForgotPassword
        self.onDismiss = onDismiss
    }

    func start() async {
        state = .loading
        submitError = nil
        values = OryFormValues()
        // The project's settings can change at any time, so they are loaded with every flow.
        // A self-hosted Kratos has no Ory Elements configuration, so the screen keeps its
        // defaults when the configuration cannot be loaded.
        async let configuration = try? client.elementsConfiguration()
        do {
            let flow = try await client.createLoginFlow(options: options)
            // OryClient cannot show a captcha, so a captcha-protected flow can never be submitted here.
            guard !flow.requiresCaptcha else { throw OryClientError.captchaRequired }
            offersPasswordRecovery = await configuration?.recoveryEnabled ?? true
            apply(flow)
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    func submit(pressing action: OryInputField) async {
        guard case let .form(flow) = state, !isSubmitting else { return }
        isSubmitting = true
        submitError = nil
        defer { isSubmitting = false }
        do {
            switch try await client.submitLoginFlow(flow, values: values, pressing: action) {
            case let .success(result):
                // `result.verification` and `result.secondFactorEnrollment` name a next screen when
                // the project's login hooks ask for one. This example goes straight to the app.
                onSignedIn(result.session)
            case let .pending(nextFlow):
                apply(nextFlow)
            @unknown default:
                // A result added in a later OryClient release that this app does not handle yet.
                submitError = "This step isn't supported in this version of the app."
            }
        } catch let OryClientError.addressVerificationRequired(verification) where onVerificationNeeded != nil {
            // The password was right, but the project signs in verified addresses only. The
            // server already sent a code; verify, then sign in again.
            onVerificationNeeded?(verification)
        } catch OryClientError.flowExpired(let replacementFlowID) {
            await continueExpiredFlow(replacementFlowID: replacementFlowID)
        } catch {
            submitError = error.localizedDescription
        }
    }

    /// The user took too long. The client returns the flow to continue with: the replacement the
    /// server prepared, or a new one. The entries the user typed stay.
    private func continueExpiredFlow(replacementFlowID: String?) async {
        do {
            let flow = try await client.continueExpiredLoginFlow(replacementFlowID: replacementFlowID, options: options)
            guard !flow.requiresCaptcha else {
                state = .failed(OryClientError.captchaRequired.localizedDescription)
                return
            }
            apply(flow)
            // The server's replacement says what happened; a new flow does not.
            if flow.id != replacementFlowID {
                submitError = OryClientError.flowExpired(replacementFlowID: nil).localizedDescription
            }
        } catch {
            submitError = error.localizedDescription
        }
    }

    /// Re-authentication and second-factor flows confirm the signed-in user instead of signing
    /// someone in, so the screen is titled differently and offers no password recovery.
    var confirmsSignedInUser: Bool {
        options.refresh || options.aal == .aal2
    }

    /// "Forgot password?" shows only when the project allows recovery.
    var showsForgotPassword: Bool {
        !confirmsSignedInUser && offersPasswordRecovery
    }

    /// After a wrong identifier or password the server re-renders the flow with message
    /// `invalidCredentials`. The screen then points the user at password recovery.
    var emphasizesForgotPassword: Bool {
        guard showsForgotPassword, case let .form(flow) = state else { return false }
        return flow.messages.contains { $0.id == .invalidCredentials }
    }

    func forgotPassword() {
        onForgotPassword()
    }

    func dismiss() {
        onDismiss()
    }

    private func apply(_ flow: OryFlow) {
        values = flow.makeValues(keeping: values)
        submitError = nil
        state = .form(flow)
    }
}

#if DEBUG
extension LoginViewModel {
    /// A view-only fixture: `.task` loads a sample flow (or fails when `failing` is set).
    static func preview(failing: Bool = false) -> LoginViewModel {
        var client = PreviewOryClient()
        if failing { client.createFlowError = .server(status: 500, id: nil, messages: []) }
        return LoginViewModel(client: client, onSignedIn: { _ in }, onForgotPassword: {}, onDismiss: {})
    }
}
#endif
