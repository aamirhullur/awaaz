import AwaazRemote
import Darwin
import Foundation

let directory = URL(
    filePath: FileManager.default.currentDirectoryPath, directoryHint: .isDirectory)
let outcome: Outcome
if let invocation = Invocation.parse(Array(CommandLine.arguments.dropFirst()), directory: directory)
{
    let executable = Bundle.main.executableURL ?? URL(filePath: CommandLine.arguments[0])
    if let socket = invocation.socket ?? SocketPlace.path(executable: executable) {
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
