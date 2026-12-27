#if canImport(CoreGraphics)
import CoreGraphics
#endif
import Foundation
import HarnessCore
import HarnessProtocol
import Synchronization

/// Asking the user before a step on Linux.
public enum LinuxAsking {
    /// How long an answer may take for what was found before the question to be trusted still.
    public static let trusted: Duration = .milliseconds(300)

    private final class Approved: Sendable {
        let step = Mutex<AskedStep?>(nil)
    }

    /// Runs `action`, and when its question took the user a while to say yes to, runs it once more
    /// from the start: what the question was about is found again, and has to be the same step.
    public static func freshly<T>(
        _ context: ActionContext, trusted: Duration = trusted, _ action: (ActionContext) async throws -> T
    ) async throws -> T {
        guard let asking = context.asking, !context.isDryRun else { return try await action(context) }
        let approved = Approved()
        var first = context
        first.asking = { step in
            let began = ContinuousClock.now
            let answer = await asking(step)
            guard answer == .yes, ContinuousClock.now - began > trusted else { return answer }
            approved.step.withLock { $0 = step }
            return .outdated
        }
        do {
            return try await action(first)
        } catch {
            guard let step = approved.step.withLock({ $0 }) else { throw error }
            var again = context
            again.asking = { $0 == step ? .yes : .outdated }
            return try await action(again)
        }
    }

    /// What an app goes by: its ID, its window's, its desktop entries and its program, in lower case.
    static func names(of app: AppRef, windowID: String? = nil, installed: InstalledApps = .shared, processes: LinuxProcesses = LinuxProcesses()) -> Set<String> {
        var names = [app.name, app.bundleIdentifier, windowID].compactMap(\.self)
        if app.pid > 0 {
            for entry in installed.identities(of: app.pid) { names += [entry.id, entry.windowClass, entry.snap].compactMap(\.self) }
            if let package = processes.package(of: app.pid) { names.append(package.name) }
            if let program = processes.program(of: app.pid) { names.append((program as NSString).lastPathComponent) }
        }
        return Set(names.map { $0.lowercased() }.filter { !$0.isEmpty })
    }
}

/// Whether what runs now is part of a dry run, in which the desktop must not ask the user anything
/// either.
public enum LinuxDryRun {
    @TaskLocal public static var isOn = false

    /// Throws in a dry run, where going on would have the desktop ask the user something.
    static func check() throws {
        guard isOn else { return }
        throw RPCError(code: RPCErrorCode.failed, message: "Dry run: the desktop would have to be asked for this first, so nothing was done.")
    }
}

extension AskedStep {
    /// A step on a Linux desktop app.
    init(_ action: Action, label: String = "", name: String = "", isSecure: Bool = false, in app: AppRef, windowID: String? = nil) {
        self.init(action, label: label, name: name, isSecure: isSecure, app: app, linuxNames: LinuxAsking.names(of: app, windowID: windowID))
    }

    init(_ action: Action, label: String = "", name: String = "", isSecure: Bool = false, in place: LinuxDesktop.Place) {
        self.init(action, label: label, name: name, isSecure: isSecure, in: place.ref, windowID: place.placed?.appID)
    }
}

extension LinuxDesktop {
    /// The step an action through accessibility is, for asking the user before it.
    static func asked(_ params: ActMethod.Params, _ located: Located) -> AskedStep {
        let label = located.node.label ?? "", place = located.place
        let action: AskedStep.Action = switch params.action {
        case .press: .press
        case .type, .paste, .setValue: .text(params.value ?? "")
        case .key: .key(params.value ?? "")
        case .scrollTo, .focus, .point: .look
        default: .other("Choose “\(params.option ?? params.value ?? label)” in \(place.ref.name)?")
        }
        return AskedStep(action, label: label, name: located.name, isSecure: isSecure(located.item.path, in: place.items), in: place)
    }

    /// The step a pointer action is, on `node` or the control at the point it names.
    static func asked(_ params: PointerMethod.Params, on node: RawNode?, in place: Place) -> AskedStep {
        let found = node.map { TreeShaper(window: place.frame, maxNodes: 1, maxDepth: 0, ref: registrar(place)).makeNode($0, visible: $0.frame) }
        let label = found?.label ?? params.element.flatMap { $0.ocr == true ? $0.text : nil } ?? ""
        let action: AskedStep.Action = switch params.action {
        case .click, .doubleClick, .longPress: .press
        case .drag: .other("Drag \(label.isEmpty ? "something" : "“\(label)”") in \(place.ref.name)?")
        case .hover, .scroll, .rightClick, .swipe: .look
        }
        return AskedStep(action, label: label, name: found.map(ActionService.describe) ?? "", in: place)
    }

    /// The step that keys typed into a window are: into `named`, or what has the focus in `tree`. Where
    /// that can't be told and the window shows a password field, they count as typed there.
    static func asked(_ params: ActMethod.Params, keys: String, into named: RawNode?, tree: RawNode, in place: Place) throws -> AskedStep {
        let node = named ?? deepestFocus(in: tree)
        let found = node.map { TreeShaper(window: place.frame, maxNodes: 1, maxDepth: 0, ref: registrar(place)).makeNode($0, visible: $0.frame) }
        let path = (node?.key?.base as? ATSPIKey)?.path
        let isSecure = path.map { isSecure($0, in: place.items) } ?? place.items.contains { $0.role == ATSPIRoles.password && $0.states.contains(.showing) }
        return AskedStep(
            params.action == .key ? .key(try written(KeyChord.parse(keys))) : .text(keys), label: found?.label ?? "",
            name: found.map(ActionService.describe) ?? "", isSecure: isSecure, in: place
        )
    }

    /// A chord written one way, whatever way the caller wrote it.
    static func written(_ chord: KeyChord) throws -> String {
        let modifiers = [(KeyModifiers.control, "ctrl"), (.command, "ctrl"), (.option, "alt"), (.shift, "shift")].filter { chord.modifiers.contains($0.0) }.map(\.1)
        let key = switch chord.key {
        case .character(let character): String(character)
        case .named(.return): "enter"
        case .named(.delete): "backspace"
        case .named(.forwardDelete): "delete"
        case .named(let named): named.rawValue.lowercased()
        }
        return (modifiers.reduce(into: []) { if !$0.contains($1) { $0.append($1) } } + [key]).joined(separator: "+")
    }

    /// The element with the focus that holds no other that has it.
    static func deepestFocus(in tree: RawNode) -> RawNode? {
        for child in tree.children {
            if let found = deepestFocus(in: child) { return found }
        }
        return tree.focused == true ? tree : nil
    }

    /// The control a click at `point` in the window reaches as far as the tree tells: the last one
    /// drawn there that can be pressed, or the smallest element with a name.
    static func control(at point: CGPoint, in tree: RawNode) -> RawNode? {
        var pressable: RawNode?, named: RawNode?
        func area(_ node: RawNode) -> CGFloat { node.frame.map { $0.width * $0.height } ?? .infinity }
        func visit(_ node: RawNode) {
            if let frame = node.frame, frame.contains(point) {
                if node.actions.contains("AXPress"), node.label != nil { pressable = node }
                if node.label != nil, area(node) <= named.map(area) ?? .infinity { named = node }
            }
            node.children.forEach(visit)
        }
        tree.children.forEach(visit)
        return pressable ?? named
    }
}
