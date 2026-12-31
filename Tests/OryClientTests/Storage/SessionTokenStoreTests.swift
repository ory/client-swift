import Foundation
import Testing
@testable import Ory

@Suite(.timeLimit(.minutes(1)))
struct SessionTokenStoreTests {

    @Test("Clients that share a session storage change the token one at a time")
    func sharedStorageChangesSerialize() async throws {
        // Given two clients' token stores over one storage, whose next read pauses mid-check
        let storage = PausingSessionStorage(token: "ory_st_old")
        let first = SessionTokenStore(storage: storage)
        let second = SessionTokenStore(storage: storage)

        // When one client clears the old token while the other stores a new one
        async let clearing: Void = first.clear(ifStillStoring: "ory_st_old")
        await storage.waitUntilReading()
        async let storing: Void = second.store("ory_st_new")
        try await Task.sleep(for: .milliseconds(200))
        await storage.release()
        try await clearing
        try await storing

        // Then the new token survives
        #expect(try await storage.sessionToken() == "ory_st_new")
    }

    // MARK: - Authentication state

    @Test("The first state follows the stored token", arguments: [
        (nil, OryAuthenticationState.signedOut),
        ("", .signedOut),
        ("ory_st_1", .signedIn(OrySignedInState())),
    ] as [(String?, OryAuthenticationState)])
    func firstStateFollowsStoredToken(token: String?, expected: OryAuthenticationState) async {
        // Given
        let store = SessionTokenStore(storage: ScriptedSessionStorage(token: token))

        // When
        var states = store.authenticationStates().makeAsyncIterator()

        // Then
        #expect(await states.next() == expected)
    }

    @Test("A storage read that fails counts as signed out until a later read succeeds")
    func failedFirstReadIsSignedOut() async throws {
        // Given a stored token that cannot be read yet
        let storage = ScriptedSessionStorage(token: "ory_st_1", failsReads: true)
        let store = SessionTokenStore(storage: storage)
        var states = store.authenticationStates().makeAsyncIterator()
        #expect(await states.next() == .signedOut)

        // When the storage becomes readable and the client reads the token
        await storage.setFailsReads(false)
        _ = try await store.token()

        // Then the state catches up
        #expect(await states.next() == .signedIn(OrySignedInState()))
    }

    @Test("Storing and clearing the token send signed in, then signed out")
    func storeAndClearSendChanges() async throws {
        // Given
        let store = SessionTokenStore(storage: ScriptedSessionStorage(token: nil))
        var states = store.authenticationStates().makeAsyncIterator()
        #expect(await states.next() == .signedOut)

        // When / Then
        try await store.store("ory_st_1")
        #expect(await states.next() == .signedIn(OrySignedInState()))
        try await store.clear()
        #expect(await states.next() == .signedOut)
    }

    @Test("A token stored over another one sends nothing")
    func replacingTokenSendsNothing() async throws {
        // Given a signed-in observer
        let store = SessionTokenStore(storage: ScriptedSessionStorage(token: "ory_st_1"))
        var states = store.authenticationStates(bufferingPolicy: .unbounded).makeAsyncIterator()
        #expect(await states.next() == .signedIn(OrySignedInState()))

        // When the token is stored again and replaced, then cleared
        try await store.store("ory_st_2")
        #expect(try await store.replaceWithCompleteSession("ory_st_2", with: "ory_st_3"))
        try await store.clear()

        // Then the next value is the sign-out, with no repeated signed in before it
        #expect(await states.next() == .signedOut)
    }

    @Test("A failed write leaves the state unchanged")
    func failedWriteSendsNothing() async throws {
        // Given a storage that rejects writes
        let storage = ScriptedSessionStorage(token: nil, failsWrites: true)
        let store = SessionTokenStore(storage: storage)

        // When storing a token fails
        await #expect(throws: ScriptedSessionStorage.Failure.self) {
            try await store.store("ory_st_1")
        }

        // Then the state is still signed out
        var states = store.authenticationStates().makeAsyncIterator()
        #expect(await states.next() == .signedOut)
    }

    // MARK: - Pending step

    @Test("A read keeps the pending step of the stored token")
    func readKeepsPendingStep() async throws {
        // Given a second factor pending for the stored token
        let store = SessionTokenStore(storage: ScriptedSessionStorage(token: nil))
        try await store.store("ory_st_1", pendingStep: .secondFactor)

        // When the token is read
        _ = try await store.token()

        // Then the step stays
        #expect(await store.loadedState() == .signedIn(OrySignedInState(pendingStep: .secondFactor)))
    }

    @Test("A read that finds another token drops the pending step of the old one")
    func readOfAnotherTokenDropsPendingStep() async throws {
        // Given a second factor pending for the stored token
        let storage = ScriptedSessionStorage(token: nil)
        let store = SessionTokenStore(storage: storage)
        try await store.store("ory_st_1", pendingStep: .secondFactor)

        // When another client sharing the storage signs in with a complete session
        try await SessionTokenStore(storage: storage).store("ory_st_2")
        _ = try await store.token()

        // Then the step of the old token no longer applies
        #expect(await store.loadedState() == .signedIn(OrySignedInState()))
    }

    @Test("An enrollment without a handle keeps the handle known for the same token only")
    func enrollmentHandleBelongsToItsToken() async throws {
        // Given an enrollment pending with a known settings flow
        let handle = OrySettingsHandle(flowID: "settings-1")
        let storage = ScriptedSessionStorage(token: nil)
        let store = SessionTokenStore(storage: storage)
        try await store.store("ory_st_1", pendingStep: .secondFactorEnrollment(handle))

        // When the same token reports the enrollment without a flow
        await store.setPendingStep(.secondFactorEnrollment(nil), ifStillStoring: "ory_st_1")

        // Then the known flow stays
        #expect(await store.loadedState() == .signedIn(OrySignedInState(pendingStep: .secondFactorEnrollment(handle))))

        // When another client stored a new token, and that token reports an enrollment without a flow
        try await SessionTokenStore(storage: storage).store("ory_st_2")
        await store.setPendingStep(.secondFactorEnrollment(nil), ifStillStoring: "ory_st_2")

        // Then the flow of the old token is not carried over
        #expect(await store.loadedState() == .signedIn(OrySignedInState(pendingStep: .secondFactorEnrollment(nil))))
    }

    @Test("A pending step is recorded only for the token it was learned with")
    func pendingStepNeedsItsToken() async throws {
        let store = SessionTokenStore(storage: ScriptedSessionStorage(token: nil))
        try await store.store("ory_st_1")

        await store.setPendingStep(.secondFactor, ifStillStoring: "ory_st_other")
        #expect(await store.loadedState() == .signedIn(OrySignedInState()))

        await store.setPendingStep(.secondFactor, ifStillStoring: "ory_st_1")
        #expect(await store.loadedState() == .signedIn(OrySignedInState(pendingStep: .secondFactor)))
    }

    @Test("Clearing a token that was already replaced keeps the state")
    func conditionalClearOfReplacedTokenSendsNothing() async throws {
        // Given a signed-in observer whose token was replaced
        let store = SessionTokenStore(storage: ScriptedSessionStorage(token: "ory_st_new"))
        var states = store.authenticationStates(bufferingPolicy: .unbounded).makeAsyncIterator()
        #expect(await states.next() == .signedIn(OrySignedInState()))

        // When the old token is cleared conditionally, then the current one is cleared
        try await store.clear(ifStillStoring: "ory_st_old")
        try await store.clear(ifStillStoring: "ory_st_new")

        // Then only the second clear signs out
        #expect(await states.next() == .signedOut)
    }

    @Test("Every subscriber receives the current state and later changes")
    func severalSubscribers() async throws {
        // Given two observers
        let store = SessionTokenStore(storage: ScriptedSessionStorage(token: nil))
        var first = store.authenticationStates().makeAsyncIterator()
        var second = store.authenticationStates().makeAsyncIterator()
        #expect(await first.next() == .signedOut)
        #expect(await second.next() == .signedOut)

        // When
        try await store.store("ory_st_1")

        // Then
        #expect(await first.next() == .signedIn(OrySignedInState()))
        #expect(await second.next() == .signedIn(OrySignedInState()))
    }

    @Test("A cancelled subscriber is removed")
    func cancelledSubscriberIsRemoved() async throws {
        // Given an observing task
        let store = SessionTokenStore(storage: ScriptedSessionStorage(token: nil))
        let observing = Task {
            for await _ in store.authenticationStates() {}
        }
        while await store.subscriberCount == 0 {
            try Task.checkCancellation()
            await Task.yield()
        }

        // When the task is cancelled
        observing.cancel()
        await observing.value

        // Then the store no longer holds its stream
        while await store.subscriberCount > 0 {
            try Task.checkCancellation()
            await Task.yield()
        }
        #expect(await store.subscriberCount == 0)
    }

    @Test("A stream cancelled before it subscribed is never kept")
    func streamCancelledBeforeSubscribing() async throws {
        // Given a stream that is dropped right away
        let store = SessionTokenStore(storage: ScriptedSessionStorage(token: nil))
        do {
            _ = store.authenticationStates()
        }

        // When a live subscriber registers after it
        var states = store.authenticationStates().makeAsyncIterator()
        #expect(await states.next() == .signedOut)

        // Then only the live subscriber is kept, also once every queued registration ran
        for _ in 0..<100 {
            await Task.yield()
        }
        #expect(await store.subscriberCount == 1)
    }
}

/// A storage whose reads or writes can be made to fail.
private actor ScriptedSessionStorage: OrySessionStorage {

    struct Failure: Error {}

    private var token: String?
    private var failsReads: Bool
    private let failsWrites: Bool

    init(token: String?, failsReads: Bool = false, failsWrites: Bool = false) {
        self.token = token
        self.failsReads = failsReads
        self.failsWrites = failsWrites
    }

    func setFailsReads(_ fails: Bool) {
        failsReads = fails
    }

    func sessionToken() async throws -> String? {
        if failsReads { throw Failure() }
        return token
    }

    func store(sessionToken: String) async throws {
        if failsWrites { throw Failure() }
        token = sessionToken
    }

    func clear() async throws {
        if failsWrites { throw Failure() }
        token = nil
    }
}

/// A storage whose first read waits until `release()`, so another call can run in between.
private actor PausingSessionStorage: OrySessionStorage {
    private var token: String?
    private var pauseNextRead = true
    private var isReading = false
    private var isReleased = false
    private var readingWaiter: CheckedContinuation<Void, Never>?
    private var releaseWaiter: CheckedContinuation<Void, Never>?

    init(token: String?) {
        self.token = token
    }

    func sessionToken() async throws -> String? {
        let value = token
        if pauseNextRead {
            pauseNextRead = false
            isReading = true
            readingWaiter?.resume()
            readingWaiter = nil
            if !isReleased {
                await withCheckedContinuation { releaseWaiter = $0 }
            }
        }
        return value
    }

    func store(sessionToken: String) async throws {
        token = sessionToken
    }

    func clear() async throws {
        token = nil
    }

    func waitUntilReading() async {
        guard !isReading else { return }
        await withCheckedContinuation { readingWaiter = $0 }
    }

    func release() {
        isReleased = true
        releaseWaiter?.resume()
        releaseWaiter = nil
    }
}
