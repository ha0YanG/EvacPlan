import CoreGraphics
import Foundation

extension Mark {
    static let routePointLimit = 10_000
    static let mediumRouteWidth: CGFloat = 26

    var effectiveRouteMultiplier: CGFloat {
        customRouteMultiplier.map { CGFloat($0) } ?? (routeWeight ?? .medium).multiplier
    }

    var routeWidth: CGFloat { Self.mediumRouteWidth * effectiveRouteMultiplier }
    var hasRouteRisk: Bool { tool == .route && riskLevel != nil }

    var routePaths: [[CGPoint]] { [points] + (routeBranches ?? []) }

    static func routeCenterline(_ paths: [[CGPoint]]) -> CGPath {
        let line = CGMutablePath()
        for points in paths where points.count >= 2 { line.addLines(between: points) }
        return line
    }

    var routeCorridor: CGPath {
        let outline = Self.routeCenterline(routePaths).copy(strokingWithWidth: routeWidth,
                                                            lineCap: .round, lineJoin: .round, miterLimit: 10)
        // Resolve overlapping turns and branches into one fill and one exterior outline.
        return outline.normalized(using: .winding)
    }

    var routeSegments: [(CGPoint, CGPoint)] {
        routePaths.flatMap { path in zip(path, path.dropFirst()).filter { $0.0 != $0.1 } }
    }

    var validRouteBranches: Bool {
        guard let routeBranches else { return true }
        guard tool == .route, points.count >= 2, !routeBranches.isEmpty else { return false }
        var remaining = Self.routePointLimit - points.count
        for path in routeBranches {
            guard path.count >= 2, path.count <= remaining, path.allSatisfy(\.isValidPlanPoint) else { return false }
            remaining -= path.count
        }
        return true
    }
}

@MainActor
extension Workspace {
    var selectedRoutes: [Mark] {
        let byID = Dictionary(selectedMarks.filter { $0.tool == .route }.map { ($0.id, $0) },
                              uniquingKeysWith: { first, _ in first })
        return selections.compactMap { byID[$0.owner] }
    }

    var singleSelectedRoute: Mark? {
        guard selections.count == 1, let mark = selectedMarks.first, mark.tool == .route else { return nil }
        return mark
    }

    func setRouteThickness(_ weight: RouteWeight, custom: Double? = nil) {
        routeWeight = weight
        customRouteMultiplier = custom
        if let id = singleSelectedRoute?.id {
            editMark(id) {
                $0.routeWeight = weight
                $0.customRouteMultiplier = custom
            }
        }
    }

    var splittableRoute: Mark? {
        guard selections.count == 1, let route = selectedRoutes.first, route.routeSegments.count > 1 else { return nil }
        return route
    }

    func reverseRoute(_ id: UUID) {
        guard let index = project.marks.firstIndex(where: { $0.id == id && $0.tool == .route }),
              !project.marks[index].routeSegments.isEmpty else { return }
        update(status: "已反向疏散路线 · 可撤销") {
            $0.marks[index].points.reverse()
            $0.marks[index].routeBranches = $0.marks[index].routeBranches?.map { Array($0.reversed()) }
        }
    }

    func splitSelectedRoute() {
        guard let route = splittableRoute, let index = project.marks.firstIndex(where: { $0.id == route.id }) else { return }
        let segments = route.routeSegments
        guard project.marks.count - 1 + segments.count <= 100_000 else { status = "图元超出可编辑范围"; return }
        let pieces = segments.map { a, b in
            Mark(tool: .route, points: [a, b], routeWeight: route.routeWeight,
                 customRouteMultiplier: route.customRouteMultiplier, riskLevel: route.riskLevel)
        }
        update(status: "已拆分为 \(pieces.count) 条单段路线 · 可撤销") {
            $0.marks.replaceSubrange(index...index, with: pieces)
        }
        selection = .mark(pieces[0].id)
    }

    func mergeSelectedRoutes() {
        let routes = selectedRoutes
        guard routes.count >= 2, let first = routes.first else { return }
        let paths = routes.flatMap(\.routePaths)
        guard paths.reduce(0, { $0 + $1.count }) <= Mark.routePointLimit else {
            status = "合并路线超出折点上限"
            return
        }
        guard connectedRoutes(routes) else {
            alert = "路线需要有交点才可合并"
            return
        }
        // Preserve each directed path through a junction without drawing a connector between branches.
        var merged = first
        merged.routeBranches = Array(paths.dropFirst())
        if routes.contains(where: { $0.riskLevel != first.riskLevel }) { merged.riskLevel = nil }
        let replaced = Set(routes.dropFirst().map(\.id))
        update(status: "已合并 \(routes.count) 条疏散路线 · 可撤销") { project in
            project.marks = project.marks.compactMap { mark in
                if mark.id == merged.id { return merged }
                return replaced.contains(mark.id) ? nil : mark
            }
        }
        selection = .mark(merged.id)
    }
}

private func connectedRoutes(_ routes: [Mark]) -> Bool {
    let tolerance = RoomTopology.epsilon
    let bounds = routes.map { $0.bounds.insetBy(dx: -tolerance, dy: -tolerance) }
    let segments = routes.map(\.routeSegments)
    guard segments.allSatisfy({ !$0.isEmpty }) else { return false }

    func touches(_ first: Int, _ second: Int) -> Bool {
        guard bounds[first].intersects(bounds[second]) else { return false }
        return segments[first].contains { a, b in
            segments[second].contains { c, d in
                if let t = RoomTopology.lineIntersection(a, b, c, d), (0...1).contains(t) { return true }
                return a.distance(to: a.projected(on: c, d)) <= tolerance ||
                    b.distance(to: b.projected(on: c, d)) <= tolerance ||
                    c.distance(to: c.projected(on: a, b)) <= tolerance ||
                    d.distance(to: d.projected(on: a, b)) <= tolerance
            }
        }
    }

    var pending = Set(routes.indices.dropFirst())
    var connected = [0]
    while !pending.isEmpty, let index = connected.popLast() {
        let neighbors = pending.filter { touches(index, $0) }
        pending.subtract(neighbors)
        connected.append(contentsOf: neighbors)
    }
    return pending.isEmpty
}
