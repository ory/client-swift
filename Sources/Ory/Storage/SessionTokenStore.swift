import Foundation

/// Runs reads and writes of stored session tokens one at a time, so a decision based on the token
/// a request was sent with cannot clear or overwrite a token that another call stored while the
/// request was in flight.
///
/// The queue is shared by every client in the process, because two clients can share one stored
/// token: the same storage, or two Keychain storages for the same service. The storage methods are
/// `async`, so actor isolation alone would let another call run between a read and the write that
/// depends on it. Each operation waits for the previous one instead.
///
/// The store also owns this client's ``OryAuthenticationState``. Every operation updates it inside
/// its turn on the queue, after storage succeeded, so subscribers see changes in the order the
/// token changed.
actor SessionTokenStore {

    private typealias Subscriber = AsyncStream<OryAuthenticationState>.Continuation

    /// Whether a token is stored and, when it is, the step the client knows that token still needs.
    private enum TokenState: Equatable {
        case absent
        case present(token: String, pendingStep: OryPendingStep?)
    }

    private let storage: OrySessionStorage
    private var tokenState: TokenState?
    private var isDevicePINLocked = false
    private var sentState: OryAuthenticationState?
    private var subscribers: [UUID: Subscriber] = [:]

    init(storage: OrySessionStorage) {
        self.storage = storage
    }

    func token() async throws -> String? {
        try await serialized { storage in
            let token = try await storage.sessionToken()
            await self.observeStoredToken(token)
            return token
        }
    }

    /// Stores `token` for a new session whose pending step is `pendingStep`.
    func store(_ token: String, pendingStep: OryPendingStep? = nil) async throws {
        try await serialized { storage in
            try await storage.store(sessionToken: token)
            await self.setTokenState(Self.tokenState(for: token, pendingStep: pendingStep))
        }
    }

    func clear() async throws {
        try await serialized { storage in
            try await storage.clear()
            await self.setTokenState(.absent)
        }
    }

    /// Clears the stored token only while it is still `token`.
    func clear(ifStillStoring token: String) async throws {
        try await serialized { storage in
            if try await storage.sessionToken() == token {
                try await storage.clear()
                await self.setTokenState(.absent)
            }
        }
    }

    /// Stores `replacement` only while `current` is still the stored token, and records that the
    /// session has no pending step.
    ///
    /// - Returns: Whether `current` was still stored. A `nil` or unchanged `replacement` writes
    ///   nothing.
    func replaceWithCompleteSession(_ current: String, with replacement: String?) async throws -> Bool {
        try await serialized { storage in
            guard try await storage.sessionToken() == current else {
                return false
            }
            let stored = replacement ?? current
            if stored != current {
                try await storage.store(sessionToken: stored)
            }
            await self.setTokenState(.present(token: stored, pendingStep: nil))
            return true
        }
    }

    /// Records what the server said about the session of `token`, while it is still the stored
    /// token. A missing enrollment handle keeps the one already known for the same step.
    func setPendingStep(_ pendingStep: OryPendingStep?, ifStillStoring token: String) async {
        _ = try? await serialized { storage in
            guard try await storage.sessionToken() == token else {
                return
            }
            await self.updatePendingStep(pendingStep, of: token)
        }
    }

    func setDevicePINLocked(_ locked: Bool) {
        isDevicePINLocked = locked
        publishIfChanged()
    }

    /// A new stream of this client's authentication state: the current state, then every change.
    ///
    /// - Parameter bufferingPolicy: Tests pass `.unbounded` to see every value sent.
    nonisolated func authenticationStates(
        bufferingPolicy: AsyncStream<OryAuthenticationState>.Continuation.BufferingPolicy = .bufferingNewest(1)
    ) -> AsyncStream<OryAuthenticationState> {
        AsyncStream(bufferingPolicy: bufferingPolicy) { subscriber in
            let id = UUID()
            subscriber.onTermination = { _ in
                Task { await self.unsubscribe(id) }
            }
            Task { await self.subscribe(id, subscriber) }
        }
    }

    private func subscribe(_ id: UUID, _ subscriber: Subscriber) async {
        let current = await loadedState()
        // A stream cancelled before this ran is already terminated and must not be kept.
        guard case .enqueued = subscriber.yield(current) else {
            return
        }
        subscribers[id] = subscriber
    }

    private func unsubscribe(_ id: UUID) {
        subscribers[id] = nil
    }

    var subscriberCount: Int {
        subscribers.count
    }

    /// The current state, reading the stored token on first use. A failed read counts as signed
    /// out: every call that needs the token fails the same way.
    func loadedState() async -> OryAuthenticationState {
        if tokenState == nil {
            _ = try? await serialized { storage in
                let token = try? await storage.sessionToken()
                await self.restore(Self.tokenState(for: token, pendingStep: nil))
            }
        }
        return currentState ?? .signedOut
    }

    /// Sets the state read from storage, unless an operation queued earlier already set it.
    private func restore(_ restored: TokenState) {
        if tokenState == nil {
            tokenState = restored
            sentState = currentState
        }
    }

    /// A read keeps the pending step of the token it finds, when that token is already known.
    private func observeStoredToken(_ token: String?) {
        if let token, case .present(token, _) = tokenState {
            return
        }
        setTokenState(Self.tokenState(for: token, pendingStep: nil))
    }

    /// Records the step of `token`. An enrollment without a handle keeps the handle already known
    /// for that token; a step known for another token is dropped.
    private func updatePendingStep(_ pendingStep: OryPendingStep?, of token: String) {
        var pendingStep = pendingStep
        if case .secondFactorEnrollment(nil) = pendingStep,
           case .present(token, .secondFactorEnrollment(let known?)) = tokenState {
            pendingStep = .secondFactorEnrollment(known)
        }
        setTokenState(.present(token: token, pendingStep: pendingStep))
    }

    private func setTokenState(_ new: TokenState) {
        tokenState = new
        publishIfChanged()
    }

    private var currentState: OryAuthenticationState? {
        switch tokenState {
        case nil:
            return nil
        case .absent:
            return .signedOut
        case let .present(_, pendingStep):
            return .signedIn(OrySignedInState(pendingStep: pendingStep, isDevicePINLocked: isDevicePINLocked))
        }
    }

    private func publishIfChanged() {
        guard let current = currentState, current != sentState else {
            return
        }
        sentState = current
        for (id, subscriber) in subscribers {
            if case .terminated = subscriber.yield(current) {
                subscribers[id] = nil
            }
        }
    }

    private static func tokenState(for token: String?, pendingStep: OryPendingStep?) -> TokenState {
        guard let token, !token.isEmpty else {
            return .absent
        }
        return .present(token: token, pendingStep: pendingStep)
    }

    private func serialized<T: Sendable>(
        _ operation: @escaping @Sendable (OrySessionStorage) async throws -> T
    ) async throws -> T {
        let storage = storage
        return try await SessionTokenQueue.shared.run { try await operation(storage) }
    }
}

private actor SessionTokenQueue {

    static let shared = SessionTokenQueue()

    private var tail: Task<Void, Never>?

    func run<T: Sendable>(_ operation: @escaping @Sendable () async throws -> T) async throws -> T {
        let previous = tail
        let task = Task {
            await previous?.value
            return try await operation()
        }
        tail = Task { _ = try? await task.value }
        return try await task.value
    }
}
