/// Whether the microphone gives sound yet, once listening has been asked for. Whoever turns it on says so to
/// the model, which takes it to be there as long as nobody says otherwise.
public enum TalkSound: Equatable, Sendable {
    /// Taken to be there.
    case expected
    /// Not there yet, so what is said now is lost.
    case awaited(from: Source)
    /// There, after it was waited for.
    case arrived

    /// What has to be turned on first.
    public enum Source: Sendable {
        /// A Bluetooth headset, which has to leave the way it plays music.
        case headset
        /// A microphone of which nothing more is known.
        case microphone

        /// What to tell a user who had finished before there was any sound.
        public var tooEarly: String {
            let what = self == .headset ? "a headset's microphone" : "the microphone"
            return "That was too early: \(what) needs a moment to turn on. Speak once it says “\(TalkSound.arrived.prompt)”."
        }
    }

    /// What the bar says while no words have been heard.
    public var prompt: String {
        switch self {
        case .expected: "Listening…"
        case .awaited(.headset): "Getting your headset ready…"
        case .awaited(.microphone): "Turning on the microphone…"
        case .arrived: "Speak now"
        }
    }
}
