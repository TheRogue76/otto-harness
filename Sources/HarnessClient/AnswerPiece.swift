import Foundation
import HarnessProtocol

/// One line a session writes, with what a program wants to know of it.
struct AnswerPiece {
    /// What the line is.
    enum Status: String, Encodable {
        /// The reply to a line that ran.
        case ran
        /// Why a line failed.
        case failed
        /// That a line behind a failed one wasn't run.
        case notRun
        /// A change that landed after the reply of the line before.
        case later
    }

    /// The whole line, with its mark.
    var text: String
    var status: Status
    /// The line of the caller's it answers; nil for one that came later.
    var line: String?
    /// The helper's result the reply was made from, when there is one.
    var result: (any Encodable)?
    /// The picture that goes with the reply, and the file it was saved in.
    var picture: ScreenshotMethod.Result?
    var path: String?
    /// The error a failure was made from.
    var error: RPCError?
    /// More of what the reply before it is about, which JSON puts into that one's result by this name.
    var addition: String?
    /// Whether the line couldn't be read, so that nothing was asked of the helper.
    var isUnreadable = false

    /// A reply made without the helper.
    static func reply(_ text: String, to line: String) -> AnswerPiece {
        AnswerPiece(text: Lines.line(.reply, text), status: .ran, line: line)
    }

    /// The failure `error` is for `line`, said as `text`.
    static func failure(_ text: String, of line: String?, error: any Error, isUnreadable: Bool = false) -> AnswerPiece {
        AnswerPiece(text: Lines.line(.failure, text), status: .failed, line: line, error: code(of: error, saying: text), isUnreadable: isUnreadable)
    }

    /// The pieces that say `lines` weren't run.
    static func notRun<Given: Sequence<String>>(_ lines: Given) -> [AnswerPiece] {
        lines.map { AnswerPiece(text: Lines.line(.failure, Lines.notRun), status: .notRun, line: $0) }
    }

    /// An error as JSON gives it: with its code, and the text the caller is shown.
    private static func code(of error: any Error, saying text: String) -> RPCError {
        switch error {
        case let error as RPCError: RPCError(code: error.code, message: text)
        case is LineProblem: RPCError(code: RPCErrorCode.invalidParams, message: text)
        case SocketError.timedOut: RPCError(code: RPCErrorCode.timedOut, message: text)
        default: RPCError(code: RPCErrorCode.internalError, message: text)
        }
    }
}
