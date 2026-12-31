import Foundation

/// App-wide configuration for the example.
///
/// **Set your own Ory project before running** with the `ORY_PROJECT_URL` build setting, in the
/// target's build settings or on the command line:
/// `xcodebuild ORY_PROJECT_URL=https://<your-slug>.projects.oryapis.com`. The default is a
/// placeholder: the app launches with it, but every request fails until it points at a real
/// project. Find the URL in the Ory Console under your project's API endpoints.
///
/// To try the device-authentication screens, the project also needs the `deviceauthn` method
/// enabled and your app's `<TeamID>.<BundleID>` on its iOS allow-list.
enum AppConfiguration {

    /// Read from the `OryProjectURL` Info.plist key, which the build fills from `ORY_PROJECT_URL`.
    static let projectURL: URL = {
        let configured = Bundle.main.object(forInfoDictionaryKey: "OryProjectURL") as? String
        guard let configured, let url = URL(string: configured), url.scheme != nil else {
            preconditionFailure("Set ORY_PROJECT_URL to your project's URL, got \(configured ?? "nothing").")
        }
        return url
    }()
}
