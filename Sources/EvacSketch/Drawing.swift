import AppKit
import SwiftUI

enum Theme {
    static let green = Color(red: 0.033, green: 0.46, blue: 0.255)
    static let control = Color(red: 0.07, green: 0.39, blue: 0.28)
    static let highlight = Color(red: 0.89, green: 0.95, blue: 0.92)
    static let route = Color(red: 0.83, green: 0.92, blue: 0.79)
    static let blue = Color(red: 0.09, green: 0.35, blue: 0.63)
    static let safetyRed = Color(red: 0.71, green: 0.18, blue: 0.20)
    static let ink = Color(red: 0.13, green: 0.22, blue: 0.18)
    static let muted = Color(red: 0.31, green: 0.40, blue: 0.36)
    static let border = Color(red: 0.82, green: 0.87, blue: 0.84)
    static let stage = Color(red: 0.89, green: 0.92, blue: 0.90)
    static let ruler = Color(red: 0.94, green: 0.96, blue: 0.94)
    static let equipment = Color(red: 0.86, green: 0.93, blue: 0.98)
    static let equipmentEdge = Color(red: 0.26, green: 0.45, blue: 0.60)
    static let warning = Color(red: 0.60, green: 0.32, blue: 0.08)
}

enum ElevatorSymbol {
    static func draw(_ g: PlanCanvas, in rect: CGRect, outline: Color, lineWidth: CGFloat = 2) {
        let frame = Path(rect)
        g.fill(frame, color: Theme.ruler)
        let diagonals = Path { path in
            path.move(to: CGPoint(x: rect.minX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            path.move(to: CGPoint(x: rect.maxX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.minX, y: rect.maxY))
        }
        g.stroke(diagonals, color: outline, lineWidth: lineWidth * 0.65)
        g.stroke(frame, color: outline, lineWidth: lineWidth)
    }
}

extension PlanMode {
    var accent: Color { self == .risk ? Color(red: 68 / 255, green: 114 / 255, blue: 196 / 255) : Theme.control }
    var highlight: Color { self == .risk ? Color(red: 0.88, green: 0.93, blue: 0.99) : Theme.highlight }
    var border: Color { self == .risk ? Color(red: 0.73, green: 0.81, blue: 0.92) : Theme.border }
    var stageColor: Color { self == .risk ? Color(red: 0.89, green: 0.92, blue: 0.97) : Theme.stage }
    var rulerColor: Color { self == .risk ? Color(red: 0.94, green: 0.96, blue: 1) : Theme.ruler }
    var panelColor: Color { self == .risk ? Color(red: 0.96, green: 0.97, blue: 1) : Color(nsColor: .controlBackgroundColor) }
    var positionColor: Color { self == .risk ? Theme.green : Theme.blue }
    var title: String { self == .risk ? rawValue : "疏散平面图" }
}

extension RiskLevel {
    var color: Color {
        switch self {
        case .major: Color(red: 1, green: 0, blue: 0)
        case .high: Color(red: 1, green: 97 / 255, blue: 0)
        case .general: Color(red: 1, green: 1, blue: 0)
        case .low: Color(red: 0, green: 0, blue: 1)
        case .notApplicable: .white
        }
    }
    var lightText: Bool { self == .low || self == .major }
}

struct DetailGeometry {
    static let center = CGPoint(x: 326, y: 306)
    let angle: Double
    var isOverview = false
    var portrait = false

    var pivot: CGPoint {
        guard portrait || isOverview else { return Self.center }
        return CGPoint(x: originalBounds.midX, y: originalBounds.midY)
    }

    var pageCenter: CGPoint {
        guard portrait else { return pivot }
        let drawing = PaperGeometry(portrait: true, isOverview: isOverview).placementBounds
        return CGPoint(x: drawing.midX, y: drawing.midY)
    }

    private var originalBounds: CGRect { isOverview ? PaperGeometry.overviewBounds : PaperGeometry.detailBounds }

    var fit: CGFloat {
        let radians = angle * .pi / 180
        let c = abs(cos(radians))
        let s = abs(sin(radians))
        if portrait {
            let drawing = PaperGeometry(portrait: true, isOverview: isOverview).placementBounds.insetBy(dx: 3, dy: 3)
            let bounds = originalBounds
            return min(1, drawing.width / (bounds.width * c + bounds.height * s),
                       drawing.height / (bounds.width * s + bounds.height * c))
        }
        let width = isOverview ? PaperGeometry.overviewBounds.width : 575
        let height = isOverview ? PaperGeometry.overviewBounds.height : 326
        let availableHeight = isOverview ? height : 363
        return min(1, width / (width * c + height * s), availableHeight / (width * s + height * c))
    }

    func logicalPoint(from sheetPoint: CGPoint, zoom: CGFloat = 1, pan: CGPoint = .zero) -> CGPoint {
        let radians = -angle * .pi / 180
        let relative = sheetPoint - pageCenter - pan
        let scaled = CGPoint(x: relative.x / (fit * zoom), y: relative.y / (fit * zoom))
        return pivot + scaled.rotated(by: radians)
    }

    func sheetPoint(from logicalPoint: CGPoint, zoom: CGFloat = 1, pan: CGPoint = .zero) -> CGPoint {
        let relative = (logicalPoint - pivot).rotated(by: angle * .pi / 180)
        return pageCenter + pan + CGPoint(x: relative.x * fit * zoom, y: relative.y * fit * zoom)
    }

    func panKeeping(_ anchor: CGPoint, at newZoom: CGFloat, from zoom: CGFloat, pan: CGPoint) -> CGPoint {
        let logical = logicalPoint(from: anchor, zoom: zoom, pan: pan)
        return anchor - sheetPoint(from: logical, zoom: newZoom)
    }

}

struct PaperGeometry {
    let portrait: Bool
    var isOverview = false
    var mode: PlanMode = .evacuation
    static let detailBounds = CGRect(x: 25, y: 116, width: 600, height: 405)
    static let overviewBounds = CGRect(x: 20, y: 20, width: 800, height: 554)
    static let landscapeLegendBottom: CGFloat = 342

    // Keep existing artwork in the same position as the printable area expands.
    var placementBounds: CGRect {
        if !portrait { return isOverview ? Self.overviewBounds : Self.detailBounds }
        return isOverview ? CGRect(x: 20, y: 20, width: 554, height: 800)
                          : CGRect(x: 25, y: 116, width: 544, height: 453)
    }

    var drawingBounds: CGRect {
        var bounds = placementBounds
        if !isOverview { bounds.size.height += portrait ? (mode == .risk ? 36 : 12) : 25 }
        return bounds
    }

    var size: CGSize { portrait ? CGSize(width: 594, height: 840) : CGSize(width: 840, height: 594) }
    var bottomRuleY: CGFloat { size.height - (portrait ? 10 : 16) }
    var portraitPanelTop: CGFloat { drawingBounds.maxY + 46 }
    var overviewFrame: CGRect {
        portrait ? CGRect(x: 395, y: portraitPanelTop + 32, width: 174, height: 159)
                 : CGRect(x: 656, y: Self.landscapeLegendBottom + 26, width: 156, height: 94)
    }
    var overviewShare: CGFloat { overviewFrame.width * overviewFrame.height / (size.width * size.height) }

    func millimetersPerPageUnit(for paper: Paper) -> CGFloat {
        paper.dimensions(portrait: portrait).width / size.width
    }

    func detailGeometry(angle: Double) -> DetailGeometry {
        DetailGeometry(angle: angle, isOverview: isOverview, portrait: portrait)
    }

    func logicalPoint(from paperPoint: CGPoint, angle: Double, zoom: CGFloat = 1, pan: CGPoint = .zero) -> CGPoint {
        detailGeometry(angle: angle).logicalPoint(from: paperPoint, zoom: zoom, pan: pan)
    }

    func paperPoint(from point: CGPoint, angle: Double, zoom: CGFloat = 1, pan: CGPoint = .zero) -> CGPoint {
        detailGeometry(angle: angle).sheetPoint(from: point, zoom: zoom, pan: pan)
    }

}

@MainActor
struct OverviewArtwork {
    let project: Project
    private let walls: WallArtwork
    private let source: CGRect

    init(project: Project) {
        self.project = project
        walls = WallArtwork(project.wallParts())
        let bounds = DrawingBounds()
        let view = PaperView(project: project, isOverview: true)
        let projection = DetailGeometry(angle: project.angle, isOverview: true)
        view.drawArtwork(view.detailCanvas(PlanCanvas(measuring: bounds), projection: projection), walls: walls)
        source = bounds.rect
    }

    var hasGraphics: Bool { !source.isEmpty }

    private var geometry: DetailGeometry { DetailGeometry(angle: project.angle, isOverview: true) }
    private func scale(to viewport: CGRect) -> CGFloat {
        // A small or extremely thin drawing should still have space for a highlight.
        min(viewport.width / max(20, source.width), viewport.height / max(20, source.height))
    }

    func highlight(from box: CGRect, in frame: CGRect) -> OverviewHighlight? {
        let clipped = box.intersection(frame)
        guard hasGraphics, !clipped.isEmpty else { return nil }
        let viewport = frame.insetBy(dx: 5, dy: 5)
        let scale = scale(to: viewport)
        let corners = clipped.vertices.map { point in
            let sheetPoint = CGPoint(x: source.midX + (point.x - viewport.midX) / scale,
                                     y: source.midY + (point.y - viewport.midY) / scale)
            return geometry.logicalPoint(from: sheetPoint)
        }
        return OverviewHighlight(corners: corners)
    }

    func draw(_ context: PlanCanvas, in frame: CGRect, highlight: OverviewHighlight?) {
        guard hasGraphics else { return }
        let viewport = frame.insetBy(dx: 5, dy: 5)
        let scale = scale(to: viewport)
        let view = PaperView(project: project, isOverview: true)
        var fitted = context
        fitted.clip(to: Path(frame))
        fitted.translateBy(x: viewport.midX, y: viewport.midY)
        fitted.scaleBy(x: scale, y: scale)
        fitted.translateBy(x: -source.midX, y: -source.midY)
        let layer = view.detailCanvas(fitted, projection: geometry)
        var highlightPath: Path?
        if let highlight {
            var path = Path()
            path.addLines(highlight.corners)
            path.closeSubpath()
            layer.fill(path, color: Theme.warning.opacity(0.19))
            highlightPath = path
        }
        view.drawArtworkBelowSigns(layer, walls: walls)
        if let path = highlightPath {
            layer.stroke(path, color: Theme.safetyRed, lineWidth: 1.65 / (scale * geometry.fit))
        }
        view.drawSafetySigns(layer)
    }
}

struct PaperView: View {
    let project: Project
    var reference: NSImage?
    var draft: [CGPoint] = []
    var activeTool: Tool = .select
    var ghost: Mark?
    var highlighted: CheckItem.ID?
    var selections: [Selection] = []
    var cutStart: WallHit?
    var cutPreview: WallHit?
    var snapPoint: CGPoint?
    var editBase = false
    var zoom: CGFloat = 1
    var pan: CGPoint = .zero
    var showGuides = false
    var routePreview: CGPoint?
    var routeWeight: RouteWeight = .medium
    var customRouteMultiplier: Double?
    var divideStart: WallHit?
    var alignmentGuides: [[CGPoint]] = []
    var smartGuides: [SmartAlignment.Guide] = []
    var detailOnly = false
    var selectionBox: CGRect?
    var isOverview = false
    var overviewArtwork: OverviewArtwork?
    var overviewHighlight: OverviewHighlight?
    var overviewSelectionBox: CGRect?
    var mode: PlanMode = .evacuation
    var wallArtwork: WallArtwork?

    var body: some View {
        Canvas { context, size in
            draw(PlanCanvas(context), size: size)
        }
        .accessibilityLabel(mode.title)
    }

    func draw(_ context: PlanCanvas, size: CGSize) {
        var page = context
        page.scaleBy(x: size.width / paper.size.width, y: size.height / paper.size.height)
        let background = detailOnly ? paper.drawingBounds : CGRect(origin: .zero, size: paper.size)
        fill(page, background, mode == .risk ? Color(red: 0.98, green: 0.99, blue: 1) : .white)
        drawPaper(page)
    }

    private var paper: PaperGeometry { PaperGeometry(portrait: project.portrait, isOverview: isOverview, mode: mode) }

    func detailCanvas(_ context: PlanCanvas, projection: DetailGeometry? = nil) -> PlanCanvas {
        let geometry = projection ?? paper.detailGeometry(angle: project.angle)
        var layer = context
        layer.translateBy(x: geometry.pageCenter.x + pan.x, y: geometry.pageCenter.y + pan.y)
        layer.scaleBy(x: geometry.fit * zoom, y: geometry.fit * zoom)
        layer.rotate(by: .degrees(project.angle))
        layer.translateBy(x: -geometry.pivot.x, y: -geometry.pivot.y)
        return layer
    }

    func selections(in box: CGRect) -> [Selection] {
        guard !box.isEmpty else { return [] }
        let coverage = box.insetBy(dx: -0.000001, dy: -0.000001)
        return measuredMarks { _ in true }.compactMap { mark, frame, parts in
            guard coverage.contains(frame) else { return nil }
            if !mark.tool.isRoom, parts.count == 1, let part = parts.first {
                let midpoint = (part.span.lowerBound + part.span.upperBound) / 2
                return .wall(WallSelection(key: part.key, position: midpoint))
            }
            return .mark(mark.id)
        }
    }

    func alignmentFrames(including include: (Mark) -> Bool) -> [CGRect] {
        measuredMarks(including: include).map { _, frame, _ in frame }
    }

    private func measuredMarks(including include: (Mark) -> Bool) -> [(Mark, CGRect, [WallPart])] {
        let marks = project.marks.filter { $0.tool.visible(in: mode) && include($0) }
        let needsWalls = marks.contains { $0.tool.isRoom || $0.tool == .wall || $0.tool == .split }
        let walls = needsWalls ? Dictionary(grouping: project.wallParts(), by: \.key.owner) : [:]
        let measured = DrawingBounds()
        let detail = detailCanvas(PlanCanvas(measuring: measured))
        return marks.compactMap { mark in
            measured.rect = .null
            let parts = walls[mark.id] ?? []
            for part in parts { drawWall(part, detail) }
            if mark.tool.isRoom {
                // A grouped room retains its full footprint across door and wall cuts.
                let outline = mark.tool == .ellipse ? CGPath(ellipseIn: mark.bounds, transform: nil) :
                    RoomTopology.path(mark.roomContours)
                detail.includeInBounds(outline)
            } else if mark.tool == .route, mode == .risk {
                detail.includeInBounds(mark.routeCorridor)
            } else {
                drawMark(mark, detail)
            }
            return measured.rect.isEmpty ? nil : (mark, measured.rect, parts)
        }
    }

    private func drawPaper(_ page: PlanCanvas) {
        let drawingBounds = paper.drawingBounds
        if !isOverview && !detailOnly {
            let right = paper.size.width - 28
            fill(page, CGRect(x: 0, y: 0, width: paper.size.width, height: 58), mode == .risk ? mode.accent : Theme.green)
            words(page, mode.title, 27, 29, 31, color: .white, weight: .bold)
            let caption = [project[.facility], project[.floor]].filter { !$0.isEmpty }.joined(separator: "  |  ")
            words(page, String(caption.prefix(paper.portrait ? 20 : 30)), right, 30, 15, anchor: .trailing,
                  color: .white, weight: .semibold)
            words(page, mode == .risk ? "楼层风险分布" : "楼层疏散详图", 29, 101, 18,
                  color: mode == .risk ? mode.accent : Theme.ink, weight: .bold)
            if paper.portrait {
                line(page, [(25, paper.portraitPanelTop), (569, paper.portraitPanelTop)], color: mode.border, width: 1)
                line(page, [(25, paper.bottomRuleY), (569, paper.bottomRuleY)], color: mode.border, width: 1)
            } else {
                line(page, [(638, 80), (638, paper.bottomRuleY)], color: mode.border, width: 1)
                line(page, [(29, paper.bottomRuleY), (812, paper.bottomRuleY)], color: mode.border, width: 1)
            }
        }

        var clipped = page
        clipped.clip(to: Path(drawingBounds))
        let detail = detailCanvas(clipped)
        var guideArea = page
        guideArea.clip(to: Path(drawingBounds.insetBy(dx: 0, dy: -19)))
        let overlays = detailCanvas(guideArea)
        if project.referenceVisible, let reference, let position = project.basePose {
            var backing = detail
            backing.opacity = project.referenceOpacity
            backing.translateBy(x: position.center.x, y: position.center.y)
            backing.rotate(by: .degrees(position.angle))
            backing.image(reference, in: position.localRect)
        }
        let walls = wallArtwork ?? WallArtwork(project.wallParts())
        drawArtworkBelowSigns(detail, walls: walls)
        if activeTool == .measure {
            if draft.count == 2 { stroke(detail, draft, color: Theme.blue, width: 1.8, dash: [5, 4]) }
            for (index, point) in draft.enumerated() {
                detail.fill(Path(ellipseIn: CGRect(x: point.x - 4, y: point.y - 4, width: 8, height: 8)),
                            color: Theme.blue)
                uprightText(detail, index == 0 ? "A" : "B", point.x + 11, point.y - 7, 12, color: Theme.blue)
            }
        }
        if let ghost, !ghost.tool.isTopLayerSign { drawMark(ghost, detail, preview: true) }
        if !selections.isEmpty {
            let selected = Dictionary(selections.map { ($0.owner, $0) }, uniquingKeysWith: { first, _ in first })
            let selectedWalls = Dictionary(grouping: walls.parts.filter { selected[$0.key.owner] != nil }, by: \.key.owner)
            for mark in project.marks {
                guard let item = selected[mark.id] else { continue }
                selectionOutline(item, mark: mark, parts: selectedWalls[mark.id] ?? [], detail, handles: overlays)
            }
        }
        for guide in alignmentGuides {
            if guide.count == 2 {
                stroke(detail, guide, color: .white, width: 5)
                stroke(detail, guide, color: Theme.green, width: 3)
            } else if let corner = guide.first {
                handle(detail, corner, color: Theme.green)
            }
        }
        if showGuides {
            for guide in smartGuides {
                let color = guide.axis == .x ? Color(red: 0.78, green: 0.17, blue: 0.40)
                                            : Color(red: 0.11, green: 0.40, blue: 0.82)
                stroke(clipped, [guide.start, guide.end], color: color, width: guide.width)
            }
        }
        if let start = divideStart { handle(overlays, start.point, color: Theme.blue, circular: true) }
        if let first = cutStart {
            if let candidate = cutPreview, first.part.key == candidate.part.key {
                let range = min(first.position, candidate.position)...max(first.position, candidate.position)
                stroke(overlays, first.part.curve.points(in: range), color: Theme.warning, width: 4, dash: [6, 4])
            }
            handle(overlays, first.point, color: Theme.warning, circular: true)
        }
        if let snapPoint {
            let dot = CGRect(x: snapPoint.x - 4, y: snapPoint.y - 4, width: 8, height: 8)
            overlays.stroke(Path(dot), color: Theme.green, lineWidth: 1.8)
        }
        if editBase, project.referenceVisible, let position = project.basePose, !position.frozen {
            let corners = position.corners
            stroke(overlays, corners + [corners[0]], color: Theme.blue, width: 1.4, dash: [5, 3])
            stroke(overlays, [position.toMap(CGPoint(x: 0, y: -position.height / 2)), position.rotationHandle],
                   color: Theme.blue, width: 1.3)
            for corner in corners { handle(overlays, corner, color: Theme.blue) }
            handle(overlays, position.rotationHandle, color: Theme.blue, circular: true)
        }
        if highlighted == .sign {
            for mark in project.marks where mark.tool.isSign && mark.height < 7 {
                guard let p = mark.points.first else { continue }
                detail.stroke(Path(ellipseIn: CGRect(x: p.x - 15, y: p.y - 15, width: 30, height: 30)),
                              color: Theme.warning, style: StrokeStyle(lineWidth: 2, dash: [4, 3]))
            }
        }
        if !detailOnly, highlighted == .heading { outline(page, CGRect(x: 3, y: 3, width: paper.size.width - 6, height: 52)) }
        if highlighted == .wall { outline(page, drawingBounds.insetBy(dx: 3, dy: 3)) }
        if showGuides {
            page.stroke(Path(drawingBounds), color: Theme.blue.opacity(0.42),
                        style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
            if let selectionBox {
                let outline = Path(selectionBox)
                clipped.fill(outline, color: Theme.blue.opacity(0.12))
                clipped.stroke(outline, color: Theme.blue, lineWidth: 1.35)
            }
        }
        drawSafetySigns(detail)
        if !isOverview && !detailOnly {
            if mode == .risk { riskInformationPanels(page) }
            else { informationPanels(page) }
            if let scale = project.scale { scaleBar(page, scale: scale, y: drawingBounds.maxY + (paper.portrait ? 13 : 8)) }
        }
    }

    func drawArtwork(_ detail: PlanCanvas, walls: [WallPart]) {
        drawArtwork(detail, walls: WallArtwork(walls))
    }

    fileprivate func drawArtwork(_ detail: PlanCanvas, walls: WallArtwork) {
        drawArtworkBelowSigns(detail, walls: walls)
        drawSafetySigns(detail)
    }

    fileprivate func drawArtworkBelowSigns(_ detail: PlanCanvas, walls: WallArtwork) {
        let regions = mode == .risk ? project.riskRegions() : []
        for region in regions { riskFill(detail, Path(region.path), level: region.level) }
        let visible = project.marks.filter { $0.tool.visible(in: mode) }
        let routes = visible.filter { $0.tool == .route }
        let routeFills: [(path: CGPath, level: RiskLevel)] = mode == .risk ? routes.compactMap { mark in
            guard let level = mark.riskLevel else { return nil }
            return (mark.routeCorridor, level)
        } : []
        for route in routeFills { riskFill(detail, Path(route.path), level: route.level) }
        if mode == .risk, showGuides {
            for mark in routes where mark.riskLevel == nil {
                detail.stroke(Path(mark.routeCorridor), color: Color(white: 0.5),
                              style: StrokeStyle(lineWidth: min(1.15, mark.routeWidth / 2), dash: [4, 3]))
            }
        }
        walls.drawStraightWalls(detail)
        for piece in walls.curvedParts { drawWall(piece, detail) }
        for mark in visible where mark.tool == .stairs || mark.tool == .elevator || mark.tool == .equipment {
            drawMark(mark, detail)
        }
        for mark in visible where mark.tool == .window { drawMark(mark, detail) }
        if mode == .evacuation {
            for mark in routes { drawMark(mark, detail) }
        }
        if mode == .evacuation, activeTool == .route, !draft.isEmpty {
            var preview = detail
            preview.opacity = 0.85
            let multiplier = customRouteMultiplier.map { CGFloat($0) } ?? routeWeight.multiplier
            route(preview, [draft + (routePreview.map { [$0] } ?? [])], multiplier: multiplier)
        }
        for mark in visible where mark.tool.isDoor { drawMark(mark, detail) }
        for mark in visible where mark.tool == .leader { drawMark(mark, detail) }
        for mark in visible where mark.tool == .label || mark.tool == .equipment {
            let center = mark.labelCenter
            let level = routeFills.last { $0.path.contains(center, using: .evenOdd) }?.level
                ?? regions.last { $0.path.contains(center, using: .evenOdd) }?.level
            let clip = mark.tool == .equipment ? Path(mark.bounds) : nil
            drawLabel(mark, detail, clippedTo: clip, lightText: level?.lightText == true)
        }
        for mark in visible where mark.tool == .northArrow { drawMark(mark, detail) }
    }

    fileprivate func drawSafetySigns(_ detail: PlanCanvas) {
        var pending = ghost
        for mark in project.marks where mark.tool.isTopLayerSign && mark.tool != .you && mark.tool.visible(in: mode) {
            if let replacement = pending, replacement.id == mark.id {
                drawMark(replacement, detail)
                selectionOutline(.mark(replacement.id), mark: replacement, parts: [], detail, handles: detail)
                pending = nil
            } else {
                drawMark(mark, detail)
            }
        }
        if let pending, pending.tool.isTopLayerSign, pending.tool != .you, pending.tool.visible(in: mode) {
            drawMark(pending, detail, preview: true)
        }
        for mark in project.marks where mark.tool == .you { drawMark(mark, detail) }
        if let ghost, ghost.tool == .you { drawMark(ghost, detail, preview: true) }
    }

    private func handle(_ context: PlanCanvas, _ point: CGPoint, color: Color, circular: Bool = false) {
        let box = CGRect(x: point.x - 4.5, y: point.y - 4.5, width: 9, height: 9)
        let path = circular ? Path(ellipseIn: box) : Path(box)
        context.fill(path, color: .white)
        context.stroke(path, color: color, lineWidth: 1.7)
    }

    private func drawWall(_ part: WallPart, _ context: PlanCanvas) {
        stroke(context, part.curve.points(in: part.span), color: Theme.ink, width: part.width, cap: .butt)
    }

    private func selectionOutline(_ selection: Selection, mark: Mark, parts: [WallPart],
                                  _ context: PlanCanvas, handles: PlanCanvas) {
        func outlineWall(_ part: WallPart) {
            let points = part.curve.points(in: part.span)
            stroke(context, points, color: Theme.blue.opacity(0.70), width: 4.8)
            if let first = points.first, let last = points.last {
                handle(context, first, color: Theme.blue)
                handle(context, last, color: Theme.blue)
            }
        }
        if case .wall(let wall) = selection, let part = parts.first(where: { $0.key == wall.key && $0.span.contains(wall.position) }) {
            outlineWall(part)
        } else if mark.tool == .wall || mark.tool == .split {
            for part in parts { outlineWall(part) }
        } else {
            if mark.tool.needsWall, let center = project.attachedPoint(for: mark) {
                var local = context
                let style = project.fixtureStyle(for: mark)
                local.translateBy(x: center.x, y: center.y)
                local.rotate(by: .radians(style.radians))
                if style.reversed { local.scaleBy(x: 1, y: -1) }
                let depth = mark.tool.isDoor ? style.length * (mark.tool == .doubleDoor ? 0.48 : 0.92) : 3
                let rect = CGRect(x: -style.length / 2 - 3, y: -depth - 3, width: style.length + 6, height: depth + 6)
                local.stroke(Path(rect), color: Theme.blue, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                handle(local, .zero, color: Theme.blue, circular: true)
            } else if mark.tool.isRoom {
                let path = mark.tool == .ellipse ? Path(ellipseIn: mark.bounds) : Path(RoomTopology.path(mark.roomContours))
                context.stroke(path, color: Theme.blue.opacity(0.85), style: StrokeStyle(lineWidth: 3, dash: [6, 4]))
                if showGuides, activeTool == .select, selections.count == 1 {
                    context.stroke(Path(mark.bounds), color: Theme.blue, style: StrokeStyle(lineWidth: 1.15, dash: [4, 3]))
                    for grip in RoomResizeHandle.allCases { handle(context, grip.point(in: mark.bounds), color: Theme.blue) }
                }
            } else if let pose = mark.symbolPose {
                let corners = pose.corners
                stroke(context, corners + [corners[0]], color: Theme.blue, width: 1.5, dash: [4, 3])
                if selections.count == 1 {
                    for corner in corners { handle(handles, corner, color: Theme.blue) }
                    stroke(handles, [pose.toMap(CGPoint(x: 0, y: -pose.height / 2)), pose.rotationHandle],
                           color: Theme.blue, width: 1.3)
                    handle(handles, pose.rotationHandle, color: Theme.blue, circular: true)
                }
            } else if mark.tool == .equipment {
                context.stroke(Path(mark.bounds), color: Theme.blue, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
                if selections.count == 1 {
                    for corner in mark.bounds.vertices { handle(context, corner, color: Theme.blue) }
                }
            } else if (!mark.facilityItems.isEmpty || mark.tool == .riskSign), let origin = mark.points.first {
                var local = context
                local.translateBy(x: origin.x, y: origin.y)
                local.rotate(by: .degrees(-project.angle))
                let bounds = mark.tool == .riskSign ? mark.safetySignBounds : mark.facilityBounds(at: project.angle)
                local.stroke(Path(bounds.insetBy(dx: -3, dy: -3)), color: Theme.blue,
                             style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
            } else if mark.tool == .route {
                for path in mark.routePaths { stroke(context, path, color: Theme.blue, width: 1.5, dash: [4, 3]) }
            } else if mark.tool == .leader {
                stroke(context, mark.points, color: Theme.blue, width: 1.5, dash: [4, 3])
            } else {
                let box = mark.bounds.insetBy(dx: -7, dy: -7)
                context.stroke(Path(box), color: Theme.blue, style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
            }
        }
    }

    private func informationPanels(_ g: PlanCanvas) {
        let layout = EvacuationSidebarLayout(project: project, paper: paper,
                                             sharedAssembly: overviewArtwork?.project.hasAssemblyPoint == true)
        if highlighted == .noticeSize { outline(g, layout.notice.insetBy(dx: -3, dy: -1)) }
        words(g, "安全通告", layout.notice.minX, layout.notice.minY + 11, 16, weight: .bold)
        let bodyTop = layout.notice.minY + EvacuationSidebarLayout.headingHeight
        for (index, row) in layout.lines.enumerated() where !row.isEmpty {
            let y = bodyTop + (CGFloat(index) + 0.5) * layout.noticeLineHeight
            words(g, row, layout.notice.minX + 1, y, layout.noticeFontSize)
        }
        let ruleY = layout.notice.maxY + EvacuationSidebarLayout.gap / 2
        line(g, [(layout.notice.minX, ruleY), (layout.notice.maxX, ruleY)], color: Theme.border, width: 1)
        let legendHeadingY = layout.legend.minY + 11
        words(g, "图例", layout.legend.minX, legendHeadingY, 16, weight: .bold)
        let cellWidth = layout.legend.width / CGFloat(layout.columns)
        let hasExitDirection = project.marks.contains(where: \.hasExitArrow)
        for (index, tool) in layout.legendTools.enumerated() {
            let x = layout.legend.minX + CGFloat(index % layout.columns) * cellWidth
            let y = layout.legend.minY + EvacuationSidebarLayout.headingHeight +
                (CGFloat(index / layout.columns) + 0.5) * EvacuationSidebarLayout.legendRowHeight
            legendItem(g, tool, at: CGPoint(x: x, y: y), compact: layout.columns == 2, hasExitDirection: hasExitDirection)
        }
        if paper.portrait {
            let top = paper.portraitPanelTop
            let headingY = top + 17
            let panelBottom = paper.evacuationSidebar.maxY
            line(g, [(206, top + 10), (206, panelBottom)], color: Theme.border, width: 1)
            line(g, [(386, top + 10), (386, panelBottom)], color: Theme.border, width: 1)
            words(g, "图签", 218, headingY, 15, weight: .bold)
            titleFields(g, at: CGPoint(x: 218, y: top + 40), maxCharacters: 11)
            overviewPanel(g, titleY: headingY)
        } else {
            let legendBottom = PaperGeometry.landscapeLegendBottom
            let overview = paper.overviewFrame
            line(g, [(656, legendBottom), (812, legendBottom)], color: Theme.border, width: 1)
            overviewPanel(g, titleY: overview.minY - 11)
            let titleRuleY = overview.maxY + 3
            line(g, [(656, titleRuleY), (812, titleRuleY)], color: Theme.border, width: 1)
            titleFields(g, at: CGPoint(x: 657, y: titleRuleY + 16), maxCharacters: 14)
        }
    }

    private func riskInformationPanels(_ g: PlanCanvas) {
        if paper.portrait {
            let top = paper.portraitPanelTop
            for x: CGFloat in [201, 376] {
                line(g, [(x, top + 10), (x, paper.bottomRuleY - 8)], color: mode.border, width: 1)
            }
            riskLegend(g, at: CGPoint(x: 25, y: top + 19))
            legend(g, at: CGPoint(x: 213, y: top + 19), bottom: paper.bottomRuleY - 8)
            riskTitleFields(g, at: CGPoint(x: 389, y: top + 19), width: 180)
        } else {
            riskLegend(g, at: CGPoint(x: 656, y: 101))
            line(g, [(656, 252), (812, 252)], color: mode.border, width: 1)
            legend(g, at: CGPoint(x: 656, y: 271), bottom: 389)
            line(g, [(656, 389), (812, 389)], color: mode.border, width: 1)
            riskTitleFields(g, at: CGPoint(x: 656, y: 409), width: 156)
        }
    }

    private func riskLegend(_ g: PlanCanvas, at origin: CGPoint) {
        words(g, "风险等级", origin.x, origin.y, 16, color: mode.accent, weight: .bold)
        for (index, level) in RiskLevel.allCases.enumerated() {
            let y = origin.y + 28 + CGFloat(index) * 23
            let swatch = Path(CGRect(x: origin.x + 1, y: y - 6, width: 21, height: 12))
            riskFill(g, swatch, level: level)
            g.stroke(swatch, color: mode.border, lineWidth: 0.9)
            words(g, level.title, origin.x + 33, y, 12)
        }
    }

    private func riskFill(_ g: PlanCanvas, _ shape: Path, level: RiskLevel) {
        g.fill(shape, color: level.color, evenOdd: true)
        guard level == .notApplicable else { return }
        var clipped = g
        clipped.clip(to: shape, evenOdd: true)
        let box = shape.boundingRect
        let step = max(6, (box.width + box.height) / 500)
        var hatch = Path()
        for x in stride(from: box.minX - box.height, through: box.maxX, by: step) {
            hatch.move(to: CGPoint(x: x, y: box.maxY))
            hatch.addLine(to: CGPoint(x: x + box.height, y: box.minY))
        }
        clipped.stroke(hatch, color: Color(white: 0.61), lineWidth: 0.7)
    }

    private func riskTitleFields(_ g: PlanCanvas, at origin: CGPoint, width: CGFloat) {
        words(g, "图签", origin.x, origin.y, 15, color: mode.accent, weight: .bold)
        let valueOffset: CGFloat = 73
        let font = NSFont.systemFont(ofSize: 9.5, weight: .semibold)
        for (index, field) in TitleField.risk.enumerated() {
            let y = origin.y + 25 + CGFloat(index) * 23
            words(g, field.displayName, origin.x, y, 9.5, color: Theme.muted)
            var firstLine = "", secondLine = ""
            for character in project[field].prefix(120) {
                let candidate = firstLine + String(character)
                if secondLine.isEmpty && (candidate as NSString).size(withAttributes: [.font: font]).width <= width - valueOffset {
                    firstLine = candidate
                } else {
                    let next = secondLine + String(character)
                    guard (next as NSString).size(withAttributes: [.font: font]).width < width - valueOffset - 10 else {
                        secondLine += "…"
                        break
                    }
                    secondLine = next
                }
            }
            words(g, firstLine, origin.x + valueOffset, y, 9.5, weight: .semibold)
            if !secondLine.isEmpty { words(g, secondLine, origin.x + valueOffset, y + 10, 9.5, weight: .semibold) }
        }
    }

    private func legend(_ g: PlanCanvas, at origin: CGPoint, bottom: CGFloat) {
        words(g, mode == .risk ? "消防设施图例" : "图例", origin.x, origin.y, 16,
              color: mode == .risk ? mode.accent : Theme.ink, weight: .bold)
        let rows = project.legendTools(in: mode)
        let firstRow = origin.y + 21
        let spacing = min(17, (bottom - 8 - firstRow) / CGFloat(max(1, rows.count - 1)))
        let hasExitDirection = project.marks.contains(where: \.hasExitArrow)
        for (index, tool) in rows.enumerated() {
            let y = firstRow + CGFloat(index) * spacing
            legendItem(g, tool, at: CGPoint(x: origin.x, y: y), hasExitDirection: hasExitDirection)
        }
    }

    private func legendItem(_ g: PlanCanvas, _ tool: Tool, at origin: CGPoint, compact: Bool = false, hasExitDirection: Bool) {
        let center = CGPoint(x: origin.x + (compact ? 11 : 14), y: origin.y)
        let directionalExit = tool == .exit && hasExitDirection
        switch tool {
        case .route:
            fill(g, CGRect(x: center.x - 11, y: center.y - 6, width: 22, height: 12), Theme.route)
            arrow(g, center, radians: 0, width: 13)
        case .stairs, .elevator:
            var symbol = g
            symbol.translateBy(x: center.x, y: center.y)
            symbol.scaleBy(x: 0.5, y: 0.5)
            let rect = CGRect(x: -18, y: -11, width: 36, height: 22)
            if tool == .stairs { stairs(symbol, rect: rect) }
            else { ElevatorSymbol.draw(symbol, in: rect, outline: Theme.ink) }
        case .exit where directionalExit:
            facilitySign(g, FacilitySign(tool: .exit, height: 5.5, exitArrow: .right),
                         at: center - CGPoint(x: 5.5, y: 0), angle: 0)
        default:
            badge(g, tool, center, size: 12)
        }
        let name = tool == .route ? "疏散方向" : tool.displayName
        words(g, name, origin.x + (compact ? 24 : 37), origin.y, compact ? 10 : 12)
    }

    private func overviewPanel(_ g: PlanCanvas, titleY: CGFloat) {
        let overview = paper.overviewFrame
        words(g, "总平面图", overview.minX, titleY, 15, weight: .bold)
        fill(g, overview, Theme.ruler)
        overviewArtwork?.draw(g, in: overview, highlight: overviewHighlight)
        if showGuides, let overviewSelectionBox {
            fill(g, overviewSelectionBox, Theme.blue.opacity(0.12))
            g.stroke(Path(overviewSelectionBox), color: Theme.blue, lineWidth: 1.35)
        }
        if highlighted == .overview { outline(g, overview.insetBy(dx: -3, dy: -3)) }
    }

    private func titleFields(_ g: PlanCanvas, at origin: CGPoint, maxCharacters: Int) {
        for (index, field) in TitleField.evacuation.enumerated() {
            let lineY = origin.y + CGFloat(index) * 14
            words(g, field.rawValue, origin.x, lineY, 9.5, color: Theme.muted)
            words(g, String(project[field].prefix(maxCharacters)), origin.x + 56, lineY, 9.5, weight: .semibold)
        }
    }

    private func scaleBar(_ g: PlanCanvas, scale: Int, y: CGFloat) {
        let unitsPerMeter = 1_000 / (CGFloat(scale) * paper.millimetersPerPageUnit(for: project.paper))
        let lengths: [CGFloat] = [0.1, 0.2, 0.5, 1, 2, 5, 10, 20, 50, 100, 200, 500, 1_000]
        guard let meters = lengths.first(where: { $0 * unitsPerMeter >= 85 }) else { return }
        let width = meters * unitsPerMeter
        guard width < 275 else { return }
        line(g, [(46, y), (46 + width, y)], color: Theme.muted, width: 1.5)
        for x in [46, 46 + width / 2, 46 + width] {
            line(g, [(x, y - 4), (x, y + 4)], color: Theme.muted, width: 1.2)
        }
        words(g, "0", 46, y + 14, 10, anchor: .center)
        words(g, (meters / 2).formatted(), 46 + width / 2, y + 14, 10, anchor: .center)
        words(g, meters.formatted() + " m", 46 + width, y + 14, 10, anchor: .center)
    }

    private func drawMark(_ mark: Mark, _ g: PlanCanvas, preview: Bool = false) {
        guard let first = mark.points.first else { return }
        let color = preview ? Theme.blue : Theme.ink
        switch mark.tool {
        case .rectangle, .ellipse:
            guard preview else { return }
            let path = mark.tool == .rectangle ? Path(mark.bounds) : Path(ellipseIn: mark.bounds)
            g.stroke(path, color: color, style: StrokeStyle(lineWidth: 2.6, dash: preview ? [5, 3] : []))
        case .wall, .split:
            guard preview else { return }
            stroke(g, mark.points, color: color, width: 2.6, dash: preview ? [5, 3] : [])
        case .route:
            route(g, mark.routePaths, multiplier: mark.effectiveRouteMultiplier)
        case .equipment:
            let path = Path(mark.bounds)
            if mode == .evacuation { g.fill(path, color: Theme.equipment) }
            g.stroke(path, color: mode == .risk ? Theme.ink : Theme.equipmentEdge,
                     style: StrokeStyle(lineWidth: 1.6, dash: preview || mode == .risk ? [5, 3] : []))
        case .leader:
            stroke(g, mark.points, color: color, width: mark.wallWidth ?? 1.45)
            g.fill(Path(ellipseIn: CGRect(x: first.x - 2.6, y: first.y - 2.6, width: 5.2, height: 5.2)), color: color)
        case .door, .doubleDoor, .window:
            var fixture = g
            let center = project.attachedPoint(for: mark) ?? first
            fixture.translateBy(x: center.x, y: center.y)
            let style = project.fixtureStyle(for: mark)
            fixture.rotate(by: .radians(style.radians))
            if style.reversed { fixture.scaleBy(x: 1, y: -1) }
            if mark.tool.isDoor { door(fixture, length: style.length, double: mark.tool == .doubleDoor) }
            else { window(fixture, length: style.length) }
        case .stairs, .elevator:
            guard let pose = mark.symbolPose else { return }
            var local = g
            local.translateBy(x: pose.center.x, y: pose.center.y)
            local.rotate(by: .degrees(pose.angle))
            if mark.tool == .stairs {
                if preview { local.opacity = 0.72 }
                stairs(local, rect: pose.localRect)
            } else {
                ElevatorSymbol.draw(local, in: pose.localRect, outline: color)
            }
        case .northArrow:
            guard let pose = mark.symbolPose else { return }
            var local = g
            local.translateBy(x: pose.center.x, y: pose.center.y)
            local.rotate(by: .degrees(pose.angle))
            if preview { local.opacity = 0.72 }
            NorthArrowSymbol.draw(local, in: pose.localRect)
        case .label:
            drawLabel(mark, g)
        case .riskSign:
            var local = g
            local.translateBy(x: first.x, y: first.y)
            local.rotate(by: .degrees(-project.angle))
            if preview { local.opacity = 0.68 }
            for (id, position) in mark.safetySignPlacements {
                let cell = CGRect(x: position.x - mark.height, y: position.y - mark.height,
                                  width: mark.height * 2, height: mark.height * 2)
                if let image = SafetySignLibrary.shared.image(for: id) {
                    let factor = min(cell.width / image.size.width, cell.height / image.size.height)
                    let size = CGSize(width: image.size.width * factor, height: image.size.height * factor)
                    let imageFrame = CGRect(x: cell.midX - size.width / 2, y: cell.midY - size.height / 2,
                                            width: size.width, height: size.height)
                    local.fill(Path(imageFrame), color: .white)
                    local.image(image, in: imageFrame)
                } else {
                    local.stroke(Path(cell), color: mode.accent, lineWidth: 1)
                    words(local, "?", position.x, position.y, 12, anchor: .center, color: mode.accent)
                }
            }
        case .signGroup, .exit, .extinguisher, .hydrant, .firstAid, .alarm, .assembly:
            var group = g
            group.translateBy(x: first.x, y: first.y)
            group.rotate(by: .degrees(-project.angle))
            for (item, position) in mark.symbolPlacements(at: project.angle) {
                facilitySign(group, item, at: position, angle: project.angle)
            }
        case .you:
            var upright = g
            upright.translateBy(x: first.x, y: first.y)
            upright.rotate(by: .degrees(-project.angle))
            let signWidth = CGFloat(mark.height) * 2
            badge(upright, mark.tool, .zero, size: signWidth)
            upright.scaleBy(x: mark.positionLabelScale, y: mark.positionLabelScale)
            upright.fill(Path(roundedRect: Mark.positionLabelBounds, cornerRadius: 3),
                         color: mode.positionColor)
            words(upright, "您在此", 0, Mark.positionLabelBounds.midY, 10, anchor: .center,
                  color: .white, weight: .bold)
        default:
            break
        }
    }

    private func facilitySign(_ g: PlanCanvas, _ item: FacilitySign, at center: CGPoint, angle: Double) {
        var local = g
        local.translateBy(x: center.x, y: center.y)
        let arrow = item.arrowFrame(at: angle).map { ($0, item.arrowDirection.radians(inViewAt: angle)) }
        FireSymbol.draw(item.tool, in: item.face, context: local, arrow: arrow)
    }

    private func drawLabel(_ mark: Mark, _ context: PlanCanvas, clippedTo path: Path? = nil, lightText: Bool = false) {
        var g = context
        if let path { g.clip(to: path) }
        let center = mark.labelCenter
        let units = 1 / paper.millimetersPerPageUnit(for: project.paper)
        let size = mark.textHeight == nil ? mark.labelHeight * 2 : mark.labelHeight * units
        uprightText(g, mark.labelValue, center.x, center.y, size, color: lightText ? .white : Theme.ink)
    }

    private func route(_ g: PlanCanvas, _ paths: [[CGPoint]], multiplier: CGFloat) {
        let channel = Path(Mark.routeCenterline(paths))
        guard !channel.isEmpty else { return }
        g.stroke(channel, color: Theme.route, style: StrokeStyle(lineWidth: Mark.mediumRouteWidth * multiplier,
                                                                lineCap: .round, lineJoin: .round))
        for points in paths {
            for (a, b) in zip(points, points.dropFirst()) {
                let length = a.distance(to: b)
                guard length >= 6 else { continue }
                let count = min(20, max(1, Int((length / 62).rounded())))
                for i in 0..<count {
                    let point = a.interpolate(to: b, at: (CGFloat(i) + 0.5) / CGFloat(count))
                    arrow(g, point, radians: atan2(b.y - a.y, b.x - a.x), width: 19 * multiplier)
                }
            }
        }
    }

    private func arrow(_ g: PlanCanvas, _ center: CGPoint, radians: CGFloat, width: CGFloat) {
        // 公有领域类型 D 矢量轮廓。来源见源码说明。
        let polygon: [(CGFloat, CGFloat)] = [
            (92.5,0),(36.25,0),(91.783,51.996),(0,51.996),(0,94.997),
            (91.791,94.997),(36.25,147),(92.5,147),(171,73.5)
        ]
        var local = g
        local.translateBy(x: center.x, y: center.y)
        local.rotate(by: .radians(radians))
        local.scaleBy(x: width / 171, y: width / 171)
        local.translateBy(x: -85.5, y: -73.5)
        var path = Path()
        path.addLines(polygon.map { CGPoint(x: $0.0, y: $0.1) })
        path.closeSubpath()
        local.fill(path, color: Theme.green)
    }

    private func badge(_ g: PlanCanvas, _ tool: Tool, _ center: CGPoint, size: CGFloat) {
        let rect = CGRect(x: center.x - size / 2, y: center.y - size / 2, width: size, height: size)
        if tool == .you {
            g.fill(Path(ellipseIn: rect.insetBy(dx: size * 0.13, dy: size * 0.13)), color: mode.positionColor)
            g.stroke(Path(ellipseIn: rect.insetBy(dx: size * 0.13, dy: size * 0.13)), color: .white, lineWidth: 1.5)
        } else {
            FireSymbol.draw(tool, in: rect, context: g)
        }
    }

    private func door(_ g: PlanCanvas, length: CGFloat, double: Bool) {
        let half = length / 2
        let reach = length * (double ? 0.48 : 0.92)
        let end = double ? 0 : half
        func leaf(_ side: PlanCanvas) {
            line(side, [(-half, 0), (-half, -reach)], color: Theme.ink, width: 1.2)
            var arc = Path()
            arc.move(to: CGPoint(x: -half, y: -reach))
            arc.addQuadCurve(to: CGPoint(x: end, y: 0),
                             control: CGPoint(x: end * 0.9, y: -reach))
            side.stroke(arc, color: Theme.muted, lineWidth: 1.05)
        }
        leaf(g)
        if double {
            var opposite = g
            opposite.scaleBy(x: -1, y: 1)
            leaf(opposite)
        }
    }

    private func window(_ g: PlanCanvas, length: CGFloat) {
        let half = length / 2
        line(g, [(-half, -1.1), (half, -1.1)], color: Theme.muted, width: 0.9)
        line(g, [(-half, 1.1), (half, 1.1)], color: Theme.muted, width: 0.9)
    }

    private func stairs(_ g: PlanCanvas, rect: CGRect) {
        fill(g, rect, Theme.ruler)
        g.stroke(Path(rect), color: Theme.muted, lineWidth: 1)
        let intervals = Int((rect.height / 4.5).rounded().clamped(to: 2...400))
        for index in 1..<intervals {
            let y = rect.minY + rect.height * CGFloat(index) / CGFloat(intervals)
            line(g, [(rect.minX,y),(rect.maxX,y)], color: Theme.muted, width: 0.9)
        }
        line(g, [(rect.midX, rect.minY), (rect.midX, rect.maxY)], color: Theme.muted, width: 1)
        let head = min(3.4, rect.width / 8, rect.height / 6)
        let margin = min(rect.height / 4, max(2, head * 1.5))
        let top = rect.minY + margin
        let bottom = rect.maxY - margin
        for (x, start, tip) in [(rect.minX + rect.width / 4, bottom, top),
                                (rect.maxX - rect.width / 4, top, bottom)] {
            let wing = tip + (start > tip ? head : -head)
            var arrow = Path()
            arrow.move(to: CGPoint(x: x, y: start))
            arrow.addLine(to: CGPoint(x: x, y: tip))
            arrow.move(to: CGPoint(x: x - head, y: wing))
            arrow.addLine(to: CGPoint(x: x, y: tip))
            arrow.addLine(to: CGPoint(x: x + head, y: wing))
            g.stroke(arrow, color: Theme.ink, style: StrokeStyle(lineWidth: min(1.2, head * 0.7),
                                                                  lineCap: .round, lineJoin: .round))
        }
    }

    private func uprightText(_ g: PlanCanvas, _ title: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat, color: Color = Theme.ink) {
        var text = g
        text.translateBy(x: x, y: y)
        text.rotate(by: .degrees(-project.angle))
        words(text, title, 0, 0, size, anchor: .center, color: color, weight: .semibold)
    }

    private func words(_ g: PlanCanvas, _ value: String, _ x: CGFloat, _ y: CGFloat, _ size: CGFloat,
                       anchor: UnitPoint = .leading, color: Color = Theme.ink, weight: Font.Weight = .regular) {
        g.text(value, at: CGPoint(x: x, y: y), size: size, anchor: anchor, color: color, weight: weight)
    }

    private func line(_ g: PlanCanvas, _ points: [(CGFloat, CGFloat)], color: Color = Theme.ink, width: CGFloat = 1.35) {
        stroke(g, points.map { CGPoint(x: $0.0, y: $0.1) }, color: color, width: width)
    }

    private func stroke(_ g: PlanCanvas, _ points: [CGPoint], color: Color, width: CGFloat, dash: [CGFloat] = [], cap: CGLineCap = .round) {
        var path = Path()
        path.addLines(points)
        g.stroke(path, color: color, style: StrokeStyle(lineWidth: width, lineCap: cap, lineJoin: .round, dash: dash))
    }

    private func fill(_ g: PlanCanvas, _ rect: CGRect, _ color: Color) {
        g.fill(Path(rect), color: color)
    }

    private func outline(_ g: PlanCanvas, _ rect: CGRect) {
        g.stroke(Path(rect), color: Theme.warning, style: StrokeStyle(lineWidth: 2, dash: [5, 4]))
    }
}

enum NorthArrowSymbol {
    static func draw(_ canvas: PlanCanvas, in rect: CGRect) {
        var artwork = canvas
        artwork.translateBy(x: rect.midX, y: rect.midY)
        artwork.scaleBy(x: rect.width / 22, y: rect.height / 38)
        let ink = Color(red: 33 / 255, green: 56 / 255, blue: 46 / 255)

        var north = Path()
        north.addLines([CGPoint(x: -3, y: -11), CGPoint(x: -3, y: -18),
                        CGPoint(x: 3, y: -11), CGPoint(x: 3, y: -18)])
        artwork.stroke(north, color: ink, style: StrokeStyle(lineWidth: 1.3, lineCap: .round, lineJoin: .round))

        let tip = CGPoint(x: 0, y: -8)
        let left = CGPoint(x: -10, y: 18)
        let notch = CGPoint(x: 0, y: 12)
        var face = Path()
        face.addLines([tip, left, notch, CGPoint(x: 10, y: 18)])
        face.closeSubpath()
        artwork.fill(face, color: .white)
        artwork.stroke(face, color: ink, style: StrokeStyle(lineWidth: 1.1, lineJoin: .round))

        var shadedHalf = Path()
        shadedHalf.addLines([tip, left, notch])
        shadedHalf.closeSubpath()
        artwork.fill(shadedHalf, color: ink)
    }
}
