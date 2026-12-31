import Foundation
import Observation
import Ory

/// Drives the account-settings flow for the signed-in user (change password, update
/// profile, manage factors).
///
/// Like the other flows it is server-driven: ``OryClient`` returns the fields to render and
/// this view model submits them back. Two things are specific to settings: it requires a
/// signed-in session (``OryClient`` reads the stored token for you), and the session may not
/// be strong enough. A sensitive change on an old session throws
/// ``OryClientError/reauthenticationRequired``, and a project that requires the highest
/// assurance level throws ``OryClientError/secondFactorRequired`` for a session without the
/// account's second factor, for example right after recovery. The user is still signed in, so
/// the view model asks for a refresh or an AAL2 login and then retries the load or the change.
@MainActor
@Observable
final class SettingsViewModel {

    enum State {
        case loading
        case form(OryFlow)
        case verification(VerificationViewModel)
        case saved
        case failed(String)
    }

    private(set) var state: State = .loading
    private(set) var isSubmitting = false
    private(set) var submitError: String?
    var values = OryFormValues()
    /// The login shown before the settings flow loads or a change is retried.
    private(set) var confirmation: LoginViewModel?
    private var retryAfterConfirmation: (() async -> Void)?
    private var confirmationCancelledMessage = ""
    /// Counts confirmations, so a completion names the one it belongs to.
    private(set) var confirmationAttempt = 0

    private let client: OryClientProtocol
    private let existingFlowID: String?
    private let onPasswordChanged: (() -> Void)?

    /// An existing flow continues recovery. Only a successful password save calls
    /// `onPasswordChanged`; saving another settings section does not complete recovery.
    init(
        client: OryClientProtocol,
        existingFlowID: String? = nil,
        onPasswordChanged: (() -> Void)? = nil
    ) {
        self.client = client
        self.existingFlowID = existingFlowID
        self.onPasswordChanged = onPasswordChanged
    }

    func start() async {
        state = .loading
        submitError = nil
        values = OryFormValues()
        do {
            let flow = if let existingFlowID {
                try await client.getSettingsFlow(id: existingFlowID)
            } else {
                try await client.createSettingsFlow()
            }
            apply(flow)
        } catch OryClientError.flowExpired(let replacementFlowID) {
            // The flow recovery handed over expired before it was shown.
            await continueExpiredFlow(replacementFlowID: replacementFlowID)
        } catch OryClientError.secondFactorRequired {
            confirm(with: OryLoginFlowOptions(aal: .aal2)) { [weak self] in await self?.start() }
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
            switch try await client.submitSettingsFlow(flow, values: values, pressing: action) {
            case let .success(result):
                if let verification = result.verification {
                    state = .verification(VerificationViewModel(
                        client: client,
                        existingFlowID: verification.flowID,
                        onVerified: { [weak self] in self?.didSave(result) }
                    ))
                } else {
                    didSave(result)
                }
            case let .pending(nextFlow):
                apply(nextFlow)
            @unknown default:
                // A result added in a later OryClient release that this app does not handle yet.
                submitError = "This step isn't supported in this version of the app."
            }
        } catch OryClientError.flowExpired(let replacementFlowID) {
            await continueExpiredFlow(replacementFlowID: replacementFlowID)
        } catch OryClientError.reauthenticationRequired {
            // The session is too old for this change. The user stays signed in: confirm their
            // credential in a refresh login flow, then retry the same submit.
            confirm(with: OryLoginFlowOptions(refresh: true)) { [weak self] in
                await self?.submit(pressing: action)
            }
        } catch OryClientError.secondFactorRequired {
            confirm(with: OryLoginFlowOptions(aal: .aal2)) { [weak self] in
                await self?.submit(pressing: action)
            }
        } catch {
            submitError = error.localizedDescription
        }
    }

    /// The confirmation login of `attempt` succeeded; retry what needed it.
    func confirmed(attempt: Int) async {
        // A dismissed attempt's sign-in can still finish; it must not retry a later attempt's change.
        guard attempt == confirmationAttempt, let retry = retryAfterConfirmation else { return }
        retryAfterConfirmation = nil
        confirmation = nil
        await retry()
    }

    func cancelConfirmation() {
        guard confirmation != nil else { return }
        confirmation = nil
        retryAfterConfirmation = nil
        if case .form = state {
            submitError = confirmationCancelledMessage
        } else {
            state = .failed(confirmationCancelledMessage)
        }
    }

    private func confirm(with options: OryLoginFlowOptions, retry: @escaping () async -> Void) {
        retryAfterConfirmation = retry
        confirmationAttempt += 1
        let attempt = confirmationAttempt
        confirmationCancelledMessage = options.aal == .aal2
            ? "Your account settings need your second factor."
            : "This change needs you to confirm your password."
        confirmation = LoginViewModel(
            client: client,
            options: options,
            onSignedIn: { [weak self] _ in Task { await self?.confirmed(attempt: attempt) } },
            onForgotPassword: {},
            onDismiss: { [weak self] in self?.cancelConfirmation() }
        )
    }

    /// The user took too long. The client returns the flow to continue with: the replacement the
    /// server prepared, or a new one. The entries the user typed stay.
    private func continueExpiredFlow(replacementFlowID: String?) async {
        do {
            let flow = try await client.continueExpiredSettingsFlow(replacementFlowID: replacementFlowID)
            apply(flow)
            // The server's replacement says what happened; a new flow does not.
            if flow.id != replacementFlowID {
                submitError = OryClientError.flowExpired(replacementFlowID: nil).localizedDescription
            }
        } catch OryClientError.secondFactorRequired {
            confirm(with: OryLoginFlowOptions(aal: .aal2)) { [weak self] in
                await self?.continueExpiredFlow(replacementFlowID: replacementFlowID)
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

    private func didSave(_ result: OrySettingsResult) {
        state = .saved
        if result.changedMethod == .password {
            onPasswordChanged?()
        }
    }

    private func apply(_ flow: OryFlow) {
        values = flow.makeValues(keeping: values)
        submitError = nil
        state = .form(flow)
    }
}

#if DEBUG
extension SettingsViewModel {
    /// A view-only fixture: `.task` loads a sample flow (or fails when `failing` is set).
    static func preview(failing: Bool = false) -> SettingsViewModel {
        var client = PreviewOryClient()
        if failing { client.createFlowError = .server(status: 500, id: nil, messages: []) }
        return SettingsViewModel(client: client)
    }
}
#endif
