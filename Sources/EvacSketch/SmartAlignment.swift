import CoreGraphics
import Foundation

struct SmartAlignment {
    enum Axis: CaseIterable {
        case x, y

        func span(of rect: CGRect) -> ClosedRange<CGFloat> {
            switch self {
            case .x: rect.minX...rect.maxX
            case .y: rect.minY...rect.maxY
            }
        }

        func crossSpan(of rect: CGRect) -> ClosedRange<CGFloat> {
            switch self {
            case .x: Axis.y.span(of: rect)
            case .y: Axis.x.span(of: rect)
            }
        }
    }

    enum Edge: CaseIterable {
        case leading, center, trailing

        func value(in span: ClosedRange<CGFloat>) -> CGFloat {
            switch self {
            case .leading: span.lowerBound
            case .center: (span.lowerBound + span.upperBound) / 2
            case .trailing: span.upperBound
            }
        }
    }

    struct Match {
        let axis: Axis
        let edge: Edge
        let coordinate: CGFloat
        let correction: CGFloat
        let neighbor: CGRect
    }

    struct Guide {
        let axis: Axis
        let start: CGPoint
        let end: CGPoint
        let width: CGFloat
    }

    let targets: [CGRect]
    let unitsPerPoint: CGFloat
    private var threshold: CGFloat { 5 * unitsPerPoint }

    func matches(for moving: CGRect, resizing: Bool = false,
                 allows: (Axis, Edge) -> Bool = { _, _ in true }) -> [Match] {
        guard !moving.isEmpty else { return [] }
        let edges: [Edge] = resizing ? [.leading, .trailing] : Edge.allCases
        return Axis.allCases.compactMap { axis in
            let cross = axis.crossSpan(of: moving)
            let span = axis.span(of: moving)
            var best: Match?
            var bestDistance = threshold.nextUp
            var bestGap = CGFloat.infinity
            for target in targets {
                let other = axis.crossSpan(of: target)
                let gap = max(0, other.lowerBound - cross.upperBound, cross.lowerBound - other.upperBound)
                guard gap <= 96 * unitsPerPoint else { continue }
                let targetSpan = axis.span(of: target)
                guard targetSpan.upperBound >= span.lowerBound - threshold,
                      targetSpan.lowerBound <= span.upperBound + threshold else { continue }
                for edge in edges where allows(axis, edge) {
                    let position = edge.value(in: span)
                    for targetEdge in edges where (targetEdge == .center) == (edge == .center) {
                        let coordinate = targetEdge.value(in: targetSpan)
                        let correction = coordinate - position
                        let distance = abs(correction)
                        if distance < bestDistance || (distance == bestDistance && gap < bestGap) {
                            best = Match(axis: axis, edge: edge, coordinate: coordinate,
                                         correction: correction, neighbor: target)
                            bestDistance = distance
                            bestGap = gap
                        }
                    }
                }
            }
            return best
        }
    }

    func offset(for matches: [Match]) -> CGPoint {
        CGPoint(x: matches.first { $0.axis == .x }?.correction ?? 0,
                y: matches.first { $0.axis == .y }?.correction ?? 0)
    }

    func guides(for matches: [Match], actual: CGRect) -> [Guide] {
        guard !actual.isEmpty else { return [] }
        return matches.compactMap { match in
            let axis = match.axis
            guard abs(match.edge.value(in: axis.span(of: actual)) - match.coordinate) <= unitsPerPoint * 0.15 else {
                return nil
            }
            let first = axis.crossSpan(of: actual)
            let second = axis.crossSpan(of: match.neighbor)
            let start = min(first.lowerBound, second.lowerBound) - 8 * unitsPerPoint
            let end = max(first.upperBound, second.upperBound) + 8 * unitsPerPoint
            return Guide(axis: axis,
                         start: axis == .x ? CGPoint(x: match.coordinate, y: start) : CGPoint(x: start, y: match.coordinate),
                         end: axis == .x ? CGPoint(x: match.coordinate, y: end) : CGPoint(x: end, y: match.coordinate),
                         width: unitsPerPoint)
        }
    }

    func snap<Value>(at cursor: CGPoint, initial: (Value, CGRect), resizing: Bool,
                     sample: (CGPoint) -> (Value, CGRect)?) -> (Value, [Guide]) {
        let bounds = initial.1
        guard !matches(for: bounds, resizing: resizing).isEmpty else { return (initial.0, []) }
        // Probe the actual constrained geometry in paper coordinates. This also
        // works for proportional handles and fixtures that slide along an angled wall.
        let unit = unitsPerPoint
        let probeX = sample(cursor + CGPoint(x: unit, y: 0))?.1 ?? bounds
        let probeY = sample(cursor + CGPoint(x: 0, y: unit))?.1 ?? bounds
        func gradient(_ axis: Axis, _ edge: Edge) -> CGPoint {
            let start = edge.value(in: axis.span(of: bounds))
            return CGPoint(x: (edge.value(in: axis.span(of: probeX)) - start) / unit,
                           y: (edge.value(in: axis.span(of: probeY)) - start) / unit)
        }
        let candidates = matches(for: bounds, resizing: resizing) { axis, edge in
            gradient(axis, edge).distance(to: .zero) > 0.03
        }
        func attempt(_ delta: CGPoint, requiring count: Int) -> (Value, [Guide])? {
            guard delta.distance(to: .zero) <= threshold * 1.6,
                  let (value, frame) = sample(cursor + delta) else { return nil }
            let guides = guides(for: candidates, actual: frame)
            return guides.count >= count ? (value, guides) : nil
        }
        if candidates.count == 2 {
            let first = candidates[0], second = candidates[1]
            let a = gradient(first.axis, first.edge), b = gradient(second.axis, second.edge)
            let determinant = a.x * b.y - a.y * b.x
            if abs(determinant) > 0.01 {
                let delta = CGPoint(x: (first.correction * b.y - a.y * second.correction) / determinant,
                                    y: (a.x * second.correction - first.correction * b.x) / determinant)
                if let result = attempt(delta, requiring: 2) { return result }
            }
        }
        for match in candidates.sorted(by: { abs($0.correction) < abs($1.correction) }) {
            let slope = gradient(match.axis, match.edge)
            let scale = match.correction / slope.dot(slope)
            if let result = attempt(CGPoint(x: slope.x * scale, y: slope.y * scale), requiring: 1) {
                return result
            }
        }
        return (initial.0, [])
    }
}
