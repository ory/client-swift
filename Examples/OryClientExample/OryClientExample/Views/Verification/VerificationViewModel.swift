import Foundation
import Observation
import Ory

@MainActor
@Observable
final class VerificationViewModel {

    enum State {
        case loading
        case form(OryFlow)
        case verified
        case failed(String)
    }

    private(set) var state: State = .loading
    private(set) var isSubmitting = false
    private(set) var submitError: String?
    var values = OryFormValues()

    private let client: OryClientProtocol
    private let existingFlowID: String?
    private let onVerified: () -> Void

    init(
        client: OryClientProtocol,
        existingFlowID: String? = nil,
        onVerified: @escaping () -> Void
    ) {
        self.client = client
        self.existingFlowID = existingFlowID
        self.onVerified = onVerified
    }

    func start() async {
        state = .loading
        submitError = nil
        values = OryFormValues()
        do {
            let flow = if let existingFlowID {
                try await client.getVerificationFlow(id: existingFlowID)
            } else {
                try await client.createVerificationFlow()
            }
            // OryClient cannot show a captcha, so a captcha-protected flow can never be submitted here.
            guard !flow.requiresCaptcha else { throw OryClientError.captchaRequired }
            apply(flow)
        } catch OryClientError.flowExpired(let replacementFlowID) {
            // The flow another screen handed over expired before it was shown.
            await continueExpiredFlow(replacementFlowID: replacementFlowID)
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
            switch try await client.submitVerificationFlow(flow, values: values, pressing: action) {
            case .success:
                state = .verified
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
            let flow = try await client.continueExpiredVerificationFlow(replacementFlowID: replacementFlowID)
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
            show(error)
        }
    }

    /// Shows `error` on the form, or in its place when no flow loaded yet.
    private func show(_ error: any Error) {
        if case .form = state {
            submitError = error.localizedDescription
        } else {
            state = .failed(error.localizedDescription)
        }
    }

    /// Continue once the address is verified. With "sign in after registration" off no
    /// session exists yet, so the caller routes the user to sign-in.
    func finish() {
        onVerified()
    }

    private func apply(_ flow: OryFlow) {
        values = flow.makeValues(keeping: values)
        submitError = nil
        state = .form(flow)
    }
}

#if DEBUG
extension VerificationViewModel {
    /// A view-only fixture: `.task` loads a sample flow (or fails when `failing` is set).
    static func preview(failing: Bool = false) -> VerificationViewModel {
        var client = PreviewOryClient()
        if failing { client.createFlowError = .server(status: 500, id: nil, messages: []) }
        return VerificationViewModel(client: client, onVerified: {})
    }
}
#endif
