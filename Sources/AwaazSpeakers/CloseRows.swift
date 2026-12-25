import Accelerate

// ADR 0016 D32
struct CloseRows {
    private static let block = 64

    private let dimension: Int
    private let slack: Float
    private var rows: [Float] = []
    private var norms: [Float]
    private var nodes: [Int]
    private var places: [Int]
    private var merged = 0
    private var near: [Float]

    // ADR 0016 D32
    init?(_ points: [Double], count: Int, dimension: Int) {
        guard dimension <= 1 << 20 else { return nil }
        let room = count + count / 31 + 2
        rows.reserveCapacity(room * dimension)
        rows.append(contentsOf: points.lazy.map { Float($0) })
        norms = []
        norms.reserveCapacity(room)
        for row in 0..<count { norms.append(Self.norm(rows, row, dimension)) }
        let longest = norms.max() ?? 0
        guard longest >= 0x1p-60, longest <= 0x1p120 else { return nil }
        slack = 4 * Float(dimension + 8) * Float.ulpOfOne * longest * Old.slackScale
        self.dimension = dimension
        nodes = []
        nodes.reserveCapacity(room)
        nodes.append(contentsOf: 0..<count)
        places = Array(0..<count) + [Int](repeating: -1, count: count - 1)
        near = [Float](repeating: 0, count: room)
    }

    private static func norm(_ rows: [Float], _ row: Int, _ dimension: Int) -> Float {
        rows.withUnsafeBufferPointer { all in
            let start = all.baseAddress! + row * dimension
            return cblas_sdot(Int32(dimension), start, 1, start, 1)
        }
    }

    // ADR 0016 D32
    func firstCandidates(_ visit: (_ node: Int, _ candidates: [Int]) throws -> Void) rethrows {
        let count = nodes.count
        var products = [Float](repeating: 0, count: Self.block * count)
        for from in stride(from: 0, to: count, by: Self.block) {
            let to = min(from + Self.block, count)
            rows.withUnsafeBufferPointer { all in
                cblas_sgemm(
                    CblasRowMajor, CblasNoTrans, CblasTrans, Int32(to - from), Int32(to),
                    Int32(dimension), -2, all.baseAddress! + from * dimension, Int32(dimension),
                    all.baseAddress!, Int32(dimension), 0, &products, Int32(count))
            }
            for node in max(from, 1)..<max(to, 1) {
                let candidates = products.withUnsafeMutableBufferPointer {
                    Self.closest(
                        $0.baseAddress! + (node - from) * count, count: node, norms: norms,
                        nodes: nodes, slack: slack)
                }
                try visit(node, candidates)
            }
        }
    }

    // ADR 0016 D32
    mutating func candidates(before node: Int) -> [Int] {
        let place = places[node]
        let row = Array(rows[place * dimension..<(place + 1) * dimension])
        cblas_sgemv(
            CblasRowMajor, CblasNoTrans, Int32(place), Int32(dimension), -2, rows,
            Int32(dimension), row, 1, 0, &near, 1)
        return Self.closest(&near, count: place, norms: norms, nodes: nodes, slack: slack)
    }

    // ADR 0016 D32
    private static func closest(
        _ products: UnsafeMutablePointer<Float>, count: Int, norms: [Float], nodes: [Int],
        slack: Float
    ) -> [Int] {
        vDSP_vadd(products, 1, norms, 1, products, 1, vDSP_Length(count))
        var least = Float.infinity
        vDSP_minv(products, 1, &least, vDSP_Length(count))
        let limit = least + slack
        var found: [Int] = []
        var place = 0
        let raw = UnsafeRawPointer(products)
        while place + 16 <= count {
            let some = raw.loadUnaligned(fromByteOffset: place * 4, as: SIMD16<Float>.self)
            if any(some .<= limit) {
                for lane in 0..<16 where some[lane] <= limit { found.append(nodes[place + lane]) }
            }
            place += 16
        }
        while place < count {
            if products[place] <= limit { found.append(nodes[place]) }
            place += 1
        }
        return found
    }

    mutating func merge(
        _ first: Int, _ second: Int, into node: Int, at centroid: ArraySlice<Double>
    ) {
        norms[places[first]] = .infinity
        norms[places[second]] = .infinity
        merged += 2
        if merged * 16 > nodes.count { pack() }
        let place = nodes.count
        rows.append(contentsOf: centroid.lazy.map { Float($0) })
        norms.append(Self.norm(rows, place, dimension))
        nodes.append(node)
        places[node] = place
    }

    private mutating func pack() {
        var kept = 0
        for place in nodes.indices where norms[place] < .infinity {
            if kept < place {
                rows.withUnsafeMutableBufferPointer { all in
                    (all.baseAddress! + kept * dimension).update(
                        from: all.baseAddress! + place * dimension, count: dimension)
                }
                norms[kept] = norms[place]
                nodes[kept] = nodes[place]
            }
            places[nodes[kept]] = kept
            kept += 1
        }
        let gone = nodes.count - kept
        rows.removeLast(gone * dimension)
        norms.removeLast(gone)
        nodes.removeLast(gone)
        merged = 0
    }
}
