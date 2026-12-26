import Foundation

public enum WindowsMethod: RPCMethod {
    public static let name = "windows"
    public static let timing = RequestTiming.waits

    public struct Params: Codable, Sendable {
        /// nil lists windows of every regular app.
        public var app: String?

        public init(app: String? = nil) {
            self.app = app
        }
    }

    public struct Result: Codable, Sendable {
        public var windows: [WindowInfo]

        public init(windows: [WindowInfo]) {
            self.windows = windows
        }
    }
}

public enum SnapshotMethod: RPCMethod {
    public static let name = "snapshot"
    public static let timing = RequestTiming.waits

    public struct Params: Codable, Sendable {
        public var target: Target
        /// Start from this ref instead of the window (to expand an omitted subtree).
        public var root: String?
        public var maxNodes: Int
        public var maxDepth: Int

        public init(target: Target, root: String? = nil, maxNodes: Int = 250, maxDepth: Int = 40) {
            self.target = target
            self.root = root
            self.maxNodes = maxNodes
            self.maxDepth = maxDepth
        }
    }

    public struct Result: Codable, Sendable {
        public var window: WindowInfo
        public var root: UINode
        public var notices: [Notice]
        /// Elements printed, and elements read in total before pruning.
        public var shownCount: Int
        public var readCount: Int
        public var milliseconds: Int

        public init(window: WindowInfo, root: UINode, notices: [Notice], shownCount: Int, readCount: Int, milliseconds: Int) {
            self.window = window
            self.root = root
            self.notices = notices
            self.shownCount = shownCount
            self.readCount = readCount
            self.milliseconds = milliseconds
        }
    }
}

public enum FindMethod: RPCMethod {
    public static let name = "find"
    public static let timing = RequestTiming.waits

    public struct Params: Codable, Sendable {
        public var target: Target
        /// Matches label, value or identifier, case-insensitively.
        public var text: String?
        /// AX role with or without the AX prefix (`button`, `AXButton`).
        public var role: String?
        public var identifier: String?
        /// Require the whole label/value/identifier to equal `text`.
        public var exact: Bool
        public var limit: Int

        /// Look for `text` in the window's pixels with text recognition instead of the accessibility tree.
        public var ocr: Bool?

        public init(
            target: Target, text: String? = nil, role: String? = nil, identifier: String? = nil,
            exact: Bool = false, limit: Int = 20, ocr: Bool? = nil
        ) {
            self.target = target
            self.text = text
            self.role = role
            self.identifier = identifier
            self.exact = exact
            self.limit = limit
            self.ocr = ocr
        }
    }

    public struct Match: Codable, Sendable, Equatable {
        public var node: UINode
        /// Labels of the nearest labeled ancestors, outermost first.
        public var path: [String]
        /// The cells of the table row the element is in, on one line and cut short when they're
        /// long; absent outside a row, and when they say no more than the element itself.
        public var row: String?

        public init(node: UINode, path: [String], row: String? = nil) {
            self.node = node
            self.path = path
            self.row = row
        }
    }

    public struct Result: Codable, Sendable {
        public var window: WindowInfo
        public var matches: [Match]
        public var notices: [Notice]

        public init(window: WindowInfo, matches: [Match], notices: [Notice]) {
            self.window = window
            self.matches = matches
            self.notices = notices
        }
    }
}

public enum ScreenshotMethod: RPCMethod {
    public static let name = "screenshot"
    public static let timing = RequestTiming.waitsForPixels

    public struct Params: Codable, Sendable {
        public var target: Target
        /// Crop to this element.
        public var element: String?
        /// Longest edge in pixels; 0 keeps full resolution.
        public var maxSize: Int
        /// One pixel per window point when the window fits within `maxSize`, so the image's pixels
        /// are click coordinates; nil or false keeps the native resolution, capped at `maxSize`.
        public var points: Bool?

        public init(target: Target, element: String? = nil, maxSize: Int = 1600, points: Bool? = nil) {
            self.target = target
            self.element = element
            self.maxSize = maxSize
            self.points = points
        }
    }

    public struct Result: Codable, Sendable {
        public var window: WindowInfo
        public var pngBase64: String
        public var width: Int
        public var height: Int
        /// Pixels per window point. Window-relative point = pixel / scale (+ crop origin).
        public var scale: Double
        /// Window-relative area the image shows, when cropped to an element.
        public var crop: Rect?
        public var notices: [Notice]

        public init(
            window: WindowInfo, pngBase64: String, width: Int, height: Int, scale: Double, crop: Rect?,
            notices: [Notice]
        ) {
            self.window = window
            self.pngBase64 = pngBase64
            self.width = width
            self.height = height
            self.scale = scale
            self.crop = crop
            self.notices = notices
        }
    }
}

public enum MenuMethod: RPCMethod {
    public static let name = "menu"
    public static let timing = RequestTiming.waits

    public struct Params: Codable, Sendable {
        public var app: String
        /// Menu titles to descend through, e.g. ["File", "Open Recent"]. Empty lists the menu bar.
        public var path: [String]
        /// Read the app's menu bar extras (status items) instead of its menu bar; the path then
        /// starts at an extra's name.
        public var extras: Bool?

        public init(app: String, path: [String] = [], extras: Bool? = nil) {
            self.app = app
            self.path = path
            self.extras = extras
        }
    }

    public struct Item: Codable, Sendable, Equatable {
        public var title: String
        public var enabled: Bool
        /// Keyboard shortcut as shown in the menu, e.g. ⇧⌘S.
        public var shortcut: String?
        /// ✓ or • when the item is checked.
        public var mark: String?
        public var isSeparator: Bool
        public var hasSubmenu: Bool
        /// The accessibility identifier of a menu bar extra, e.g. com.apple.menuextra.wifi.
        public var identifier: String?

        public init(
            title: String, enabled: Bool, shortcut: String?, mark: String?, isSeparator: Bool,
            hasSubmenu: Bool, identifier: String? = nil
        ) {
            self.title = title
            self.enabled = enabled
            self.shortcut = shortcut
            self.mark = mark
            self.isSeparator = isSeparator
            self.hasSubmenu = hasSubmenu
            self.identifier = identifier
        }
    }

    public struct Result: Codable, Sendable {
        public var app: AppRef
        public var items: [Item]
        public var notices: [Notice]

        public init(app: AppRef, items: [Item], notices: [Notice] = []) {
            self.app = app
            self.items = items
            self.notices = notices
        }
    }
}

/// A browser window's tabs, as refs to press, and the address of the page showing.
public enum TabsMethod: RPCMethod {
    public static let name = "tabs"
    public static let timing = RequestTiming.waits

    public struct Params: Codable, Sendable {
        public var target: Target

        public init(target: Target) {
            self.target = target
        }
    }

    public struct Result: Codable, Sendable {
        public var window: WindowInfo
        /// The tabs in order, each a ref with its title; `selected` marks the one showing.
        public var tabs: [UINode]
        /// The address of the page showing, when the browser gives it.
        public var url: String?
        /// The browser profile the window belongs to, when the browser names it.
        public var profile: String?

        public init(window: WindowInfo, tabs: [UINode], url: String?, profile: String? = nil) {
            self.window = window
            self.tabs = tabs
            self.url = url
            self.profile = profile
        }
    }
}

/// Reads one element in full, or the whole window: its label and value without shortening, all
/// the text inside it in reading order, and the links inside it with where they go.
public enum ReadMethod: RPCMethod {
    public static let name = "read"
    public static let timing = RequestTiming.waits

    public struct Params: Codable, Sendable {
        public var target: Target
        /// The element to read; nil reads the window.
        public var element: ElementSelector?
        /// Reads only the web page in a browser window, without the browser's own controls.
        public var page: Bool?
        /// Reads only what's on screen, leaving out the rows of tables and lists scrolled out of view.
        public var visible: Bool?

        public init(target: Target, element: ElementSelector? = nil, page: Bool? = nil, visible: Bool? = nil) {
            self.target = target
            self.element = element
            self.page = page
            self.visible = visible
        }
    }

    /// A table or outline's column headers and rows, each row its cells' text.
    public struct Table: Codable, Sendable, Equatable {
        /// Column headers, in order; empty when the table shows none.
        public var columns: [String]
        public var rows: [[String]]
        /// Position of the first row returned among all the table's rows, counting from 0.
        public var first: Int?
        /// How many rows the table holds, read or not.
        public var total: Int

        public init(columns: [String], rows: [[String]], first: Int?, total: Int) {
            self.columns = columns
            self.rows = rows
            self.first = first
            self.total = total
        }
    }

    public struct Result: Codable, Sendable, Equatable {
        public var app: AppRef
        public var window: WindowInfo
        /// The element, with its whole label and value.
        public var element: UINode
        /// All the text inside it, in reading order, one block per line; nil when it has none
        /// beyond its own label and value.
        public var text: String?
        /// The columns and rows, when the element is a table or an outline.
        public var table: Table?
        public var notices: [Notice]

        public init(app: AppRef, window: WindowInfo, element: UINode, text: String?, table: Table? = nil, notices: [Notice]) {
            self.app = app
            self.window = window
            self.element = element
            self.text = text
            self.table = table
            self.notices = notices
        }
    }
}

/// Gathers every item of a list that shows only part of itself at a time (a web timeline, a long
/// table, an iOS or Android list), scrolling it without the real mouse, and returns each item once.
public enum CollectMethod: RPCMethod {
    public static let name = "collect"
    public static let timing = RequestTiming.waits

    public struct Params: Codable, Sendable {
        public var target: Target
        /// Which elements are the items: a role such as article, row or cell, or text or an identifier.
        public var item: ElementSelector
        /// Ref of the list or scroll area to read and scroll; nil means the window.
        public var within: String?
        /// Most items to return.
        public var max: Int
        /// Stop after the first item whose text contains this.
        public var until: String?
        /// Longest time to keep scrolling, in seconds.
        public var maxSeconds: Double
        /// Leave out items this session already got from this list.
        public var `continue`: Bool?

        public init(
            target: Target, item: ElementSelector, within: String? = nil, max: Int = 50,
            until: String? = nil, maxSeconds: Double = 45, continue: Bool? = nil
        ) {
            self.target = target
            self.item = item
            self.within = within
            self.max = max
            self.until = until
            self.maxSeconds = maxSeconds
            self.continue = `continue`
        }
    }

    /// One item of the list.
    public struct Item: Codable, Sendable, Equatable {
        /// Good while the item is still in the tree; lists drop items scrolled far away.
        public var ref: String
        /// All the text inside it, as `read` gives it.
        public var text: String

        public init(ref: String, text: String) {
            self.ref = ref
            self.text = text
        }
    }

    public struct Result: Codable, Sendable, Equatable {
        public var app: AppRef
        public var window: WindowInfo
        public var items: [Item]
        /// Why it stopped: `max`, `until`, `end` (nothing new after scrolling), `time` or `stuck`
        /// (it couldn't scroll further).
        public var stopped: String
        /// The table's column headers, when the items are a table's rows; each item's text is then
        /// its cells, separated by " | ".
        public var columns: [String]?
        /// Where reading started: `top` of the list, where the last call ended (`continued`), or
        /// where the list `stood` because it couldn't be scrolled to its top. Absent when the
        /// helper doesn't say.
        public var started: String?
        public var notices: [Notice]

        public init(
            app: AppRef, window: WindowInfo, items: [Item], stopped: String, columns: [String]? = nil, started: String? = nil, notices: [Notice]
        ) {
            self.app = app
            self.window = window
            self.items = items
            self.stopped = stopped
            self.columns = columns
            self.started = started
            self.notices = notices
        }
    }
}
