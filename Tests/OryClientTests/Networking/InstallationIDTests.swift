import Foundation
import OryTestDoubles
import Testing
@testable import Ory

@Suite("Installation ID")
struct InstallationIDTests {

    private let projectURL = URL(string: "https://example.ory")!

    private func idFile(in directory: URL) -> URL {
        directory.appendingPathComponent("installation-id")
    }

    @Test("The ID is created once and read back by a later launch")
    func persistsAcrossLaunches() async throws {
        // Given
        let directory = URL.temporaryTestDirectory()
        let first = try #require(await InstallationIDStore(directory: directory).id())

        // When
        let second = await InstallationIDStore(directory: directory).id()

        // Then
        #expect(second == first)
        #expect(try String(contentsOf: idFile(in: directory), encoding: .utf8) == first.uuidString.lowercased())
    }

    @Test("Removing the file, as deleting the app does, gives a new ID")
    func newIDAfterReinstall() async throws {
        // Given
        let directory = URL.temporaryTestDirectory()
        let first = try #require(await InstallationIDStore(directory: directory).id())
        try FileManager.default.removeItem(at: idFile(in: directory))

        // When
        let second = await InstallationIDStore(directory: directory).id()

        // Then
        #expect(second != nil)
        #expect(second != first)
    }

    @Test("The ID file is excluded from backups")
    func excludedFromBackup() async throws {
        // Given
        let directory = URL.temporaryTestDirectory()

        // When
        _ = try #require(await InstallationIDStore(directory: directory).id())

        // Then
        let values = try idFile(in: directory).resourceValues(forKeys: [.isExcludedFromBackupKey])
        #expect(values.isExcludedFromBackup == true)
    }

    @Test("A stored ID that is not excluded from backups yet is excluded before it is used")
    func excludesStoredFile() async throws {
        // Given
        let directory = URL.temporaryTestDirectory()
        let stored = UUID()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data(stored.uuidString.lowercased().utf8).write(to: idFile(in: directory))

        // When
        let id = await InstallationIDStore(directory: directory).id()

        // Then
        #expect(id == stored)
        let values = try idFile(in: directory).resourceValues(forKeys: [.isExcludedFromBackupKey])
        #expect(values.isExcludedFromBackup == true)
    }

    @Test("A file that does not hold a UUID is replaced")
    func replacesCorruptFile() async throws {
        // Given
        let directory = URL.temporaryTestDirectory()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data("not-a-uuid".utf8).write(to: idFile(in: directory))

        // When
        let id = try #require(await InstallationIDStore(directory: directory).id())

        // Then
        #expect(try String(contentsOf: idFile(in: directory), encoding: .utf8) == id.uuidString.lowercased())
    }

    @Test("A file that cannot be read yet keeps its ID and no ID is sent")
    func keepsUnreadableFile() async throws {
        // Given
        let directory = URL.temporaryTestDirectory()
        let stored = try #require(await InstallationIDStore(directory: directory).id())
        let file = idFile(in: directory)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: file.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path) }

        // When
        let id = await InstallationIDStore(directory: directory).id()

        // Then
        #expect(id == nil)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        #expect(try String(contentsOf: file, encoding: .utf8) == stored.uuidString.lowercased())
    }

    @Test("Every request to the project carries the ID, visible to interceptors and the observer")
    func everyRequestCarriesHeader() async throws {
        // Given
        let store = InstallationIDStore(directory: .temporaryTestDirectory())
        let client = URLSessionHTTPClient(baseURL: projectURL, installationIDStore: store)
        let expected = try #require(await store.id()).uuidString.lowercased()
        let request = ResolvedHTTPRequest(method: .get, url: projectURL.appendingPathComponent("probe"), body: nil, sessionToken: nil)

        // When
        let (urlRequest, outgoing, event) = try await client.makeURLRequest(request)

        // Then
        #expect(urlRequest.value(forHTTPHeaderField: "Ory-Client-Installation-Id") == expected)
        #expect(outgoing.headers["Ory-Client-Installation-Id"] == expected)
        #expect(event.headers["Ory-Client-Installation-Id"] == expected)
    }

    @Test("Clients built from configurations share one ID, and a client that turns it off sends none")
    func configurationWiring() async throws {
        // Given
        let store = InstallationIDStore(directory: .temporaryTestDirectory())
        let capture = HeaderCapture()
        func makeClient(sendsInstallationID: Bool) -> OryClient {
            var configuration = OryClientConfiguration(
                projectURL: projectURL,
                sessionStorage: InMemorySessionStorage(),
                deviceKeyStore: InMemoryDeviceKeyStore(),
                requestInterceptors: [capture],
                sendsInstallationID: sendsInstallationID
            )
            configuration.installationIDStore = store
            return OryClient(configuration: configuration)
        }

        // When
        _ = try? await makeClient(sendsInstallationID: true).createRegistrationFlow()
        _ = try? await makeClient(sendsInstallationID: true).createRegistrationFlow()
        _ = try? await makeClient(sendsInstallationID: false).createRegistrationFlow()

        // Then
        let expected = try #require(await store.id()).uuidString.lowercased()
        #expect(await capture.installationIDs == [expected, expected, nil])
    }

    @Test("No ID is sent when the app turns it off")
    func noHeaderWithoutStore() async throws {
        // Given
        let client = URLSessionHTTPClient(baseURL: projectURL, installationIDStore: nil)
        let request = ResolvedHTTPRequest(method: .get, url: projectURL.appendingPathComponent("probe"), body: nil, sessionToken: nil)

        // When
        let (urlRequest, _, _) = try await client.makeURLRequest(request)

        // Then
        #expect(urlRequest.value(forHTTPHeaderField: "Ory-Client-Installation-Id") == nil)
    }
}

/// Records the installation ID header of each request and stops it before it is sent.
private actor HeaderCapture: OryRequestInterceptor {

    private(set) var installationIDs: [String?] = []

    func intercept(_ request: OryOutgoingRequest) async throws -> OryOutgoingRequest {
        installationIDs.append(request.headers["Ory-Client-Installation-Id"])
        throw CancellationError()
    }
}

extension URL {

    /// A directory that does not exist yet, unique to one test.
    static func temporaryTestDirectory() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("ory-tests-\(UUID().uuidString)")
    }
}
