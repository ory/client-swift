import Testing
@testable import OryTestDoubles

@Suite("Test process")
struct TestProcessTests {

    @Test("Given this test runs, when the process is checked, then it counts as running tests")
    func recognizesTests() {
        #expect(TestProcess.isRunningTests)
    }

    @Test("Given Swift Testing runs this test, when the process is checked, then Swift Testing is found")
    func findsSwiftTesting() {
        #expect(TestProcess.isSwiftTestingLoaded)
    }
}
