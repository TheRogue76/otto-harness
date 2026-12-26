import Foundation

/// Picks one element: by ref from an earlier snapshot, or by what it says and is.
public struct ElementSelector: Codable, Sendable, Equatable {
    public var ref: String?
    /// Label, value or identifier contains this (or equals it with `exact`).
    public var text: String?
    public var role: String?
    public var identifier: String?
    public var exact: Bool
    /// Find `text` in the window's pixels with text recognition instead of the accessibility tree.
    public var ocr: Bool?

    public init(
        ref: String? = nil, text: String? = nil, role: String? = nil, identifier: String? = nil, exact: Bool = false, ocr: Bool? = nil
    ) {
        self.ref = ref
        self.text = text
        self.role = role
        self.identifier = identifier
        self.exact = exact
        self.ocr = ocr
    }

    public var isEmpty: Bool { ref == nil && text == nil && role == nil && identifier == nil }
}

public enum ElementAction: String, Codable, Sendable, CaseIterable {
    case press
    case setValue = "set-value"
    case focus
    case select
    case increment
    case decrement
    case scrollTo = "scroll-to"
    /// Inserts text at the focused element's cursor (or the selected element's).
    case type
    /// A key combination such as cmd+s or return, sent to the app without moving the cursor.
    case key
    /// Pastes text at the focused element's cursor (or the selected element's) through the
    /// clipboard, then puts back what the user had copied.
    case paste
    /// Answers an open file dialog with a file or folder.
    case chooseFile = "choose-file"
}

/// Reads the clipboard: its types, and its text unless a password manager marked it concealed.
public enum ClipboardMethod: RPCMethod {
    public static let name = "clipboard"

    public struct Params: Codable, Sendable {
        public init() {}
    }

    public struct Result: Codable, Sendable, Equatable {
        /// The pasteboard types on it, such as public.utf8-plain-text.
        public var types: [String]
        /// Its text, if it has any and isn't concealed.
        public var text: String?
        /// Whether a password manager marked it concealed, so its text isn't given.
        public var concealed: Bool
        /// How many items it holds.
        public var items: Int

        public init(types: [String], text: String?, concealed: Bool, items: Int) {
            self.types = types
            self.text = text
            self.concealed = concealed
            self.items = items
        }
    }
}

/// One difference between the UI before and after an action.
public struct UIChange: Codable, Sendable, Equatable {
    /// `added`, `removed` or `changed`.
    public var kind: String
    public var node: UINode
    /// The element before the change, for `changed`.
    public var before: UINode?

    public init(kind: String, node: UINode, before: UINode? = nil) {
        self.kind = kind
        self.node = node
        self.before = before
    }
}

/// What an action did and what it changed.
/// Where the keyboard focus went: the element that has it, and the text selected in it.
public struct FocusMove: Codable, Equatable, Sendable {
    /// The element that has the keyboard focus.
    public var element: UINode
    /// The text selected in that element, which typing would replace; nil when nothing is
    /// selected or it can't be read.
    public var selectedText: String?

    public init(element: UINode, selectedText: String? = nil) {
        self.element = element
        self.selectedText = selectedText
    }
}

public struct ActionResult: Codable, Sendable {
    public var app: AppRef
    public var window: WindowInfo?
    /// The element acted on, as it looked before the action.
    public var element: UINode?
    /// What was done, e.g. `pressed button "7"`.
    public var performed: String
    /// How: `AX`, `background keys` or `real input`.
    public var via: String
    public var changes: [UIChange]
    /// Changes left out of `changes` for length.
    public var moreChanges: Int
    public var settledMilliseconds: Int
    public var notices: [Notice]
    /// Global screen point acted on, for the on-screen ripple.
    public var screenPoint: Point?
    /// For a drag that ended in another window: that window and what changed in it.
    public var destination: Destination?
    /// Whether the action visibly did something: `confirmed`, `noChange` or `unverifiable`.
    public var effect: String?
    /// What to try next when the effect isn't confirmed.
    public var suggestion: String?
    /// True on an early reply to a `live` action when `changes` notifications follow for this
    /// request; absent otherwise.
    public var following: Bool?
    /// The element that has the keyboard focus now, when the action moved it and `changes`
    /// doesn't already say so: it went outside the acted-on window's tree, or to another window
    /// of the app.
    public var focus: FocusMove?

    /// The window a drag ended in, when it isn't the one it started in. Refs in `changes` belong
    /// to that window's app.
    public struct Destination: Codable, Sendable {
        public var window: WindowInfo
        public var changes: [UIChange]
        /// Changes left out of `changes` for length.
        public var moreChanges: Int

        public init(window: WindowInfo, changes: [UIChange] = [], moreChanges: Int = 0) {
            self.window = window
            self.changes = changes
            self.moreChanges = moreChanges
        }
    }

    public init(
        app: AppRef, window: WindowInfo?, element: UINode?, performed: String, via: String,
        changes: [UIChange] = [], moreChanges: Int = 0, settledMilliseconds: Int = 0, notices: [Notice] = [],
        screenPoint: Point? = nil, destination: Destination? = nil, effect: String? = nil, suggestion: String? = nil
    ) {
        self.app = app
        self.window = window
        self.element = element
        self.performed = performed
        self.via = via
        self.changes = changes
        self.moreChanges = moreChanges
        self.settledMilliseconds = settledMilliseconds
        self.notices = notices
        self.screenPoint = screenPoint
        self.destination = destination
        self.effect = effect
        self.suggestion = suggestion
    }
}

public enum ActMethod: RPCMethod {
    public static let name = "act"

    public struct Params: Codable, Sendable {
        public var target: Target
        /// Nil acts on the app's focused element (useful for `type` and `key`).
        public var element: ElementSelector?
        public var action: ElementAction
        /// The value for `set-value`, the text for `type`, the combination for `key`, the path for
        /// `choose-file`.
        public var value: String?
        /// For `select`: the option to choose in a pop-up button, menu button or combo box. Nil
        /// selects the element itself.
        public var option: String?
        /// How many times for `increment` and `decrement`.
        public var count: Int
        /// Wait for the UI to settle and report what changed.
        public var diff: Bool
        /// For type and key: send real keystrokes to the frontmost app instead of background events.
        public var real: Bool
        /// Wait only until the app's own change events pause instead of the full settle, so a
        /// change that lands a moment later isn't reported. Nil means off.
        public var quick: Bool?
        /// Answer as soon as the first read after the action shows what changed so far, and send
        /// what the rest of the wait adds as `changes` notifications on the same connection. Nil
        /// means off.
        public var live: Bool?

        public init(
            target: Target, element: ElementSelector?, action: ElementAction, value: String? = nil,
            option: String? = nil, count: Int = 1, diff: Bool = true, real: Bool = false, quick: Bool? = nil, live: Bool? = nil
        ) {
            self.target = target
            self.element = element
            self.action = action
            self.value = value
            self.option = option
            self.count = count
            self.diff = diff
            self.real = real
            self.quick = quick
            self.live = live
        }

        public init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            target = try container.decode(Target.self, forKey: .target)
            element = try container.decodeIfPresent(ElementSelector.self, forKey: .element)
            action = try container.decode(ElementAction.self, forKey: .action)
            value = try container.decodeIfPresent(String.self, forKey: .value)
            option = try container.decodeIfPresent(String.self, forKey: .option)
            count = try container.decodeIfPresent(Int.self, forKey: .count) ?? 1
            diff = try container.decodeIfPresent(Bool.self, forKey: .diff) ?? true
            real = try container.decodeIfPresent(Bool.self, forKey: .real) ?? false
            quick = try container.decodeIfPresent(Bool.self, forKey: .quick)
            live = try container.decodeIfPresent(Bool.self, forKey: .live)
        }
    }

    public typealias Result = ActionResult
}

public enum MenuSelectMethod: RPCMethod {
    public static let name = "menu-select"

    public struct Params: Codable, Sendable {
        public var app: String
        /// Menu titles down to the item, e.g. ["File", "Export as PDF…"].
        public var path: [String]
        /// Bring the app to the front first.
        public var activate: Bool
        public var diff: Bool
        /// Choose from one of the app's menu bar extras (status items): the path starts at the
        /// extra's name, which may be left out when the app has only one.
        public var extras: Bool?
        /// With extras, click the extra with the real mouse instead of pressing it through
        /// accessibility, for extras that open only on a click (SwiftUI's window-style ones).
        public var real: Bool?
        /// Wait only until the app's own change events pause instead of the full settle, so a
        /// change that lands a moment later isn't reported. Nil means off.
        public var quick: Bool?
        /// Answer as soon as the first read after choosing the item shows what changed so far, and
        /// send what the rest of the wait adds as `changes` notifications on the same connection.
        /// Nil means off; choosing from a menu bar extra always answers once.
        public var live: Bool?

        public init(
            app: String, path: [String], activate: Bool = true, diff: Bool = true, extras: Bool? = nil, real: Bool? = nil,
            quick: Bool? = nil, live: Bool? = nil
        ) {
            self.app = app
            self.path = path
            self.activate = activate
            self.diff = diff
            self.extras = extras
            self.real = real
            self.quick = quick
            self.live = live
        }
    }

    public typealias Result = ActionResult
}

public enum WindowActionMethod: RPCMethod {
    public static let name = "window"

    public enum Action: String, Codable, Sendable, CaseIterable {
        case activate, move, resize, minimize, restore, fullscreen
        case exitFullscreen = "exit-fullscreen"
        case close
    }

    public struct Params: Codable, Sendable {
        public var target: Target
        public var action: Action
        /// Global top-left position for `move`, in points.
        public var x: Double?
        public var y: Double?
        /// Size for `resize`, in points.
        public var width: Double?
        public var height: Double?

        public init(target: Target, action: Action, x: Double? = nil, y: Double? = nil, width: Double? = nil, height: Double? = nil) {
            self.target = target
            self.action = action
            self.x = x
            self.y = y
            self.width = width
            self.height = height
        }
    }

    public typealias Result = ActionResult
}

public enum LaunchMethod: RPCMethod {
    public static let name = "launch"

    /// Whether an item to open is a URL (`https://…`, any `scheme://…`) rather than a file path.
    public static func isURL(_ item: String) -> Bool {
        item.range(of: "^[A-Za-z][A-Za-z0-9+.-]*://", options: .regularExpression) != nil
    }

    /// An item to open as the helper takes it: a URL as given, a path made absolute against
    /// `directory` (the current one when nil) with `~` expanded.
    public static func openItem(_ item: String, relativeTo directory: String? = nil) -> String {
        guard !isURL(item) else { return item }
        let expanded = (item as NSString).expandingTildeInPath
        guard !(expanded as NSString).isAbsolutePath else { return (expanded as NSString).standardizingPath }
        let base = directory ?? FileManager.default.currentDirectoryPath
        return ((base as NSString).appendingPathComponent(expanded) as NSString).standardizingPath
    }

    public struct Params: Codable, Sendable, Equatable {
        /// App name, bundle ID or path to an .app.
        public var app: String
        public var arguments: [String]
        public var environment: [String: String]
        /// Files or URLs to open with the app; a running browser opens a URL in a new tab.
        public var open: [String]
        /// Bring it to the front.
        public var activate: Bool
        /// Seconds to wait for its first window.
        public var timeout: Double
        /// Start another copy even if the app is running (a browser with its own profile).
        public var newInstance: Bool?
        /// `light` or `dark`, for this app only.
        public var appearance: String?
        /// A language code such as `fr` or `pt-BR`, for this app only.
        public var language: String?
        /// A locale such as `fr_FR`, for this app only.
        public var locale: String?
        /// Let the app be slowed when other windows cover it (App Nap for a native Mac app,
        /// occlusion throttling for a Chromium or Electron one), instead of launching it with that
        /// turned off.
        public var allowIdleWhenCovered: Bool?
        /// The running app's window to open the files or URLs in: it's made the app's main window first.
        public var window: UInt32?
        /// A running app with no window anywhere is asked to open one.
        public var openWindow: Bool?

        public init(
            app: String, arguments: [String] = [], environment: [String: String] = [:], open: [String] = [],
            activate: Bool = false, timeout: Double = 15, newInstance: Bool? = nil, appearance: String? = nil,
            language: String? = nil, locale: String? = nil, allowIdleWhenCovered: Bool? = nil, window: UInt32? = nil,
            openWindow: Bool? = nil
        ) {
            self.window = window
            self.openWindow = openWindow
            self.app = app
            self.arguments = arguments
            self.environment = environment
            self.open = open
            self.activate = activate
            self.timeout = timeout
            self.newInstance = newInstance
            self.appearance = appearance
            self.language = language
            self.locale = locale
            self.allowIdleWhenCovered = allowIdleWhenCovered
        }
    }

    public struct Result: Codable, Sendable {
        public var app: AppRef
        public var windows: [WindowInfo]
        public var alreadyRunning: Bool
        public var milliseconds: Int
        public var notices: [Notice]?

        public init(app: AppRef, windows: [WindowInfo], alreadyRunning: Bool, milliseconds: Int, notices: [Notice]? = nil) {
            self.app = app
            self.windows = windows
            self.alreadyRunning = alreadyRunning
            self.milliseconds = milliseconds
            self.notices = notices
        }
    }
}

public enum QuitMethod: RPCMethod {
    public static let name = "quit"

    public struct Params: Codable, Sendable {
        public var app: String
        /// Kill it instead of asking it to quit (unsaved work is lost).
        public var force: Bool
        public var timeout: Double

        public init(app: String, force: Bool = false, timeout: Double = 5) {
            self.app = app
            self.force = force
            self.timeout = timeout
        }
    }

    public struct Result: Codable, Sendable {
        public var app: AppRef
        public var quit: Bool
        public var message: String

        public init(app: AppRef, quit: Bool, message: String) {
            self.app = app
            self.quit = quit
            self.message = message
        }
    }
}

public enum WaitMethod: RPCMethod {
    public static let name = "wait"
    public static let letsLiveWaitFinish = true

    public struct Params: Codable, Sendable {
        public var target: Target
        public var element: ElementSelector
        /// Wait for it to disappear instead.
        public var gone: Bool
        public var timeout: Double

        public init(target: Target, element: ElementSelector, gone: Bool = false, timeout: Double = 10) {
            self.target = target
            self.element = element
            self.gone = gone
            self.timeout = timeout
        }
    }

    public struct Result: Codable, Sendable {
        public var satisfied: Bool
        public var node: UINode?
        public var window: WindowInfo?
        public var milliseconds: Int
        /// When a wait for recognized text times out, the lines its last pass read, top to bottom.
        public var lastRead: [String]?
        /// Notes on the wait, such as text found only in a browser's toolbar.
        public var notices: [Notice]?

        public init(satisfied: Bool, node: UINode?, window: WindowInfo?, milliseconds: Int, lastRead: [String]? = nil, notices: [Notice]? = nil) {
            self.satisfied = satisfied
            self.node = node
            self.window = window
            self.milliseconds = milliseconds
            self.lastRead = lastRead
            self.notices = notices
        }
    }
}

public enum PointerAction: String, Codable, Sendable, CaseIterable {
    case click
    case doubleClick = "double-click"
    case rightClick = "right-click"
    case hover
    case drag
    case scroll
    case longPress = "long-press"
    case swipe
}

/// Real mouse input. It moves the user's cursor (put back afterwards) and needs the app in front.
public enum PointerMethod: RPCMethod {
    public static let name = "pointer"

    public struct Params: Codable, Sendable {
        public var target: Target
        public var action: PointerAction
        /// Where: an element (its click point) or `point`.
        public var element: ElementSelector?
        /// Window-relative point, used when no element is given.
        public var point: Point?
        /// Drag destination: an element or `toPoint`.
        public var to: ElementSelector?
        public var toPoint: Point?
        /// The app and window a drag ends in, when that isn't the target's window; `to` and
        /// `toPoint` are then in it. Nil ends the drag in the window it starts in.
        public var toTarget: Target?
        /// cmd, shift, opt, ctrl held during the action.
        public var modifiers: [String]
        /// Scroll amounts in pixels (positive dy scrolls content up, like a trackpad); for swipe, how far
        /// the finger moves in points (positive dx right, positive dy down).
        public var dx: Double
        public var dy: Double
        /// Drag: seconds to hold before moving; hover: seconds to stay; long-press: seconds to hold.
        public var hold: Double
        /// Drag: seconds the move takes.
        public var duration: Double
        public var diff: Bool
        /// Use the real mouse for clicks and scrolls that could otherwise reach the window in the
        /// background.
        public var real: Bool?
        /// Wait only until the app's own change events pause instead of the full settle, so a
        /// change that lands a moment later isn't reported. Nil means off.
        public var quick: Bool?
        /// Answer as soon as the first read after the action shows what changed so far, and send
        /// what the rest of the wait adds as `changes` notifications on the same connection. Nil
        /// means off.
        public var live: Bool?

        public init(
            target: Target, action: PointerAction, element: ElementSelector? = nil, point: Point? = nil,
            to: ElementSelector? = nil, toPoint: Point? = nil, toTarget: Target? = nil, modifiers: [String] = [],
            dx: Double = 0, dy: Double = 0, hold: Double = 0.3, duration: Double = 0.6, diff: Bool = true, real: Bool? = nil,
            quick: Bool? = nil, live: Bool? = nil
        ) {
            self.target = target
            self.action = action
            self.element = element
            self.point = point
            self.to = to
            self.toPoint = toPoint
            self.toTarget = toTarget
            self.modifiers = modifiers
            self.dx = dx
            self.dy = dy
            self.hold = hold
            self.duration = duration
            self.diff = diff
            self.real = real
            self.quick = quick
            self.live = live
        }
    }

    public typealias Result = ActionResult
}

extension Target {
    /// Where a drag ends when `app` or `window` names another window: that app (this target's when
    /// only `window` is given) and window. Nil when neither is given, so the drag stays in this
    /// target's window.
    public func drop(app: String?, window: UInt32?) -> Target? {
        guard app != nil || window != nil else { return nil }
        return Target(app: app ?? self.app, window: window)
    }
}

extension WindowInfo {
    /// `TextEdit window 455 “Untitled”`, leaving out the app's name when it's `app`.
    public func name(besides app: AppRef?) -> String {
        let window = title.isEmpty ? "window \(id)" : "window \(id) “\(title)”"
        return app?.pid == self.app.pid ? window : "\(self.app.name) \(window)"
    }
}
