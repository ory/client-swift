import Ory
import SwiftUI

struct SettingsView: View {

    @State private var viewModel: SettingsViewModel
    private let preferredMethod: OryNodeGroup?

    /// `preferredMethod` opens a section first, for example the password after recovery.
    init(viewModel: SettingsViewModel, preferredMethod: OryNodeGroup? = nil) {
        _viewModel = State(wrappedValue: viewModel)
        self.preferredMethod = preferredMethod
    }

    var body: some View {
        Group {
            switch viewModel.state {
            case .loading:
                ProgressView()

            case let .form(flow):
                FlowFormView(
                    flow: flow,
                    values: $viewModel.values,
                    isSubmitting: viewModel.isSubmitting,
                    submitError: viewModel.submitError,
                    preferredMethod: preferredMethod
                ) { action in
                    Task { await viewModel.submit(pressing: action) }
                }

            case let .verification(verification):
                VerificationView(
                    viewModel: verification,
                    successMessage: "Your new address has been verified and your changes have been saved.",
                    continueTitle: "Back to settings"
                )

            case .saved:
                ContentUnavailableView {
                    Label("Saved", systemImage: "checkmark.seal.fill")
                } description: {
                    Text("Your changes have been saved.")
                } actions: {
                    Button("Make another change") { Task { await viewModel.start() } }
                }

            case let .failed(message):
                ContentUnavailableView {
                    Label("Something went wrong", systemImage: "exclamationmark.triangle")
                } description: {
                    Text(message)
                } actions: {
                    Button("Try again") { Task { await viewModel.start() } }
                }
            }
        }
        .navigationTitle("Account settings")
        .task { await viewModel.start() }
        .sheet(isPresented: Binding(
            get: { viewModel.confirmation != nil },
            set: { if !$0 { viewModel.cancelConfirmation() } }
        )) {
            if let confirmation = viewModel.confirmation {
                NavigationStack { LoginView(viewModel: confirmation) }
            }
        }
    }
}

#if DEBUG
#Preview("Form") {
    NavigationStack { SettingsView(viewModel: .preview()) }
}

#Preview("Failed") {
    NavigationStack { SettingsView(viewModel: .preview(failing: true)) }
}
#endif
