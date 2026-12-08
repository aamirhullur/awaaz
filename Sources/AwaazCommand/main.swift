import AwaazRemote
import Darwin
import Foundation

let directory = URL(
    filePath: FileManager.default.currentDirectoryPath, directoryHint: .isDirectory)
let arguments = Array(CommandLine.arguments.dropFirst())
let executable = (Bundle.main.executableURL ?? URL(filePath: CommandLine.arguments[0]))
    .resolvingSymlinksInPath()
let outcome: Outcome
if let origin = arguments.first, origin.hasPrefix("chrome-extension://") {
    outcome = await MeetHost.serve(arguments, executable: executable)
} else if let invocation = Invocation.parse(arguments, directory: directory) {
    if invocation.action == .meetManifest {
        FileHandle.standardOutput.write(
            Data(MeetHost.manifest(path: executable.path(percentEncoded: false))))
        outcome = .done
    } else if let socket = invocation.socket ?? SocketPlace.path(executable: executable) {
        outcome = await Session(invocation: invocation, socket: socket).run()
    } else {
        FileHandle.standardError.write(
            Data("awaaz is not inside Awaaz.app; pass --socket <path>.\n".utf8))
        outcome = .usage
    }
} else {
    FileHandle.standardError.write(Data((Invocation.usage + "\n").utf8))
    outcome = .usage
}
exit(outcome.rawValue)
