import Foundation
import Observation
import Ory

@MainActor
@Observable
final class RegistrationViewModel {

    enum State {
        case loading
        case form(OryFlow)
        case failed(String)
    }

    private(set) var state: State = .loading
    private(set) var isSubmitting = false
    private(set) var submitError: String?
    var values = OryFormValues()

    private let client: OryClientProtocol
    private let onSignedIn: (OrySession) -> Void
    private let onVerificationNeeded: (_ handle: OryVerificationHandle, _ signedIn: Bool) -> Void
    private let onAccountCreated: () -> Void
    private let onDismiss: () -> Void

    init(
        client: OryClientProtocol,
        onSignedIn: @escaping (OrySession) -> Void,
        onVerificationNeeded: @escaping (_ handle: OryVerificationHandle, _ signedIn: Bool) -> Void,
        onAccountCreated: @escaping () -> Void,
        onDismiss: @escaping () -> Void
    ) {
        self.client = client
        self.onSignedIn = onSignedIn
        self.onVerificationNeeded = onVerificationNeeded
        self.onAccountCreated = onAccountCreated
        self.onDismiss = onDismiss
    }

    func start() async {
        state = .loading
        submitError = nil
        values = OryFormValues()
        do {
            let flow = try await client.createRegistrationFlow()
            // OryClient cannot show a captcha, so a captcha-protected flow can never be submitted here.
            guard !flow.requiresCaptcha else { throw OryClientError.captchaRequired }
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
            switch try await client.submitRegistrationFlow(flow, values: values, pressing: action) {
            case let .success(result):
                route(result)
            case let .pending(nextFlow):
                apply(nextFlow)
            @unknown default:
                // A result added in a later OryClient release that this app does not handle yet.
                submitError = "This step isn't supported in this version of the app."
            }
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
            let flow = try await client.continueExpiredRegistrationFlow(replacementFlowID: replacementFlowID)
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

    func dismiss() {
        onDismiss()
    }

    /// Routes a successful registration. The branch depends on your project's settings:
    ///
    /// - **Verification on:** verify the address first, also when the user is already signed
    ///   in. A project that signs in verified addresses only would reject the next sign-in
    ///   otherwise.
    /// - **Sign in after registration on:** a session is issued (its token is already
    ///   stored) — go to the app, after the verification when there is one.
    /// - **Neither:** the account exists but the user still has to sign in.
    private func route(_ result: OryRegistrationResult) {
        if let verification = result.verification {
            onVerificationNeeded(verification, result.session != nil)
        } else if let session = result.session {
            onSignedIn(session.session)
        } else {
            onAccountCreated()
        }
    }

    private func apply(_ flow: OryFlow) {
        values = flow.makeValues(keeping: values)
        submitError = nil
        state = .form(flow)
    }
}

#if DEBUG
extension RegistrationViewModel {
    /// A view-only fixture: `.task` loads a sample flow (or fails when `failing` is set).
    static func preview(failing: Bool = false) -> RegistrationViewModel {
        var client = PreviewOryClient()
        if failing { client.createFlowError = .server(status: 500, id: nil, messages: []) }
        return RegistrationViewModel(client: client, onSignedIn: { _ in }, onVerificationNeeded: { _, _ in }, onAccountCreated: {}, onDismiss: {})
    }
}
#endif
