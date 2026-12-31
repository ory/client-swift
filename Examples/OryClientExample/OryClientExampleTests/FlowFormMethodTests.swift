import Ory
import Testing
@testable import OryClientExample

@MainActor
struct FlowFormMethodTests {

    private let methods: [OryNodeGroup] = [.profile, .password]

    @Test("The preferred method is shown when nothing else chose one")
    func preferredMethodShown() {
        let shown = FlowFormView.shownMethod(in: methods, selected: nil, active: nil, preferred: .password)

        #expect(shown == .password)
    }

    @Test("The user's choice wins over the preferred method")
    func selectionWins() {
        let shown = FlowFormView.shownMethod(in: methods, selected: .profile, active: nil, preferred: .password)

        #expect(shown == .profile)
    }

    @Test("The method the flow is in the middle of wins over the preferred method")
    func activeMethodWins() {
        let shown = FlowFormView.shownMethod(in: methods, selected: nil, active: .profile, preferred: .password)

        #expect(shown == .profile)
    }

    @Test("A preferred method the flow does not offer falls back to the first method")
    func unknownPreferenceFallsBack() {
        let shown = FlowFormView.shownMethod(in: [.profile], selected: nil, active: nil, preferred: .password)

        #expect(shown == .profile)
    }
}
