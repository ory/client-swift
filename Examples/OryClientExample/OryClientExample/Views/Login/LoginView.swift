import Ory
import SwiftUI

struct LoginView: View {

    @State private var viewModel: LoginViewModel

    init(viewModel: LoginViewModel) {
        _viewModel = State(wrappedValue: viewModel)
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
                    submitError: viewModel.submitError
                ) { action in
                    Task { await viewModel.submit(pressing: action) }
                }
                .safeAreaInset(edge: .top) {
                    // The second step of an identifier-first login has no identifier field.
                    if let identifier = flow.submittedIdentifier {
                        HStack {
                            Text("Signing in as \(identifier)")
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer()
                            Button("Use another account") { Task { await viewModel.start() } }
                                .disabled(viewModel.isSubmitting)
                        }
                        .font(.footnote)
                        .padding(.horizontal)
                        .padding(.vertical, 8)
                        .background(.bar)
                    }
                }
                .safeAreaInset(edge: .bottom) {
                    if viewModel.showsForgotPassword {
                        Button("Forgot password?") { viewModel.forgotPassword() }
                            .fontWeight(viewModel.emphasizesForgotPassword ? .semibold : .regular)
                            .padding()
                            .disabled(viewModel.isSubmitting)
                    }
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
        .navigationTitle(viewModel.confirmsSignedInUser ? "Verify it's you" : "Sign in")
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") { viewModel.dismiss() }
            }
        }
        .task { await viewModel.start() }
    }
}

#if DEBUG
#Preview("Form") {
    NavigationStack { LoginView(viewModel: .preview()) }
}

#Preview("Failed") {
    NavigationStack { LoginView(viewModel: .preview(failing: true)) }
}
#endif
