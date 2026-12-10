import AppKit
import SwiftUI

enum ClipboardCommand: String {
    case copy = "c", paste = "v", cut = "x"

    var title: String {
        switch self {
        case .copy: "复制"
        case .paste: "粘贴"
        case .cut: "剪切"
        }
    }

    init?(selector: Selector) {
        switch NSStringFromSelector(selector) {
        case "copy:": self = .copy
        case "paste:": self = .paste
        case "cut:": self = .cut
        default: return nil
        }
    }
}

struct ElementClipboard: Codable {
    static let vectorType = NSPasteboard.PasteboardType("org.evacsketch.elements-json")

    let version: Int
    let id: UUID
    let workspaceID: UUID
    let sheetID: UUID
    let marks: [Mark]

    @MainActor
    func write(to pasteboard: NSPasteboard, source: Project, isOverview: Bool, mode: PlanMode) throws -> Bool {
        let vector = try JSONEncoder().encode(self)
        var artwork = source
        artwork.marks = marks
        artwork.wallRiskFills = nil
        let onlyReferences = marks.allSatisfy { $0.tool == .route && $0.riskLevel == nil }
        let imageMode = onlyReferences ? PlanMode.evacuation : mode
        let png = try ElementImage(project: artwork, isOverview: isOverview, mode: imageMode).pngData()
        let item = NSPasteboardItem()
        guard item.setData(png, forType: .png), item.setData(vector, forType: Self.vectorType) else { return false }
        pasteboard.clearContents()
        return pasteboard.writeObjects([item])
    }

    static func read(from pasteboard: NSPasteboard) -> ElementClipboard? {
        guard let data = pasteboard.data(forType: vectorType), data.count <= 64 * 1024 * 1024,
              let clip = try? JSONDecoder().decode(Self.self, from: data), (1...7).contains(clip.version), !clip.marks.isEmpty,
              clip.marks.allSatisfy({ ![.select, .merge, .cut, .erase, .measure, .riskFill].contains($0.tool) }),
              Set(clip.marks.map(\.id)).count == clip.marks.count else { return nil }
        let project = Project(marks: clip.marks)
        guard project.safeToOpen() else { return nil }
        let marksByID = Dictionary(uniqueKeysWithValues: clip.marks.map { ($0.id, $0) })
        guard clip.marks.allSatisfy({ mark in
            guard let anchor = mark.anchor else { return true }
            guard mark.tool.needsWall, let owner = marksByID[anchor.key.owner] else { return false }
            return project.wallCurves(for: owner).indices.contains(anchor.key.edge)
        }) else { return nil }
        return clip
    }

    func relocated(by offset: CGPoint) -> [Mark] {
        let ids = Dictionary(uniqueKeysWithValues: marks.map { ($0.id, UUID()) })
        return marks.map { mark in
            var pasted = mark.shifted(by: offset)
            pasted.id = ids[mark.id]!
            if let anchor = mark.anchor, let owner = ids[anchor.key.owner] {
                pasted.anchor = WallAnchor(key: WallKey(owner: owner, edge: anchor.key.edge), position: anchor.position,
                                           length: anchor.length, reversed: anchor.reversed)
            }
            return pasted
        }
    }
}

extension Project {
    func clipboardMarks(for selections: [Selection]) -> [Mark] {
        let chosen = Dictionary(selections.map { ($0.owner, $0) }, uniquingKeysWith: { first, _ in first })
        let fullOwners = Set(chosen.compactMap { entry -> UUID? in
            if case .mark(let id) = entry.value { return id }
            return nil
        })
        let pieces = Dictionary(grouping: wallParts().filter { chosen[$0.key.owner] != nil }, by: \.key.owner)
        return marks.compactMap { mark in
            guard let selected = chosen[mark.id] else { return nil }
            if case .wall(let wall) = selected {
                guard let part = pieces[mark.id]?.first(where: { $0.key == wall.key && $0.span.contains(wall.position) }),
                      case .line = part.curve else { return nil }
                let points = [part.curve.point(part.span.lowerBound), part.curve.point(part.span.upperBound)]
                return Mark(id: mark.id, tool: .wall, points: points, wallWidth: part.width)
            }
            if mark.tool.needsWall, let source = mark.anchor,
               (!fullOwners.contains(source.key.owner) || curve(for: source.key) == nil) {
                return detachedFixture(mark)
            }
            return mark
        }
    }
}

@MainActor
private struct ElementImage {
    let project: Project
    let isOverview: Bool
    let mode: PlanMode

    private func draw(_ context: PlanCanvas) {
        var layer = context
        layer.rotate(by: .degrees(project.angle))
        PaperView(project: project, mode: mode).drawArtwork(layer, walls: project.wallParts())
    }

    func pngData() throws -> Data {
        let measurement = DrawingBounds()
        draw(PlanCanvas(measuring: measurement))
        let bounds = measurement.rect
        guard !bounds.isEmpty, bounds.width.isFinite, bounds.height.isFinite else { throw ProjectFileError.invalidPNG }
        let paper = PaperGeometry(portrait: project.portrait, isOverview: isOverview, mode: mode)
        let dotsPerMillimeter: CGFloat = 300 / 25.4
        let natural = paper.millimetersPerPageUnit(for: project.paper) * paper.detailGeometry(angle: project.angle).fit * dotsPerMillimeter
        // Allow a full A0 selection at print resolution, with a ceiling for art extending off the paper.
        let largest = Paper.a0.landscape
        let maxEdge = ceil(largest.width * dotsPerMillimeter)
        let maxArea = maxEdge * ceil(largest.height * dotsPerMillimeter)
        let pixelsPerUnit = min(natural, maxEdge / max(bounds.width, bounds.height),
                                sqrt(maxArea / (bounds.width * bounds.height)))
        let crop = bounds.insetBy(dx: -2 / pixelsPerUnit, dy: -2 / pixelsPerUnit)
        let size = CGSize(width: ceil(crop.width * pixelsPerUnit), height: ceil(crop.height * pixelsPerUnit))
        let view = Canvas { context, _ in
            var layer = PlanCanvas(context)
            layer.scaleBy(x: pixelsPerUnit, y: pixelsPerUnit)
            layer.translateBy(x: -crop.minX, y: -crop.minY)
            draw(layer)
        }
        .frame(width: size.width, height: size.height)
        .environment(\.colorScheme, .light)
        let renderer = ImageRenderer(content: view)
        renderer.proposedSize = ProposedViewSize(size)
        guard let bitmap = renderer.cgImage else { throw ProjectFileError.invalidPNG }
        return try PlanPNG.data(for: bitmap)
    }
}

@MainActor
extension Workspace {
    func canUseClipboard(_ command: ClipboardCommand, pasteboard: NSPasteboard = .general) -> Bool {
        switch command {
        case .copy, .cut: !selections.isEmpty && group != .base
        case .paste: pasteboard.availableType(from: [ElementClipboard.vectorType]) != nil
        }
    }

    @discardableResult
    func useClipboard(_ command: ClipboardCommand, pasteboard: NSPasteboard = .general) -> Bool {
        guard canUseClipboard(command, pasteboard: pasteboard) else { return false }
        if command == .paste { return pasteElements(from: pasteboard) }
        let source = bookForSaving.activeSheet.snapshot.project
        let marks = source.clipboardMarks(for: selections).filter { $0.tool.visible(in: mode) }
        guard !marks.isEmpty else { return false }
        guard Project(marks: marks).safeToOpen() else {
            status = "选中图元超出可复制范围"
            return true
        }
        let version: Int
        if marks.contains(where: \.hasRouteRisk) {
            version = 7
        } else if marks.contains(where: { $0.tool == .northArrow || $0.customRouteMultiplier != nil }) {
            version = 6
        } else if marks.contains(where: { $0.routeWeight == .extraThin }) {
            version = 5
        } else if marks.contains(where: \.hasExitArrow) {
            version = 4
        } else if marks.contains(where: { $0.tool == .riskSign || $0.riskLevel != nil }) {
            version = 3
        } else {
            version = marks.contains { $0.routeBranches != nil } ? 2 : 1
        }
        let clip = ElementClipboard(version: version, id: UUID(), workspaceID: clipboardWorkspaceID, sheetID: activeSheetID, marks: marks)
        do {
            guard try clip.write(to: pasteboard, source: source, isOverview: isOverview, mode: mode) else {
                status = "无法写入剪贴板"
                return true
            }
        } catch {
            status = "无法生成剪贴板图像，图元保留在当前页"
            return true
        }
        if command == .cut { deleteSelection(cutting: true) }
        else { status = "已复制 \(marks.count) 个图元" }
        return true
    }

    private func pasteElements(from pasteboard: NSPasteboard) -> Bool {
        guard let clip = ElementClipboard.read(from: pasteboard) else {
            status = "剪贴板中的安疏图图元无法读取"
            return true
        }
        let hasSafetySigns = clip.marks.contains { $0.tool == .riskSign }
        if hasSafetySigns && mode != .risk {
            guard !book.evacuations.isEmpty else { status = "请先新建楼层图纸"; return true }
            setMode(.risk)
        }
        let layout = PaperGeometry(portrait: project.portrait, isOverview: isOverview, mode: mode)
        let projection = layout.detailGeometry(angle: project.angle)
        var preview = project
        preview.marks = clip.marks
        preview.wallRiskFills = nil
        let plan = PaperView(project: preview, showGuides: true, isOverview: isOverview, mode: mode)
        let measurement = DrawingBounds()
        plan.drawArtwork(plan.detailCanvas(PlanCanvas(measuring: measurement)), walls: preview.wallParts())
        let bounds = measurement.rect
        guard !bounds.isEmpty else { return true }
        let sameSheet = clip.workspaceID == clipboardWorkspaceID && clip.sheetID == activeSheetID
        let count = lastElementPaste?.clipID == clip.id && lastElementPaste?.sheetID == activeSheetID
            ? (lastElementPaste?.count ?? 0) + 1 : 1
        let shift = sameSheet ? 5 * CGFloat(count) / layout.millimetersPerPageUnit(for: project.paper) : 0
        let placedBounds = bounds.offsetBy(dx: shift, dy: shift)
        let offset: CGPoint
        if layout.drawingBounds.contains(placedBounds) {
            offset = projection.logicalPoint(from: CGPoint(x: shift, y: shift)) - projection.logicalPoint(from: .zero)
        } else {
            let center = CGPoint(x: layout.drawingBounds.midX, y: layout.drawingBounds.midY)
            let target = projection.logicalPoint(from: center, zoom: zoom, pan: pan)
            offset = target - projection.logicalPoint(from: CGPoint(x: bounds.midX, y: bounds.midY))
        }
        let marks = clip.relocated(by: offset)
        guard Project(marks: marks).safeToOpen(), project.marks.count <= 100_000 - marks.count else {
            status = "图元超出可编辑范围"
            return true
        }
        if group == .base { group = .architecture }
        choose(.select)
        update(status: "已粘贴 \(marks.count) 个图元 · 可撤销") { $0.marks.append(contentsOf: marks) }
        let insertedWalls = Dictionary(grouping: Project(marks: marks).wallParts(), by: \.key.owner)
        selections = marks.filter { $0.tool.visible(in: mode) }.map { mark in
            if !mark.tool.isRoom, let parts = insertedWalls[mark.id], parts.count == 1, let part = parts.first {
                return .wall(WallSelection(key: part.key, position: (part.span.lowerBound + part.span.upperBound) / 2))
            }
            return .mark(mark.id)
        }
        lastElementPaste = (clip.id, activeSheetID, count)
        return true
    }
}
