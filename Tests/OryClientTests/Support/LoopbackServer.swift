import Foundation
import Network

/// An HTTP server on this machine. It answers every request with `response`, or accepts the
/// connection and never answers when `response` is `nil`.
final class LoopbackServer: @unchecked Sendable {

    let url: URL

    private let listener: NWListener
    private let response: String?
    private let queue: DispatchQueue
    private var connections: [NWConnection] = []
    private var requests = 0

    /// How many requests arrived.
    var requestCount: Int { queue.sync { requests } }

    init(response: String?) async throws {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        let listener = try NWListener(using: parameters)
        let queue = DispatchQueue(label: "LoopbackServer")
        listener.newConnectionHandler = { $0.cancel() }
        let states = AsyncStream<NWListener.State>.makeStream()
        listener.stateUpdateHandler = { states.continuation.yield($0) }
        listener.start(queue: queue)
        for await state in states.stream {
            if case .failed(let error) = state { throw error }
            if case .ready = state { break }
        }

        self.url = URL(string: "http://127.0.0.1:\(listener.port!.rawValue)")!
        self.listener = listener
        self.response = response
        self.queue = queue
        listener.newConnectionHandler = { [weak self] in self?.serve($0) }
    }

    deinit {
        listener.cancel()
        connections.forEach { $0.cancel() }
    }

    private func serve(_ connection: NWConnection) {
        connections.append(connection)
        connection.start(queue: queue)
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] _, _, _, _ in
            guard let self else { return }
            requests += 1
            guard let response else { return }
            connection.send(content: Data(response.utf8), completion: .contentProcessed { _ in connection.cancel() })
        }
    }
}
