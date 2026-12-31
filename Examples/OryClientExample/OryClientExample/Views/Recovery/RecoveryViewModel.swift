import Foundation
import Observation
import Ory

/// Drives the account-recovery flow (recover access with a code).
///
/// Recovery is a server-driven, multi-step flow, so this view model mirrors the login and
/// verification ones: it renders whatever fields ``OryClient`` returns and submits them
/// back, re-rendering on each `.pending` step. The project decides the steps: enter an address,
/// choose one of the account's masked addresses, enter it in full, then enter the code; or only
/// the email address and the code. Ory leaves out the steps it does not need, so nothing here
/// depends on their order.
///
/// On success ``OryClient`` has already stored the privileged session token for you, and
/// ``OryRecoveryResult/settings`` points to the settings flow where the user sets a new
/// password. Setting the new password is a settings flow, handled by its own screen.
@MainActor
@Observable
final class RecoveryViewModel {

    enum State {
        case loading
        case form(OryFlow)
        case settings(SettingsViewModel)
        case recovered
        case failed(String)
    }

    private(set) var state: State = .loading
    private(set) var isSubmitting = false
    private(set) var submitError: String?
    var values = OryFormValues()

    private let client: OryClientProtocol
    private let onFinished: () -> Void

    init(client: OryClientProtocol, onFinished: @escaping () -> Void) {
        self.client = client
        self.onFinished = onFinished
    }

    func start() async {
        state = .loading
        submitError = nil
        values = OryFormValues()
        do {
            let flow = try await client.createRecoveryFlow()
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
            switch try await client.submitRecoveryFlow(flow, values: values, pressing: action) {
            case let .success(result):
                if let settings = result.settings {
                    state = .settings(SettingsViewModel(
                        client: client,
                        existingFlowID: settings.flowID,
                        onPasswordChanged: { [weak self] in self?.state = .recovered }
                    ))
                } else {
                    state = .recovered
                }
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
            let flow = try await client.continueExpiredRecoveryFlow(replacementFlowID: replacementFlowID)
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

    func finish() {
        guard case .recovered = state else { return }
        onFinished()
    }

    private func apply(_ flow: OryFlow) {
        values = flow.makeValues(keeping: values)
        submitError = nil
        state = .form(flow)
    }
}

#if DEBUG
extension RecoveryViewModel {
    /// A view-only fixture: `.task` loads a sample flow (or fails when `failing` is set).
    static func preview(failing: Bool = false) -> RecoveryViewModel {
        var client = PreviewOryClient()
        if failing { client.createFlowError = .server(status: 500, id: nil, messages: []) }
        return RecoveryViewModel(client: client, onFinished: {})
    }
}
#endif
