// ADR 0013 D430
public struct Leftovers: CustomStringConvertible {
    private let objects: [(name: String, alive: () -> Bool)]

    public init(_ objects: AnyObject...) {
        self.objects = objects.map { object in
            (String(describing: type(of: object)), { [weak object] in object != nil })
        }
    }

    public var gone: Bool {
        !objects.contains { $0.alive() }
    }

    public var description: String {
        objects.filter { $0.alive() }.map(\.name).joined(separator: ", ")
    }
}
