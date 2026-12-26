import Foundation
import HarnessProtocol

/// What `build` asks for: a scheme, where its project is and what to build it for.
public struct BuildLine: Equatable, Sendable {
    public var scheme: String?
    public var run = false
    public var mac = false
    public var project: String?
    public var workspace: String?
    public var configuration = "Debug"
    public var directory: String?

    static let options = ["project", "workspace", "configuration", "directory"]

    /// What follows the command word: the scheme, the words `run` and `mac`, and options.
    init(_ given: LineWords) throws {
        for word in given.words {
            switch word.bare {
            case "run"?: run = true
            case "mac"?: mac = true
            default:
                guard scheme == nil else {
                    throw LineProblem("build takes one scheme, and \(word.text) is a second; put a scheme's name with spaces in double quotes")
                }
                scheme = word.text
            }
        }
        project = given.value("project")
        workspace = given.value("workspace")
        configuration = given.value("configuration") ?? configuration
        directory = given.value("directory")
    }

    /// The build for a session on `target`: for its simulator when it is one, unless the line says
    /// `mac`.
    func request(for target: Target) -> AppBuilder.Request {
        AppBuilder.Request(
            project: project.map(Self.path), workspace: workspace.map(Self.path), scheme: scheme, configuration: configuration,
            device: mac ? nil : target.simulatorDevice, mac: mac, directory: directory.map(Self.path) ?? FileManager.default.currentDirectoryPath
        )
    }

    private static func path(_ text: String) -> String {
        (text as NSString).expandingTildeInPath
    }
}
