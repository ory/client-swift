import Ory
import SwiftUI
import UniformTypeIdentifiers

/// Renders any server-driven Ory flow — inputs from `flow.nodes`, buttons from
/// `flow.actions`, messages — so login and registration reuse one view. `OryClient`
/// stays UI-agnostic; this is the glue an integrator writes once.
///
/// When the flow offers several methods (`flow.availableMethods`, for example a password and a
/// one-time code), a picker shows one method at a time: the shared fields such as the
/// identifier stay visible, and only the chosen method's fields and buttons are added.
struct FlowFormView: View {

    let flow: OryFlow
    @Binding var values: OryFormValues
    let isSubmitting: Bool
    let submitError: String?
    /// Shown first when the flow does not name a method, for example the password after recovery.
    var preferredMethod: OryNodeGroup?
    let onSubmit: (OryInputField) -> Void

    @State private var selectedMethod: OryNodeGroup?

    /// Device authentication signs with this device's key, so the app offers it on its own
    /// screens (`loginWithDevice`, `authenticateWithDevice`) instead of in the generic form.
    /// Social sign-in and SSO continue in a browser (`browserLocationChangeRequired`), which this
    /// app does not handle, and OryClient cannot complete passkeys, security keys, captchas, or
    /// magic links, so none of their fields are shown.
    private static let hiddenGroups: Set<OryNodeGroup> = [
        .deviceAuthn, .oidc, .saml, .passkey, .webauthn, .captcha, .link,
    ]

    private var methods: [OryNodeGroup] {
        flow.availableMethods.filter { !Self.hiddenGroups.contains($0) }
    }

    private var activeMethod: OryNodeGroup? {
        Self.shownMethod(in: methods, selected: selectedMethod, active: flow.activeMethod, preferred: preferredMethod)
    }

    /// The user's choice, then the method the flow is in, then `preferred`, then the first method.
    static func shownMethod(
        in methods: [OryNodeGroup],
        selected: OryNodeGroup?,
        active: OryNodeGroup?,
        preferred: OryNodeGroup?
    ) -> OryNodeGroup? {
        [selected, active, preferred].compactMap { $0 }.first { methods.contains($0) } ?? methods.first
    }

    /// A node or action is shown when it is shared, or belongs to the chosen method.
    private func isShown(_ group: OryNodeGroup) -> Bool {
        guard !Self.hiddenGroups.contains(group) else { return false }
        return !methods.contains(group) || methods.count == 1 || group == activeMethod
    }

    var body: some View {
        Form {
            if let submitError {
                Section {
                    Text(submitError).foregroundStyle(.red)
                }
            }

            if !flow.messages.isEmpty {
                Section {
                    ForEach(flow.messages, id: \.id) { message in
                        Text(message.localizedText)
                            .foregroundStyle(message.kind == .error ? .red : .primary)
                    }
                }
            }

            if methods.count > 1 {
                Section {
                    Picker("Method", selection: Binding(get: { activeMethod }, set: { selectedMethod = $0 })) {
                        ForEach(methods, id: \.self) { method in
                            Text(methodTitle(method)).tag(Optional(method))
                        }
                    }
                    .pickerStyle(.segmented)
                }
            }

            Section {
                ForEach(flow.nodes.filter { isShown($0.group) }) { node in
                    row(for: node)
                }
            }

            // Recovery asks where to send the code when the account has several addresses. The
            // labels are masked, for example al****@example.com.
            if !flow.recoveryAddressActions.isEmpty {
                Section {
                    ForEach(flow.recoveryAddressActions, id: \.self) { address in
                        let title = actionTitle(for: address)
                        Button { onSubmit(address) } label: {
                            Label(title, systemImage: title.contains("@") ? "envelope" : "message")
                        }
                        .disabled(address.isDisabled)
                    }
                }
            }

            Section {
                ForEach(flow.actions.filter { isShown($0.group) && $0.name != .recoverySelectAddress }, id: \.self) { action in
                    Button(actionTitle(for: action)) { onSubmit(action) }
                        .disabled(action.isDisabled)
                }
            }
        }
        .disabled(isSubmitting)
        .overlay {
            if isSubmitting {
                ProgressView().controlSize(.large)
            }
        }
    }

    private func methodTitle(_ method: OryNodeGroup) -> String {
        switch method {
        case .password: "Password"
        case .code: "Email code"
        case .totp: "Authenticator"
        case .lookupSecret: "Backup codes"
        case .profile: "Profile"
        default: method.rawValue
        }
    }

    private func actionTitle(for action: OryInputField) -> String {
        if flow.kind == .settings, action.name == .method {
            switch action.value {
            case "profile": return "Save profile"
            case "password": return "Change password"
            default: break
            }
        }
        return action.label?.localizedText ?? "Continue"
    }

    @ViewBuilder
    private func row(for node: OryNode) -> some View {
        switch node.content {
        case let .input(field):
            FlowInputRow(
                field: field,
                messages: node.messages,
                text: binding(for: field),
                isOn: boolBinding(for: field)
            )
        case .text where node.id == "lookup_secret_codes":
            // The codes arrive as one text node; `lookupSecrets` reads them one by one.
            LookupSecretsRow(secrets: flow.lookupSecrets)
        case let .text(message) where node.id == "totp_secret_key":
            TOTPSecretRow(secret: message.text)
        case let .text(message):
            Text(message.localizedText)
        case .image where node.id == "totp_qr":
            // The authenticator app QR code arrives inline; `totpSetup` decodes it.
            if let png = flow.totpSetup?.qrCodePNG, let image = UIImage(data: png) {
                Image(uiImage: image).interpolation(.none).resizable().scaledToFit().frame(maxWidth: 220)
            }
        case let .image(url):
            AsyncImage(url: url) { $0.resizable().scaledToFit() } placeholder: { ProgressView() }
        case let .link(label, url):
            Link(label.localizedText, destination: url)
        @unknown default:
            EmptyView()
        }
    }

    private func binding(for field: OryInputField) -> Binding<String> {
        Binding(get: { values[field] }, set: { values[field] = $0 })
    }

    private func boolBinding(for field: OryInputField) -> Binding<Bool> {
        Binding(get: { values[field] == "true" }, set: { values[field] = $0 ? "true" : "false" })
    }
}

/// The authenticator key, for an authenticator app on this phone, which cannot scan its own
/// screen. Copying it lets the user paste it into the app.
private struct TOTPSecretRow: View {

    let secret: String

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Or enter this key in your authenticator app:")
            HStack {
                Text(secret).font(.body.monospaced()).textSelection(.enabled)
                Spacer()
                Button("Copy") { copyCredential(secret) }
                .buttonStyle(.borderless)
            }
        }
    }
}

/// The backup codes, with used ones struck through, and a button that copies the unused ones so
/// the user can store them in a password manager.
private struct LookupSecretsRow: View {

    let secrets: [OryLookupSecret]

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Store these codes somewhere safe. Each one signs you in once.")
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], alignment: .leading) {
                ForEach(Array(secrets.enumerated()), id: \.offset) { _, secret in
                    Text(secret.code ?? "used")
                        .font(.body.monospaced())
                        .strikethrough(secret.isUsed)
                        .foregroundStyle(secret.isUsed ? .secondary : .primary)
                }
            }
            Button("Copy unused codes") {
                copyCredential(secrets.compactMap(\.code).joined(separator: "\n"))
            }
            .buttonStyle(.borderless)
        }
    }
}

/// Copies a credential off Universal Clipboard, and clears it after two minutes.
private func copyCredential(_ text: String) {
    UIPasteboard.general.setItems(
        [[UTType.plainText.identifier: text]],
        options: [.localOnly: true, .expirationDate: Date().addingTimeInterval(120)]
    )
}

/// Maps one ``OryInputField`` to a native control by its `kind` and `autocomplete`, so
/// any identity-schema trait (email, phone, custom) renders correctly.
private struct FlowInputRow: View {

    let field: OryInputField
    let messages: [OryUIMessage]
    @Binding var text: String
    @Binding var isOn: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            switch field.kind {
            case .password:
                SecureField(field.label?.localizedText ?? field.name.rawValue, text: $text)
                    .textContentType(.password)

            case .checkbox:
                Toggle(field.label?.localizedText ?? field.name.rawValue, isOn: $isOn)

            default:
                TextField(field.label?.localizedText ?? field.name.rawValue, text: $text)
                    .keyboardType(keyboardType)
                    .textContentType(textContentType)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }

            ForEach(messages, id: \.id) { message in
                Text(message.localizedText)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
        .disabled(field.isDisabled)
    }

    private var keyboardType: UIKeyboardType {
        switch field.kind {
        case .email: return .emailAddress
        case .number: return .numberPad
        case .telephone: return .phonePad
        case .url: return .URL
        default:
            if isOneTimeCode { return (field.inputMode ?? .numeric) == .numeric ? .numberPad : .asciiCapable }
            return isUnhintedIdentifier ? .emailAddress : .default
        }
    }

    /// Ory sends the sign-in identifier and the recovery address, an email address or a phone
    /// number, as plain text without an `autocomplete` attribute.
    private var isUnhintedIdentifier: Bool {
        (field.name == .identifier || field.name == .recoveryAddress) && field.autocomplete == nil
    }

    /// Kratos sends the TOTP code field without an `autocomplete` attribute.
    private var isOneTimeCode: Bool {
        field.autocomplete == .oneTimeCode || field.name == .totpCode
    }

    private var textContentType: UITextContentType? {
        if isOneTimeCode { return .oneTimeCode }
        if isUnhintedIdentifier { return .username }
        guard let autocomplete = field.autocomplete else { return nil }
        switch autocomplete {
        case .email: return .emailAddress
        case .telephone: return .telephoneNumber
        case .url: return .URL
        case .currentPassword: return .password
        case .newPassword: return .newPassword
        case .oneTimeCode: return .oneTimeCode
        case .username, .usernameWebAuthn: return .username
        default: return nil
        }
    }
}

#if DEBUG
#Preview("Form") {
    @Previewable @State var values = OryFormValues()
    FlowFormView(flow: PreviewData.loginFlow(), values: $values, isSubmitting: false, submitError: nil, onSubmit: { _ in })
}

#Preview("Submitting") {
    @Previewable @State var values = OryFormValues()
    FlowFormView(flow: PreviewData.loginFlow(), values: $values, isSubmitting: true, submitError: nil, onSubmit: { _ in })
}

#Preview("Error") {
    @Previewable @State var values = OryFormValues()
    FlowFormView(flow: PreviewData.loginFlow(), values: $values, isSubmitting: false, submitError: "The credentials are invalid.", onSubmit: { _ in })
}
#endif
