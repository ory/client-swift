import Foundation

/// Keeps the random ID sent in the ``HTTPHeader/installationID`` header.
///
/// The ID lives in a file in the app's container, excluded from backups. Deleting the app
/// removes it, and a backup restored on another device does not bring it along, so every
/// install on every device gets its own ID. The Keychain would survive deleting the app, and
/// `UserDefaults` is part of backups.
actor InstallationIDStore {

    static let shared = InstallationIDStore(directory: defaultDirectory)

    private let fileURL: URL
    private var cached: UUID?

    init(directory: URL) {
        fileURL = directory.appendingPathComponent("installation-id")
    }

    /// The ID, created on first use. `nil` when the file can neither be read nor created, for
    /// example while the device is locked after a restart; the next call tries again.
    func id() -> UUID? {
        if let cached { return cached }
        cached = load()
        return cached
    }

    private func load() -> UUID? {
        if let data = try? Data(contentsOf: fileURL) {
            if let id = UUID(uuidString: String(decoding: data, as: UTF8.self)) {
                return excludeFromBackup() ? id : nil
            }
            try? FileManager.default.removeItem(at: fileURL)
        }
        return create()
    }

    private func create() -> UUID? {
        let id = UUID()
        do {
            try FileManager.default.createDirectory(
                at: fileURL.deletingLastPathComponent(),
                withIntermediateDirectories: true
            )
            // `.withoutOverwriting`: a file that exists but cannot be read yet (data protection
            // before the first unlock) must keep its ID.
            try Data(id.uuidString.lowercased().utf8).write(
                to: fileURL,
                options: [.withoutOverwriting, .completeFileProtectionUntilFirstUserAuthentication]
            )
        } catch {
            return nil
        }
        guard excludeFromBackup() else {
            try? FileManager.default.removeItem(at: fileURL)
            return nil
        }
        return id
    }

    /// Runs on every load too, so a file left by a launch that ended before this step is
    /// excluded before its ID is sent.
    private func excludeFromBackup() -> Bool {
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var file = fileURL
        return (try? file.setResourceValues(values)) != nil
    }

    /// The bundle identifier keeps apps outside the macOS sandbox, which share one Application
    /// Support directory, from sharing an ID.
    static var defaultDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent(Bundle.main.bundleIdentifier ?? "Ory")
            .appendingPathComponent("sh.ory.client")
    }
}
