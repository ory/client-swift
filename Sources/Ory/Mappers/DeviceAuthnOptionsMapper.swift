import Foundation

/// Reads the iOS entry of the `first_factor_user_verification` list that the hidden
/// `deviceauthn_options` node carries as a JSON string.
enum DeviceAuthnOptionsMapper {

    static let nodeName = "deviceauthn_options"

    private struct Options: Decodable {
        let firstFactorUserVerification: [String: [String]]?

        enum CodingKeys: String, CodingKey {
            case firstFactorUserVerification = "first_factor_user_verification"
        }
    }

    /// The device keys the server lets sign in without a password, or `nil` when the server
    /// sends no list. An empty set is a list that admits no device key.
    static func firstFactorMethods(options: String?) -> Set<OryDeviceAuthenticationMethod>? {
        guard let options,
              let decoded = try? JSONDecoder().decode(Options.self, from: Data(options.utf8)),
              let lists = decoded.firstFactorUserVerification
        else { return nil }
        return Set((lists["iOS"] ?? []).compactMap { verification in
            switch verification {
            case "pin": .pin
            case "platform": .biometric
            default: nil
            }
        })
    }
}
