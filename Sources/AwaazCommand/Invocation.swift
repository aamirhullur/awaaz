import AwaazRemote
import Foundation

struct Invocation: Equatable {
    enum Action: Equatable {
        case status
        case meetManifest
        case transcribe(file: String, TranscribeRequest)
        case meetings(MeetingsRequest)
    }

    let action: Action
    let json: Bool
    let socket: String?

    var reads: Bool {
        guard case .meetings = action else { return false }
        return true
    }

    static let usage = """
        usage: awaaz [--socket <path>] status [--json]
               awaaz [--socket <path>] transcribe <file> [--raw] [--locale <id>] [--live] [--json]
               awaaz [--socket <path>] meetings list [--limit <n>] [--json]
               awaaz [--socket <path>] meetings show <id|last> [--json]
               awaaz meet-manifest > <browser support folder>/NativeMessagingHosts/com.razah.awaaz.meet.json
        """

    static let listLimit = 20

    static func parse(_ arguments: [String], directory: URL) -> Invocation? {
        var words = arguments[...]
        var loose: [String] = []
        var flags: Set<String> = []
        var socket: String?
        var locale: String?
        var limit: Int?
        while let word = words.popFirst() {
            switch word {
            case "--socket", "--locale":
                guard let value = words.popFirst() else { return nil }
                if word == "--socket" { socket = value } else { locale = value }
            case "--limit":
                guard let value = words.popFirst().flatMap(Int.init), value > 0 else { return nil }
                limit = value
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
        case ("status", 1) where locale == nil && limit == nil && flags.isSubset(of: ["--json"]):
            return Invocation(action: .status, json: json, socket: socket)
        case ("meetings", _) where locale == nil && flags.isSubset(of: ["--json"]):
            switch Array(loose.dropFirst()) {
            case ["list"]:
                let request = MeetingsRequest.list(limit: limit ?? listLimit)
                return Invocation(action: .meetings(request), json: json, socket: socket)
            case let words where words.count == 2 && words[0] == "show" && limit == nil:
                guard let reference = MeetingReference(words[1]) else { return nil }
                let request = MeetingsRequest.show(reference, json ? .lines : .markdown)
                return Invocation(action: .meetings(request), json: json, socket: socket)
            default:
                return nil
            }
        case ("meet-manifest", 1)
        where locale == nil && limit == nil && socket == nil && flags.isEmpty:
            return Invocation(action: .meetManifest, json: false, socket: nil)
        case ("transcribe", 2) where limit == nil:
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
