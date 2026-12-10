import CoreGraphics
import Foundation

enum RiskLevel: String, CaseIterable, Codable, Identifiable {
    case major, high, general, low, notApplicable
    var id: Self { self }

    var title: String {
        switch self {
        case .major: "重大风险"
        case .high: "较大风险"
        case .general: "一般风险"
        case .low: "低风险"
        case .notApplicable: "不适用区域"
        }
    }
}

struct WallRiskFill: Codable, Equatable {
    var walls: [WallKey]
    var probe: CGPoint
    var level: RiskLevel

    var isValid: Bool {
        (1...10_000).contains(walls.count) && Set(walls).count == walls.count &&
            walls.allSatisfy { (0..<10_000).contains($0.edge) } && probe.isValidPlanPoint
    }
}

struct RiskRegion {
    let path: CGPath
    let area: CGFloat
    let level: RiskLevel
}

struct RiskFace {
    let outline: [CGPoint]
    var holes: [[CGPoint]] = []
    let walls: [WallKey]

    var path: CGPath { RoomTopology.path([outline] + holes) }
    var outerArea: CGFloat { abs(RoomTopology.area(outline)) }
    var area: CGFloat { outerArea - holes.reduce(0) { $0 + abs(RoomTopology.area($1)) } }

    func contains(_ point: CGPoint) -> Bool { path.contains(point, using: .evenOdd) }

    var probe: CGPoint {
        let shape = path
        for (start, end) in RoomTopology.edges(outline) {
            let middle = start.interpolate(to: end, at: 0.5)
            let vector = end - start
            let length = vector.distance(to: .zero)
            guard length > 0 else { continue }
            for offset: CGFloat in [0.2, 0.05, 0.005] {
                let point = middle + CGPoint(x: -vector.y * offset / length, y: vector.x * offset / length)
                if shape.contains(point, using: .evenOdd) { return point }
            }
        }
        return outline[0]
    }

    func matches(_ mark: Mark) -> Bool {
        let bounds = path.boundingBoxOfPath
        let other = mark.bounds
        let expectedArea = mark.riskArea
        return abs(bounds.minX - other.minX) < 0.3 && abs(bounds.minY - other.minY) < 0.3 &&
            abs(bounds.maxX - other.maxX) < 0.3 && abs(bounds.maxY - other.maxY) < 0.3 &&
            abs(area - expectedArea) <= max(1, expectedArea * 0.004)
    }
}

extension Mark {
    var canHoldRisk: Bool { tool.isRoom || tool == .equipment || tool == .route }

    var riskPath: CGPath {
        if tool == .ellipse { return CGPath(ellipseIn: bounds, transform: nil) }
        if tool == .equipment { return CGPath(rect: bounds, transform: nil) }
        return RoomTopology.path(roomContours)
    }

    var riskArea: CGFloat {
        switch tool {
        case .ellipse: return .pi * bounds.width * bounds.height / 4
        case .equipment: return bounds.width * bounds.height
        default:
            let areas = roomContours.map { abs(RoomTopology.area($0)) }
            return (areas.first ?? 0) - areas.dropFirst().reduce(0, +)
        }
    }
}

extension Project {
    var riskWallGeometry: [Mark] { marks.filter { $0.tool.isRoom || $0.tool == .wall || $0.tool == .split } }

    func riskFaces() -> [RiskFace] {
        RiskTopology.faces(wallParts(includeOpenings: false))
    }

    func riskRegions() -> [RiskRegion] {
        var regions = marks.compactMap { mark -> RiskRegion? in
            guard mark.tool != .route, let level = mark.riskLevel, mark.canHoldRisk, mark.riskArea > 1 else { return nil }
            return RiskRegion(path: mark.riskPath, area: mark.riskArea, level: level)
        }
        if let fills = wallRiskFills, !fills.isEmpty {
            let faces = riskFaces()
            for fill in fills {
                guard let face = faces.matching(fill) else { continue }
                regions.append(RiskRegion(path: face.path, area: face.area, level: fill.level))
            }
        }
        return regions.sorted { $0.area > $1.area }
    }

    mutating func validateRiskFills(previous: Project? = nil) {
        let cutRooms = marks.indices.filter { marks[$0].riskLevel != nil && (marks[$0].cuts?.isEmpty == false) }
        guard !cutRooms.isEmpty || wallRiskFills?.isEmpty == false else { return }
        let faces = riskFaces()
        for index in cutRooms {
            if !faces.contains(where: { $0.matches(marks[index]) }) { marks[index].riskLevel = nil }
        }
        let fills = wallRiskFills ?? []
        var oldFaces: [RiskFace]?
        var retained: [WallRiskFill] = []
        for fill in fills {
            if let face = faces.matching(fill) {
                var updated = fill
                if !face.contains(fill.probe) { updated.probe = face.probe }
                retained.append(updated)
            } else if let previous, previous.wallRiskFills?.contains(fill) == true {
                if oldFaces == nil { oldFaces = previous.riskFaces() }
                guard let old = oldFaces?.matching(fill) else { continue }
                for face in faces.covering(old) {
                    retained.append(WallRiskFill(walls: face.walls, probe: face.probe, level: fill.level))
                }
            }
        }
        wallRiskFills = retained.isEmpty ? nil : retained
    }

    mutating func setRisk(_ level: RiskLevel?, on face: RiskFace, at point: CGPoint) {
        var fills = wallRiskFills ?? []
        fills.removeAll { $0.walls == face.walls && face.contains($0.probe) }
        if let level { fills.append(WallRiskFill(walls: face.walls, probe: point, level: level)) }
        wallRiskFills = fills.isEmpty ? nil : fills
    }

    func riskLevel(forWalls ids: Set<UUID>, outline: [CGPoint]) -> RiskLevel? {
        guard let fills = wallRiskFills, !fills.isEmpty else { return nil }
        let room = Mark.room([outline])
        guard let face = riskFaces().first(where: { Set($0.walls.map(\.owner)) == ids && $0.matches(room) }) else { return nil }
        return fills.first { $0.walls == face.walls && face.contains($0.probe) }?.level
    }
}

private extension Array where Element == RiskFace {
    func matching(_ fill: WallRiskFill) -> RiskFace? {
        let candidates = filter { $0.walls == fill.walls }
        return candidates.first(where: { $0.contains(fill.probe) }) ?? (candidates.count == 1 ? candidates[0] : nil)
    }

    func covering(_ previous: RiskFace) -> [RiskFace] {
        let shape = previous.path
        let edges = ([previous.outline] + previous.holes).flatMap(RoomTopology.edges)
        let bounds = shape.boundingBoxOfPath.insetBy(dx: -RiskTopology.tolerance, dy: -RiskTopology.tolerance)
        let candidates = filter { face in
            face.area <= previous.area + 1 && bounds.contains(face.path.boundingBoxOfPath) &&
                shape.contains(face.probe, using: .evenOdd) && face.outline.allSatisfy { point in
                    shape.contains(point, using: .evenOdd) || edges.contains { a, b in
                        point.distance(to: point.projected(on: a, b)) <= RiskTopology.tolerance
                    }
                }
        }
        let total = candidates.reduce(0) { $0 + $1.area }
        return abs(total - previous.area) <= Swift.max(0.2, previous.area * 0.00001) ? candidates : []
    }
}

private enum RiskTopology {
    static let tolerance: CGFloat = 0.14

    struct Segment {
        let start: CGPoint
        let end: CGPoint
        let wall: WallKey
        let bounds: CGRect
        var breaks: [CGFloat] = [0, 1]

        init(_ start: CGPoint, _ end: CGPoint, _ wall: WallKey) {
            self.start = start
            self.end = end
            self.wall = wall
            bounds = CGRect(x: min(start.x, end.x), y: min(start.y, end.y),
                            width: abs(start.x - end.x), height: abs(start.y - end.y))
        }

        func parameter(at point: CGPoint) -> CGFloat {
            let vector = end - start
            return ((point - start).dot(vector) / vector.dot(vector)).clamped(to: 0...1)
        }
    }

    struct Cell: Hashable {
        let x: Int
        let y: Int
    }

    struct Edge: Hashable {
        let a: Int
        let b: Int
        var reverse: Edge { Edge(a: b, b: a) }
        var ordered: Edge { a < b ? self : reverse }
    }

    static func faces(_ parts: [WallPart]) -> [RiskFace] {
        var segments = parts.flatMap { part in
            let points = part.curve.points(in: part.span)
            return zip(points, points.dropFirst()).compactMap { a, b in
                a.distance(to: b) > 0.0001 ? Segment(a, b, part.key) : nil
            }
        }.sorted { $0.bounds.minX < $1.bounds.minX }
        for index in segments.indices {
            let first = segments[index]
            for other in segments.indices.dropFirst(index + 1) {
                let second = segments[other]
                if second.bounds.minX > first.bounds.maxX + tolerance { break }
                guard first.bounds.maxY + tolerance >= second.bounds.minY,
                      second.bounds.maxY + tolerance >= first.bounds.minY else { continue }
                let a = first.end - first.start
                let b = second.end - second.start
                let determinant = RoomTopology.cross(a, b)
                if abs(determinant) > 0.0000001 {
                    let offset = second.start - first.start
                    let t = RoomTopology.cross(offset, b) / determinant
                    let u = RoomTopology.cross(offset, a) / determinant
                    if (0...1).contains(t), (0...1).contains(u) {
                        segments[index].breaks.append(t)
                        segments[other].breaks.append(u)
                    }
                }
                for point in [second.start, second.end] where point.distance(to: point.projected(on: first.start, first.end)) <= tolerance {
                    segments[index].breaks.append(first.parameter(at: point))
                }
                for point in [first.start, first.end] where point.distance(to: point.projected(on: second.start, second.end)) <= tolerance {
                    segments[other].breaks.append(second.parameter(at: point))
                }
            }
        }

        var nodes: [CGPoint] = []
        var grid: [Cell: [Int]] = [:]
        func node(_ point: CGPoint) -> Int {
            let key = Cell(x: Int(floor(point.x / tolerance)), y: Int(floor(point.y / tolerance)))
            for y in (key.y - 1)...(key.y + 1) {
                for x in (key.x - 1)...(key.x + 1) {
                    if let match = grid[Cell(x: x, y: y)]?.first(where: { nodes[$0].distance(to: point) <= tolerance }) {
                        return match
                    }
                }
            }
            nodes.append(point)
            grid[key, default: []].append(nodes.count - 1)
            return nodes.count - 1
        }

        var edgeWalls: [Edge: WallKey] = [:]
        var neighbors: [Int: [Int]] = [:]
        for segment in segments {
            let parameters = segment.breaks.sorted()
            let vertices = parameters.map { node(segment.start.interpolate(to: segment.end, at: $0)) }
            for (a, b) in zip(vertices, vertices.dropFirst()) where a != b {
                let edge = Edge(a: a, b: b).ordered
                if let previous = edgeWalls[edge] {
                    if wallPrecedes(segment.wall, previous) { edgeWalls[edge] = segment.wall }
                } else {
                    edgeWalls[edge] = segment.wall
                    neighbors[a, default: []].append(b)
                    neighbors[b, default: []].append(a)
                }
            }
        }
        for (vertex, connections) in neighbors {
            let center = nodes[vertex]
            neighbors[vertex] = connections.sorted {
                let lhs = nodes[$0] - center, rhs = nodes[$1] - center
                return atan2(lhs.y, lhs.x) < atan2(rhs.y, rhs.x)
            }
        }

        var visited: Set<Edge> = []
        var bounded: [RiskFace] = []
        for edge in edgeWalls.keys.sorted(by: { ($0.a, $0.b) < ($1.a, $1.b) }) {
            for start in [edge, edge.reverse] where !visited.contains(start) {
                var cycle: [Edge] = []
                var current = start
                while visited.insert(current).inserted {
                    cycle.append(current)
                    guard let options = neighbors[current.b], let reverseIndex = options.firstIndex(of: current.a) else { break }
                    let next = options[(reverseIndex + options.count - 1) % options.count]
                    current = Edge(a: current.b, b: next)
                }
                guard current == start else { continue }
                let traversed = Set(cycle)
                let boundary = cycle.filter { !traversed.contains($0.reverse) }
                let outline = boundary.map { nodes[$0.a] }
                guard outline.count >= 3, RoomTopology.area(outline) > 1 else { continue }
                let walls = Set(boundary.compactMap { edgeWalls[$0.ordered] }).sorted(by: wallPrecedes)
                bounded.append(RiskFace(outline: outline, walls: walls))
            }
        }

        // Disconnected loops contained by larger cycles form interior holes.
        let paths = bounded.map { RoomTopology.path([$0.outline]) }
        let boxes = paths.map(\.boundingBoxOfPath)
        let areas = bounded.map(\.outerArea)
        for child in bounded.indices {
            let parent = bounded.indices.filter { candidate in
                candidate != child && areas[candidate] > areas[child] &&
                    boxes[candidate].contains(boxes[child]) &&
                    bounded[child].outline.allSatisfy { paths[candidate].contains($0) }
            }.min { areas[$0] < areas[$1] }
            if let parent { bounded[parent].holes.append(bounded[child].outline) }
        }
        return bounded
    }

    private static func wallPrecedes(_ lhs: WallKey, _ rhs: WallKey) -> Bool {
        lhs.owner == rhs.owner ? lhs.edge < rhs.edge : lhs.owner.uuidString < rhs.owner.uuidString
    }
}
