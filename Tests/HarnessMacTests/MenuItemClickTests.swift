import ApplicationServices
import HarnessCore
import HarnessProtocol
import Testing
@testable import HarnessMac

struct MenuItemClickTests {
    private func pressed(_ role: String, in window: WindowInfo, isInPage: Bool = false, real: Bool? = nil, modifiers: [String] = []) -> ActMethod.Params? {
        var params = PointerMethod.Params(target: Target(app: "Notes"), action: .click, element: ElementSelector(ref: "k4"))
        params.real = real
        params.modifiers = modifiers
        let element = AXUIElementCreateApplication(1)
        let target = PointerService.Placement(point: .zero, node: UINode(ref: "k4", role: role), element: element)
        return PointerService.choosesFromMenu(params, target: target, window: WindowService.Window(info: window, element: element), isInPage: { _ in isInPage })
    }

    @Test func aClickOnAnItemOfAnOpenMenuChoosesIt() {
        let window = WindowInfo(
            id: 3, app: AppRef(name: "Notes", bundleIdentifier: nil, pid: 9), title: "Notes", frame: Rect(x: 0, y: 0, width: 10, height: 10),
            onScreen: true, minimized: false, focused: true, main: true, subrole: nil, hasSheet: false
        )
        let press = pressed("AXMenuItem", in: window)
        #expect(press?.action == .press && press?.element?.ref == "k4")
        #expect(pressed("AXButton", in: window) == nil)
        #expect(pressed("AXMenuItem", in: window, isInPage: true) == nil)
        #expect(pressed("AXMenuItem", in: window, real: true) == nil && pressed("AXMenuItem", in: window, modifiers: ["cmd"]) == nil)
    }
}
