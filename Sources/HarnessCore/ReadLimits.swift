import Foundation

/// How much of an accessibility tree one read takes in: how many elements, how deep, and for how
/// long.
public struct ReadLimits: Sendable, Equatable {
    public var maxNodes: Int
    public var maxDepth: Int
    public var timeBudget: TimeInterval

    public init(maxNodes: Int, maxDepth: Int, timeBudget: TimeInterval) {
        self.maxNodes = maxNodes
        self.maxDepth = maxDepth
        self.timeBudget = timeBudget
    }

    /// Whether a read within these limits takes in at least what one within `other` does.
    public func covers(_ other: ReadLimits) -> Bool {
        maxNodes >= other.maxNodes && maxDepth >= other.maxDepth && timeBudget >= other.timeBudget
    }
}

extension RawNode {
    /// The tree a read within `limits` that leaves rows out of view out would have given, cut from
    /// this one: a read within limits that cover them, its rows out of view put off until the rest
    /// was read. Time counts what the narrower read would have spent, on its own elements only.
    /// Where this read stopped before the narrower one would have, the result stops there too.
    public func narrowed(to limits: ReadLimits) -> RawNode {
        Narrowing(limits: limits).narrow(self, depth: 0)
    }
}

/// One pass of `RawNode.narrowed(to:)`, counting what the narrower read would have read so far.
private final class Narrowing {
    let limits: ReadLimits
    var nodes = 0
    var seconds: TimeInterval = 0
    var stopped = false

    init(limits: ReadLimits) {
        self.limits = limits
    }

    func narrow(_ node: RawNode, depth: Int) -> RawNode {
        nodes += 1
        seconds += node.readSeconds
        var kept = node
        kept.children = []
        kept.unread = 0
        kept.rowsPutOff = 0
        kept.rowsOutOfView = 0
        guard depth < limits.maxDepth else {
            kept.unread = node.children.count + node.unread + node.rowsOutOfView
            return kept
        }
        kept.rowsOutOfView = node.rowsOutOfView + node.rowsPutOff
        let inView = node.children.filter { !$0.putOff }
        let putOffUnread = node.rowsPutOff - (node.children.count - inView.count)
        let unreadInView = max(0, node.unread - max(0, putOffUnread))
        for (index, child) in inView.enumerated() {
            if stopped || nodes >= limits.maxNodes || seconds > limits.timeBudget {
                stopped = true
                let rest = inView[index...]
                let buttons = node.role == "AXWindow" ? rest.filter { $0.windowButtonName != nil } : []
                kept.children += buttons.map { narrow($0, depth: depth + 1) }
                kept.unread = rest.count - buttons.count + unreadInView
                return kept
            }
            kept.children.append(narrow(child, depth: depth + 1))
        }
        if unreadInView > 0 {
            stopped = true
            kept.unread = unreadInView
        }
        return kept
    }
}
