import CoreGraphics
import Foundation

struct MoveAlignment {
    let delta: CGPoint
    var guides: [[CGPoint]] = []
}

struct MoveProposal {
    let project: Project
    let guides: [[CGPoint]]
}

private struct StraightWall {
    let owner: UUID
    let first: CGPoint
    let last: CGPoint
    let axis: CGPoint
    let inward: CGPoint?

    init?(_ part: WallPart, room: CGPath?) {
        guard case .line = part.curve else { return nil }
        let a = part.curve.point(part.span.lowerBound)
        let b = part.curve.point(part.span.upperBound)
        let length = a.distance(to: b)
        guard length > RoomTopology.epsilon else { return nil }
        owner = part.key.owner
        first = a
        last = b
        axis = (b - a) * (1 / length)
        if let room {
            let normal = CGPoint(x: -axis.y, y: axis.x)
            let mid = a.interpolate(to: b, at: 0.5)
            let distance = min(0.25, length / 10)
            let plus = room.contains(mid + normal * distance, using: .evenOdd)
            let minus = room.contains(mid - normal * distance, using: .evenOdd)
            inward = plus == minus ? nil : (plus ? normal : normal * -1)
        } else { inward = nil }
    }

    var endpoints: [CGPoint] { [first, last] }

    func sharedSpan(with moving: StraightWall, after delta: CGPoint) -> [CGPoint]? {
        guard let portion = RoomTopology.overlap(first, last, moving.first + delta, moving.last + delta) else { return nil }
        return [first.interpolate(to: last, at: portion.lowerBound), first.interpolate(to: last, at: portion.upperBound)]
    }
}

private extension CGPoint {
    static func * (p: CGPoint, k: CGFloat) -> CGPoint { CGPoint(x: p.x * k, y: p.y * k) }
}

extension Project {
    /// Translating geometry is independent of where on that geometry the pointer was pressed.
    func alignMovingWalls(_ ids: Set<UUID>, by proposed: CGPoint, tolerance: CGFloat, options: SnapOptions) -> MoveAlignment {
        let free = MoveAlignment(delta: proposed)
        guard options.segments || options.corners else { return free }
        var roomPaths: [UUID: CGPath] = [:]
        for room in marks where room.tool.isRoom && room.tool != .ellipse {
            roomPaths[room.id] = RoomTopology.path(room.roomContours)
        }
        func canAlign(_ source: StraightWall, to target: StraightWall, after delta: CGPoint) -> Bool {
            guard let incoming = source.inward, let existing = target.inward,
                  incoming.dot(existing) > -0.9 else { return true }
            // A shared boundary can also have both interiors on the same side when one room is nested.
            guard let inner = roomPaths[source.owner], let outer = roomPaths[target.owner] else { return false }
            let outerBounds = outer.boundingBoxOfPath.insetBy(dx: -0.000001, dy: -0.000001)
            guard outerBounds.contains(inner.boundingBoxOfPath.offsetBy(dx: delta.x, dy: delta.y)) else { return false }
            var transform = CGAffineTransform(translationX: delta.x, y: delta.y)
            guard let moved = inner.copy(using: &transform) else { return false }
            return moved.subtracting(outer, using: .evenOdd).isEmpty
        }
        // Treat door/window symbols as insertions. Explicit cuts still interrupt the wall.
        let walls = wallParts(includeOpenings: false).compactMap { StraightWall($0, room: roomPaths[$0.key.owner]) }
        let moving = walls.filter { ids.contains($0.owner) }
        guard !moving.isEmpty else { return free }
        let stationary = walls.filter { !ids.contains($0.owner) }

        if options.segments {
            var match: (guide: [CGPoint], delta: CGPoint, distance: CGFloat, moving: StraightWall, fixed: StraightWall)?
            for source in moving {
                for target in stationary {
                    guard abs(RoomTopology.cross(source.axis, target.axis)) < 0.000001 else { continue }
                    let normal = CGPoint(x: -target.axis.y, y: target.axis.x)
                    let correction = (target.first - source.first - proposed).dot(normal)
                    let distance = abs(correction)
                    guard distance <= tolerance, distance <= (match?.distance ?? tolerance) + 0.00001 else { continue }
                    var adjusted = proposed + normal * correction
                    if target.first.x == target.last.x, source.first.x == source.last.x {
                        adjusted.x = target.first.x - source.first.x
                    } else if target.first.y == target.last.y, source.first.y == source.last.y {
                        adjusted.y = target.first.y - source.first.y
                    }
                    guard let span = target.sharedSpan(with: source, after: adjusted),
                          canAlign(source, to: target, after: adjusted) else { continue }
                    if let previous = match, abs(previous.distance - distance) < 0.00001,
                       span[0].distance(to: span[1]) <= previous.guide[0].distance(to: previous.guide[1]) { continue }
                    match = (span, adjusted, distance, source, target)
                }
            }
            if let match {
                if options.corners {
                    var along: (distance: CGFloat, result: MoveAlignment)?
                    for from in match.moving.endpoints {
                        for to in match.fixed.endpoints {
                            let correction = (to - from - match.delta).dot(match.fixed.axis)
                            let corrected = match.delta + match.fixed.axis * correction
                            let distance = corrected.distance(to: proposed)
                            guard distance <= tolerance, distance < (along?.distance ?? .infinity),
                                  let span = match.fixed.sharedSpan(with: match.moving, after: corrected),
                                  canAlign(match.moving, to: match.fixed, after: corrected) else { continue }
                            along = (distance, MoveAlignment(delta: corrected, guides: [span]))
                        }
                    }
                    if let along { return along.result }
                }
                return MoveAlignment(delta: match.delta, guides: [match.guide])
            }
        }

        if options.corners {
            var closest: (distance: CGFloat, result: MoveAlignment)?
            let targets = stationary.flatMap(\.endpoints)
            for source in moving.flatMap(\.endpoints) {
                for target in targets {
                    let distance = (source + proposed).distance(to: target)
                    guard distance <= tolerance, distance < (closest?.distance ?? .infinity) else { continue }
                    closest = (distance, MoveAlignment(delta: target - source, guides: [[target]]))
                }
            }
            if let closest { return closest.result }
        }
        return free
    }

    func roomResized(_ id: UUID, to next: CGRect) -> Project? {
        guard let index = marks.firstIndex(where: { $0.id == id && $0.tool.isRoom }) else { return nil }
        let original = marks[index].bounds
        guard original.width > 0, original.height > 0, next.width > 0, next.height > 0,
              [next.minX, next.minY, next.maxX, next.maxY].allSatisfy({ $0.isFinite && abs($0) < 1_000_000 }) else { return nil }
        func scale(_ p: CGPoint) -> CGPoint {
            CGPoint(x: next.minX + (p.x - original.minX) / original.width * next.width,
                    y: next.minY + (p.y - original.minY) / original.height * next.height)
        }
        var changed = self
        changed.marks[index].points = marks[index].points.map(scale)
        changed.marks[index].outlines = marks[index].outlines?.map { $0.map(scale) }

        // Anchors keep their relative position on the same wall, while the actual door/window widths remain fixed.
        let attached = marks.compactMap(\.anchor).filter { $0.key.owner == id }
        if attached.isEmpty { return changed }
        let parts = changed.wallParts(includeOpenings: false).filter { $0.key.owner == id }
        let walls = Dictionary(grouping: attached, by: \.key)
        for (key, anchors) in walls {
            guard let curve = changed.curve(for: key) else { return nil }
            // Allow existing contacts at the endpoint, but do not create invalid or overlapping openings.
            var reserved: [ClosedRange<CGFloat>] = []
            for anchor in anchors.sorted(by: { $0.position < $1.position }) {
                let rate = curve.rate(anchor.position)
                guard rate > 0 else { return nil }
                let half = anchor.length / (rate * 2)
                let start = anchor.position - half
                let end = anchor.position + half
                let slack = max(0.000001, RoomTopology.epsilon / rate)
                guard parts.contains(where: { $0.key == key && start >= $0.span.lowerBound - slack && end <= $0.span.upperBound + slack }),
                      reserved.last.map({ start + slack >= $0.upperBound }) ?? true else { return nil }
                reserved.append(start...end)
            }
        }
        return changed
    }

}

enum RoomResizeHandle: CaseIterable {
    case topLeft, top, topRight, right, bottomRight, bottom, bottomLeft, left

    private var direction: CGPoint {
        switch self {
        case .topLeft: CGPoint(x: -1, y: -1)
        case .top: CGPoint(x: 0, y: -1)
        case .topRight: CGPoint(x: 1, y: -1)
        case .right: CGPoint(x: 1, y: 0)
        case .bottomRight: CGPoint(x: 1, y: 1)
        case .bottom: CGPoint(x: 0, y: 1)
        case .bottomLeft: CGPoint(x: -1, y: 1)
        case .left: CGPoint(x: -1, y: 0)
        }
    }

    func point(in box: CGRect) -> CGPoint {
        let side = direction
        return CGPoint(x: box.midX + side.x * box.width / 2, y: box.midY + side.y * box.height / 2)
    }

    static func hit(_ point: CGPoint, box: CGRect, tolerance: CGFloat) -> Self? {
        if let nearest = allCases.min(by: { $0.point(in: box).distance(to: point) < $1.point(in: box).distance(to: point) }),
           nearest.point(in: box).distance(to: point) <= tolerance { return nearest }
        guard box.insetBy(dx: -tolerance, dy: -tolerance).contains(point) else { return nil }
        let edges: [(Self, CGFloat)] = [(.top, abs(point.y - box.minY)), (.right, abs(point.x - box.maxX)),
                                       (.bottom, abs(point.y - box.maxY)), (.left, abs(point.x - box.minX))]
        return edges.filter { $0.1 <= tolerance }.min(by: { $0.1 < $1.1 })?.0
    }

    func bounds(from original: CGRect, to pointer: CGPoint, proportional: Bool) -> CGRect {
        let side = direction
        let fixed = CGPoint(x: original.midX - side.x * original.width / 2,
                            y: original.midY - side.y * original.height / 2)
        let minimum: CGFloat = 2
        let maximum: CGFloat = 20_000
        var width = side.x == 0 ? original.width : ((pointer.x - fixed.x) * side.x).clamped(to: minimum...maximum)
        var height = side.y == 0 ? original.height : ((pointer.y - fixed.y) * side.y).clamped(to: minimum...maximum)
        if proportional, side.x != 0, side.y != 0 {
            let diagonal = point(in: original) - fixed
            let lower = max(minimum / original.width, minimum / original.height)
            let upper = min(maximum / original.width, maximum / original.height)
            if lower <= upper {
                let scale = ((pointer - fixed).dot(diagonal) / diagonal.dot(diagonal)).clamped(to: lower...upper)
                width = original.width * scale
                height = original.height * scale
            }
        }
        let x = side.x == 0 ? original.minX : side.x < 0 ? fixed.x - width : fixed.x
        let y = side.y == 0 ? original.minY : side.y < 0 ? fixed.y - height : fixed.y
        return CGRect(x: x, y: y, width: width, height: height)
    }
}
