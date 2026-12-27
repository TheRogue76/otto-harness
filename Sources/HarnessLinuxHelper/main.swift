import Foundation
import HarnessClient
import HarnessCore
import HarnessLinux
import HarnessProtocol

let opensWindow = CommandLine.arguments.contains(LinuxHelper.windowArgument)
if opensWindow {
    do {
        try AgentClassifier.checkOpensWindow(caller: AgentClassifier.identify(chain: LinuxProcesses().chain(from: getpid())))
    } catch {
        FileHandle.standardError.write(Data("\(error)\n".utf8))
        exit(1)
    }
}
let helper = LinuxHelper()
do {
    try helper.start()
    if opensWindow { helper.window.open() }
} catch SocketServer.StartError.alreadyRunning(let path) where opensWindow {
    do {
        _ = try HarnessConnection.connect(socketPath: path, variant: helper.variant).call(TowerOpenMethod.self, EmptyParams(), timeout: 10)
        exit(0)
    } catch {
        FileHandle.standardError.write(Data("The window didn't open: \(error)\n".utf8))
        exit(1)
    }
} catch {
    FileHandle.standardError.write(Data("\(HarnessProduct.helperName) couldn't start: \(error)\n".utf8))
    exit(1)
}
dispatchMain()
