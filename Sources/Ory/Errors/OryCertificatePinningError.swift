import Foundation

/// The client refused to talk to a server because of
/// ``OryClientConfiguration/pinnedPublicKeys``.
///
/// It means that no public key in the server's certificate chain is pinned, or that the system does
/// not trust the chain. Nothing was sent. Either the pins in your app are out of date, or something
/// between the app and the server intercepts the connection, for example a company proxy.
///
/// It is the underlying error of ``OryClientError/network(underlying:)``, and an
/// ``OryNetworkObserver`` receives it too:
///
/// ```swift
/// } catch let OryClientError.network(underlying) where underlying is OryCertificatePinningError {
///     // Load new pins and create a new client, or ask the user to update the app.
/// }
/// ```
public struct OryCertificatePinningError: Error, Sendable, LocalizedError {

    /// Creates the error, for example for a test of how your app handles it.
    public init() {}

    /// A sentence for logs, always in English.
    public var errorDescription: String? {
        "The server's certificate chain is not trusted or has no pinned public key."
    }
}
