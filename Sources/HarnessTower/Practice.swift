import HarnessClient

/// A list of made-up trails that moves when the user says so, since Otto doesn't act in its own windows.
struct Practice: Equatable {
    static let trails: [(name: String, length: String)] = [
        ("Heron Pass", "6.1 km"), ("Copper Gorge", "11.4 km"), ("Lantern Ridge", "8.7 km"), ("Otter Falls", "3.2 km"), ("Juniper Loop", "14.9 km"),
        ("Granite Stair", "5.5 km"), ("Willow Bend", "7.8 km"), ("Marmot Saddle", "9.6 km"), ("Cinder Flats", "4.3 km"), ("Aspen Traverse", "12.2 km"),
        ("Kestrel Point", "2.9 km"), ("Silver Creek", "10.1 km"), ("Badger Hollow", "6.8 km"), ("Thistle Climb", "8.1 km"), ("Quarry Steps", "3.7 km"),
        ("Osprey Lake", "13.5 km"), ("Fern Tunnel", "5.0 km"), ("Slate Crossing", "9.2 km"), ("Wren Valley", "7.1 km"), ("Harbor View", "4.6 km"),
    ]

    /// The first trail that shows.
    private(set) var top = 0
    /// Whether it has moved.
    private(set) var hasMoved = false

    /// Does a scroll up or down; anything else isn't for this page.
    mutating func run(_ lines: [String]) -> TalkSession.Outcome {
        for line in lines {
            let words = line.split(separator: " ")
            guard words.count >= 2, words[0] == "scroll", ["up", "down"].contains(words[1]) else {
                return .init(succeeded: false, reply: "This page only scrolls. Try “scroll down” or “scroll up”.")
            }
            let rows = words.count > 2 ? max(1, (Int(words[2]) ?? 300) / 100) : 4
            top = min(max(top + (words[1] == "down" ? rows : -rows), 0), Self.trails.count - 8)
            hasMoved = true
        }
        return .init(succeeded: true, reply: "")
    }
}
