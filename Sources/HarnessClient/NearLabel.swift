import Foundation

/// The label in a window that a misheard one most likely means, such as “Kourosh” for “Kurosh”.
public enum NearLabel {
    /// The one of `labels` that is a letter or two from `said`, or three when only the vowels differ,
    /// which is how names are misheard; nil when none is, or several are as near.
    static func closest(to said: String, in labels: [String]) -> String? {
        let wanted = plain(said)
        guard wanted.count >= 4 else { return nil }
        let bones = consonants(wanted)
        let near = Set(labels).compactMap { label in
            let letters = plain(label)
            let most = bones.count >= 3 && consonants(letters) == bones ? 3 : wanted.count >= 8 ? 2 : 1
            return distance(letters, wanted, atMost: most).map { (label: label, far: $0) }
        }
        guard let least = near.map(\.far).min() else { return nil }
        let best = near.filter { $0.far == least }
        return best.count == 1 ? best[0].label : nil
    }

    /// The labels in a listing.
    static func labels(in listing: String) -> [String] {
        listing.split(separator: " | ").compactMap { entry in
            guard let start = entry.firstIndex(of: "\"") else { return nil }
            var label = "", escaped = false
            for letter in entry[entry.index(after: start)...] {
                if escaped {
                    label.append(letter)
                    escaped = false
                } else if letter == "\\" {
                    escaped = true
                } else if letter == "\"" {
                    return label
                } else {
                    label.append(letter)
                }
            }
            return nil
        }
    }

    /// Whether `said` is all of a label in `listing`, and no other label there goes on with another word,
    /// as “Save as” does after “Save”.
    static func isWhole(_ said: String, in listing: String) -> Bool {
        let whole = said.lowercased()
        let labels = labels(in: listing).map { $0.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "….:")) }
        return labels.contains(whole) && !labels.contains { $0.hasPrefix(whole + " ") }
    }

    /// The line `line` with the label it names in double quotes changed to the closest one in
    /// `listing`; nil when it isn't one that presses or selects by a label, or nothing is close.
    static func corrected(_ line: String, by listing: String) -> String? {
        guard let match = line.wholeMatch(of: /(?<verb>press|select|focus) "(?<label>[^"\\]+)"/),
              let label = closest(to: String(match.label), in: labels(in: listing)) else { return nil }
        let written = label.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        return "\(match.verb) exactly \"\(written)\""
    }

    /// The letters without vowels, and without the second of two alike.
    private static func consonants(_ letters: [Character]) -> [Character] {
        letters.filter { !"aeiouy".contains($0) }.reduce(into: []) { if $0.last != $1 { $0.append($1) } }
    }

    /// How alike two texts are, from 0 to 1, by their letters.
    public static func likeness(_ one: String, _ other: String) -> Double {
        let (first, second) = (plain(one), plain(other))
        let longest = max(first.count, second.count)
        guard longest > 0, !first.isEmpty, !second.isEmpty else { return 0 }
        return 1 - Double(distance(first, second, atMost: longest) ?? longest) / Double(longest)
    }

    private static func plain(_ text: String) -> [Character] {
        Array(text.lowercased().folding(options: .diacriticInsensitive, locale: nil).filter { $0.isLetter || $0.isNumber })
    }

    /// How many letters have to be changed, added or left out to make one of the other; nil when that is
    /// more than `most`.
    private static func distance(_ one: [Character], _ other: [Character], atMost most: Int) -> Int? {
        guard abs(one.count - other.count) <= most, !one.isEmpty else { return nil }
        var row = Array(0...other.count)
        for (i, letter) in one.enumerated() {
            var last = row[0]
            row[0] = i + 1
            for (j, its) in other.enumerated() {
                let changed = last + (letter == its ? 0 : 1)
                last = row[j + 1]
                row[j + 1] = min(changed, row[j] + 1, row[j + 1] + 1)
            }
        }
        return row[other.count] <= most ? row[other.count] : nil
    }
}
