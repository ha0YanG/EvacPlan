import CoreGraphics
import Foundation

extension Mark {
    var symbolPose: BasePose? {
        guard [.stairs, .elevator, .northArrow].contains(tool), let first = points.first else { return nil }
        let bounds = self.bounds
        let box: CGRect
        if points.count == 2 && bounds.width > 0 && bounds.height > 0 {
            box = bounds
        } else if tool == .stairs {
            // Preserve the position of single-point stairs in earlier projects.
            box = CGRect(x: first.x - 12, y: first.y - 17, width: 25, height: 34)
        } else if tool == .northArrow, points.count == 1 {
            box = CGRect(x: first.x - 11, y: first.y - 19, width: 22, height: 38)
        } else { return nil }
        return BasePose(center: CGPoint(x: box.midX, y: box.midY), width: box.width, height: box.height,
                        angle: rotation ?? 0)
    }

    mutating func setSymbolPose(_ pose: BasePose) {
        let box = pose.localRect
        points = [pose.center + box.origin, pose.center + CGPoint(x: box.maxX, y: box.maxY)]
        rotation = pose.angle
    }
}

struct StairPlacement {
    let mark: Mark
    var guides: [[CGPoint]] = []
}

func transformedSymbol(_ pose: BasePose, operation: BaseOperation, start: CGPoint, end: CGPoint, shift: Bool) -> BasePose {
    var result = pose.transformed(operation, start: start, end: end, shift: shift)
    if case .rotate = operation, shift, end.distance(to: pose.center) > 2 {
        result.angle = ((result.angle / 45).rounded() * 45).truncatingRemainder(dividingBy: 360)
    }
    return result
}

private extension CGPoint {
    func scaled(by value: CGFloat) -> CGPoint { CGPoint(x: x * value, y: y * value) }
}

private struct StairWallLine {
    let start: CGPoint
    let end: CGPoint
    let axis: CGPoint
    let normal: CGPoint
    let length: CGFloat

    init?(_ part: WallPart) {
        guard case .line = part.curve else { return nil }
        let start = part.curve.point(part.span.lowerBound)
        let end = part.curve.point(part.span.upperBound)
        let distance = start.distance(to: end)
        guard distance > RoomTopology.epsilon else { return nil }
        self.start = start
        self.end = end
        length = distance
        axis = (end - start).scaled(by: 1 / distance)
        normal = CGPoint(x: -axis.y, y: axis.x)
    }

    func guide(for pose: BasePose) -> [CGPoint] {
        let coordinates = pose.corners.compactMap { corner -> CGFloat? in
            let offset = corner - start
            return abs(offset.dot(normal)) < 0.0001 ? offset.dot(axis) : nil
        }
        guard let minimum = coordinates.min(), let maximum = coordinates.max(),
              maximum >= -0.0001, minimum <= length + 0.0001 else { return [] }
        let near = start.interpolate(to: end, at: (minimum / length).clamped(to: 0...1))
        let far = start.interpolate(to: end, at: (maximum / length).clamped(to: 0...1))
        return near.distance(to: far) > RoomTopology.epsilon ? [near, far] : [near]
    }

    func offset(for pose: BasePose) -> CGFloat {
        let signed = (pose.center - start).dot(normal)
        let side: CGFloat = signed < 0 ? -1 : 1
        let extent = pose.corners.reduce(CGFloat(0)) { max($0, abs(($1 - pose.center).dot(normal))) }
        return side * extent - signed
    }
}

private struct StairAlignment {
    let correction: CGPoint
    let guides: [[CGPoint]]

    func preferred(over current: StairAlignment?) -> Bool {
        guard let current else { return true }
        if guides.count != current.guides.count { return guides.count > current.guides.count }
        let distance = correction.distance(to: .zero)
        let other = current.correction.distance(to: .zero)
        if abs(distance - other) > 0.0001 { return distance < other }
        return guides.flatMap { $0 }.count > current.guides.flatMap { $0 }.count
    }
}

private struct StairWallConstraint {
    let line: StairWallLine
    let offset: CGFloat

    func with(_ other: Self) -> CGPoint? {
        let a = line.normal
        let b = other.line.normal
        let determinant = RoomTopology.cross(a, b)
        if abs(determinant) < 0.000001 {
            let correction = a.scaled(by: offset)
            let separation = abs((line.start - other.line.start).dot(a))
            guard separation > RoomTopology.epsilon, abs(correction.dot(b) - other.offset) < 0.0001 else { return nil }
            return correction
        }
        return CGPoint(x: (offset * b.y - a.y * other.offset) / determinant,
                       y: (a.x * other.offset - offset * b.x) / determinant)
    }
}

private func straightStairAlignment(for pose: BasePose, on lines: [StairWallLine], tolerance: CGFloat,
                                    keeping primary: StairWallLine? = nil,
                                    placementPointer: CGPoint? = nil) -> StairAlignment? {
    let radius = hypot(pose.width, pose.height) / 2
    let placementLimit = max(tolerance, radius)
    let candidates = lines.compactMap { line -> StairWallConstraint? in
        let offset = line.offset(for: pose)
        // A joint correction can move along either wall as well as towards it.
        let reach = radius + tolerance * 1.5
        let along = (pose.center - line.start).dot(line.axis)
        let pointerTargetsWall = placementPointer.map { $0.distance(to: $0.projected(on: line.start, line.end)) <= tolerance } ?? false
        let limit = pointerTargetsWall ? placementLimit : tolerance
        guard abs(offset) <= limit, along >= -reach, along <= line.length + reach else { return nil }
        return StairWallConstraint(line: line, offset: offset)
    }
    var best: StairAlignment?
    func consider(_ correction: CGPoint, _ first: StairWallLine, _ second: StairWallLine? = nil) {
        var adjusted = pose
        adjusted.center = pose.center + correction
        let firstGuide = first.guide(for: adjusted)
        guard !firstGuide.isEmpty else { return }
        let guides: [[CGPoint]]
        if let second {
            let otherGuide = second.guide(for: adjusted)
            guard !otherGuide.isEmpty else { return }
            guides = [firstGuide, otherGuide]
        } else { guides = [firstGuide] }
        if let primary, primary.guide(for: adjusted).isEmpty { return }
        let result = StairAlignment(correction: correction, guides: guides)
        if result.preferred(over: best) { best = result }
    }
    let maximum = placementPointer == nil ? tolerance : placementLimit
    for (index, first) in candidates.enumerated() {
        consider(first.line.normal.scaled(by: first.offset), first.line)
        for second in candidates.dropFirst(index + 1) {
            guard let correction = first.with(second), correction.distance(to: .zero) <= maximum * sqrt(2) else { continue }
            consider(correction, first.line, second.line)
        }
    }
    return best
}

extension Project {
    func stairPlacement(at point: CGPoint, tolerance: CGFloat, options: SnapOptions) -> StairPlacement {
        var item = Mark(tool: .stairs, points: [point])
        var pose = BasePose(center: point, width: 25, height: 34)
        var guides: [[CGPoint]] = []
        if options.segments {
            let walls = wallParts()
            let straight = walls.compactMap(StairWallLine.init)
            let closest = walls.map { $0.nearest(to: point) }.min {
                $0.point.distance(to: point) < $1.point.distance(to: point)
            }
            if let hit = closest, hit.point.distance(to: point) <= tolerance {
                let angle = hit.part.curve.tangent(hit.position)
                let degrees = angle * 180 / .pi
                pose.angle = degrees - (degrees / 90).rounded() * 90
                let normal = CGPoint(x: -sin(angle), y: cos(angle))
                let side: CGFloat = (point - hit.point).dot(normal) < 0 ? -1 : 1
                let extent = pose.corners.reduce(CGFloat(0)) { max($0, abs(($1 - pose.center).dot(normal))) }
                pose.center = hit.point + normal.scaled(by: side * extent)
                if let primary = StairWallLine(hit.part) {
                    if let result = straightStairAlignment(for: pose, on: straight, tolerance: tolerance, keeping: primary, placementPointer: point) {
                        pose.center = pose.center + result.correction
                        guides = result.guides
                    } else {
                        let shared = primary.guide(for: pose)
                        if !shared.isEmpty { guides = [shared] }
                    }
                } else { guides = [[hit.point]] }
            } else if let result = straightStairAlignment(for: pose, on: straight, tolerance: tolerance) {
                pose.center = pose.center + result.correction
                guides = result.guides
            }
        }
        if guides.isEmpty, options.corners {
            let result = snap(point, tolerance: tolerance, options: SnapOptions(segments: false, corners: true))
            pose.center = result.point
            if result.kind != nil { guides = [[result.point]] }
        }
        item.setSymbolPose(pose)
        return StairPlacement(mark: item, guides: guides)
    }

    func alignMovingStairs(_ ids: Set<UUID>, by proposed: CGPoint, tolerance: CGFloat, options: SnapOptions) -> MoveAlignment {
        guard options.segments || options.corners else { return MoveAlignment(delta: proposed) }
        let walls = wallParts().filter { !ids.contains($0.key.owner) }
        let straight = options.segments ? walls.compactMap(StairWallLine.init) : []
        let curved = options.segments ? walls.filter { if case .ellipse = $0.curve { return true }; return false } : []
        let endpoints: [CGPoint] = options.corners ? walls.flatMap {
            [$0.curve.point($0.span.lowerBound), $0.curve.point($0.span.upperBound)]
        } : []
        var best: StairAlignment?
        func consider(_ result: StairAlignment) {
            if result.preferred(over: best) { best = result }
        }
        for item in marks where item.tool == .stairs && ids.contains(item.id) {
            guard var pose = item.symbolPose else { continue }
            pose.center = pose.center + proposed
            if let result = straightStairAlignment(for: pose, on: straight, tolerance: tolerance) { consider(result) }

            // Curved walls can share a contact point with a stair corner.
            for corner in pose.corners {
                for wall in curved {
                    let target = wall.nearest(to: corner).point
                    if corner.distance(to: target) <= tolerance {
                        consider(StairAlignment(correction: target - corner, guides: [[target]]))
                    }
                }
                for target in endpoints where corner.distance(to: target) <= tolerance {
                    consider(StairAlignment(correction: target - corner, guides: [[target]]))
                }
            }
        }
        guard let best else { return MoveAlignment(delta: proposed) }
        return MoveAlignment(delta: proposed + best.correction, guides: best.guides)
    }

    func symbolTransformed(_ id: UUID, to pose: BasePose) -> Project? {
        guard pose.valid, let index = marks.firstIndex(where: { $0.id == id && $0.symbolPose != nil }) else { return nil }
        var result = self
        result.marks[index].setSymbolPose(pose)
        return result
    }
}
