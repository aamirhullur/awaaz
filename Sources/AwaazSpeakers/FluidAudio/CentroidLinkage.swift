// Ported from FluidAudio 0.18.5 (Apache License 2.0, Copyright FluidInference),
// Sources/FastClusterWrapper/, which carries fastcluster (BSD 2-Clause License, Copyright Daniel
// Muellner until package version 1.1.23 and Google Inc. from 1.1.24; the license is in
// THIRD_PARTY_LICENSES.md).
// Awaaz ports to Swift the one path AHCClustering runs, fastcluster's
// `generic_linkage_vector_alternative` for the centroid method with its SciPy output, so the
// package has no C++ target. The sums run in the C++ order, so the rows match to the bit.

// ADR 0016 D4
enum CentroidLinkage {
    /// SciPy linkage rows (left, right, distance, size) for `count` points of `dimension` values,
    /// row-major. Nil where the wrapper fails: no dimension, or a value that is not finite (on the
    /// unit rows AHCClustering passes, that is where the C++ throws its NaN error).
    static func linkage(_ data: [Double], count n: Int, dimension d: Int) -> [Double]? {
        precondition(data.count == n * d, "data holds count rows of dimension values")
        guard n > 0 else { return [] }
        guard d > 0 else { return nil }
        guard n > 1 else { return [] }
        guard data.allSatisfy(\.isFinite) else { return nil }
        var state = State(data: data, count: n, dimension: d)
        return state.run()
    }

    private struct State {
        let data: [Double]
        let n: Int
        let d: Int
        var centroids: [Double]
        var members: [Double]
        var succ: [Int]
        var pred: [Int]
        var start = 0
        var neighbor: [Int]
        var minDistance: [Double]
        var heapSize: Int
        var heap: [Int]
        var position: [Int]

        init(data: [Double], count n: Int, dimension d: Int) {
            self.data = data
            self.n = n
            self.d = d
            let nodes = 2 * n - 1
            centroids = [Double](repeating: 0, count: (n - 1) * d)
            members = [Double](repeating: 1, count: nodes)
            succ = Array(1...nodes) + [0]
            pred = [0] + Array(0..<nodes)
            neighbor = [Int](repeating: 0, count: 2 * n - 2)
            minDistance = [Double](repeating: 0, count: 2 * n - 2)
            heapSize = n - 1
            heap = Array(1..<n)
            position = [Int](repeating: 0, count: 2 * n - 2)
            for slot in 0..<(n - 1) { position[slot + 1] = slot }
        }

        func value(_ node: Int, _ k: Int) -> Double {
            node < n ? data[node * d + k] : centroids[(node - n) * d + k]
        }

        // ADR 0016 D4
        func squaredDistance(_ i: Int, _ j: Int) -> Double {
            data.withUnsafeBufferPointer { points in
                centroids.withUnsafeBufferPointer { merged in
                    let a = i < n ? points.baseAddress! + i * d : merged.baseAddress! + (i - n) * d
                    let b = j < n ? points.baseAddress! + j * d : merged.baseAddress! + (j - n) * d
                    var sum = 0.0
                    for k in 0..<d {
                        let difference = a[k] - b[k]
                        sum.addProduct(difference, difference)
                    }
                    return sum
                }
            }
        }

        mutating func deactivate(_ i: Int) {
            if i == start {
                start = succ[i]
            } else {
                succ[pred[i]] = succ[i]
                pred[succ[i]] = pred[i]
            }
            succ[i] = 0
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

        mutating func raise(_ node: Int, to distance: Double) {
            minDistance[node] = distance
            siftDown(position[node])
        }

        mutating func lower(_ node: Int, to distance: Double) {
            minDistance[node] = distance
            siftUp(position[node])
        }

        mutating func removeFromHeap(_ node: Int) {
            heapSize -= 1
            position[heap[heapSize]] = position[node]
            heap[position[node]] = heap[heapSize]
            if keyAt(heapSize) <= minDistance[node] {
                siftUp(position[node])
            } else {
                siftDown(position[node])
            }
        }

        mutating func replaceInHeap(_ old: Int, with new: Int, distance: Double) {
            position[new] = position[old]
            heap[position[new]] = new
            if distance <= minDistance[old] {
                lower(new, to: distance)
            } else {
                raise(new, to: distance)
            }
        }

        mutating func run() -> [Double] {
            for i in 1..<n {
                var best = Double.infinity
                var nearest = 0
                for j in 0..<i {
                    let distance = squaredDistance(i, j)
                    if distance < best {
                        best = distance
                        nearest = j
                    }
                }
                minDistance[i] = best
                neighbor[i] = nearest
            }
            var slot = heapSize >> 1
            while slot > 0 {
                slot -= 1
                siftDown(slot)
            }

            var merges: [(Int, Int, Double)] = []
            merges.reserveCapacity(n - 1)
            for i in n..<(2 * n - 1) {
                var first = heap[0]
                while succ[neighbor[first]] == 0 {
                    var j = start
                    neighbor[first] = j
                    var best = squaredDistance(first, j)
                    j = succ[j]
                    while j < first {
                        let distance = squaredDistance(first, j)
                        if distance < best {
                            best = distance
                            neighbor[first] = j
                        }
                        j = succ[j]
                    }
                    raise(first, to: best)
                    first = heap[0]
                }
                let second = neighbor[first]
                deactivate(first)
                deactivate(second)
                merges.append((first, second, minDistance[first]))
                guard i < 2 * (n - 1) else { continue }
                let firstMembers = members[first]
                let secondMembers = members[second]
                for k in 0..<d {
                    // ADR 0016 D4
                    centroids[(i - n) * d + k] =
                        (value(second, k) * secondMembers).addingProduct(
                            value(first, k), firstMembers) / (firstMembers + secondMembers)
                }
                members[i] = firstMembers + secondMembers
                neighbor[i] = start
                var best = squaredDistance(start, i)
                var j = succ[start]
                while j < i {
                    let distance = squaredDistance(j, i)
                    if distance < best {
                        best = distance
                        neighbor[i] = j
                    }
                    j = succ[j]
                }
                removeFromHeap(second < start ? start : second)
                replaceInHeap(first, with: i, distance: best)
            }

            var rows: [Double] = []
            rows.reserveCapacity((n - 1) * 4)
            for (left, right, distance) in merges {
                let size =
                    (left < n ? 1 : rows[(left - n) * 4 + 3])
                    + (right < n ? 1 : rows[(right - n) * 4 + 3])
                rows += [
                    Double(min(left, right)), Double(max(left, right)), distance.squareRoot(), size,
                ]
            }
            return rows
        }
    }
}
