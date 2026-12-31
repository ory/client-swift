import CryptoKit
import Foundation
import Security

/// The keys of ``OryClientConfiguration/pinnedPublicKeys``, compared with the chain of a server.
struct PinnedPublicKeys: Sendable {

    private let hashes: Set<Data>

    init(_ pins: [String]) {
        hashes = Set(pins.compactMap { Data(base64Encoded: $0) })
    }

    /// Throws ``MalformedPinError`` for the first pin that is not the base64 form of a SHA-256 hash.
    static func validate(_ pins: [String]) throws(MalformedPinError) {
        for pin in pins where Data(base64Encoded: pin)?.count != SHA256.byteCount {
            throw MalformedPinError(pin: pin)
        }
    }

    /// Whether the system trusts the server and a key of its certificate chain is pinned.
    func accept(_ trust: SecTrust) -> Bool {
        // The evaluation has to come first. Until then the chain is what the server sent, and an
        // attacker can send a certificate with a pinned key along.
        guard SecTrustEvaluateWithError(trust, nil) else { return false }
        return Self.chain(of: trust).contains { certificate in
            Self.hash(of: certificate).map(hashes.contains) ?? false
        }
    }

    /// The SHA-256 hash of the certificate's SubjectPublicKeyInfo (RFC 5280, 4.1), or `nil` for an
    /// algorithm that is not supported.
    static func hash(of certificate: SecCertificate) -> Data? {
        guard let key = SecCertificateCopyKey(certificate),
              let bytes = SecKeyCopyExternalRepresentation(key, nil) as Data?,
              let algorithm = algorithmIdentifier(of: key)
        else { return nil }
        // Security returns the bare key, so the structure around it is built here.
        let info = der(0x30, algorithm + der(0x03, [0] + bytes))
        return Data(SHA256.hash(data: info))
    }

    private static func chain(of trust: SecTrust) -> [SecCertificate] {
        #if os(iOS)
        guard #available(iOS 15.0, *) else {
            return (0..<SecTrustGetCertificateCount(trust)).compactMap { SecTrustGetCertificateAtIndex(trust, $0) }
        }
        #endif
        return SecTrustCopyCertificateChain(trust) as? [SecCertificate] ?? []
    }

    /// The DER form of the AlgorithmIdentifier (RFC 3279, RFC 5480).
    private static func algorithmIdentifier(of key: SecKey) -> [UInt8]? {
        let attributes = SecKeyCopyAttributes(key) as? [CFString: Any]
        guard let type = attributes?[kSecAttrKeyType] as? String,
              let size = attributes?[kSecAttrKeySizeInBits] as? Int
        else { return nil }
        if type == kSecAttrKeyTypeRSA as String {
            return der(0x30, [0x06, 0x09, 0x2a, 0x86, 0x48, 0x86, 0xf7, 0x0d, 0x01, 0x01, 0x01, 0x05, 0x00])
        }
        guard type == kSecAttrKeyTypeECSECPrimeRandom as String else { return nil }
        let curve: [UInt8]
        switch size {
        case 256: curve = [0x06, 0x08, 0x2a, 0x86, 0x48, 0xce, 0x3d, 0x03, 0x01, 0x07]
        case 384: curve = [0x06, 0x05, 0x2b, 0x81, 0x04, 0x00, 0x22]
        case 521: curve = [0x06, 0x05, 0x2b, 0x81, 0x04, 0x00, 0x23]
        default: return nil
        }
        return der(0x30, [0x06, 0x07, 0x2a, 0x86, 0x48, 0xce, 0x3d, 0x02, 0x01] + curve)
    }

    private static func der(_ tag: UInt8, _ content: [UInt8]) -> [UInt8] {
        guard content.count > 127 else { return [tag, UInt8(content.count)] + content }
        let length = withUnsafeBytes(of: content.count.bigEndian) { Array($0.drop { $0 == 0 }) }
        return [tag, 0x80 | UInt8(length.count)] + length + content
    }
}

struct MalformedPinError: Error, Sendable, LocalizedError {
    let pin: String

    var errorDescription: String? {
        "\"\(pin)\" in pinnedPublicKeys is not the base64-encoded SHA-256 hash of a public key."
    }
}
