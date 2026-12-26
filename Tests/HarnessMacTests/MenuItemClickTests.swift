import ApplicationServices
import HarnessCore
import HarnessProtocol
import Testing
@testable import HarnessMac

struct MenuItemClickTests {
    private func pressed(_ role: String, in window: WindowInfo) -> ActMethod.Params? {
        let params = PointerMethod.Params(target: Target(app: "Notes"), action: .click, element: ElementSelector(ref: "k4"))
        let target = PointerService.Placement(point: .zero, node: UINode(ref: "k4", role: role), element: nil)
        return PointerService.choosesFromMenu(params, target: target, window: WindowService.Window(info: window, element: AXUIElementCreateApplication(1)))
    }

    @Test func aClickOnAnItemOfAnOpenMenuChoosesIt() {
        let window = WindowInfo(
            id: 3, app: AppRef(name: "Notes", bundleIdentifier: nil, pid: 9), title: "Notes", frame: Rect(x: 0, y: 0, width: 10, height: 10),
            onScreen: true, minimized: false, focused: true, main: true, subrole: nil, hasSheet: false
        )
        let press = pressed("AXMenuItem", in: window)
        #expect(press?.action == .press && press?.element?.ref == "k4")
        #expect(pressed("AXButton", in: window) == nil)
    }
}
