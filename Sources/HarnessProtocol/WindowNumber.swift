extension UInt32 {
    /// The window ID `value` is, kept within what a window ID can be and 0 for NaN. An ID takes all
    /// 32 bits on Linux, so it can be more than `init(bounded:)` keeps.
    package init(windowID value: Double) {
        self = value.isNaN ? 0 : UInt32(Swift.min(Swift.max(value, 0), Double(UInt32.max)))
    }
}
