import AppKit
import Darwin
import HarnessCore
import HarnessHelperCore
import HarnessMac
import HarnessProtocol
import Observation

/// Live permission state, polled while some UI shows it.
@MainActor
@Observable
final class PermissionsModel {
    private(set) var accessibility = Permissions.accessibility
    private(set) var screenRecording = Permissions.screenRecording
    /// Set once the user asked for Screen Recording, so the UI can offer a restart.
    var screenRecordingRequested = false

    var allGranted: Bool { accessibility && screenRecording }
    var grantedCount: Int { (accessibility ? 1 : 0) + (screenRecording ? 1 : 0) }

    /// Debug: pretend some permissions are missing, to review the setup window.
    @ObservationIgnored var preview: (accessibility: Bool, screenRecording: Bool)?

    func refresh() {
        let ax = preview?.accessibility ?? Permissions.accessibility
        let sr = preview?.screenRecording ?? Permissions.screenRecording
        if ax != accessibility { accessibility = ax }
        if sr != screenRecording { screenRecording = sr }
    }
}

/// The pages of the app's window.
enum WindowPage: String, CaseIterable {
    case home, agents, talk, rules, journal, settings, diagnosis

    var title: String { self == .diagnosis ? "Tester's checks" : rawValue.capitalized }

    /// The pages this version has: the checks are for testers, so only alphas, betas and the dev build
    /// have them.
    @MainActor static var shown: [WindowPage] { allCases.filter { $0 != .diagnosis || Diagnosis.isOffered } }
}

/// Which page the window shows, or which step of the setup for talking.
@MainActor
@Observable
final class WindowNavigation {
    var page = WindowPage.home
    var setup: TalkSetupStep?
    /// The AI provider shown open, by its name, for looking at the design; nil for the one in use.
    var provider: String?
}

/// The steps of the setup for talking.
enum TalkSetupStep: Int, CaseIterable {
    case voice, thinker, shortcut, tryIt

    var title: String {
        switch self {
        case .voice: "Voice"
        case .thinker: "Your AI"
        case .shortcut: "Shortcut"
        case .tryIt: "Try it"
        }
    }

    var next: TalkSetupStep? { TalkSetupStep(rawValue: rawValue + 1) }
    var previous: TalkSetupStep? { TalkSetupStep(rawValue: rawValue - 1) }
}

/// Small pictures of the windows agents last worked in, for the session cards.
@MainActor
@Observable
final class WindowThumbnails {
    private(set) var images: [UInt32: NSImage] = [:]

    /// Refreshes the pictures of the sessions' last windows.
    func refresh(for sessions: [AgentSession]) async {
        for session in sessions {
            guard let id = session.lastWindowID, let image = await Thumbnailer.capture(windowID: id) else { continue }
            images[id] = image
        }
    }
}
