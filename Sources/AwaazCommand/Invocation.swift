import AwaazRemote
import Foundation

struct Invocation: Equatable {
    enum Action: Equatable {
        case status
        case transcribe(file: String, TranscribeRequest)
    }

    let action: Action
    let json: Bool
    let socket: String?

    static let usage = """
        usage: awaaz [--socket <path>] status [--json]
               awaaz [--socket <path>] transcribe <file> [--raw] [--locale <id>] [--live] [--json]
        """

    static func parse(_ arguments: [String], directory: URL) -> Invocation? {
        var words = arguments[...]
        var loose: [String] = []
        var flags: Set<String> = []
        var socket: String?
        var locale: String?
        while let word = words.popFirst() {
            switch word {
            case "--socket", "--locale":
                guard let value = words.popFirst() else { return nil }
                if word == "--socket" { socket = value } else { locale = value }
            case "--json", "--raw", "--live":
                flags.insert(word)
            case let word where word.hasPrefix("--"):
                return nil
            default:
                loose.append(word)
            }
        }
        let json = flags.contains("--json")
        switch (loose.first, loose.count) {
        case ("status", 1) where locale == nil && flags.isSubset(of: ["--json"]):
            return Invocation(action: .status, json: json, socket: socket)
        case ("transcribe", 2):
            let file = URL(filePath: loose[1], relativeTo: directory).standardizedFileURL
            let request = TranscribeRequest(
                locale: locale, shaped: !flags.contains("--raw"), live: flags.contains("--live"))
            return Invocation(
                action: .transcribe(file: file.path(percentEncoded: false), request), json: json,
                socket: socket)
        default:
            return nil
        }
    }
}
