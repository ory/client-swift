import Foundation

/// One backup code (lookup secret), read from a settings flow with ``OryFlow/lookupSecrets``.
///
/// Backup codes are a second factor for when the authenticator app is out of reach. Each code
/// works once. A used code has no ``code`` any more, only when it was used:
///
/// ```swift
/// for secret in flow.lookupSecrets {
///     if let code = secret.code {
///         Text(code).monospaced()
///     } else {
///         Text("Used").strikethrough()
///     }
/// }
/// ```
///
/// Printing, interpolating or `dump`-ing a secret leaves out ``code``, so it does not reach logs.
public struct OryLookupSecret: Sendable, Hashable {

    /// The code to type at a second-factor sign-in, or `nil` once it was used.
    public let code: String?

    /// When the code was used, or `nil` while it is unused or when the server does not say.
    public let usedAt: Date?

    /// Whether the code was used and no longer signs in.
    public var isUsed: Bool {
        code == nil
    }

    /// Creates an unused code. Provided for tests and previews.
    public init(code: String) {
        self.code = code
        self.usedAt = nil
    }

    /// Creates a used code. Provided for tests and previews.
    public init(usedAt: Date?) {
        self.code = nil
        self.usedAt = usedAt
    }
}

extension OryLookupSecret: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {

    /// A description without the code, for example `OryLookupSecret(isUsed: false)`.
    public var description: String {
        "OryLookupSecret(isUsed: \(isUsed))"
    }

    /// The same as ``description``.
    public var debugDescription: String {
        description
    }

    /// A mirror without the code, so `dump` and `po` do not show it.
    public var customMirror: Mirror {
        Mirror(self, children: ["isUsed": isUsed, "usedAt": usedAt as Any], displayStyle: .struct)
    }
}
