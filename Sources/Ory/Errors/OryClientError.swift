import Foundation

/// A user-facing message returned by Ory, for example a validation error on a flow.
///
/// Show ``localizedText``: the message in the app's language, safe to show to users. To show your
/// own wording instead, match on ``id`` and fill in the values from ``context``:
///
/// ```swift
/// // 4000003: "length must be >= {min_length}, but got {actual_length}"
/// if message.id == 4_000_003, case let .int(minimum)? = message.context["min_length"] {
///     label.text = String(localized: "Use at least \(minimum) characters.")
/// } else {
///     label.text = message.localizedText
/// }
/// ```
///
/// Printing, interpolating or `dump`-ing a message shows only its ``id`` and ``kind``. ``text`` and
/// ``context`` are left out, because they can contain what the user typed or a secret such as a backup
/// code. This is a guard against logging them by mistake; the properties still return them. If you want
/// the text in a log, read ``text`` yourself.
public struct OryUIMessage: Sendable, Hashable {

    /// The kind of message.
    ///
    /// A wrapper around the server's message type rather than an enum, so a type added by a
    /// newer backend still decodes. Compare against the constants, and keep a `default:` arm
    /// in a `switch`.
    public struct Kind: RawRepresentable, Sendable, Hashable, CustomStringConvertible {

        /// The message type as Ory sends it, for example `error`.
        public let rawValue: String

        /// Creates a kind from the message type Ory sends.
        public init(rawValue: String) {
            self.rawValue = rawValue
        }

        public var description: String { rawValue }

        /// Neutral information, such as a hint.
        public static let info = Kind(rawValue: "info")

        /// A problem the user must fix, such as a validation error.
        public static let error = Kind(rawValue: "error")

        /// Confirmation that an action succeeded.
        public static let success = Kind(rawValue: "success")

        /// A message Ory sent without a type. Show the text as neutral information.
        public static let unknown = Kind(rawValue: "unknown")
    }

    /// The identifier of an Ory message, for example `4000006` for wrong credentials.
    ///
    /// The id is the stable way to recognize a message; the text may change or be reworded.
    /// Compare against the named constants, or against an integer literal for an id without a
    /// constant:
    ///
    /// ```swift
    /// if flow.messages.contains(where: { $0.id == .invalidCredentials }) {
    ///     passwordField.shake()
    /// }
    /// if message.id == 4_000_003 { … }
    /// ```
    ///
    /// A wrapper around `Int` rather than an enum, so an id added by a newer backend still
    /// decodes. Keep a `default:` arm in a `switch`.
    public struct ID: RawRepresentable, Sendable, Hashable, ExpressibleByIntegerLiteral, CustomStringConvertible {

        /// The numeric id as Ory sends it.
        public let rawValue: Int

        /// Creates an id from the number Ory sends.
        public init(rawValue: Int) {
            self.rawValue = rawValue
        }

        /// Creates an id from an integer literal, so `message.id == 4_000_006` compiles.
        public init(integerLiteral value: Int) {
            self.rawValue = value
        }

        public var description: String { String(rawValue) }

        /// The identifier or password is wrong (`4000006`). A login submit returns it on the
        /// pending flow, not as an error.
        public static let invalidCredentials: ID = 4_000_006

        /// The captcha challenge was not solved (`4000038`).
        public static let captchaFailed: ID = 4_000_038

        /// The login code is wrong or was already used (`4010008`).
        public static let loginCodeInvalidOrAlreadyUsed: ID = 4_010_008

        /// The recovery code is wrong or was already used (`4060006`).
        public static let recoveryCodeInvalidOrAlreadyUsed: ID = 4_060_006

        /// The verification code is wrong or was already used (`4070006`).
        public static let verificationCodeInvalidOrAlreadyUsed: ID = 4_070_006

        /// A login code was sent to the address the user entered (`1010014`).
        public static let loginCodeSent: ID = 1_010_014

        /// A code was sent to an address of the signed-in user, for a second factor or a
        /// re-authentication (`1010025`).
        public static let loginCodeSentForAuthenticatedUser: ID = 1_010_025

        /// A registration code was sent to the email address the user entered (`1040005`).
        public static let registrationCodeSent: ID = 1_040_005

        /// A recovery code was sent to the email address the user entered (`1060003`).
        public static let recoveryCodeSent: ID = 1_060_003

        /// A recovery code was sent to the address the message names in masked form (`1060004`).
        /// Sent instead of ``recoveryCodeSent`` when the project lets the user choose the recovery
        /// address. The address is `masked_address` in ``OryUIMessage/context``.
        public static let recoveryCodeSentToMaskedAddress: ID = 1_060_004

        /// A verification code was sent to the email address (`1080003`).
        public static let verificationEmailCodeSent: ID = 1_080_003

        /// A verification code was sent to the phone number (`1080004`).
        public static let verificationPhoneCodeSent: ID = 1_080_004
    }

    /// The Ory message id, the stable way to recognize a specific message. Compare it with the
    /// ``ID`` constants, for example `message.id == .invalidCredentials`.
    public let id: ID

    /// The message text as Ory sent it, in English. Show ``localizedText`` to users instead.
    public let text: String

    /// The kind of message.
    public let kind: Kind

    /// The values Ory substituted into ``text``, keyed by name — for example `min_length` and
    /// `actual_length` for a too-short value. Use them to build your own localized text.
    /// Empty when the message has no values.
    public let context: [String: OryJSONValue]

    /// The message in the app's language, ready to show to users.
    ///
    /// The client translates every message Ory can send into the languages Ory Elements ships, and
    /// fills in the values from ``context``: dates and times in the app's locale, lists joined for
    /// the language, and field names such as "password" translated. It uses the language the app
    /// runs in, never a device language the app does not support. When the client has no
    /// translation for ``id``, for example for a message added by a newer Ory version, it returns
    /// ``text``.
    ///
    /// ```swift
    /// errorLabel.text = flow.messages.first?.localizedText
    /// ```
    public var localizedText: String {
        localizedText(in: .current)
    }

    /// Creates a UI message.
    public init(id: ID, text: String, kind: Kind, context: [String: OryJSONValue] = [:]) {
        self.id = id
        self.text = text
        self.kind = kind
        self.context = context
    }

    func localizedText(in localizer: OryLocalizer) -> String {
        localizer.string(for: self) ?? text
    }
}

extension OryUIMessage: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {

    /// A description of the message with only its ``id`` and ``kind``.
    public var description: String {
        "OryUIMessage(id: \(id), kind: \(kind))"
    }

    /// The same as ``description``.
    public var debugDescription: String {
        description
    }

    /// A mirror with the same values as ``description``, so `dump` and `po` do not show what
    /// the user typed or a backup code.
    public var customMirror: Mirror {
        Mirror(self, children: ["id": id, "kind": kind], displayStyle: .struct)
    }
}

/// An error thrown by ``OryClient``.
///
/// Match the cases you can act on and let the rest fall through to a generic handler — for
/// example, route to a sign-in screen on ``notAuthenticated`` or ``sessionExpired``, and show
/// the ``OryUIMessage/localizedText`` from ``server(status:id:messages:)`` to the user.
///
/// ```swift
/// do {
///     let session = try await client.currentSession()
/// } catch OryClientError.notAuthenticated, OryClientError.sessionExpired {
///     presentSignIn()
/// } catch OryClientError.server(_, _, let messages) {
///     show(messages.map(\.localizedText))
/// } catch {
///     showGenericError()
/// }
/// ```
///
/// Every case has a ``errorDescription`` that is safe to show the user, in the app's language.
///
/// A wrong password, an invalid code or another rejected form value is not an error: the submit
/// returns `.pending(flow)` with the reason in the flow's messages, for example
/// ``OryUIMessage/ID/invalidCredentials``.
///
/// When the task that awaits a client call is cancelled while a request is in flight, the call
/// throws `CancellationError` instead of an ``OryClientError``.
///
/// - Important: New cases are added in minor releases as Ory grows new conditions. End a
///   `switch` that lists every case with `@unknown default:`, so a new case raises a warning
///   instead of a build error, or use `default:` when you handle only some cases.
///   Conditions that only differ in *which* server rule was hit — rather than in what the app
///   should do — do not become cases: they arrive as ``server(status:id:messages:)`` with an
///   ``OryErrorID``, which is an open type precisely so an id this build has never seen still
///   decodes. Device authentication errors grow inside ``OryDeviceAuthenticationError``.
public enum OryClientError: Error, Sendable {

    /// No session is stored, so the request was not attempted. The user needs to sign in.
    case notAuthenticated

    /// The server reported that the session no longer exists: it expired, was revoked, or the
    /// token is invalid (HTTP 401). ``OryClient/currentSession()`` clears the stored token on this
    /// error. A 403 this build does not recognize arrives as ``server(status:id:messages:)``
    /// instead, and the token is kept.
    case sessionExpired

    /// The session is valid but was established too long ago for a privileged change such as
    /// setting a new PIN or removing a device (`session_refresh_required`).
    ///
    /// The user is still signed in — do **not** send them to a full sign-in. Ask them to prove
    /// their credential again and retry: start a re-authentication flow with
    /// `createLoginFlow(options: OryLoginFlowOptions(refresh: true))`, or step up with
    /// ``OryDeviceStepUp/authenticateWithDevice(pin:)`` when the device is enrolled. Ory
    /// Network's privileged window is 15 minutes by default.
    case reauthenticationRequired

    /// The project requires a second factor that this identity has not enrolled yet
    /// (`session_aal2_enrollment_required`).
    ///
    /// Distinct from ``secondFactorRequired``: there is no factor to prompt for, so send the
    /// user through enrollment — for example ``OryDeviceEnrollment/enrollDevice(name:protection:)``.
    case secondFactorEnrollmentRequired

    /// The credentials were correct, but the project requires a verified email address or
    /// phone number before signing in (`session_verified_address_required`, HTTP 403).
    ///
    /// No session is issued. Send the user to verify the address, then let them sign in again:
    ///
    /// ```swift
    /// } catch let OryClientError.addressVerificationRequired(verification) {
    ///     let flow = try await client.getVerificationFlow(id: verification.flowID)
    ///     // Render it; the server has already sent a code or a link to verification.address.
    /// }
    /// ```
    ///
    /// - Parameter verification: The verification flow the server created for the address.
    case addressVerificationRequired(OryVerificationHandle)

    /// The flow expired before it was submitted (HTTP 410).
    ///
    /// Flows are short-lived, so this is routine whenever a user is interrupted mid-sign-in.
    /// Continue with the flow's `continueExpired…Flow(replacementFlowID:options:)` method, for
    /// example ``OryLoginFlow/continueExpiredLoginFlow(replacementFlowID:options:)``. It returns
    /// the flow to show next. Keep what the user typed with ``OryFlow/makeValues(keeping:)``.
    ///
    /// - Parameter replacementFlowID: The flow the server already created to replace the
    ///   expired one, when it named one. It carries the "this took too long" message.
    case flowExpired(replacementFlowID: String?)

    /// The flow cannot continue in the app: the server asks to continue in a browser at
    /// `redirectURL` (HTTP 422, `browser_location_change_required`).
    ///
    /// It happens when the user picks a method that signs in at a third party, such as a
    /// social sign-in provider (``OryNodeGroup/oidc``) or enterprise SSO (``OryNodeGroup/saml``).
    /// Remove those methods from the screen when your app does not handle this error.
    ///
    /// - Parameter redirectURL: The page the server wants the browser to open.
    case browserLocationChangeRequired(redirectURL: URL)

    /// The project protects this flow with a captcha, and the submit did not carry a solved
    /// challenge (HTTP 400 with message ``OryUIMessage/ID/captchaFailed``).
    ///
    /// OryClient cannot show or solve the challenge, so retrying the same submit fails again.
    /// Tell the user that this sign-in is not available in the app. ``OryFlow/requiresCaptcha``
    /// reports the captcha before the user fills in the form.
    ///
    /// Thrown by the login, registration, recovery and verification submits.
    case captchaRequired

    /// The request was rate limited (HTTP 429). Back off before retrying.
    ///
    /// - Parameter retryAfter: How long the server asked the client to wait, in seconds, when
    ///   it said. Honour it — retrying sooner extends the limit.
    case rateLimited(retryAfter: TimeInterval?)

    /// The first factor succeeded, but the project requires a second factor (AAL2) that
    /// the session does not yet satisfy.
    ///
    /// The session token is valid and stored — do **not** send the user back to full
    /// sign-in. Instead prompt the second factor: start a second-factor login flow with
    /// `createLoginFlow(options: OryLoginFlowOptions(aal: .aal2))` and submit it, or, when
    /// this device is enrolled, call ``OryClientProtocol/authenticateWithDevice(pin:)``,
    /// passing the PIN when ``OryClientProtocol/deviceEnrollment()`` reports a PIN key.
    ///
    /// ```swift
    /// do {
    ///     let session = try await client.currentSession()
    /// } catch OryClientError.secondFactorRequired {
    ///     switch try await client.deviceEnrollment() {
    ///     case .enrolled(.pin):
    ///         _ = try await client.authenticateWithDevice(pin: enteredPIN)  // AAL2
    ///     case .enrolled:
    ///         _ = try await client.authenticateWithDevice()                 // AAL2
    ///     default:
    ///         let flow = try await client.createLoginFlow(options: OryLoginFlowOptions(aal: .aal2))
    ///         // Render the flow and submit it with submitLoginFlow(_:values:pressing:).
    ///     }
    /// }
    /// ```
    case secondFactorRequired

    /// A transport-level failure, such as no connectivity or a timeout. The underlying error is an
    /// ``OryCertificatePinningError`` when the server has no public key that your app pins.
    case network(underlying: any Error & Sendable)

    /// The server returned an error this client does not model as its own case.
    ///
    /// - Parameters:
    ///   - status: The HTTP status.
    ///   - id: Ory's machine-readable ``OryErrorID``, when the body carried one. This is the
    ///     stable way to tell conditions apart — match against it for anything the cases above
    ///     do not cover, for example `id == .identityDisabled`.
    ///   - messages: User-facing messages; show their ``OryUIMessage/localizedText``. On a
    ///     rejected form submission these are the validation messages.
    case server(status: Int, id: OryErrorID?, messages: [OryUIMessage])

    /// The response could not be decoded into the expected shape.
    case unexpectedResponse(underlying: any Error & Sendable)

    /// Reading or writing ``OrySessionStorage`` failed.
    case storage(underlying: any Error & Sendable)

    /// A device authentication call failed: enrolling a device key, signing in or stepping up
    /// with it, or managing it.
    ///
    /// ```swift
    /// } catch OryClientError.deviceAuthentication(.cancelled) {
    ///     // The user dismissed Face ID. Let them try again.
    /// }
    /// ```
    ///
    /// - Parameter error: Why it failed. See ``OryDeviceAuthenticationError`` for what to do
    ///   about each case.
    case deviceAuthentication(OryDeviceAuthenticationError)

    /// The PIN breaks the client's ``OryPINPolicy``, so it was not enrolled or set.
    ///
    /// Thrown by ``OryDeviceEnrollment/enrollDevice(name:protection:)`` with
    /// ``OryDeviceProtection/pin(_:)`` and by ``OryDeviceManagement/resetDevicePIN(newPin:)``
    /// before any request is sent, so nothing changed on the device or the server. Show the
    /// violation and ask for another PIN. Check the PIN with ``OryPINPolicy/violation(for:)``
    /// first to show the problem while the user types.
    case pinPolicyViolation(OryPINPolicy.Violation)
}

/// A `Sendable` wrapper for an arbitrary underlying error.
///
/// ``OrySessionStorage`` is a public protocol, so a custom implementation may throw an
/// error that is not `Sendable`. Wrapping it preserves a readable description while
/// keeping ``OryClientError`` `Sendable`.
struct UnderlyingError: Error, Sendable, LocalizedError {
    let message: String

    init(_ error: any Error) {
        self.message = String(describing: error)
    }

    var errorDescription: String? { message }
}

extension OryClientError: LocalizedError {

    /// A one-sentence description that is safe to show the user, for example in an alert, in
    /// the app's language.
    ///
    /// For ``server(status:id:messages:)`` it is the ``OryUIMessage/localizedText`` of the first
    /// server message. The client uses the language the app runs in, never a device language the
    /// app does not support. Read it through `localizedDescription`.
    public var errorDescription: String? {
        description(in: .current)
    }

    func description(in localizer: OryLocalizer) -> String {
        switch self {
        case .notAuthenticated:
            return localizer.text("client.error.not_authenticated")
        case .sessionExpired:
            return localizer.text("client.error.session_expired")
        case .secondFactorRequired:
            return localizer.text("client.error.second_factor_required")
        case .reauthenticationRequired:
            return localizer.text("client.error.reauthentication_required")
        case .secondFactorEnrollmentRequired:
            return localizer.text("client.error.second_factor_enrollment_required")
        case .addressVerificationRequired:
            return localizer.text("client.error.address_verification_required")
        case .flowExpired:
            return localizer.text("client.error.flow_expired")
        case .browserLocationChangeRequired:
            return localizer.text("client.error.browser_location_change_required")
        case .captchaRequired:
            return localizer.text("client.error.captcha_required")
        case .rateLimited:
            return localizer.text("client.error.rate_limited")
        case let .network(underlying):
            return localizer.text("client.error.network_details", ["details": .text(underlying.localizedDescription)])
        case let .server(status, _, messages):
            if let message = messages.first {
                return message.localizedText(in: localizer)
            }
            return localizer.text("client.error.server_status", ["status": .text(String(status))])
        case let .unexpectedResponse(underlying):
            return localizer.text("client.error.unexpected_response_details", ["details": .text(underlying.localizedDescription)])
        case let .storage(underlying):
            return localizer.text("client.error.storage_details", ["details": .text(underlying.localizedDescription)])
        case let .deviceAuthentication(error):
            return error.description(in: localizer)
        case let .pinPolicyViolation(violation):
            switch violation {
            case let .tooShort(minimumLength):
                return localizer.text("client.pin.too_short", ["minimum_length": .integer(minimumLength)])
            case let .tooLong(maximumLength):
                return localizer.text("client.pin.too_long", ["maximum_length": .integer(maximumLength)])
            case .repeatedCharacter:
                return localizer.text("client.pin.repeated_character")
            case .sequentialDigits:
                return localizer.text("client.pin.sequential_digits")
            case let .custom(message):
                return message
            }
        }
    }
}

extension OryClientError: Equatable {

    /// Two errors are equal when they are the same case with equal associated values.
    ///
    /// An `underlying` error is compared by its bridged `NSError` domain and code, so two
    /// network errors with the same `URLError` code are equal even when their messages differ.
    public static func == (lhs: OryClientError, rhs: OryClientError) -> Bool {
        switch lhs {
        case .notAuthenticated:
            if case .notAuthenticated = rhs { return true }
        case .sessionExpired:
            if case .sessionExpired = rhs { return true }
        case .reauthenticationRequired:
            if case .reauthenticationRequired = rhs { return true }
        case .secondFactorEnrollmentRequired:
            if case .secondFactorEnrollmentRequired = rhs { return true }
        case let .addressVerificationRequired(handle):
            if case let .addressVerificationRequired(other) = rhs { return handle == other }
        case let .flowExpired(replacementFlowID):
            if case let .flowExpired(other) = rhs { return replacementFlowID == other }
        case let .browserLocationChangeRequired(redirectURL):
            if case let .browserLocationChangeRequired(other) = rhs { return redirectURL == other }
        case .captchaRequired:
            if case .captchaRequired = rhs { return true }
        case let .rateLimited(retryAfter):
            if case let .rateLimited(other) = rhs { return retryAfter == other }
        case .secondFactorRequired:
            if case .secondFactorRequired = rhs { return true }
        case let .network(underlying):
            if case let .network(other) = rhs { return isSameError(underlying, other) }
        case let .server(status, id, messages):
            if case let .server(otherStatus, otherID, otherMessages) = rhs {
                return status == otherStatus && id == otherID && messages == otherMessages
            }
        case let .unexpectedResponse(underlying):
            if case let .unexpectedResponse(other) = rhs { return isSameError(underlying, other) }
        case let .storage(underlying):
            if case let .storage(other) = rhs { return isSameError(underlying, other) }
        case let .deviceAuthentication(error):
            if case let .deviceAuthentication(other) = rhs { return error == other }
        case let .pinPolicyViolation(violation):
            if case let .pinPolicyViolation(other) = rhs { return violation == other }
        }
        return false
    }

    static func isSameError(_ lhs: any Error, _ rhs: any Error) -> Bool {
        let (lhs, rhs) = (lhs as NSError, rhs as NSError)
        return lhs.domain == rhs.domain && lhs.code == rhs.code
    }
}
