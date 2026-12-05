import CoreGraphics
import Foundation

struct WallKey: Codable, Hashable {
    let owner: UUID
    let edge: Int
}

struct WallAnchor: Codable, Equatable {
    let key: WallKey
    let position: CGFloat
    let length: CGFloat
    var reversed = false
}

struct FixtureStyle: Codable, Equatable {
    let length: CGFloat
    let radians: CGFloat
    let reversed: Bool

    var isValid: Bool { length.isFinite && (1...1_000).contains(length) && radians.isFinite }
}

struct WallCut: Codable, Equatable {
    let edge: Int
    let start: CGFloat
    let end: CGFloat

    var range: ClosedRange<CGFloat> { start...end }

    var isValid: Bool {
        (0..<10_000).contains(edge) && start.isFinite && end.isFinite && start >= 0 && end <= 1 && start < end
    }
}

struct WallSelection: Equatable {
    let key: WallKey
    let position: CGFloat
}

enum Selection: Equatable {
    case mark(UUID)
    case wall(WallSelection)

    var owner: UUID {
        switch self {
        case .mark(let id): id
        case .wall(let wall): wall.key.owner
        }
    }
}

enum WallCurve {
    case line(CGPoint, CGPoint)
    case ellipse(CGRect)

    func point(_ t: CGFloat) -> CGPoint {
        switch self {
        case .line(let start, let end):
            return start.interpolate(to: end, at: t)
        case .ellipse(let box):
            let angle = t * 2 * .pi
            return CGPoint(x: box.midX + cos(angle) * box.width / 2, y: box.midY + sin(angle) * box.height / 2)
        }
    }

    func tangent(_ t: CGFloat) -> CGFloat {
        switch self {
        case .line(let a, let b):
            return atan2(b.y - a.y, b.x - a.x)
        case .ellipse(let box):
            let angle = t * 2 * .pi
            return atan2(cos(angle) * box.height, -sin(angle) * box.width)
        }
    }

    func rate(_ t: CGFloat) -> CGFloat {
        switch self {
        case .line(let a, let b): return a.distance(to: b)
        case .ellipse(let box):
            let angle = t * 2 * .pi
            return .pi * hypot(box.width * sin(angle), box.height * cos(angle))
        }
    }

    func closest(to target: CGPoint, in range: ClosedRange<CGFloat>) -> CGFloat {
        switch self {
        case .line(let a, let b):
            let vector = b - a
            let lengthSquared = vector.dot(vector)
            guard lengthSquared > 0 else { return range.lowerBound }
            return ((target - a).dot(vector) / lengthSquared).clamped(to: range)
        case .ellipse:
            let width = range.upperBound - range.lowerBound
            let samples = max(6, Int(ceil(width * 48)))
            let step = width / CGFloat(samples)
            let initial = (0...samples).min {
                point(range.lowerBound + CGFloat($0) * step).distance(to: target) <
                point(range.lowerBound + CGFloat($1) * step).distance(to: target)
            } ?? 0
            let middle = range.lowerBound + CGFloat(initial) * step
            var low = max(range.lowerBound, middle - step)
            var high = min(range.upperBound, middle + step)
            for _ in 0..<16 {
                let left = low + (high - low) / 3
                let right = high - (high - low) / 3
                if point(left).distance(to: target) <= point(right).distance(to: target) { high = right }
                else { low = left }
            }
            return [range.lowerBound, range.upperBound, (low + high) / 2].min {
                point($0).distance(to: target) < point($1).distance(to: target)
            } ?? middle
        }
    }

    func points(in span: ClosedRange<CGFloat>) -> [CGPoint] {
        let steps: Int
        switch self {
        case .line: steps = 1
        case .ellipse: steps = max(2, Int(ceil(112 * (span.upperBound - span.lowerBound))))
        }
        return (0...steps).map {
            point(span.lowerBound + (span.upperBound - span.lowerBound) * CGFloat($0) / CGFloat(steps))
        }
    }
}

struct WallPart {
    let key: WallKey
    let curve: WallCurve
    let span: ClosedRange<CGFloat>
    let width: CGFloat

    func nearest(to target: CGPoint) -> WallHit {
        let position = curve.closest(to: target, in: span)
        return WallHit(part: self, position: position, point: curve.point(position))
    }

    func fittingPosition(for length: CGFloat, near position: CGFloat) -> CGFloat? {
        let half = length / (2 * max(1, curve.rate(position)))
        let lower = span.lowerBound + half
        let upper = span.upperBound - half
        guard lower <= upper else { return nil }
        let fitted = position.clamped(to: lower...upper)
        let actual = length / (2 * max(1, curve.rate(fitted)))
        guard fitted - actual >= span.lowerBound - 0.000001,
              fitted + actual <= span.upperBound + 0.000001 else { return nil }
        return fitted
    }
}

struct WallHit {
    let part: WallPart
    let position: CGFloat
    let point: CGPoint
}

struct SnapOptions: Equatable {
    var segments = true
    var corners = true
}

enum SnapKind {
    case corner, segment, orthogonal
}

struct SnapResult {
    let point: CGPoint
    var kind: SnapKind?

    var hasTarget: Bool { kind == .corner || kind == .segment }
}

extension CGPoint {
    static func + (a: CGPoint, b: CGPoint) -> CGPoint { CGPoint(x: a.x + b.x, y: a.y + b.y) }
    static func - (a: CGPoint, b: CGPoint) -> CGPoint { CGPoint(x: a.x - b.x, y: a.y - b.y) }
    func dot(_ other: CGPoint) -> CGFloat { x * other.x + y * other.y }

    func rotated(by radians: CGFloat) -> CGPoint {
        CGPoint(x: x * cos(radians) - y * sin(radians), y: x * sin(radians) + y * cos(radians))
    }

    func equalSides(from start: CGPoint) -> CGPoint {
        let dx = x - start.x
        let dy = y - start.y
        let side = max(abs(dx), abs(dy))
        return CGPoint(x: start.x + (dx < 0 ? -side : side), y: start.y + (dy < 0 ? -side : side))
    }
}

extension CGFloat {
    func clamped(to range: ClosedRange<CGFloat>) -> CGFloat {
        Swift.min(range.upperBound, Swift.max(range.lowerBound, self))
    }
}

extension CGRect {
    var vertices: [CGPoint] {
        [CGPoint(x: minX, y: minY), CGPoint(x: maxX, y: minY),
         CGPoint(x: maxX, y: maxY), CGPoint(x: minX, y: maxY)]
    }
}

extension Project {
    func wallCurves(for mark: Mark) -> [WallCurve] {
        if mark.tool == .room {
            return mark.roomContours.flatMap(RoomTopology.edges).map { .line($0.0, $0.1) }
        }
        guard mark.points.count == 2 else { return [] }
        switch mark.tool {
        case .wall, .split:
            return [.line(mark.points[0], mark.points[1])]
        case .rectangle:
            let corners = mark.bounds.vertices
            return corners.indices.map { .line(corners[$0], corners[($0 + 1) % 4]) }
        case .ellipse:
            guard mark.bounds.width > 0, mark.bounds.height > 0 else { return [] }
            return [.ellipse(mark.bounds)]
        default:
            return []
        }
    }

    func curve(for key: WallKey) -> WallCurve? {
        guard let owner = marks.first(where: { $0.id == key.owner }) else { return nil }
        let curves = wallCurves(for: owner)
        return curves.indices.contains(key.edge) ? curves[key.edge] : nil
    }

    func wallParts(ignoringOpeningOf ignored: UUID? = nil, includeOpenings: Bool = true) -> [WallPart] {
        var openings: [WallKey: [WallAnchor]] = [:]
        if includeOpenings {
            for mark in marks where mark.id != ignored {
                if let anchor = mark.anchor { openings[anchor.key, default: []].append(anchor) }
            }
        }
        var parts: [WallPart] = []
        for mark in marks {
            for (edge, curve) in wallCurves(for: mark).enumerated() {
                let key = WallKey(owner: mark.id, edge: edge)
                var gaps = (mark.cuts ?? []).filter { $0.edge == edge }.map(\.range)
                for opening in openings[key] ?? [] {
                    let half = halfSpan(of: opening, on: curve)
                    gaps.append(max(0, opening.position - half)...min(1, opening.position + half))
                }
                var cursor: CGFloat = 0
                let width = mark.wallWidth ?? 2.6
                for gap in gaps.sorted(by: { $0.lowerBound < $1.lowerBound }) {
                    if gap.lowerBound > cursor + 0.00001 {
                        parts.append(WallPart(key: key, curve: curve, span: cursor...gap.lowerBound, width: width))
                    }
                    cursor = max(cursor, gap.upperBound)
                }
                if cursor < 0.99999 { parts.append(WallPart(key: key, curve: curve, span: cursor...1, width: width)) }
            }
        }
        return parts
    }

    func halfSpan(of anchor: WallAnchor, on curve: WallCurve) -> CGFloat {
        min(0.5, anchor.length / (2 * max(1, curve.rate(anchor.position))))
    }

    func attachedPoint(for mark: Mark) -> CGPoint? {
        guard let anchor = mark.anchor, let curve = curve(for: anchor.key) else { return mark.points.first }
        return curve.point(anchor.position)
    }

    func fixtureStyle(for mark: Mark) -> FixtureStyle {
        if let anchor = mark.anchor, let curve = curve(for: anchor.key) {
            return FixtureStyle(length: anchor.length, radians: curve.tangent(anchor.position), reversed: anchor.reversed)
        }
        return mark.fixtureStyle ?? FixtureStyle(length: mark.anchor?.length ?? mark.tool.attachmentLength,
                                                  radians: 0, reversed: false)
    }

    func detachedFixture(_ mark: Mark) -> Mark {
        var fixture = mark
        if let center = attachedPoint(for: mark) { fixture.points = [center] }
        fixture.fixtureStyle = fixtureStyle(for: mark)
        fixture.anchor = nil
        return fixture
    }

    func pickWall(at point: CGPoint, tolerance: CGFloat, ignoringOpeningOf ignored: UUID? = nil,
                  owner: UUID? = nil, from origin: CGPoint? = nil, orthogonal: Bool = false) -> WallHit? {
        let parts = wallParts(ignoringOpeningOf: ignored).filter { owner == nil || $0.key.owner == owner }
        guard orthogonal, let origin else {
            return parts.map { $0.nearest(to: point) }.filter { $0.point.distance(to: point) <= tolerance }
                .min { $0.point.distance(to: point) < $1.point.distance(to: point) }
        }
        let horizontal = abs(point.x - origin.x) >= abs(point.y - origin.y)
        let axis = horizontal ? CGPoint(x: 1,y: 0) : CGPoint(x: 0,y: 1)
        let target = horizontal ? CGPoint(x: point.x, y: origin.y) : CGPoint(x: origin.x, y: point.y)
        return parts.flatMap { part in
            axisHits(part, around: target, origin: origin, axis: axis)
        }.filter { $0.point.distance(to: target) <= tolerance }
            .min { $0.point.distance(to: target) < $1.point.distance(to: target) }
    }

    private func axisHits(_ part: WallPart, around target: CGPoint, origin: CGPoint, axis: CGPoint) -> [WallHit] {
        let positions: [CGFloat]
        switch part.curve {
        case .line:
            let line = part.curve.points(in: part.span)
            positions = intersections(of: line, origin: origin, axis: axis, target: target)
                .map { part.curve.closest(to: $0, in: part.span) }
        case .ellipse(let box):
            let normal = CGPoint(x: -axis.y, y: axis.x)
            let a = normal.x * box.width / 2
            let b = normal.y * box.height / 2
            let radius = hypot(a, b)
            let center = CGPoint(x: box.midX, y: box.midY)
            guard radius > 0 else { return [] }
            let offset = (origin - center).dot(normal) / radius
            guard abs(offset) <= 1.0000001 else { return [] }
            let phase = atan2(b, a)
            let separation = acos(offset.clamped(to: -1...1))
            positions = [phase + separation, phase - separation].flatMap { angle -> [CGFloat] in
                let fraction = angle / (2 * .pi)
                let t = fraction - floor(fraction)
                return t < 0.00000001 ? [0, 1] : [t]
            }.filter { part.span.contains($0) }
        }
        return positions.map { WallHit(part: part, position: $0, point: part.curve.point($0)) }
    }

    func anchor(at point: CGPoint, tolerance: CGFloat, fitting length: CGFloat, ignoring ignored: UUID? = nil) -> WallAnchor? {
        let hits = wallParts(ignoringOpeningOf: ignored).map { $0.nearest(to: point) }
            .filter { $0.point.distance(to: point) <= tolerance }
            .sorted { $0.point.distance(to: point) < $1.point.distance(to: point) }
        for hit in hits {
            let speed = max(1, hit.part.curve.rate(hit.position))
            let half = length / (speed * 2)
            let minimum = hit.part.span.lowerBound + half
            let maximum = hit.part.span.upperBound - half
            guard minimum <= maximum else { continue }
            return WallAnchor(key: hit.part.key, position: hit.position.clamped(to: minimum...maximum), length: length)
        }
        return nil
    }

    func visiblePart(_ wall: WallSelection) -> WallPart? {
        wallParts().first { $0.key == wall.key && $0.span.contains(wall.position) }
    }

    func pick(at point: CGPoint, tolerance: CGFloat) -> Selection? {
        if let position = marks.last(where: { $0.tool == .you && $0.hitSign(point, angle: angle, tolerance: tolerance) }) {
            return .mark(position.id)
        }
        if let sign = marks.last(where: { $0.tool.isTopLayerSign && $0.tool != .you &&
            $0.hitSign(point, angle: angle, tolerance: tolerance) }) {
            return .mark(sign.id)
        }
        for mark in marks.reversed() where mark.tool.needsWall {
            guard let center = attachedPoint(for: mark) else { continue }
            if mark.anchor != nil || mark.fixtureStyle != nil {
                let style = fixtureStyle(for: mark)
                let relative = (point - center).rotated(by: -style.radians)
                if abs(relative.x) <= style.length / 2 + tolerance && abs(relative.y) <= tolerance + 3 {
                    return .mark(mark.id)
                }
            } else if center.distance(to: point) <= max(tolerance, 10) { return .mark(mark.id) }
        }
        if let compass = marks.last(where: { $0.tool == .northArrow && $0.hit(point, tolerance: tolerance) }) {
            return .mark(compass.id)
        }
        if let label = hitLabel(at: point, tolerance: tolerance * 0.36) { return .mark(label.id) }
        if let elevator = marks.last(where: { $0.tool == .elevator && $0.hit(point, tolerance: tolerance) }) {
            return .mark(elevator.id)
        }
        if let stairs = marks.last(where: { $0.tool == .stairs && $0.hit(point, tolerance: tolerance) }) {
            return .mark(stairs.id)
        }
        if let hit = pickWall(at: point, tolerance: tolerance) {
            if marks.contains(where: { $0.id == hit.part.key.owner && $0.tool.isRoom }) {
                return .mark(hit.part.key.owner)
            }
            return .wall(WallSelection(key: hit.part.key, position: hit.position))
        }
        if let line = marks.last(where: { ($0.tool == .route || $0.tool == .leader) && $0.hit(point, tolerance: tolerance) }) {
            return .mark(line.id)
        }
        if let room = marks.last(where: { $0.containsRoom(point) }) { return .mark(room.id) }
        return nil
    }

    func snap(_ raw: CGPoint, tolerance: CGFloat, options: SnapOptions, from origin: CGPoint? = nil,
              orthogonal: Bool = false, equalSides: Bool = false, excluding: Set<UUID> = []) -> SnapResult {
        let parts = wallParts().filter { !excluding.contains($0.key.owner) }
        let paths = marks.filter { !excluding.contains($0.id) && $0.tool == .route }.flatMap(\.routePaths)
        let axis: CGPoint?
        if let origin, orthogonal {
            let delta = raw - origin
            axis = abs(delta.x) >= abs(delta.y) ? CGPoint(x: 1, y: 0) : CGPoint(x: 0, y: 1)
        } else if let origin, equalSides {
            let delta = raw - origin
            axis = CGPoint(x: delta.x < 0 ? -1 : 1, y: delta.y < 0 ? -1 : 1)
        } else {
            axis = nil
        }
        let target: CGPoint
        if equalSides, let origin {
            target = raw.equalSides(from: origin)
        } else if let axis, let origin {
            target = axis.y == 0 ? CGPoint(x: raw.x, y: origin.y) : CGPoint(x: origin.x, y: raw.y)
        } else {
            target = raw
        }

        func respectsAxis(_ value: CGPoint) -> Bool {
            guard let axis, let origin else { return true }
            let displacement = value - origin
            return abs(displacement.x * axis.y - displacement.y * axis.x) < 0.01
        }

        func closest(_ candidates: [CGPoint], within radius: CGFloat) -> CGPoint? {
            candidates.filter { $0.distance(to: target) <= radius && respectsAxis($0) }
                .min { $0.distance(to: target) < $1.distance(to: target) }
        }

        if options.corners {
            let endpoints = parts.flatMap { [$0.curve.point($0.span.lowerBound), $0.curve.point($0.span.upperBound)] }
            if let corner = closest(endpoints + paths.joined(), within: tolerance) {
                return SnapResult(point: corner, kind: .corner)
            }
        }
        if options.segments {
            var candidates: [CGPoint] = []
            for part in parts {
                if let axis, let origin {
                    candidates.append(contentsOf: axisHits(part, around: target, origin: origin, axis: axis).map(\.point))
                } else {
                    candidates.append(part.nearest(to: target).point)
                }
            }
            for path in paths {
                if let axis, let origin {
                    candidates.append(contentsOf: intersections(of: path, origin: origin, axis: axis, target: target))
                } else {
                    candidates.append(contentsOf: zip(path, path.dropFirst()).map {
                        target.projected(on: $0, $1)
                    })
                }
            }
            if let segment = closest(candidates, within: tolerance) {
                return SnapResult(point: segment, kind: .segment)
            }
        }
        return SnapResult(point: target, kind: axis != nil && !equalSides ? .orthogonal : nil)
    }

    private func intersections(of points: [CGPoint], origin: CGPoint, axis: CGPoint, target: CGPoint) -> [CGPoint] {
        zip(points, points.dropFirst()).compactMap { a, b in
            let start = a - origin
            let end = b - origin
            let first = start.x * axis.y - start.y * axis.x
            let last = end.x * axis.y - end.y * axis.x
            if abs(first) < 0.00001, abs(last) < 0.00001 { return target.projected(on: a, b) }
            guard abs(first - last) > 0.00001, first * last <= 0 else { return nil }
            return a.interpolate(to: b, at: first / (first - last))
        }
    }
}

struct BasePose: Codable, Equatable {
    var center: CGPoint
    var width: CGFloat
    var height: CGFloat
    var angle: Double = 0
    var frozen = false

    static func fitted(to image: CGSize, frozen: Bool = false) -> BasePose {
        let ratio = min(573 / max(1, image.width), 350 / max(1, image.height))
        return BasePose(center: CGPoint(x: 326, y: 307), width: image.width * ratio, height: image.height * ratio, frozen: frozen)
    }

    var localRect: CGRect { CGRect(x: -width / 2, y: -height / 2, width: width, height: height) }
    var rotation: CGFloat { angle * .pi / 180 }
    var rotationHandle: CGPoint { toMap(CGPoint(x: 0, y: -height / 2 - 25)) }
    var corners: [CGPoint] { localRect.vertices.map(toMap) }

    var valid: Bool {
        center.x.isFinite && center.y.isFinite && abs(center.x) < 1_000_000 && abs(center.y) < 1_000_000 &&
            width.isFinite && height.isFinite && (0.01...10_000).contains(width) &&
            (0.01...10_000).contains(height) && angle.isFinite
    }

    func toMap(_ local: CGPoint) -> CGPoint { center + local.rotated(by: rotation) }
    func toLocal(_ point: CGPoint) -> CGPoint { (point - center).rotated(by: -rotation) }

    func operation(at point: CGPoint, tolerance: CGFloat) -> BaseOperation? {
        if point.distance(to: rotationHandle) <= tolerance { return .rotate }
        if let index = corners.firstIndex(where: { point.distance(to: $0) <= tolerance }) { return .resize(index) }
        return localRect.contains(toLocal(point)) ? .move : nil
    }

    func transformed(_ operation: BaseOperation, start: CGPoint, end: CGPoint, shift: Bool) -> BasePose {
        var result = self
        switch operation {
        case .move: result.center = center + (end - start)
        case .rotate:
            let a = start - center, b = end - center
            guard b.distance(to: .zero) > 2 else { return self }
            let value = angle + (atan2(b.y, b.x) - atan2(a.y, a.x)) * 180 / .pi
            result.angle = (value.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)
        case .resize(let index):
            let corners = localRect.vertices
            let moving = corners[index]
            let fixed = corners[(index + 2) % 4]
            let local = moving + (end - start).rotated(by: -rotation)
            let delta = local - fixed
            let signX: CGFloat = moving.x < fixed.x ? -1 : 1
            let signY: CGFloat = moving.y < fixed.y ? -1 : 1
            var w = (delta.x * signX).clamped(to: 8...4_000)
            var h = (delta.y * signY).clamped(to: 8...4_000)
            if shift {
                let vector = moving - fixed
                let lower = max(8 / width, 8 / height)
                let upper = min(4_000 / width, 4_000 / height)
                if lower <= upper {
                    let scale = (delta.dot(vector) / vector.dot(vector)).clamped(to: lower...upper)
                    w = width * scale
                    h = height * scale
                }
            }
            result.width = w
            result.height = h
            result.center = toMap(fixed + CGPoint(x: signX * w / 2, y: signY * h / 2))
        }
        return result
    }
}

enum BaseOperation { case move, rotate, resize(Int) }
