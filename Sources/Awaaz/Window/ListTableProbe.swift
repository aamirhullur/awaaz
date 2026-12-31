import AppKit

final class ListTableProbe: NSView {
    var found: (NSTableView) -> Void = { _ in }
    private weak var covered: NSTableView?

    convenience init(found: @escaping (NSTableView) -> Void) {
        self.init(frame: .zero)
        self.found = found
    }

    override func viewDidMoveToSuperview() {
        super.viewDidMoveToSuperview()
        find()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        find()
    }

    override func layout() {
        super.layout()
        find()
    }

    func find() {
        var view = superview
        while let current = view {
            if let table = current as? NSTableView { return found(table) }
            view = current.superview
        }
        // ADR 0011 D318
        guard covered?.window == nil || covered?.window !== window else { return }
        guard let content = window?.contentView, !bounds.isEmpty else { return }
        let own = convert(bounds, to: nil)
        for table in Self.tables(in: content) {
            let scroll = table.enclosingScrollView ?? table
            let overlap = scroll.convert(scroll.bounds, to: nil).intersection(own)
            if overlap.width * overlap.height > own.width * own.height / 2 {
                found(table)
                covered = table
            }
        }
    }

    private static func tables(in view: NSView) -> [NSTableView] {
        if let table = view as? NSTableView { return [table] }
        return view.subviews.flatMap(tables(in:))
    }
}
