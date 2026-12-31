import Foundation

/// A typed name for a flow input field.
///
/// The well-known authentication fields have constants, so you can reference them in a
/// type-safe, autocomplete-friendly way. Identity-schema traits and fields added by a newer
/// backend use the name Ory sends:
///
/// ```swift
/// switch field.name {
/// case .identifier: // username field
/// case .password:   // password field
/// case OryFieldName(rawValue: "traits.email"): // a schema trait
/// default: break
/// }
/// ```
///
/// It is a wrapper around the field name rather than an enum, because Ory adds fields over
/// time. Two names are equal when their ``rawValue`` is equal, so a name you build from a
/// string keeps matching after a later release adds a constant for it.
public struct OryFieldName: RawRepresentable, Sendable, Hashable, CustomStringConvertible {

    /// The field name sent to and from the server, for example `totp_code` or `traits.email`.
    public let rawValue: String

    /// Creates a field name from the name Ory sends.
    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public var description: String { rawValue }
}

public extension OryFieldName {

    /// The account identifier, such as an email address or username, on sign-in.
    static let identifier = OryFieldName(rawValue: "identifier")

    /// The password.
    static let password = OryFieldName(rawValue: "password")

    /// A one-time code the user received.
    static let code = OryFieldName(rawValue: "code")

    /// An authenticator-app one-time password.
    static let totpCode = OryFieldName(rawValue: "totp_code")

    /// The settings button that unlinks the authenticator app.
    static let totpUnlink = OryFieldName(rawValue: "totp_unlink")

    /// A backup code typed at a second-factor sign-in.
    static let lookupSecret = OryFieldName(rawValue: "lookup_secret")

    /// The settings button that shows the backup codes. See ``OryFlow/lookupSecretRevealAction``.
    static let lookupSecretReveal = OryFieldName(rawValue: "lookup_secret_reveal")

    /// The settings button that creates a new set of backup codes. See
    /// ``OryFlow/lookupSecretRegenerateAction``.
    static let lookupSecretRegenerate = OryFieldName(rawValue: "lookup_secret_regenerate")

    /// The settings button that saves newly created backup codes. See
    /// ``OryFlow/lookupSecretConfirmAction``.
    static let lookupSecretConfirm = OryFieldName(rawValue: "lookup_secret_confirm")

    /// The settings button that turns backup codes off. See ``OryFlow/lookupSecretDisableAction``.
    static let lookupSecretDisable = OryFieldName(rawValue: "lookup_secret_disable")

    /// The authentication method the submission is for. Set by pressing one of
    /// ``OryFlow/actions``.
    static let method = OryFieldName(rawValue: "method")

    /// The anti-CSRF token. Carried for you; you never set it.
    static let csrfToken = OryFieldName(rawValue: "csrf_token")

    /// The step navigation of a two-step registration, and of a recovery where the user can choose
    /// the address. See ``OryFlow/previousStepAction``.
    static let screen = OryFieldName(rawValue: "screen")

    /// The button that sends a new one-time code in a login or registration flow.
    static let resend = OryFieldName(rawValue: "resend")

    /// The address field of a recovery or verification flow. Once a code was sent, a button
    /// with this name sends a new one.
    static let email = OryFieldName(rawValue: "email")

    /// The address field of a recovery flow at ``OryFlowState/recoveryAwaitingAddress``: an email
    /// address or a phone number.
    static let recoveryAddress = OryFieldName(rawValue: "recovery_address")

    /// A button for one of the masked recovery addresses. See ``OryFlow/recoveryAddressActions``.
    static let recoverySelectAddress = OryFieldName(rawValue: "recovery_select_address")

    /// The field of a recovery flow at ``OryFlowState/recoveryConfirmingAddress`` where the user
    /// enters the chosen address in full. Once a code was sent, a button with this name sends a
    /// new one.
    static let recoveryConfirmAddress = OryFieldName(rawValue: "recovery_confirm_address")
}
