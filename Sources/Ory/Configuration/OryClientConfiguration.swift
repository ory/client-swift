import Foundation

/// The configuration ``OryClient`` is created with.
///
/// ```swift
/// let config = OryClientConfiguration(
///     projectURL: URL(string: "https://your-slug.projects.oryapis.com")!
/// )
/// let client = OryClient(configuration: config)
/// ```
///
/// By default the session token and the enrolled device key are kept in the Keychain,
/// scoped to `projectURL`, so clients for different Ory projects in one app never share
/// them. To customize where the session token is stored — for example to share it with an
/// app extension — pass your own ``OrySessionStorage``:
///
/// ```swift
/// let config = OryClientConfiguration(
///     projectURL: projectURL,
///     sessionStorage: OryKeychainSessionStorage(projectURL: projectURL, accessGroup: "TEAMID.com.acme.shared")
/// )
/// ```
public struct OryClientConfiguration: Sendable {

    /// The base URL of your Ory project, for example
    /// `https://your-slug.projects.oryapis.com`. For a self-hosted server, it must have the
    /// same origin (scheme, host, and port) as `serve.public.base_url`, or the client refuses
    /// to submit flows.
    ///
    /// It must use `https`. `http` works only for a server on the same machine, for example in
    /// the Simulator: `localhost`, `127.0.0.1` or `[::1]`. With any other URL every request throws
    /// ``OryClientError/unexpectedResponse(underlying:)`` and nothing is sent.
    public let projectURL: URL

    /// Where the session token is persisted. Defaults to ``OryKeychainSessionStorage``
    /// scoped to ``projectURL``.
    public let sessionStorage: OrySessionStorage

    /// Where the enrolled device key is persisted. Defaults to ``OryKeychainDeviceKeyStore``
    /// scoped to ``projectURL``. Override to share the key with an app extension via a Keychain access group, or to
    /// keep tests isolated with `InMemoryDeviceKeyStore` from `OryTestDoubles`.
    public let deviceKeyStore: OryDeviceKeyStore

    /// The key that wraps PIN material at rest. Only `OryTestDoubles` changes it, through
    /// `usingInsecurePINSealingForTests()`.
    package var pinSealingKeyProvider: any OryPINSealingKeyProvider = OrySecureEnclavePINSealingKeyProvider()

    /// Hooks that add headers to every outgoing request (tracing, correlation IDs). Applied in
    /// order; for the common case use ``OryHeaderInterceptor``.
    public let requestInterceptors: [any OryRequestInterceptor]

    /// Hooks that inspect every response before it is decoded, for example for logging.
    /// Applied in order.
    public let responseInterceptors: [any OryResponseInterceptor]

    /// An optional hook to observe network activity (logging, metrics, Sentry).
    public let networkObserver: (any OryNetworkObserver)?

    /// How many seconds a request may go without new data from the server before it fails with
    /// ``OryClientError/network(underlying:)`` and `URLError.timedOut`. Defaults to 60.
    ///
    /// The time starts again whenever data arrives, so this is not a limit for the whole call. To
    /// limit a whole call, cancel the task that awaits it.
    ///
    /// Keep it above 30 seconds. On Ory Network a submit waits for your project's web hooks until
    /// 30 seconds after the request started. With a shorter timeout the app reports a network
    /// error, although Ory may still create the account or the session.
    ///
    /// ```swift
    /// let config = OryClientConfiguration(projectURL: projectURL, requestTimeout: 45)
    /// ```
    public let requestTimeout: TimeInterval

    /// The public keys the client accepts from the server, or an empty array, the default, to accept
    /// every server the system trusts.
    ///
    /// Each pin is the base64-encoded SHA-256 hash of a public key (SubjectPublicKeyInfo). A
    /// connection needs one of the keys anywhere in the server's certificate chain, in addition to
    /// the validation of the system. Otherwise the call throws ``OryClientError/network(underlying:)``
    /// with ``OryCertificatePinningError`` and sends nothing. With a malformed pin or an
    /// `http` project URL every request throws ``OryClientError/unexpectedResponse(underlying:)``.
    ///
    /// - Warning: When no pin matches any more, nobody can sign in. Pin only when you control the
    ///   certificates, usually on a self-hosted server. On Ory Network, also with a custom domain,
    ///   Ory renews the certificates and can change the certificate authority.
    ///
    /// Always add the pin of a backup key. To replace pins without an update of your app, load them
    /// from a server of your own before you create the client. The README shows how to compute a pin.
    ///
    /// ```swift
    /// let config = OryClientConfiguration(
    ///     projectURL: projectURL,
    ///     pinnedPublicKeys: [currentKeyPin, backupKeyPin]
    /// )
    /// ```
    public let pinnedPublicKeys: [String]

    /// Whether every request carries the `Ory-Client-Installation-Id` header with
    /// ``OryInstallationID/current()``, so Ory can tell requests from a new install apart.
    /// Defaults to `true`.
    ///
    /// Set it to `false` when your app must not send a device identifier, for example before
    /// the user consents to it. The client then neither creates nor sends the ID. Calling
    /// ``OryInstallationID/current()`` still creates it.
    public let sendsInstallationID: Bool

    /// Where the installation ID is kept. Only tests change it.
    var installationIDStore: InstallationIDStore = .shared

    /// Which `URLSession` API the client sends requests with. Only `OrySimulator`
    /// changes it, through `usingLegacyDataTaskTransport()`.
    package var transport: HTTPTransport = .automatic

    /// How device authentication signs and attests. Defaults to
    /// ``OryAppAttestKeyAuthenticator`` (the Secure Enclave). Override only for advanced
    /// scenarios — most notably to run on the Simulator with a relaxed implementation
    /// from the `OrySimulator` product, guarded by `#if targetEnvironment(simulator)`:
    ///
    /// ```swift
    /// let config: OryClientConfiguration = {
    ///     #if targetEnvironment(simulator)
    ///     return OryClientConfiguration(projectURL: url, deviceKeyAuthenticator: RelaxedDeviceKeyAuthenticator())
    ///     #else
    ///     return OryClientConfiguration(projectURL: url)
    ///     #endif
    /// }()
    /// ```
    public let deviceKeyAuthenticator: OryDeviceKeyAuthenticator

    /// How biometric verification (Face ID / Touch ID / Optic ID) is checked before signing
    /// with a biometric device key. Defaults to ``OryLocalAuthenticationBiometricAuthenticator``.
    /// Override only to unit-test biometric flows without a system prompt.
    public let biometricAuthenticator: OryBiometricAuthenticator

    /// The message shown in the biometric system prompt when signing in or stepping up with a
    /// biometric device key. Localize or brand it for your app.
    public let biometricSignInReason: String

    /// The message shown in the biometric system prompt when enrolling a biometric device key.
    /// Localize or brand it for your app.
    public let biometricEnrollReason: String

    /// The rule a PIN must follow before ``OryClient`` enrolls a device with it or sets it as
    /// the new PIN. Defaults to ``OryPINPolicy/default``.
    public let pinPolicy: OryPINPolicy

    /// The default ``biometricSignInReason``, in the app's language.
    public static var defaultBiometricSignInReason: String {
        OryLocalizer.current.text("client.biometric.sign_in_reason")
    }

    /// The default ``biometricEnrollReason``, in the app's language.
    public static var defaultBiometricEnrollReason: String {
        OryLocalizer.current.text("client.biometric.enroll_reason")
    }

    /// Creates a configuration.
    ///
    /// - Parameters:
    ///   - projectURL: The base URL of your Ory project. It must use `https`, see ``projectURL``.
    ///   - sessionStorage: Where the session token is persisted. Defaults to `nil`, which
    ///     selects the system Keychain via ``OryKeychainSessionStorage/init(projectURL:accessGroup:)``
    ///     scoped to `projectURL`.
    ///   - deviceKeyStore: Where the enrolled device key is persisted. Defaults to `nil`, which
    ///     selects the system Keychain via ``OryKeychainDeviceKeyStore/init(projectURL:accessGroup:)``
    ///     scoped to `projectURL`.
    ///   - requestInterceptors: ``OryRequestInterceptor``s that add headers to outgoing
    ///     requests, applied in order. Defaults to none.
    ///   - responseInterceptors: ``OryResponseInterceptor``s that inspect responses,
    ///     applied in order. Defaults to none.
    ///   - networkObserver: An optional ``OryNetworkObserver`` to observe requests and
    ///     responses, for example ``OryConsoleNetworkObserver`` in debug builds.
    ///   - requestTimeout: How many seconds a request may go without new data from the server.
    ///     Defaults to 60. Keep it above 30, see ``requestTimeout``.
    ///   - pinnedPublicKeys: The public keys the client accepts from the server. Defaults to none,
    ///     which accepts every server the system trusts. Read ``pinnedPublicKeys`` before you set it.
    ///   - sendsInstallationID: Whether requests carry the installation ID header. Defaults to
    ///     `true`. See ``sendsInstallationID``.
    ///   - deviceKeyAuthenticator: How device authentication signs and attests. Defaults
    ///     to ``OryAppAttestKeyAuthenticator``. Override only on the Simulator.
    ///   - biometricAuthenticator: How biometric verification is performed before signing
    ///     with a biometric device key. Defaults to ``OryLocalAuthenticationBiometricAuthenticator``.
    ///   - biometricSignInReason: The localized biometric-prompt message for sign-in and
    ///     step-up. Defaults to ``defaultBiometricSignInReason``.
    ///   - biometricEnrollReason: The localized biometric-prompt message for enrollment.
    ///     Defaults to ``defaultBiometricEnrollReason``.
    ///   - pinPolicy: The rule a PIN must follow before it is enrolled or set as the new PIN.
    ///     Defaults to ``OryPINPolicy/default``. Your policy replaces the default entirely.
    public init(
        projectURL: URL,
        sessionStorage: OrySessionStorage? = nil,
        deviceKeyStore: OryDeviceKeyStore? = nil,
        requestInterceptors: [any OryRequestInterceptor] = [],
        responseInterceptors: [any OryResponseInterceptor] = [],
        networkObserver: (any OryNetworkObserver)? = nil,
        requestTimeout: TimeInterval = 60,
        pinnedPublicKeys: [String] = [],
        sendsInstallationID: Bool = true,
        deviceKeyAuthenticator: OryDeviceKeyAuthenticator = OryAppAttestKeyAuthenticator(),
        biometricAuthenticator: OryBiometricAuthenticator = OryLocalAuthenticationBiometricAuthenticator(),
        biometricSignInReason: String = OryClientConfiguration.defaultBiometricSignInReason,
        biometricEnrollReason: String = OryClientConfiguration.defaultBiometricEnrollReason,
        pinPolicy: OryPINPolicy = .default
    ) {
        self.projectURL = projectURL
        self.sessionStorage = sessionStorage ?? OryKeychainSessionStorage(projectURL: projectURL)
        self.deviceKeyStore = deviceKeyStore ?? OryKeychainDeviceKeyStore(projectURL: projectURL)
        self.requestInterceptors = requestInterceptors
        self.responseInterceptors = responseInterceptors
        self.networkObserver = networkObserver
        self.requestTimeout = requestTimeout
        self.pinnedPublicKeys = pinnedPublicKeys
        self.sendsInstallationID = sendsInstallationID
        self.deviceKeyAuthenticator = deviceKeyAuthenticator
        self.biometricAuthenticator = biometricAuthenticator
        self.biometricSignInReason = biometricSignInReason
        self.biometricEnrollReason = biometricEnrollReason
        self.pinPolicy = pinPolicy
    }
}
