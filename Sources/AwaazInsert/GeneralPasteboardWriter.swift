import AppKit

/// `NSPasteboard.general` behind `PasteboardWriting`.
public struct GeneralPasteboardWriter: PasteboardWriting {
    public init() {}

    public var changeCount: Int {
        NSPasteboard.general.changeCount
    }

    public func contents() -> PasteboardContents {
        let items = NSPasteboard.general.pasteboardItems ?? []
        return PasteboardContents(
            items: items.map { item in
                var types: [String: Data] = [:]
                for type in item.types {
                    if let data = item.data(forType: type) {
                        types[type.rawValue] = data
                    }
                }
                return types
            })
    }

    public func write(_ contents: PasteboardContents) throws -> Int {
        let pasteboard = NSPasteboard.general
        let count = pasteboard.clearContents()
        let items = contents.items.map { types in
            let item = NSPasteboardItem()
            for (type, data) in types {
                item.setData(data, forType: NSPasteboard.PasteboardType(type))
            }
            return item
        }
        guard items.isEmpty || pasteboard.writeObjects(items) else {
            throw PasteFailure.pasteboardRejected(itemCount: items.count)
        }
        return items.isEmpty ? count : pasteboard.changeCount
    }
}
