import Foundation

extension Double {
    /// The value with `digits` digits after a "." whatever the locale, rounded half to even as
    /// `String(format: "%.<digits>f")` prints it.
    public func fixed(_ digits: Int) -> String {
        guard isFinite else { return "\(self)" }
        let divisor = (0..<Swift.max(digits, 0)).reduce(1) { value, _ in value * 10 }
        let units = Int((Swift.abs(self) * Double(divisor)).rounded(.toNearestOrEven))
        let sign = self < 0 && units != 0 ? "-" : ""
        guard digits > 0 else { return "\(sign)\(units)" }
        let fraction = String(units % divisor)
        return "\(sign)\(units / divisor).\(String(repeating: "0", count: digits - fraction.count))\(fraction)"
    }

    /// The value as someone would write it: to 12 significant digits, so that what binary arithmetic
    /// leaves over doesn't show (`0.8`, not `0.7999999999999999`), one of single precision as that
    /// has it (`0.3`, not `0.300000011921`), and a whole one without a fraction.
    public var plain: String {
        guard isFinite else { return "\(self)" }
        if self == rounded(), abs(self) < 1e15 { return String(Int64(self)) }
        let magnitude: Double = abs(self)
        let single = Float(self)
        if Double(single) == self, let short = Double(String(single)), short != self { return short.plain }
        let digits: Double = 12 - log10(magnitude).rounded(.up)
        guard (0...22).contains(digits) else { return String(self) }
        let scale: Double = pow(10, digits)
        let clean: Double = (self * scale).rounded() / scale
        return clean == clean.rounded() ? String(Int64(clean)) : String(clean)
    }
}
