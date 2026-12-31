import Foundation

/// The entry point for integrating Ory into your iOS app.
///
/// Create one instance, typically at app start, and share it:
///
/// ```swift
/// let client = OryClient(
///     configuration: OryClientConfiguration(
///         projectURL: URL(string: "https://your-slug.projects.oryapis.com")!
///     )
/// )
///
/// let session = try await client.currentSession()
/// ```
///
/// Persistent state lives in the injected session and device key stores. Device
/// enrollment, PIN rotation, removal, forgetting and key-based authentication are
/// mutually exclusive across clients sharing a ``OryDeviceKeyStore/deviceOperationScope``
/// in this process. Overlapping calls throw
/// ``OryDeviceAuthenticationError/operationInProgress`` before starting work.
/// Read-only enrollment checks and device listings return snapshots.
///
/// Reads and writes of the session token run one at a time within one client, so a sign-in,
/// a sign-out, and a rejected token never undo each other. Clients that share one
/// ``OrySessionStorage`` are not coordinated, so create one client and share it.
///
/// The per-flow methods live in the `OryClient+*` extension files (`+Login`,
/// `+Registration`, `+Verification`, `+DeviceAuthn`); this file holds construction,
/// session lookup, and the helpers shared across them.
public final class OryClient: Sendable {

    let tokens: SessionTokenStore
    let session: any SessionRepository
    let elements: any ElementsConfigurationRepository
    let login: any LoginRepository
    let registration: any RegistrationRepository
    let verification: any VerificationRepository
    let recovery: any RecoveryRepository
    let settings: any SettingsRepository
    let deviceAuthn: any DeviceAuthnRepository
    let deviceKeyStore: OryDeviceKeyStore
    let deviceAuthenticator: OryDeviceKeyAuthenticator
    let biometricAuthenticator: OryBiometricAuthenticator
    let biometricSignInReason: String
    let biometricEnrollReason: String
    public let pinPolicy: OryPINPolicy
    let pinVault: DevicePINVault

    /// Creates a client from a configuration.
    ///
    /// - Parameter configuration: The project URL and storage to use.
    public convenience init(configuration: OryClientConfiguration) {
        let client = URLSessionHTTPClient(
            baseURL: configuration.projectURL,
            requestTimeout: configuration.requestTimeout,
            pinnedPublicKeys: configuration.pinnedPublicKeys,
            transport: configuration.transport,
            requestInterceptors: configuration.requestInterceptors,
            responseInterceptors: configuration.responseInterceptors,
            observer: configuration.networkObserver,
            installationIDStore: configuration.sendsInstallationID ? configuration.installationIDStore : nil
        )
        let gateway = FrontendGateway(client: client)
        self.init(
            storage: configuration.sessionStorage,
            frontend: LiveFrontendRepository(gateway: gateway),
            deviceAuthn: LiveDeviceAuthnRepository(gateway: gateway),
            deviceKeyStore: configuration.deviceKeyStore,
            deviceAuthenticator: configuration.deviceKeyAuthenticator,
            biometricAuthenticator: configuration.biometricAuthenticator,
            biometricSignInReason: configuration.biometricSignInReason,
            biometricEnrollReason: configuration.biometricEnrollReason,
            pinPolicy: configuration.pinPolicy,
            pinSealingKeyProvider: configuration.pinSealingKeyProvider
        )
    }

    /// Internal designated initializer used to inject fakes in tests. The device key store has
    /// no default, so no test reaches a shared Keychain service by accident; the other
    /// device-authn dependencies default to their production implementations.
    init(
        storage: OrySessionStorage,
        frontend: any ElementsConfigurationRepository & SessionRepository & LoginRepository & RegistrationRepository & VerificationRepository & RecoveryRepository & SettingsRepository,
        deviceAuthn: any DeviceAuthnRepository,
        deviceKeyStore: OryDeviceKeyStore,
        deviceAuthenticator: OryDeviceKeyAuthenticator = OryAppAttestKeyAuthenticator(),
        biometricAuthenticator: OryBiometricAuthenticator = OryLocalAuthenticationBiometricAuthenticator(),
        biometricSignInReason: String = OryClientConfiguration.defaultBiometricSignInReason,
        biometricEnrollReason: String = OryClientConfiguration.defaultBiometricEnrollReason,
        pinPolicy: OryPINPolicy = .default,
        pinSealingKeyProvider: any OryPINSealingKeyProvider = OrySecureEnclavePINSealingKeyProvider()
    ) {
        self.tokens = SessionTokenStore(storage: storage)
        self.session = frontend
        self.elements = frontend
        self.login = frontend
        self.registration = frontend
        self.verification = frontend
        self.recovery = frontend
        self.settings = frontend
        self.deviceAuthn = deviceAuthn
        self.deviceKeyStore = deviceKeyStore
        self.deviceAuthenticator = deviceAuthenticator
        self.biometricAuthenticator = biometricAuthenticator
        self.biometricSignInReason = biometricSignInReason
        self.biometricEnrollReason = biometricEnrollReason
        self.pinPolicy = pinPolicy
        self.pinVault = DevicePINVault(sealingKeyProvider: pinSealingKeyProvider)
    }

    // MARK: - Shared helpers (used by the OryClient+* extensions)

    /// Returns the stored session token, or throws ``OryClientError/notAuthenticated``
    /// when none is stored, mapping storage failures into ``OryClientError``.
    func requireSessionToken() async throws -> String {
        let token: String?
        do {
            token = try await tokens.token()
        } catch {
            throw Self.storageError(error)
        }
        guard let token, !token.isEmpty else {
            throw OryClientError.notAuthenticated
        }
        return token
    }

    /// Stores a session token, mapping storage failures into ``OryClientError``.
    ///
    /// - Parameter pendingStep: The step the new session still needs, as far as the response that
    ///   carried the token says.
    func storeToken(_ token: String, pendingStep: OryPendingStep? = nil) async throws {
        do {
            try await tokens.store(token, pendingStep: pendingStep)
        } catch {
            throw Self.storageError(error)
        }
    }

    /// Stores the token of a sign-in, with the step its session still needs.
    ///
    /// The server leaves out the identity of a sign-in session that does not meet the project's
    /// assurance level. It names the settings flow for an enrollment only with
    /// `use_continue_with_transitions`; without that hint the token is stored with
    /// ``OryPendingStep/secondFactor``, the more common step, and one session check then tells a
    /// step-up from an enrollment. A check that fails without naming the step, for example offline,
    /// keeps the stored step.
    ///
    /// The token is stored before that check, because the server already created the session. The
    /// check's answer applies only while the token is still stored, so a sign-out or another sign-in
    /// that finishes meanwhile is never undone.
    func storeSignedIn(_ session: OrySession, token: String, enrollment: OrySettingsHandle?) async throws {
        let pendingStep: OryPendingStep?
        if session.identity != nil {
            pendingStep = nil
        } else if let enrollment {
            pendingStep = .secondFactorEnrollment(enrollment)
        } else {
            pendingStep = .secondFactor
        }
        try await storeToken(token, pendingStep: pendingStep)
        if pendingStep == .secondFactor {
            await checkPendingStep(of: token)
        }
    }

    /// Asks the server which step the session of `token` needs, and drops the token when the
    /// server rejects it while it is still stored.
    private func checkPendingStep(of token: String) async {
        do {
            _ = try await observingPendingStep(of: token) {
                try await session.currentSession(sessionToken: token)
            }
            await tokens.setPendingStep(nil, ifStillStoring: token)
        } catch OryClientError.sessionExpired {
            try? await tokens.clear(ifStillStoring: token)
        } catch {
        }
    }

    /// Runs a call made with `token` and records the pending step its error reveals.
    func observingPendingStep<T: Sendable>(
        of token: String,
        _ operation: () async throws -> T
    ) async throws -> T {
        do {
            return try await operation()
        } catch {
            if let pendingStep = Self.pendingStep(for: error) {
                await tokens.setPendingStep(pendingStep, ifStillStoring: token)
            }
            throw error
        }
    }

    private static func pendingStep(for error: any Error) -> OryPendingStep? {
        switch error as? OryClientError {
        case .secondFactorRequired:
            return .secondFactor
        case .secondFactorEnrollmentRequired:
            return .secondFactorEnrollment(nil)
        default:
            return nil
        }
    }

    /// Wraps a ``OrySessionStorage`` failure into ``OryClientError``, preserving a
    /// `Sendable` cause.
    static func storageError(_ error: any Error) -> OryClientError {
        if let ory = error as? OryClientError {
            return ory
        }
        if let keychain = error as? OryKeychainError {
            return .storage(underlying: keychain)
        }
        return .storage(underlying: UnderlyingError(error))
    }
}

/// ``OryClient`` satisfies ``OryClientProtocol`` through the per-concern conformances
/// declared in the `OryClient+*` extension files (``OrySessionManagement``, ``OryLoginFlow``,
/// the `OryDevice*` protocols, …).
extension OryClient: OryClientProtocol {}
