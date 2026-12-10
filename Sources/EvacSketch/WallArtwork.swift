import SwiftUI

final class WallArtwork {
    let parts: [WallPart]
    let curvedParts: [WallPart]
    private let straightPaths: [(width: CGFloat, path: Path)]

    init(_ parts: [WallPart]) {
        self.parts = parts
        var groups: [CGFloat: [WallPart]] = [:]
        var widths: [CGFloat] = []
        var curves: [WallPart] = []
        for part in parts {
            if case .line = part.curve {
                if groups[part.width] == nil { widths.append(part.width) }
                groups[part.width, default: []].append(part)
            } else {
                curves.append(part)
            }
        }
        curvedParts = curves
        straightPaths = widths.compactMap { width in
            var graph = WallPathGraph()
            for part in groups[width] ?? [] { graph.add(part) }
            let path = graph.path()
            return path.isEmpty ? nil : (width, path)
        }
    }

    func drawStraightWalls(_ canvas: PlanCanvas) {
        for (width, path) in straightPaths {
            let style = StrokeStyle(lineWidth: width, lineCap: .butt, lineJoin: .miter, miterLimit: 6)
            canvas.stroke(path, color: Theme.ink, style: style)
        }
    }
}

private struct WallPathGraph {
    private struct Cell: Hashable {
        let x: Int
        let y: Int
    }

    private struct Junction {
        let point: CGPoint
        var ends: [Int] = []
    }

    private let tolerance: CGFloat = 0.5
    private var cells: [Cell: [Int]] = [:]
    private var junctions: [Junction] = []
    // The two ends of a segment have consecutive indices. XOR with 1 finds the other end.
    private var junctionByEnd: [Int] = []

    mutating func add(_ part: WallPart) {
        let start = part.curve.point(part.span.lowerBound)
        let end = part.curve.point(part.span.upperBound)
        guard start != end, start.isValidPlanPoint, end.isValidPlanPoint else { return }
        let canJoin = start.distance(to: end) > tolerance
        // Interior span limits are produced by openings or cuts, and keep their exact ends.
        appendEnd(start, connects: canJoin && part.span.lowerBound == 0)
        appendEnd(end, connects: canJoin && part.span.upperBound == 1, excluding: junctionByEnd.last)
    }

    private mutating func appendEnd(_ point: CGPoint, connects: Bool, excluding: Int? = nil) {
        let cell = Cell(x: Int(floor(point.x / tolerance)), y: Int(floor(point.y / tolerance)))
        var nearest: Int?
        var distance = tolerance
        if connects {
            for x in (cell.x - 1)...(cell.x + 1) {
                for y in (cell.y - 1)...(cell.y + 1) {
                    for index in cells[Cell(x: x, y: y)] ?? [] where index != excluding {
                        let separation = point.distance(to: junctions[index].point)
                        if separation <= distance {
                            nearest = index
                            distance = separation
                        }
                    }
                }
            }
        }
        let index = nearest ?? junctions.count
        if nearest == nil {
            junctions.append(Junction(point: point))
            if connects { cells[cell, default: []].append(index) }
        }
        junctions[index].ends.append(junctionByEnd.count)
        junctionByEnd.append(index)
    }

    private func point(at end: Int) -> CGPoint {
        junctions[junctionByEnd[end]].point
    }

    private func continuations() -> [Int?] {
        var next = [Int?](repeating: nil, count: junctionByEnd.count)
        func pair(_ first: Int, _ second: Int) {
            next[first] = second
            next[second] = first
        }
        for junction in junctions {
            let ends = junction.ends
            if ends.count == 2 {
                pair(ends[0], ends[1])
            } else if ends.count > 2 {
                // At branching joints, match opposite rays first. The other rays retain flat caps.
                var waiting: [Int: [Int]] = [:]
                for end in ends {
                    let vector = point(at: end ^ 1) - junction.point
                    let degrees = Int((atan2(vector.y, vector.x) * 180 / .pi).rounded())
                    let direction = (degrees + 360) % 360
                    let opposite = (direction + 180) % 360
                    var matched = false
                    for offset in [0, -1, 1, -2, 2] {
                        let key = (opposite + offset + 360) % 360
                        if let other = waiting[key]?.popLast() {
                            pair(end, other)
                            matched = true
                            break
                        }
                    }
                    if !matched { waiting[direction, default: []].append(end) }
                }
            }
        }
        return next
    }

    func path() -> Path {
        let next = continuations()
        var visited = [Bool](repeating: false, count: junctionByEnd.count / 2)
        let path = CGMutablePath()
        func appendChain(start: Int) {
            guard !visited[start / 2] else { return }
            path.move(to: point(at: start))
            var end = start
            while !visited[end / 2] {
                visited[end / 2] = true
                let farEnd = end ^ 1
                if next[farEnd] == start {
                    path.closeSubpath()
                    break
                }
                path.addLine(to: point(at: farEnd))
                guard let continuation = next[farEnd] else { break }
                end = continuation
            }
        }
        for end in next.indices where next[end] == nil { appendChain(start: end) }
        // Loops have no free end, so start them at any segment we haven't visited.
        for end in stride(from: 0, to: next.count, by: 2) { appendChain(start: end) }
        return Path(path)
    }
}
