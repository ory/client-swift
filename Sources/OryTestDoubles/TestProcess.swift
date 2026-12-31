import Foundation

/// Tells a process that runs tests from an app.
enum TestProcess {

    /// Whether XCTest or Swift Testing is loaded into this process. `swift test` can run Swift Testing
    /// without loading XCTest.
    static var isRunningTests: Bool {
        NSClassFromString("XCTestCase") != nil || isSwiftTestingLoaded
    }

    /// Looks for the entry point that Swift Testing keeps stable for the tools that start it.
    static var isSwiftTestingLoaded: Bool {
        // Swift does not import the C macro `RTLD_DEFAULT`, which is the pointer -2.
        let everyLoadedImage = UnsafeMutableRawPointer(bitPattern: -2)
        return dlsym(everyLoadedImage, "swt_abiv0_getEntryPoint") != nil
    }
}
