import Foundation

/// An input the server asked for, with everything you need to render it.
///
/// Bind your UI control to ``name`` and send the user's entry back under that name in
/// `submit…(values:)`.
///
/// Printing, interpolating or `dump`-ing a field leaves out ``value``, which can be a prefilled
/// address or one-time code. This is a guard against logging it by mistake; the property still
/// returns it.
public struct OryInputField: Sendable, Hashable {

    /// The kind of control to render, named after the HTML input type Ory sends.
    ///
    /// A wrapper around the input type rather than an enum, because Ory adds input types over
    /// time. Compare against the constants, and keep a `default:` arm in a `switch` — render
    /// an unrecognized kind as a plain text field so the user can still respond.
    public struct Kind: RawRepresentable, Sendable, Hashable, CustomStringConvertible {

        /// The input type as Ory sends it, for example `datetime-local`.
        public let rawValue: String

        /// Creates a kind from the input type Ory sends.
        public init(rawValue: String) {
            self.rawValue = rawValue
        }

        public var description: String { rawValue }

        /// A single-line text field.
        public static let text = Kind(rawValue: "text")

        /// An email address field.
        public static let email = Kind(rawValue: "email")

        /// A secure text field.
        public static let password = Kind(rawValue: "password")

        /// A numeric field.
        public static let number = Kind(rawValue: "number")

        /// A phone number field.
        public static let telephone = Kind(rawValue: "tel")

        /// A checkbox or toggle.
        public static let checkbox = Kind(rawValue: "checkbox")

        /// A value carried for submission but never shown.
        public static let hidden = Kind(rawValue: "hidden")

        /// A button that submits the flow.
        public static let submit = Kind(rawValue: "submit")

        /// A button that submits the flow with its own value.
        public static let button = Kind(rawValue: "button")

        /// A date picker.
        public static let date = Kind(rawValue: "date")

        /// A date and time picker.
        public static let datetimeLocal = Kind(rawValue: "datetime-local")

        /// A URL field.
        public static let url = Kind(rawValue: "url")

        /// Whether this field is a button the user presses to submit the flow.
        public var isSubmit: Bool { self == .submit || self == .button }
    }

    /// A hint for the keyboard and autofill, mapping to SwiftUI `textContentType`.
    ///
    /// A wrapper around the HTML `autocomplete` token rather than an enum, because Ory adds
    /// hints over time. Compare against the constants, and keep a `default:` arm in a
    /// `switch`.
    public struct Autocomplete: RawRepresentable, Sendable, Hashable, CustomStringConvertible {

        /// The autocomplete token as Ory sends it, for example `one-time-code`.
        public let rawValue: String

        /// Creates a hint from the autocomplete token Ory sends.
        public init(rawValue: String) {
            self.rawValue = rawValue
        }

        public var description: String { rawValue }

        /// An email address.
        public static let email = Autocomplete(rawValue: "email")

        /// A phone number.
        public static let telephone = Autocomplete(rawValue: "tel")

        /// A URL.
        public static let url = Autocomplete(rawValue: "url")

        /// The user's existing password.
        public static let currentPassword = Autocomplete(rawValue: "current-password")

        /// A new password, which the system can offer to generate.
        public static let newPassword = Autocomplete(rawValue: "new-password")

        /// A one-time code, which the system can fill from a message.
        public static let oneTimeCode = Autocomplete(rawValue: "one-time-code")

        /// The account username or identifier.
        public static let username = Autocomplete(rawValue: "username")

        /// The account username, marked by the server for passkey autofill. Fill it like
        /// ``username``.
        public static let usernameWebAuthn = Autocomplete(rawValue: "username webauthn")
    }

    /// The characters a field expects, which decide the keyboard to show.
    ///
    /// A wrapper around the HTML `inputmode` value rather than an enum, because Ory adds values
    /// over time. Compare against the constants, and keep a `default:` arm in a `switch`.
    public struct InputMode: RawRepresentable, Sendable, Hashable, CustomStringConvertible {

        /// The input mode as Ory sends it, for example `numeric`.
        public let rawValue: String

        /// Creates an input mode from the value Ory sends.
        public init(rawValue: String) {
            self.rawValue = rawValue
        }

        /// The same text as ``rawValue``.
        public var description: String { rawValue }

        /// Only digits. Show a number pad.
        public static let numeric = InputMode(rawValue: "numeric")

        /// Letters and digits. Show a keyboard with letters, for example `.asciiCapable`.
        public static let text = InputMode(rawValue: "text")
    }

    /// A selectable option for choice inputs.
    public struct Option: Sendable, Hashable {
        public let value: String
        public init(value: String) { self.value = value }
    }

    /// The typed field name. Use it as the key when submitting the user's value.
    public let name: OryFieldName

    /// The kind of control to render.
    public let kind: Kind

    /// The label to show with the control, if the server provided one.
    ///
    /// Show ``OryUIMessage/localizedText``, or match ``OryUIMessage/id`` and fill in
    /// ``OryUIMessage/context`` to show your own wording:
    ///
    /// ```swift
    /// TextField(field.label?.localizedText ?? "", text: $value)
    /// ```
    public let label: OryUIMessage?

    /// A prefilled value from the server. For buttons, the value submitted when pressed.
    public let value: String?

    /// Whether the user must provide a value.
    public let isRequired: Bool

    /// Whether the control should be shown disabled.
    public let isDisabled: Bool

    /// An autofill hint, if any.
    public let autocomplete: Autocomplete?

    /// Options for choice inputs; empty for plain inputs.
    public let options: [Option]

    /// The authentication method the field belongs to, such as ``OryNodeGroup/password`` or
    /// ``OryNodeGroup/code``.
    ///
    /// For an action it tells which method the button submits, so a screen can offer one
    /// method at a time. See ``OryFlow/availableMethods``.
    public let group: OryNodeGroup

    /// How many characters the field takes, or `nil` if Ory does not say.
    ///
    /// For a one-time code this is the length of the code, so a screen can draw one box per
    /// character. For any other field it is the most characters the user may enter.
    public let maxLength: Int?

    /// Which characters the field expects, or `nil` if Ory does not say.
    ///
    /// Ory sends it with a one-time code. Show a number pad for ``InputMode/numeric`` and for
    /// `nil`, and a keyboard with letters for every other value, because letters cannot be typed
    /// on a number pad:
    ///
    /// ```swift
    /// TextField("", text: $code)
    ///     .keyboardType((field.inputMode ?? .numeric) == .numeric ? .numberPad : .asciiCapable)
    /// ```
    public let inputMode: InputMode?

    /// Creates an input field. Provided for tests and previews.
    public init(
        name: OryFieldName,
        kind: Kind,
        label: OryUIMessage? = nil,
        value: String? = nil,
        isRequired: Bool = false,
        isDisabled: Bool = false,
        autocomplete: Autocomplete? = nil,
        options: [Option] = [],
        group: OryNodeGroup = .default,
        maxLength: Int? = nil,
        inputMode: InputMode? = nil
    ) {
        self.name = name
        self.kind = kind
        self.label = label
        self.value = value
        self.isRequired = isRequired
        self.isDisabled = isDisabled
        self.autocomplete = autocomplete
        self.options = options
        self.group = group
        self.maxLength = maxLength
        self.inputMode = inputMode
    }

    /// Whether this field holds an email address or account identifier, whose value the
    /// client trims of surrounding whitespace before submitting. A login `identifier` and the
    /// recovery address fields are matched by name, because they arrive as plain text or as a
    /// phone number; schema email traits are matched by their `email` kind.
    var isEmailLike: Bool {
        kind == .email || name == .identifier || name == .recoveryAddress || name == .recoveryConfirmAddress
    }
}

extension OryInputField: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {

    /// A description of the field without its ``value``.
    public var description: String {
        "OryInputField(name: \(name), kind: \(kind), label: \(String(describing: label)), "
            + "isRequired: \(isRequired), isDisabled: \(isDisabled), "
            + "autocomplete: \(String(describing: autocomplete)), options: \(options), group: \(group), "
            + "maxLength: \(String(describing: maxLength)), inputMode: \(String(describing: inputMode)))"
    }

    /// The same as ``description``.
    public var debugDescription: String {
        description
    }

    /// A mirror without ``value``, so `dump` and `po` do not show it.
    public var customMirror: Mirror {
        Mirror(
            self,
            children: [
                "name": name,
                "kind": kind,
                "label": label as Any,
                "isRequired": isRequired,
                "isDisabled": isDisabled,
                "autocomplete": autocomplete as Any,
                "options": options,
                "group": group,
                "maxLength": maxLength as Any,
                "inputMode": inputMode as Any,
            ],
            displayStyle: .struct
        )
    }
}
