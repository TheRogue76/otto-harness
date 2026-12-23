import Foundation

/// The launch argument that turns App Nap off for one run of a native Mac app, and which apps
/// are given it.
public enum NapArgument {
    /// The argument's name.
    public static let name = "-NSAppSleepDisabled"

    /// The argument's value.
    public static let value = "YES"

    /// The argument and its value, as they're added to a launch.
    public static let arguments = [name, value]

    /// How much of the start of an app's main executable is read to see what it loads.
    public static let bytesToRead = 512 * 1024

    /// The framework paths whose presence in an executable says it is built on Cocoa.
    public static let cocoaFrameworks = ["/AppKit.framework/", "/SwiftUI.framework/", "/UIKit.framework/", "/Cocoa.framework/"]

    /// Whether `arguments` already name the argument, whatever follows it.
    public static func isNamed(in arguments: [String]) -> Bool {
        arguments.contains(name)
    }

    /// Whether the first bytes of an executable name one of the Cocoa frameworks.
    public static func namesCocoa(_ bytes: Data) -> Bool {
        cocoaFrameworks.contains { bytes.range(of: Data($0.utf8)) != nil }
    }

    /// The names directly inside `Contents`, in any case, that mean another runtime.
    public static let runtimeFolders: Set<String> = ["java", "runtime", "jre", "jbr", "jdk"]

    /// Whether a bundle holds another runtime that its launcher would hand the arguments to,
    /// given the names directly inside `Contents`, `Contents/PlugIns` and `Contents/Frameworks`:
    /// `Java`, `runtime`, `jre`, `jbr` or `jdk` in `Contents` in any case, a `.jre` or `.jdk` in
    /// `PlugIns`, or `Python.framework`, `MSWebView2.framework` or a `Qt*.framework` in `Frameworks`.
    public static func holdsOtherRuntime(contents: [String], plugIns: [String], frameworks: [String]) -> Bool {
        if contents.contains(where: { runtimeFolders.contains($0.lowercased()) }) { return true }
        if plugIns.contains(where: { $0.hasSuffix(".jre") || $0.hasSuffix(".jdk") }) { return true }
        return frameworks.contains {
            $0 == "Python.framework" || $0 == "MSWebView2.framework" || ($0.hasPrefix("Qt") && $0.hasSuffix(".framework"))
        }
    }

    /// What is known about a bundle and its launch that decides whether it is given the argument.
    public struct BundleFacts: Sendable, Equatable {
        /// The bundle's identifier.
        public var identifier: String?
        /// The first bytes of its main executable; nil when there is none or it can't be read.
        public var executableStart: Data?
        /// The start of the `<executable>.debug.dylib` that an Xcode Debug build keeps its code in;
        /// nil when there is none.
        public var debugLibraryStart: Data?
        /// The names directly inside `Contents`.
        public var contents: [String]
        /// The names directly inside `Contents/PlugIns`.
        public var plugIns: [String]
        /// The names directly inside `Contents/Frameworks`.
        public var frameworks: [String]

        public init(
            identifier: String?, executableStart: Data?, contents: [String] = [], plugIns: [String] = [], frameworks: [String] = [],
            debugLibraryStart: Data? = nil
        ) {
            self.identifier = identifier
            self.executableStart = executableStart
            self.debugLibraryStart = debugLibraryStart
            self.contents = contents
            self.plugIns = plugIns
            self.frameworks = frameworks
        }
    }

    /// Whether a launch of `bundle` gets the argument: never for an app built on Chromium,
    /// Electron or CEF (`hasEngine`), when the caller lets it idle, names the argument itself, or
    /// the app is remembered as one that quit with it, or when the bundle holds another runtime;
    /// otherwise for Apple's apps and apps whose executable, or Xcode Debug build's debug library,
    /// names Cocoa.
    public static func applies(
        to bundle: BundleFacts, hasEngine: Bool, allowIdleWhenCovered: Bool, arguments: [String], remembered: Set<String>
    ) -> Bool {
        if hasEngine || allowIdleWhenCovered || isNamed(in: arguments) { return false }
        if let identifier = bundle.identifier, remembered.contains(identifier) { return false }
        if holdsOtherRuntime(contents: bundle.contents, plugIns: bundle.plugIns, frameworks: bundle.frameworks) { return false }
        if bundle.identifier?.hasPrefix("com.apple.") == true { return true }
        return [bundle.executableStart, bundle.debugLibraryStart].contains { $0.map(namesCocoa) ?? false }
    }
}
