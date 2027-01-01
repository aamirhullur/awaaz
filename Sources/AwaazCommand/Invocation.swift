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
        let isPlain = locale == nil && flags.isSubset(of: ["--json"])
        let action: Action
        switch (loose.first, loose.count) {
        case ("status", 1) where isPlain && limit == nil:
            action = .status
        case ("meetings", 2) where isPlain && loose[1] == "list":
            action = .meetings(.list(limit: limit ?? listLimit))
        case ("meetings", 3) where isPlain && loose[1] == "show" && limit == nil:
            guard let reference = MeetingReference(loose[2]) else { return nil }
            action = .meetings(.show(reference, json ? .lines : .markdown))
        case ("meet-manifest", 1) where isPlain && !json && limit == nil && socket == nil:
            action = .meetManifest
        case ("transcribe", 2) where limit == nil:
            let file = URL(filePath: loose[1], relativeTo: directory).standardizedFileURL
            let request = TranscribeRequest(
                locale: locale, shaped: !flags.contains("--raw"), live: flags.contains("--live"))
            action = .transcribe(file: file.path(percentEncoded: false), request)
        default:
            return nil
        }
        return Invocation(action: action, json: json, socket: socket)
    }
}
