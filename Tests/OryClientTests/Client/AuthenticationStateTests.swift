import Foundation
import OryTestDoubles
import Testing
@testable import Ory

/// Every place the client stores, replaces or clears the session token, seen through
/// ``OryClient/authenticationState``.
@Suite("Authentication state", .timeLimit(.minutes(1)))
struct AuthenticationStateTests {

    private let sealingKeys = InsecureEphemeralPINSealingKeyProvider()

    private func makeClient(
        token: String? = nil,
        storage: InMemorySessionStorage? = nil,
        frontend: FakeFrontendRepository = FakeFrontendRepository(),
        keyStore: any OryDeviceKeyStore = InMemoryDeviceKeyStore()
    ) -> OryClient {
        OryClient(
            storage: storage ?? InMemorySessionStorage(initialToken: token),
            frontend: frontend,
            deviceAuthn: frontend,
            deviceKeyStore: keyStore,
            deviceAuthenticator: FakeDeviceKeyAuthenticator(),
            biometricAuthenticator: FakeBiometricAuthenticator(),
            pinSealingKeyProvider: sealingKeys
        )
    }

    private static let possessionKey = OryStoredDeviceKey(
        clientKeyID: "srv-key",
        localKeyID: "apple-key",
        userVerification: .none,
        identityID: "identity-1"
    )

    // MARK: - Stores

    @Test("A login that returns a token signs in")
    func loginSignsIn() async throws {
        // Given
        let client = makeClient(frontend: FakeFrontendRepository(
            submitLogin: .success(.success(session: Sample.session(), token: "ory_st_login"))
        ))
        var states = client.authenticationState.makeAsyncIterator()
        #expect(await states.next() == .signedOut)

        // When
        _ = try await client.submitLoginFlow(Sample.loginFlow(), values: OryFormValues(), pressing: Sample.submitAction())

        // Then
        #expect(await states.next() == .signedIn(OrySignedInState()))
    }

    @Test("A registration that returns a token signs in")
    func registrationSignsIn() async throws {
        // Given
        let client = makeClient(frontend: FakeFrontendRepository(
            submitRegistration: .success(.success(identity: Sample.identity(), session: Sample.session(), token: "ory_st_reg", verification: nil))
        ))
        var states = client.authenticationState.makeAsyncIterator()
        #expect(await states.next() == .signedOut)

        // When
        _ = try await client.submitRegistrationFlow(Sample.flow(kind: .registration), values: OryFormValues(), pressing: Sample.submitAction())

        // Then
        #expect(await states.next() == .signedIn(OrySignedInState()))
    }

    @Test("A recovery that returns a token signs in before the new password is set")
    func recoverySignsIn() async throws {
        // Given
        let client = makeClient(frontend: FakeFrontendRepository(
            submitRecovery: .success(.completed(token: "ory_st_rec", settingsFlowID: "set-1"))
        ))
        var states = client.authenticationState.makeAsyncIterator()
        #expect(await states.next() == .signedOut)

        // When
        _ = try await client.submitRecoveryFlow(Sample.flow(kind: .recovery), values: OryFormValues(), pressing: Sample.submitAction())

        // Then
        #expect(await states.next() == .signedIn(OrySignedInState()))
    }

    @Test("A PIN sign-in signs in and clears a known PIN lock")
    func pinLoginSignsIn() async throws {
        // Given a PIN-protected key on a signed-out device, last seen locked
        let vault = DevicePINVault(sealingKeyProvider: sealingKeys)
        let protected = try vault.protect(pinSecret: Data(repeating: 5, count: 32), pinString: "2580")
        let keyStore = InMemoryDeviceKeyStore(initial: OryStoredDeviceKey(
            clientKeyID: "srv",
            localKeyID: "apple",
            pinSecret: protected,
            userVerification: .pin,
            identityID: "identity-1"
        ))
        let client = makeClient(
            frontend: FakeFrontendRepository(submitDeviceLogin: .success(.fake(token: "ory_st_pin"))),
            keyStore: keyStore
        )
        await client.tokens.setDevicePINLocked(true)
        var states = client.authenticationState.makeAsyncIterator()
        #expect(await states.next() == .signedOut)

        // When
        _ = try await client.loginWithDevice(pin: "2580")

        // Then
        #expect(await states.next() == .signedIn(OrySignedInState()))
    }

    @Test("A biometric sign-in signs in")
    func biometricLoginSignsIn() async throws {
        // Given a biometric key on a signed-out device
        let keyStore = InMemoryDeviceKeyStore(initial: OryStoredDeviceKey(
            clientKeyID: "srv-bio",
            localKeyID: "apple",
            userVerification: .platform,
            identityID: "identity-1"
        ))
        let client = makeClient(
            frontend: FakeFrontendRepository(submitDeviceLogin: .success(.fake(token: "ory_st_bio"))),
            keyStore: keyStore
        )
        var states = client.authenticationState.makeAsyncIterator()
        #expect(await states.next() == .signedOut)

        // When
        _ = try await client.loginWithDevice()

        // Then
        #expect(await states.next() == .signedIn(OrySignedInState()))
    }

    @Test("A step-up that replaces the token stays signed in without a new value")
    func stepUpSendsNothing() async throws {
        // Given a signed-in AAL1 session and an enrolled key
        let client = makeClient(
            token: "ory_st_aal1",
            frontend: FakeFrontendRepository(
                currentSession: .success(Sample.session(assuranceLevel: .aal1)),
                submitDeviceLogin: .success(.fake(token: "ory_st_aal2"))
            ),
            keyStore: InMemoryDeviceKeyStore(initial: Self.possessionKey)
        )
        var states = client.tokens.authenticationStates(bufferingPolicy: .unbounded).makeAsyncIterator()
        #expect(await states.next() == .signedIn(OrySignedInState()))

        // When the step-up stores the AAL2 token, and the user then signs out
        _ = try await client.authenticateWithDevice()
        try await client.logout()

        // Then the next value is the sign-out, with no repeated signed in before it
        #expect(await states.next() == .signedOut)
    }

    // MARK: - Clears

    @Test("Logout signs out")
    func logoutSignsOut() async throws {
        // Given
        let client = makeClient(token: "ory_st_1")
        var states = client.authenticationState.makeAsyncIterator()
        #expect(await states.next() == .signedIn(OrySignedInState()))

        // When
        try await client.logout()

        // Then
        #expect(await states.next() == .signedOut)
    }

    @Test("Logout signs out even when the server revoke fails")
    func logoutWithServerFailureSignsOut() async throws {
        // Given a server that cannot revoke the session
        let client = makeClient(
            token: "ory_st_1",
            frontend: FakeFrontendRepository(revokeSession: .failure(.network(underlying: URLError(.notConnectedToInternet))))
        )
        var states = client.authenticationState.makeAsyncIterator()
        #expect(await states.next() == .signedIn(OrySignedInState()))

        // When
        await #expect(throws: OryClientError.self) {
            try await client.logout()
        }

        // Then the local sign-out is still reported
        #expect(await states.next() == .signedOut)
    }

    @Test("A session the server rejects signs out")
    func rejectedSessionSignsOut() async throws {
        // Given
        let client = makeClient(
            token: "ory_st_1",
            frontend: FakeFrontendRepository(currentSession: .failure(.sessionExpired))
        )
        var states = client.authenticationState.makeAsyncIterator()
        #expect(await states.next() == .signedIn(OrySignedInState()))

        // When
        await #expect(throws: OryClientError.self) {
            _ = try await client.currentSession()
        }

        // Then
        #expect(await states.next() == .signedOut)
    }

    // MARK: - Unchanged

    @Test("A session that needs a second factor stays signed in with the step pending")
    func secondFactorRequirementKeepsSignedIn() async throws {
        // Given
        let client = makeClient(
            token: "ory_st_aal1",
            frontend: FakeFrontendRepository(currentSession: .failure(.secondFactorRequired))
        )
        var states = client.authenticationState.makeAsyncIterator()
        #expect(await states.next() == .signedIn(OrySignedInState()))

        // When the server asks for a second factor
        await #expect(throws: OryClientError.self) {
            _ = try await client.currentSession()
        }

        // Then the session stays signed in, with the second factor pending
        #expect(await states.next() == .signedIn(OrySignedInState(pendingStep: .secondFactor)))
    }

    @Test("Removing the device keeps the session")
    func removeDeviceKeepsSignedIn() async throws {
        // Given a signed-in device with an enrolled key
        let client = makeClient(
            token: "ory_st_aal1",
            frontend: FakeFrontendRepository(
                currentSession: .success(Sample.session(assuranceLevel: .aal1)),
                submitDeviceLogin: .success(.fake(token: "ory_st_aal2"))
            ),
            keyStore: InMemoryDeviceKeyStore(initial: Self.possessionKey)
        )
        var states = client.authenticationState.makeAsyncIterator()
        #expect(await states.next() == .signedIn(OrySignedInState()))

        // When the device is removed, and the user then signs out
        try await client.removeDevice()
        try await client.logout()

        // Then the removal sent nothing
        #expect(await states.next() == .signedOut)
    }

    // MARK: - Pending step

    private static let enrollmentHandle = OrySettingsHandle(flowID: "settings-1")

    private static func record(id: String, state: String) -> DeviceKeyRecord {
        DeviceKeyRecord(
            clientKeyID: id,
            deviceName: "iPhone",
            createdAt: Date(timeIntervalSince1970: 1_780_000_000),
            deviceType: "iOS",
            state: state,
            userVerification: "pin"
        )
    }

    @Test("A login with a complete session has no pending step and asks the server nothing more")
    func completeLoginHasNoPendingStep() async throws {
        // Given a login whose session carries the identity
        let frontend = FakeFrontendRepository(
            submitLogin: .success(.success(session: Sample.session(identity: Sample.identity()), token: "ory_st_login"))
        )
        let client = makeClient(frontend: frontend)

        // When
        _ = try await client.submitLoginFlow(Sample.loginFlow(), values: OryFormValues(), pressing: Sample.submitAction())

        // Then
        #expect(await client.currentAuthenticationState == .signedIn(OrySignedInState()))
        #expect(await frontend.receivedSessionToken == nil)
    }

    @Test("A login with an enrollment hint has the enrollment pending without asking the server")
    func loginWithEnrollmentHint() async throws {
        // Given a login below the required AAL that names a settings flow for enrollment
        let continuation = FlowContinuation(settings: Self.enrollmentHandle)
        let frontend = FakeFrontendRepository(
            submitLogin: .success(.success(session: Sample.session(), token: "ory_st_aal1", continuation: continuation))
        )
        let client = makeClient(frontend: frontend)

        // When
        _ = try await client.submitLoginFlow(Sample.loginFlow(), values: OryFormValues(), pressing: Sample.submitAction())

        // Then
        #expect(await client.currentAuthenticationState == .signedIn(OrySignedInState(
            pendingStep: .secondFactorEnrollment(Self.enrollmentHandle)
        )))
        #expect(await frontend.receivedSessionToken == nil)
    }

    @Test("A login without identity and without a hint asks the server which step is pending", arguments: [
        (OryClientError.secondFactorRequired, OryPendingStep.secondFactor),
        (.secondFactorEnrollmentRequired, .secondFactorEnrollment(nil)),
    ])
    func loginWithoutHintAsksServer(whoami: OryClientError, expected: OryPendingStep) async throws {
        // Given a login below the required AAL without an enrollment hint
        let frontend = FakeFrontendRepository(
            currentSession: .failure(whoami),
            submitLogin: .success(.success(session: Sample.session(), token: "ory_st_aal1"))
        )
        let client = makeClient(frontend: frontend)

        // When
        _ = try await client.submitLoginFlow(Sample.loginFlow(), values: OryFormValues(), pressing: Sample.submitAction())

        // Then the one session check decided the step
        #expect(await client.currentAuthenticationState == .signedIn(OrySignedInState(pendingStep: expected)))
        #expect(await frontend.receivedSessionToken == "ory_st_aal1")
    }

    @Test("A login without identity keeps a second factor pending when the session check fails")
    func loginWithoutHintKeepsStepWhenCheckFails() async throws {
        // Given a login below the required AAL, and a session check that cannot reach Ory
        let frontend = FakeFrontendRepository(
            currentSession: .failure(.network(underlying: URLError(.notConnectedToInternet))),
            submitLogin: .success(.success(session: Sample.session(), token: "ory_st_aal1"))
        )
        let client = makeClient(frontend: frontend)

        // When
        _ = try await client.submitLoginFlow(Sample.loginFlow(), values: OryFormValues(), pressing: Sample.submitAction())

        // Then the session is not reported as complete
        #expect(await client.currentAuthenticationState == .signedIn(OrySignedInState(pendingStep: .secondFactor)))
    }

    @Test("A sign-out during the session check of a sign-in stays signed out")
    func signOutDuringSignInCheckStaysSignedOut() async throws {
        // Given a login whose session falls short of the assurance level
        let reference = ClientReference()
        let storage = InMemorySessionStorage(initialToken: nil)
        let frontend = FakeFrontendRepository(
            currentSession: .failure(.secondFactorRequired),
            submitLogin: .success(.success(session: Sample.session(), token: "ory_st_aal1")),
            duringCurrentSession: { try await reference.client?.logout() }
        )
        let client = makeClient(storage: storage, frontend: frontend)
        reference.client = client

        // When the user signs out while the client checks the session
        _ = try await client.submitLoginFlow(Sample.loginFlow(), values: OryFormValues(), pressing: Sample.submitAction())

        // Then the check's answer does not bring the session back
        #expect(try await storage.sessionToken() == nil)
        #expect(await client.currentAuthenticationState == .signedOut)
    }

    @Test("A session check that rejects the new session signs out")
    func rejectedSignInCheckSignsOut() async throws {
        let storage = InMemorySessionStorage(initialToken: nil)
        let client = makeClient(storage: storage, frontend: FakeFrontendRepository(
            currentSession: .failure(.sessionExpired),
            submitLogin: .success(.success(session: Sample.session(), token: "ory_st_aal1"))
        ))

        _ = try await client.submitLoginFlow(Sample.loginFlow(), values: OryFormValues(), pressing: Sample.submitAction())

        #expect(try await storage.sessionToken() == nil)
        #expect(await client.currentAuthenticationState == .signedOut)
    }

    @Test("A rejection of a sign-in's session keeps a newer sign-in")
    func rejectedSignInCheckKeepsNewerSignIn() async throws {
        // Given a login whose session check is rejected, during which another sign-in stores its token
        let storage = InMemorySessionStorage(initialToken: nil)
        let frontend = FakeFrontendRepository(
            currentSession: .failure(.sessionExpired),
            submitLogin: .success(.success(session: Sample.session(), token: "ory_st_aal1")),
            duringCurrentSession: { try await storage.store(sessionToken: "ory_st_newer") }
        )
        let client = makeClient(storage: storage, frontend: frontend)

        // When
        _ = try await client.submitLoginFlow(Sample.loginFlow(), values: OryFormValues(), pressing: Sample.submitAction())

        // Then the newer token stays
        #expect(try await storage.sessionToken() == "ory_st_newer")
    }

    @Test("A sign-in cancelled during the session check still stores the token")
    func cancelledSignInKeepsToken() async throws {
        // Given a login whose session falls short of the assurance level, and a caller that is
        // cancelled while the client checks the session
        let storage = InMemorySessionStorage(initialToken: nil)
        let frontend = FakeFrontendRepository(
            currentSession: .failure(.network(underlying: URLError(.cancelled))),
            submitLogin: .success(.success(session: Sample.session(), token: "ory_st_aal1")),
            duringCurrentSession: { withUnsafeCurrentTask { $0?.cancel() } }
        )
        let client = makeClient(storage: storage, frontend: frontend)

        // When
        let signIn = Task {
            try await client.submitLoginFlow(Sample.loginFlow(), values: OryFormValues(), pressing: Sample.submitAction())
        }
        _ = await signIn.result

        // Then the session Ory already created is kept
        #expect(signIn.isCancelled)
        #expect(try await storage.sessionToken() == "ory_st_aal1")
        #expect(await client.currentAuthenticationState == .signedIn(OrySignedInState(pendingStep: .secondFactor)))
    }

    @Test("A device sign-in without identity asks the server which step is pending")
    func deviceSignInWithoutIdentityAsksServer() async throws {
        let frontend = FakeFrontendRepository(
            currentSession: .failure(.secondFactorEnrollmentRequired),
            submitDeviceLogin: .success(.fake(token: "ory_st_aal1"))
        )
        let biometricKey = OryStoredDeviceKey(
            clientKeyID: "srv-bio",
            localKeyID: "apple",
            userVerification: .platform,
            identityID: "identity-1"
        )
        let client = makeClient(frontend: frontend, keyStore: InMemoryDeviceKeyStore(initial: biometricKey))

        _ = try await client.loginWithDevice()

        #expect(await client.currentAuthenticationState == .signedIn(OrySignedInState(pendingStep: .secondFactorEnrollment(nil))))
        #expect(await frontend.receivedSessionToken == "ory_st_aal1")
    }

    @Test("A session check that reports an enrollment keeps the settings flow the login named")
    func enrollmentRequirementKeepsKnownHandle() async throws {
        // Given a login that named the enrollment settings flow
        let continuation = FlowContinuation(settings: Self.enrollmentHandle)
        let client = makeClient(frontend: FakeFrontendRepository(
            currentSession: .failure(.secondFactorEnrollmentRequired),
            submitLogin: .success(.success(session: Sample.session(), token: "ory_st_aal1", continuation: continuation))
        ))
        _ = try await client.submitLoginFlow(Sample.loginFlow(), values: OryFormValues(), pressing: Sample.submitAction())

        // When the session check reports the enrollment without a flow
        await #expect(throws: OryClientError.self) {
            _ = try await client.currentSession()
        }

        // Then the named flow is kept
        #expect(await client.currentAuthenticationState == .signedIn(OrySignedInState(
            pendingStep: .secondFactorEnrollment(Self.enrollmentHandle)
        )))
    }

    @Test("A successful session check clears the pending step")
    func sessionCheckClearsPendingStep() async throws {
        // Given a session known to need a second factor
        let frontend = FakeFrontendRepository(
            submitLogin: .success(.success(session: Sample.session(), token: "ory_st_aal1"))
        )
        let client = makeClient(token: "ory_st_aal1", frontend: frontend)
        await client.tokens.setPendingStep(.secondFactor, ifStillStoring: "ory_st_aal1")
        var states = client.authenticationState.makeAsyncIterator()
        #expect(await states.next() == .signedIn(OrySignedInState(pendingStep: .secondFactor)))

        // When the server accepts the session
        _ = try await client.currentSession()

        // Then
        #expect(await states.next() == .signedIn(OrySignedInState()))
    }

    @Test("A settings flow that needs a second factor records the pending step")
    func settingsErrorRecordsPendingStep() async throws {
        // Given
        let client = makeClient(
            token: "ory_st_aal1",
            frontend: FakeFrontendRepository(createSettingsFlow: .failure(.secondFactorRequired))
        )

        // When
        await #expect(throws: OryClientError.self) {
            _ = try await client.createSettingsFlow(options: OrySettingsFlowOptions())
        }

        // Then
        #expect(await client.currentAuthenticationState == .signedIn(OrySignedInState(pendingStep: .secondFactor)))
    }

    @Test("A device step-up clears the pending second factor")
    func stepUpClearsPendingStep() async throws {
        // Given a session the server reports below AAL2, and an enrolled key
        let client = makeClient(
            token: "ory_st_aal1",
            frontend: FakeFrontendRepository(
                currentSession: .failure(.secondFactorRequired),
                submitDeviceLogin: .success(.fake(token: "ory_st_aal2"))
            ),
            keyStore: InMemoryDeviceKeyStore(initial: Self.possessionKey)
        )
        await #expect(throws: OryClientError.self) {
            _ = try await client.currentSession()
        }
        #expect(await client.currentAuthenticationState == .signedIn(OrySignedInState(pendingStep: .secondFactor)))

        // When
        _ = try await client.authenticateWithDevice()

        // Then
        #expect(await client.currentAuthenticationState == .signedIn(OrySignedInState()))
    }

    @Test("A requirement learned for a session that was signed out meanwhile is dropped")
    func requirementForSignedOutSessionIsDropped() async throws {
        // Given a session check during which the user signs out
        let reference = ClientReference()
        let frontend = FakeFrontendRepository(
            currentSession: .failure(.secondFactorRequired),
            duringCurrentSession: { try await reference.client?.logout() }
        )
        let client = makeClient(token: "ory_st_aal1", frontend: frontend)
        reference.client = client

        // When the check then reports a second factor
        await #expect(throws: OryClientError.self) {
            _ = try await client.currentSession()
        }

        // Then the sign-out stands
        #expect(await client.currentAuthenticationState == .signedOut)
    }

    // MARK: - Device PIN lock

    @Test("The device list reports this device's PIN lock", arguments: [
        ("locked", true),
        ("confirmed", false),
    ])
    func deviceListReportsLock(serverState: String, expected: Bool) async throws {
        // Given this device's key in the given server state
        let client = makeClient(
            token: "ory_st_1",
            frontend: FakeFrontendRepository(deviceKeyRecords: [Self.record(id: "srv-key", state: serverState)]),
            keyStore: InMemoryDeviceKeyStore(initial: Self.possessionKey)
        )

        // When
        _ = try await client.enrolledDevices()

        // Then
        #expect(await client.currentAuthenticationState == .signedIn(OrySignedInState(isDevicePINLocked: expected)))
    }

    @Test("Another device's lock is not this device's lock")
    func otherDeviceLockIsIgnored() async throws {
        let client = makeClient(
            token: "ory_st_1",
            frontend: FakeFrontendRepository(deviceKeyRecords: [
                Self.record(id: "other-key", state: "locked"),
                Self.record(id: "srv-key", state: "confirmed"),
            ]),
            keyStore: InMemoryDeviceKeyStore(initial: Self.possessionKey)
        )

        _ = try await client.enrolledDevices()

        #expect(await client.currentAuthenticationState == .signedIn(OrySignedInState()))
    }

    @Test("An unreadable device list leaves the device unlocked")
    func unreadableListLeavesUnlocked() async throws {
        let client = makeClient(
            token: "ory_st_1",
            frontend: FakeFrontendRepository(removalFlow: .failure(.network(underlying: URLError(.notConnectedToInternet)))),
            keyStore: InMemoryDeviceKeyStore(initial: Self.possessionKey)
        )

        await #expect(throws: OryClientError.self) {
            _ = try await client.enrolledDevices()
        }

        #expect(await client.currentAuthenticationState == .signedIn(OrySignedInState()))
    }

    @Test("An unreadable device key record leaves a known lock as it is")
    func unreadableKeyRecordKeepsLock() async throws {
        // Given a lock the client already knows of
        let keyStore = ReadFailingDeviceKeyStore(key: Self.possessionKey)
        let client = makeClient(
            token: "ory_st_1",
            frontend: FakeFrontendRepository(deviceKeyRecords: [Self.record(id: "srv-key", state: "locked")]),
            keyStore: keyStore
        )
        _ = try await client.enrolledDevices()

        // When the list reads but this device's key record does not
        await keyStore.setFailsReads(true)
        let devices = try await client.enrolledDevices()

        // Then the lock is kept, and no device is marked as this one
        #expect(await client.currentAuthenticationState == .signedIn(OrySignedInState(isDevicePINLocked: true)))
        #expect(!devices.contains { $0.isCurrentDevice })
    }

    @Test("A readable store without a key clears a known lock")
    func missingKeyClearsLock() async throws {
        // Given a lock the client already knows of
        let keyStore = InMemoryDeviceKeyStore(initial: Self.possessionKey)
        let client = makeClient(
            token: "ory_st_1",
            frontend: FakeFrontendRepository(deviceKeyRecords: [Self.record(id: "srv-key", state: "locked")]),
            keyStore: keyStore
        )
        _ = try await client.enrolledDevices()

        // When this device no longer has a key
        try await keyStore.clear()
        _ = try await client.enrolledDevices()

        // Then no lock is reported for it
        #expect(await client.currentAuthenticationState == .signedIn(OrySignedInState()))
    }

    @Test("Forgetting the device clears a known lock")
    func forgettingDeviceClearsLock() async throws {
        // Given a device whose PIN key the list reported locked
        let client = makeClient(
            token: "ory_st_1",
            frontend: FakeFrontendRepository(deviceKeyRecords: [Self.record(id: "srv-key", state: "locked")]),
            keyStore: InMemoryDeviceKeyStore(initial: Self.possessionKey)
        )
        _ = try await client.enrolledDevices()
        var states = client.authenticationState.makeAsyncIterator()
        #expect(await states.next() == .signedIn(OrySignedInState(isDevicePINLocked: true)))

        // When
        try await client.forgetDevice()

        // Then
        #expect(await states.next() == .signedIn(OrySignedInState()))
    }

    @Test("A known lock survives a sign-out and shows again after a password sign-in")
    func lockSurvivesSignOut() async throws {
        // Given a locked PIN key, then a sign-out
        let client = makeClient(
            token: "ory_st_1",
            frontend: FakeFrontendRepository(
                submitLogin: .success(.success(session: Sample.session(identity: Sample.identity()), token: "ory_st_2")),
                deviceKeyRecords: [Self.record(id: "srv-key", state: "locked")]
            ),
            keyStore: InMemoryDeviceKeyStore(initial: Self.possessionKey)
        )
        _ = try await client.enrolledDevices()
        try await client.logout()

        // When the user signs in with a password
        _ = try await client.submitLoginFlow(Sample.loginFlow(), values: OryFormValues(), pressing: Sample.submitAction())

        // Then the lock is still known
        #expect(await client.currentAuthenticationState == .signedIn(OrySignedInState(isDevicePINLocked: true)))
    }
}

/// Lets a fake's in-flight hook call back into the client it was injected into.
private final class ClientReference: @unchecked Sendable {
    var client: OryClient?
}

/// A device key store whose reads fail on demand, as a Keychain that is not available yet.
private actor ReadFailingDeviceKeyStore: OryDeviceKeyStore {

    nonisolated let deviceOperationScope = UUID().uuidString

    private var key: OryStoredDeviceKey?
    private var failsReads = false

    init(key: OryStoredDeviceKey?) {
        self.key = key
    }

    func setFailsReads(_ fails: Bool) {
        failsReads = fails
    }

    func enrolledKey() async throws -> OryStoredDeviceKey? {
        if failsReads {
            throw CocoaError(.fileReadNoPermission)
        }
        return key
    }

    func store(_ key: OryStoredDeviceKey) async throws { self.key = key }

    func clear() async throws { key = nil }
}
