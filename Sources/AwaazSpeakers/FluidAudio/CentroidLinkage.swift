// Ported from FluidAudio 0.18.5 (Apache License 2.0, Copyright FluidInference),
// Sources/FastClusterWrapper/, which carries fastcluster (BSD 2-Clause License, Copyright Daniel
// Muellner until package version 1.1.23 and Google Inc. from 1.1.24; the license is in
// THIRD_PARTY_LICENSES.md).
// Awaaz ports to Swift the one path AHCClustering runs, fastcluster's
// `generic_linkage_vector_alternative` for the centroid method with its SciPy output, so the
// package has no C++ target. The sums run in the C++ order, so the rows match to the bit. Awaaz
// picks the few points each sum has to run for in single precision, and stops when its task is
// cancelled.

import Accelerate

// ADR 0016 D4
enum CentroidLinkage {
    /// SciPy linkage rows (left, right, distance, size) for `count` points of `dimension` values,
    /// row-major. Nil where the wrapper fails: no dimension, or a value that is not finite (on the
    /// unit rows AHCClustering passes, that is where the C++ throws its NaN error). Throws
    /// `CancellationError` soon after its task is cancelled.
    static func linkage(_ data: [Double], count n: Int, dimension d: Int) throws -> [Double]? {
        precondition(data.count == n * d, "data holds count rows of dimension values")
        guard n > 0 else { return [] }
        guard d > 0 else { return nil }
        guard n > 1 else { return [] }
        guard data.allSatisfy(\.isFinite) else { return nil }
        var state = State(data: data, count: n, dimension: d)
        return try state.run()
    }

    struct State {
        private static let block = 64

        let n: Int
        let d: Int
        /// The data's points, then each merge's centroid.
        var points: [Double]
        var members: [Double]
        var isActive: [Bool]
        // ADR 0016 D32
        var rows: [Float]
        var halfNorms: [Float]
        var nodes: [Int]
        let slack: Float
        var neighbor: [Int]
        var minDistance: [Double]
        var heapSize: Int
        var heap: [Int]
        var position: [Int]

        init(data: [Double], count n: Int, dimension d: Int) {
            self.n = n
            self.d = d
            points = data
            points.reserveCapacity((2 * n - 1) * d)
            members = [Double](repeating: 1, count: n)
            isActive = [Bool](repeating: true, count: n)
            rows = data.map { Float($0) }
            nodes = Array(0..<n)
            halfNorms = []
            for row in 0..<n { halfNorms.append(Self.halfNorm(rows, row, d)) }
            // ADR 0016 D32
            let longest = halfNorms.max() ?? 0
            let unit = Float.ulpOfOne * longest + 4 * Float.leastNormalMagnitude
            slack = 4 * Float(d + 8) * unit
            neighbor = [Int](repeating: 0, count: 2 * n - 1)
            minDistance = [Double](repeating: 0, count: 2 * n - 1)
            heapSize = n - 1
            heap = Array(1..<n)
            position = [0] + Array(0..<n - 1) + [Int](repeating: 0, count: n - 1)
        }

        private static func halfNorm(_ rows: [Float], _ row: Int, _ d: Int) -> Float {
            rows.withUnsafeBufferPointer { all in
                let start = all.baseAddress! + row * d
                return cblas_sdot(Int32(d), start, 1, start, 1) / 2
            }
        }

        // ADR 0016 D4
        func squaredDistance(_ i: Int, _ j: Int) -> Double {
            points.withUnsafeBufferPointer { all in
                let a = all.baseAddress! + i * d
                let b = all.baseAddress! + j * d
                var sum = 0.0
                for k in 0..<d {
                    let difference = a[k] - b[k]
                    sum.addProduct(difference, difference)
                }
                return sum
            }
        }

        // ADR 0016 D32
        /// The active nodes in the first `count` places that single precision puts within `slack`
        /// of the nearest, given the products of those places with a point from `first` on. A
        /// distance that is no number is close.
        func close(_ products: [Float], from first: Int = 0, count: Int) -> [Int] {
            let halves: [Float] = vDSP.subtract(
                halfNorms[..<count], products[first..<first + count])
            let limit = vDSP.minimum(halves) + slack
            return (0..<count).filter { place in
                !(halves[place] > limit) && isActive[nodes[place]]
            }.map { nodes[$0] }
        }

        /// The nearest of `others`, the first of them on a tie.
        mutating func meet(_ node: Int, nearestOf others: [Int]) throws {
            try Task.checkCancellation()
            neighbor[node] = others[0]
            minDistance[node] = squaredDistance(node, others[0])
            for other in others.dropFirst() {
                let distance = squaredDistance(node, other)
                if distance < minDistance[node] {
                    minDistance[node] = distance
                    neighbor[node] = other
                }
            }
        }

        // ADR 0016 D32
        func candidates(before node: Int) -> [Int] {
            guard let place = nodes.firstIndex(of: node) else { return [] }
            var products = [Float](repeating: 0, count: place)
            cblas_sgemv(
                CblasRowMajor, CblasNoTrans, Int32(place), Int32(d), 1, rows, Int32(d),
                Array(rows[place * d..<(place + 1) * d]), 1, 0, &products, 1)
            return close(products, count: place)
        }

        // ADR 0016 D32
        mutating func findFirstNeighbors() throws {
            var products = [Float](repeating: 0, count: Self.block * n)
            for from in stride(from: 0, to: n, by: Self.block) {
                let to = min(from + Self.block, n)
                rows.withUnsafeBufferPointer { all in
                    cblas_sgemm(
                        CblasRowMajor, CblasNoTrans, CblasTrans, Int32(to - from), Int32(to),
                        Int32(d), 1, all.baseAddress! + from * d, Int32(d), all.baseAddress!,
                        Int32(d), 0, &products, Int32(n))
                }
                for node in max(from, 1)..<max(to, 1) {
                    try meet(
                        node, nearestOf: close(products, from: (node - from) * n, count: node))
                }
            }
        }

        /// Adds the centroid of two active nodes as the next node and drops the two.
        mutating func merge(_ first: Int, _ second: Int) {
            let node = members.count
            let (ours, theirs) = (members[first], members[second])
            for k in 0..<d {
                // ADR 0016 D4
                points.append(
                    (points[second * d + k] * theirs).addingProduct(points[first * d + k], ours)
                        / (ours + theirs))
            }
            members.append(ours + theirs)
            isActive.append(true)
            nodes.append(node)
            rows.append(contentsOf: points[(node * d)...].lazy.map { Float($0) })
            halfNorms.append(Self.halfNorm(rows, nodes.count - 1, d))
            // ADR 0016 D32
            for place in nodes.indices where !isActive[nodes[place]] {
                halfNorms[place] = .infinity
            }
            let active = 2 * n - members.count
            guard active * 8 < nodes.count * 7 else { return }
            let kept = nodes.indices.filter { isActive[nodes[$0]] }
            rows = kept.flatMap { rows[$0 * d..<($0 + 1) * d] }
            halfNorms = kept.map { halfNorms[$0] }
            nodes = kept.map { nodes[$0] }
        }

        func keyAt(_ slot: Int) -> Double { minDistance[heap[slot]] }

        mutating func swapSlots(_ i: Int, _ j: Int) {
            heap.swapAt(i, j)
            position[heap[i]] = i
            position[heap[j]] = j
        }

        mutating func siftUp(_ from: Int) {
            var i = from
            while i > 0 {
                let parent = (i - 1) >> 1
                guard keyAt(i) < keyAt(parent) else { break }
                swapSlots(i, parent)
                i = parent
            }
        }

        mutating func siftDown(_ from: Int) {
            var i = from
            while true {
                var j = 2 * i + 1
                guard j < heapSize else { break }
                if keyAt(j) >= keyAt(i) {
                    j += 1
                    if j >= heapSize || keyAt(j) >= keyAt(i) { break }
                } else if j + 1 < heapSize, keyAt(j + 1) < keyAt(j) {
                    j += 1
                }
                swapSlots(i, j)
                i = j
            }
        }

        /// Puts `node` where `old` is in the heap.
        mutating func replaceInHeap(_ old: Int, with node: Int) {
            let slot = position[old]
            heap[slot] = node
            position[node] = slot
            if minDistance[node] <= minDistance[old] {
                siftUp(slot)
            } else {
                siftDown(slot)
            }
        }

        mutating func run() throws -> [Double] {
            try findFirstNeighbors()
            for slot in (0..<heapSize >> 1).reversed() { siftDown(slot) }

            var merges: [Double] = []
            for step in 0..<n - 1 {
                var first = heap[0]
                while !isActive[neighbor[first]] {
                    try meet(first, nearestOf: candidates(before: first))
                    siftDown(0)
                    first = heap[0]
                }
                let second = neighbor[first]
                merges += [
                    Double(min(first, second)), Double(max(first, second)),
                    minDistance[first].squareRoot(), members[first] + members[second],
                ]
                guard step < n - 2 else { break }
                isActive[first] = false
                isActive[second] = false
                merge(first, second)
                let node = n + step
                try meet(node, nearestOf: candidates(before: node))
                // The first active node has none before it, so it is never in the heap.
                let start = isActive.firstIndex(of: true) ?? 0
                heapSize -= 1
                replaceInHeap(max(second, start), with: heap[heapSize])
                replaceInHeap(first, with: node)
            }
            return merges
        }
    }
}
