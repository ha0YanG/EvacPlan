import CoreGraphics
import Foundation

struct RoomTopology {
    static let epsilon: CGFloat = 0.08

    static func path(_ contours: [[CGPoint]]) -> CGPath {
        let result = CGMutablePath()
        for contour in contours where contour.count > 2 {
            result.addLines(between: contour)
            result.closeSubpath()
        }
        return result
    }

    static func edges(_ polygon: [CGPoint]) -> [(CGPoint, CGPoint)] {
        guard polygon.count >= 2 else { return [] }
        return polygon.indices.map { (polygon[$0], polygon[($0 + 1) % polygon.count]) }
    }

    static func area(_ polygon: [CGPoint]) -> CGFloat {
        edges(polygon).reduce(CGFloat(0)) { $0 + cross($1.0, $1.1) } / 2
    }

    static func cross(_ a: CGPoint, _ b: CGPoint) -> CGFloat { a.x * b.y - a.y * b.x }

    static func overlap(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint, _ d: CGPoint) -> ClosedRange<CGFloat>? {
        let v = b - a
        let length = a.distance(to: b)
        guard length > epsilon,
              abs(cross(v, c - a)) / length <= epsilon,
              abs(cross(v, d - a)) / length <= epsilon else { return nil }
        let denominator = v.dot(v)
        let first = (c - a).dot(v) / denominator
        let last = (d - a).dot(v) / denominator
        let lower = max(0, min(first, last))
        let upper = min(1, max(first, last))
        return (upper - lower) * length > epsilon ? lower...upper : nil
    }

    static func union(_ rooms: [Mark], walls: [WallPart]) -> [[CGPoint]]? {
        guard rooms.count >= 2 else { return nil }
        var available: [UUID: [(CGPoint, CGPoint)]] = [:]
        let ids = Set(rooms.map(\.id))
        for wall in walls where ids.contains(wall.key.owner) {
            if case .line = wall.curve {
                available[wall.key.owner, default: []].append((wall.curve.point(wall.span.lowerBound),
                                                               wall.curve.point(wall.span.upperBound)))
            }
        }
        func sharesWall(_ a: Mark, _ b: Mark) -> Bool {
            let other = available[b.id] ?? []
            return (available[a.id] ?? []).contains { p, q in
                other.contains { r, s in overlap(p, q, r, s) != nil }
            }
        }
        let paths = rooms.map { path($0.roomContours) }
        let bounds = paths.map(\.boundingBoxOfPath)
        func canJoin(_ first: Int, _ second: Int) -> Bool {
            if sharesWall(rooms[first], rooms[second]) { return true }
            let box = bounds[first].intersection(bounds[second])
            guard !box.isEmpty else { return false }
            return !paths[first].intersection(paths[second], using: .evenOdd).isEmpty
        }

        var connected: Set<Int> = [0]
        var queue = [0]
        var offset = 0
        while offset < queue.count {
            let index = queue[offset]
            offset += 1
            for next in rooms.indices where !connected.contains(next) && canJoin(index, next) {
                connected.insert(next)
                queue.append(next)
            }
        }
        guard connected.count == rooms.count else { return nil }
        var merged = paths[0]
        for item in paths.dropFirst() { merged = merged.union(item, using: .evenOdd) }
        let contours = contours(in: merged)
        guard !contours.isEmpty,
              contours.filter({ outline in
                  guard let probe = outline.first else { return false }
                  return !contours.contains { $0 != outline && path([$0]).contains(probe, using: .evenOdd) }
              }).count == 1 else { return nil }
        return contours
    }

    private static func contours(in shape: CGPath) -> [[CGPoint]] {
        var current: [CGPoint] = []
        var output: [[CGPoint]] = []
        func store() {
            current = simplify(current)
            if current.count >= 3, abs(area(current)) > 0.25 { output.append(current) }
            current.removeAll(keepingCapacity: true)
        }
        shape.applyWithBlock { pointer in
            let element = pointer.pointee
            switch element.type {
            case .moveToPoint:
                store()
                current = [element.points[0]]
            case .addLineToPoint:
                current.append(element.points[0])
            case .closeSubpath:
                store()
            default: break
            }
        }
        store()
        return output.sorted { abs(area($0)) > abs(area($1)) }
    }

    static func simplify(_ input: [CGPoint]) -> [CGPoint] {
        var clean = input.reduce(into: [CGPoint]()) { output, point in
            if output.last.map({ $0.distance(to: point) > epsilon }) ?? true { output.append(point) }
        }
        if let first = clean.first, let last = clean.last, first.distance(to: last) <= epsilon {
            clean.removeLast()
        }
        return clean
    }

    static func lineIntersection(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint, _ d: CGPoint) -> CGFloat? {
        let p = b - a
        let q = d - c
        let crossProduct = cross(p, q)
        guard abs(crossProduct) > 0.000001 else { return nil }
        let t = cross(c - a, q) / crossProduct
        let u = cross(c - a, p) / crossProduct
        return u >= -0.00001 && u <= 1.00001 ? t : nil
    }

    static func crosses(_ start: CGPoint, _ end: CGPoint, walls: [WallPart]) -> Bool {
        let length = start.distance(to: end)
        guard length > epsilon else { return true }
        let clearance = min(0.08, 0.16 / length)
        for wall in walls {
            let points = wall.curve.points(in: wall.span)
            for (a, b) in zip(points, points.dropFirst()) {
                if let t = lineIntersection(start, end, a, b), t > clearance, t < 1 - clearance { return true }
                if let range = overlap(start, end, a, b), range.upperBound > clearance,
                   range.lowerBound < 1 - clearance { return true }
            }
        }
        return false
    }

    static func closedOutline(from segments: [(CGPoint, CGPoint)]) -> [CGPoint]? {
        guard segments.count >= 3 else { return nil }
        var vertices: [CGPoint] = []
        var graph: [Int: [Int]] = [:]
        func index(for point: CGPoint) -> Int {
            if let existing = vertices.firstIndex(where: { $0.distance(to: point) <= 0.45 }) { return existing }
            vertices.append(point)
            return vertices.count - 1
        }
        for (first, last) in segments {
            let a = index(for: first)
            let b = index(for: last)
            guard a != b, graph[a]?.contains(b) != true else { return nil }
            graph[a, default: []].append(b)
            graph[b, default: []].append(a)
        }
        guard graph.values.allSatisfy({ $0.count == 2 }) else { return nil }
        var visited: Set<Int> = []
        var outline: [CGPoint] = []
        var previous = -1, current = 0
        while !visited.contains(current) {
            visited.insert(current)
            outline.append(vertices[current])
            guard let next = graph[current]?.first(where: { $0 != previous }) else { return nil }
            previous = current
            current = next
        }
        guard current == 0, outline.count == vertices.count, abs(area(outline)) > 1 else { return nil }
        let lines = edges(outline)
        for i in lines.indices {
            for j in lines.indices where j > i + 1 && !(i == 0 && j == lines.count - 1) {
                let (a, b) = lines[i]
                let (c, d) = lines[j]
                if let t = lineIntersection(a, b, c, d), (0...1).contains(t) { return nil }
                if overlap(a, b, c, d) != nil { return nil }
            }
        }
        return outline
    }

    static func enclosure(in marks: [Mark], first: UUID, second: UUID) -> (outline: [CGPoint], walls: Set<UUID>)? {
        let candidates = marks.filter { [.wall, .split].contains($0.tool) && $0.points.count == 2 && ($0.cuts ?? []).isEmpty }
        guard let start = candidates.firstIndex(where: { $0.id == first }) else { return nil }
        var visited: Set<Int> = [start]
        var queue = [start]
        var cursor = 0
        while cursor < queue.count {
            let current = candidates[queue[cursor]]
            cursor += 1
            for index in candidates.indices where !visited.contains(index) {
                if candidates[index].points.contains(where: { p in current.points.contains { $0.distance(to: p) <= 0.45 } }) {
                    visited.insert(index)
                    queue.append(index)
                }
            }
        }
        let walls = queue.map { candidates[$0] }
        let ids = Set(walls.map(\.id))
        guard ids.contains(second), let outline = closedOutline(from: walls.map({ ($0.points[0], $0.points[1]) })) else {
            return nil
        }
        return (outline, ids)
    }

    static func split(_ room: Mark, from start: CGPoint, to end: CGPoint) -> [[[CGPoint]]]? {
        let contours = room.roomContours
        guard let outer = contours.first else { return nil }
        let lines = edges(outer)
        let acceptable: CGFloat = room.tool == .ellipse ? 0.55 : 0.16
        func projection(_ point: CGPoint) -> (index: Int, point: CGPoint)? {
            let candidates = lines.enumerated().map { index, segment in
                (index: index, point: point.projected(on: segment.0, segment.1))
            }
            guard let nearest = candidates.min(by: { $0.point.distance(to: point) < $1.point.distance(to: point) }),
                  nearest.point.distance(to: point) <= acceptable else { return nil }
            return nearest
        }
        guard let a = projection(start), let b = projection(end), a.index != b.index else { return nil }
        let region = path(contours)
        guard [0.2, 0.5, 0.8].allSatisfy({ region.contains(a.point.interpolate(to: b.point, at: $0), using: .evenOdd) }) else {
            return nil
        }

        func outline(_ first: (Int, CGPoint), _ last: (Int, CGPoint)) -> [CGPoint] {
            var points = [first.1]
            var index = (first.0 + 1) % outer.count
            while index != (last.0 + 1) % outer.count {
                points.append(outer[index])
                index = (index + 1) % outer.count
            }
            points.append(last.1)
            return simplify(points)
        }

        let first = outline((a.index, a.point), (b.index, b.point))
        let second = outline((b.index, b.point), (a.index, a.point))
        guard first.count >= 3, second.count >= 3, abs(area(first)) > 1, abs(area(second)) > 1 else { return nil }
        var firstContours = [first], secondContours = [second]
        let firstPath = path([first])
        let secondPath = path([second])
        for hole in contours.dropFirst() {
            guard let sample = hole.first else { continue }
            if firstPath.contains(sample, using: .evenOdd) { firstContours.append(hole) }
            else if secondPath.contains(sample, using: .evenOdd) { secondContours.append(hole) }
            else { return nil }
        }
        return [firstContours, secondContours]
    }
}

extension Mark {
    var roomContours: [[CGPoint]] {
        switch tool {
        case .rectangle: return [bounds.vertices]
        case .ellipse:
            let curve = WallCurve.ellipse(bounds)
            return [(0..<180).map { curve.point(CGFloat($0) / 180) }]
        case .room: return outlines ?? []
        default: return []
        }
    }

    static func room(_ contours: [[CGPoint]], lineWidth: CGFloat? = nil) -> Mark {
        let corners = contours.flatMap { $0 }
        return Mark(tool: .room, points: corners, wallWidth: lineWidth, outlines: contours)
    }

    func shifted(by delta: CGPoint) -> Mark {
        var moved = self
        moved.points = points.map { $0 + delta }
        moved.outlines = outlines?.map { $0.map { $0 + delta } }
        moved.routeBranches = routeBranches?.map { $0.map { $0 + delta } }
        return moved
    }
}

extension Project {
    mutating func replaceGeometry(_ removed: Set<UUID>, with added: [Mark]) -> Bool {
        var replacements = added
        for old in marks where removed.contains(old.id) {
            let original = wallCurves(for: old)
            for cut in old.cuts ?? [] where original.indices.contains(cut.edge) {
                let edge = original[cut.edge]
                let points = edge.points(in: cut.range)
                for i in replacements.indices {
                    for (index, curve) in wallCurves(for: replacements[i]).enumerated() {
                        guard case .line(let first, let last) = curve else { continue }
                        var cuts = replacements[i].cuts ?? []
                        for (a, b) in zip(points, points.dropFirst()) {
                            guard let shared = RoomTopology.overlap(first, last, a, b) else { continue }
                            cuts.append(WallCut(edge: index, start: shared.lowerBound, end: shared.upperBound))
                        }
                        replacements[i].cuts = cuts.isEmpty ? nil : cuts
                    }
                }
            }
        }

        var missingRetainedFixture = false
        let survivors = marks.compactMap { mark -> Mark? in
            if removed.contains(mark.id) { return nil }
            guard let anchor = mark.anchor, removed.contains(anchor.key.owner) else { return mark }
            guard let original = curve(for: anchor.key) else { return nil }
            let center = original.point(anchor.position)
            let previousTangent = original.tangent(anchor.position)
            var onRetainedWall = false
            for replacement in replacements {
                for (index, edge) in wallCurves(for: replacement).enumerated() {
                    let position = edge.closest(to: center, in: 0...1)
                    guard edge.point(position).distance(to: center) < 0.24 else { continue }
                    onRetainedWall = true
                    let rate = max(1, edge.rate(position))
                    let half = anchor.length / (rate * 2)
                    guard position - half >= -0.00001, position + half <= 1.00001 else { continue }
                    let flipped = cos(edge.tangent(position) - previousTangent) < 0
                    var result = mark
                    result.points = [edge.point(position)]
                    result.anchor = WallAnchor(key: WallKey(owner: replacement.id, edge: index), position: position,
                                               length: anchor.length, reversed: anchor.reversed != flipped)
                    return result
                }
            }
            if onRetainedWall { missingRetainedFixture = true }
            // Openings on intentionally removed interior walls have no remaining host.
            return nil
        }
        guard !missingRetainedFixture else { return false }
        marks = survivors + replacements
        return true
    }
}
