import Foundation
import HarnessProtocol

/// Why nothing was understood of what was said, or why it can't be.
public enum SpeechProblem: LocalizedError, Equatable {
    /// The microphone gave no sound at all, or only silence.
    case noSound(from: String)
    /// The microphone that listened isn't connected any more.
    case gone(String)
    /// Nothing on this computer records.
    case noRecorder(String)
    case tooSlow
    /// The process that listens has ended, with what it said of that.
    case ended(String?)
    /// The speech model couldn't be fetched.
    case download(String)

    public var errorDescription: String? {
        switch self {
        case .noSound(let name): "No sound came from \(name.isEmpty ? "the microphone" : name). Pick another microphone under Talk in \(HarnessProduct.displayName)."
        case .gone(let name): "\(name.isEmpty ? "The microphone" : name) isn't connected any more, so nobody is listening."
        case .noRecorder(let why), .download(let why): why
        case .tooSlow: "The words took too long to come. Try again."
        case .ended(let why?): "What turns speech into text couldn't start: \(why)"
        case .ended(nil): "What turns speech into text stopped working. Try again."
        }
    }
}
