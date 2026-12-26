extension FixedWidthInteger {
    /// `value` without its fraction, kept within what both this type and `Int32` hold, and 0 for
    /// NaN, so a number from an app, the compositor or a request can't be too large to convert
    /// and sums of a few can't overflow an `Int`.
    package init(bounded value: Double) {
        let kept = value.isNaN ? 0 : Swift.min(Swift.max(value, Double(Int32.min)), Double(Int32.max))
        self.init(clamping: Int(kept))
    }
}
