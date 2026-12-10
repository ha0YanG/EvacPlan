import AppKit
import SwiftUI

struct SnapFeedbackLatch {
    private var wasSnapped = false

    mutating func enteredSnap(_ snapped: Bool) -> Bool {
        defer { wasSnapped = snapped }
        return snapped && !wasSnapped
    }
}

@MainActor
struct DrawingStage: View {
    @ObservedObject var workspace: Workspace
    var performSnapFeedback: () -> Void = {
        NSHapticFeedbackManager.defaultPerformer.perform(.alignment, performanceTime: .now)
    }
    var elementPasteboard: NSPasteboard = .general

    @State private var feedbackLatch = SnapFeedbackLatch()
    @State private var pointSnapHasTarget = false
    @State private var ghost: Mark?
    @State private var snapIndicator: CGPoint?
    @State private var cutPreview: WallHit?
    @State private var routePreview: CGPoint?
    @State private var interaction: Session?
    @State private var moved: Project?
    @State private var alignmentGuides: [[CGPoint]] = []
    @State private var smartGuides: [SmartAlignment.Guide] = []
    @State private var alignmentTargets: [CGRect]?
    @State private var startingAlignmentFrame: CGRect?
    @State private var posed: BasePose?
    @State private var selectionBox: CGRect?
    @State private var overviewSelectionBox: CGRect?
    private var detailOnly: Bool { workspace.detailOnly }

    private enum Session {
        case draw(CGPoint)
        case divide(WallHit)
        case select([Selection], CGPoint, UUID)
        case marquee(CGPoint, adding: Bool)
        case highlightOverview(CGPoint)
        case equipment(UUID, BasePose, Int, CGPoint)
        case symbol(Mark, BasePose, BaseOperation, CGPoint)
        case roomResize(UUID, CGRect, RoomResizeHandle, CGPoint)
        case wallEndpoint(UUID, Int, CGPoint, CGPoint)
        case base(BasePose, BaseOperation, CGPoint)
        case pan(CGPoint, CGPoint)
        case click
    }

    private var isEditingBase: Bool {
        workspace.group == .base && workspace.tool == .select && workspace.project.referenceVisible &&
            workspace.project.basePose?.frozen == false
    }

    private var displayedProject: Project {
        if let moved { return moved }
        var project = workspace.project
        if let posed { project.basePose = posed }
        return project
    }

    private let rulerWidth: CGFloat = 30
    private let rulerHeight: CGFloat = 24
    private let padding: CGFloat = 23
    private var paperGeometry: PaperGeometry {
        PaperGeometry(portrait: workspace.project.portrait, isOverview: workspace.isOverview, mode: workspace.mode)
    }

    var body: some View {
        GeometryReader { geometry in
            let area = geometry.size
            let physical = workspace.project.paper.dimensions(portrait: workspace.project.portrait)
            let aspect = physical.width / physical.height
            let availableWidth = max(1, area.width - rulerWidth - padding * 2)
            let availableHeight = max(1, area.height - rulerHeight - padding * 2 - 39)
            let width = min(availableWidth, availableHeight * aspect)
            let page = CGSize(width: width, height: width / aspect)
            let x = rulerWidth + (area.width - rulerWidth - page.width) / 2
            let y = rulerHeight + (area.height - rulerHeight - 39 - page.height) / 2
            ZStack(alignment: .bottomTrailing) {
                if detailOnly {
                    focusedPage(in: area)
                } else {
                    ZStack(alignment: .topLeading) {
                        Rulers(origin: CGPoint(x: x, y: y), page: page, physical: physical,
                               width: rulerWidth, height: rulerHeight, mode: workspace.mode)
                        pageView(page).offset(x: x, y: y)
                    }
                }
                zoomBar
            }
        }
        .onChange(of: workspace.tool) { _, _ in
            clearPreview()
            _ = feedbackLatch.enteredSnap(false)
        }
        .onChange(of: workspace.group) { _, _ in clearPreview() }
        .onChange(of: detailOnly) { _, _ in clearPreview() }
        .onChange(of: workspace.mode) { _, _ in clearPreview(); _ = feedbackLatch.enteredSnap(false) }
        .onChange(of: workspace.project.angle) { _, _ in workspace.pan = .zero }
        .onChange(of: workspace.project.portrait) { _, _ in
            clearPreview()
            workspace.pan = .zero
            _ = feedbackLatch.enteredSnap(false)
        }
    }

    private func focusedPage(in area: CGSize) -> some View {
        let paper = paperGeometry
        let drawing = paper.drawingBounds
        let margin: CGFloat = 14
        let height = max(1, area.height - 42)
        let factor = max(0.001, min((area.width - 2 * margin) / drawing.width, (height - 2 * margin) / drawing.height))
        let page = CGSize(width: paper.size.width * factor, height: paper.size.height * factor)
        let origin = CGPoint(x: area.width / 2 - drawing.midX * factor, y: height / 2 - drawing.midY * factor)
        return pageView(page, viewport: area, paperOrigin: origin).clipped()
    }

    private func pageView(_ size: CGSize, viewport: CGSize? = nil, paperOrigin: CGPoint = .zero) -> some View {
        let visible = viewport ?? size
        let sheetID = workspace.activeSheetID
        return (detailOnly ? workspace.mode.stageColor : Color.clear)
            .frame(width: visible.width, height: visible.height)
            .overlay(alignment: .topLeading) {
                PaperView(project: displayedProject, reference: workspace.reference, draft: workspace.draft,
                          activeTool: workspace.tool, ghost: ghost, highlighted: workspace.highlighted,
                          selections: workspace.group == .base ? [] : workspace.selections,
                          cutStart: workspace.cutStart, cutPreview: cutPreview, snapPoint: snapIndicator,
                          editBase: isEditingBase, zoom: workspace.zoom, pan: workspace.pan, showGuides: true,
                          routePreview: routePreview, routeWeight: workspace.routeWeight,
                          customRouteMultiplier: workspace.customRouteMultiplier, divideStart: workspace.divideStart,
                          alignmentGuides: alignmentGuides, smartGuides: smartGuides,
                          detailOnly: detailOnly, selectionBox: selectionBox,
                          isOverview: workspace.isOverview,
                          overviewArtwork: workspace.isOverview || workspace.mode == .risk ? nil : workspace.overviewArtwork,
                          overviewHighlight: workspace.overviewHighlight, overviewSelectionBox: overviewSelectionBox, mode: workspace.mode,
                          wallArtwork: moved.map { WallArtwork($0.wallParts()) } ?? workspace.wallArtwork)
                    .frame(width: size.width, height: size.height)
                    .shadow(color: Theme.ink.opacity(0.16), radius: 10, x: 0, y: 6)
                    .offset(x: paperOrigin.x, y: paperOrigin.y)
                    .allowsHitTesting(false)
            }
            // The host NSView must fit the viewport, even where the visual page overflows it.
            .overlay {
                PaperPointer(crosshair: workspace.tool != .select,
                             respond: { phase, point, modifiers in
                                 handlePointer(phase, at: point - paperOrigin, modifiers: modifiers, size: size)
                             },
                             scroll: { delta, point, precise in
                                 if precise { panBy(delta, at: point - paperOrigin, on: size) }
                                 else { zoomBy(exp(delta.y * 0.045), at: point - paperOrigin, on: size) }
                             },
                             magnify: { delta, point in zoomBy(max(0.01, 1 + delta), at: point - paperOrigin, on: size) },
                             keyPressed: handleKey,
                             canUseClipboard: { workspace.canUseClipboard($0, pasteboard: elementPasteboard) },
                             clipboard: { workspace.useClipboard($0, pasteboard: elementPasteboard) },
                             contextMenu: { canvasMenu(at: $0 - paperOrigin, size: size) })
            }
            .overlay(alignment: .topLeading) {
                if let id = workspace.editingMark, let mark = workspace.project.marks.first(where: { $0.id == id }) {
                    let pos = pagePoint(mark.labelCenter, size: size) + paperOrigin
                    InlineTextInput(text: $workspace.editingMarkText, isConfirmingDeparture: { workspace.isConfirmingDeparture }, onCommit: { text in
                        if workspace.activeSheetID == sheetID { workspace.setText(text, for: id) }
                    }, onCancel: {
                        if workspace.activeSheetID == sheetID { workspace.editingMark = nil }
                    })
                        .id(id)
                        .position(x: pos.x.clamped(to: 84...max(84, visible.width - 84)),
                                  y: pos.y.clamped(to: 16...max(16, visible.height - 16)))
                }
            }
    }

    private func canvasMenu(at point: CGPoint, size: CGSize) -> [CanvasMenuEntry] {
        let selecting = workspace.tool == .select
        guard workspace.group != .base, size.width > 0, size.height > 0,
              selecting || (workspace.tool == .route && workspace.draft.isEmpty) else { return [] }
        let paper = paperGeometry
        let location = CGPoint(x: point.x * paper.size.width / size.width, y: point.y * paper.size.height / size.height)
        guard paper.drawingBounds.contains(location) else { return [] }
        let angle = workspace.project.angle
        let raw = paper.logicalPoint(from: location, angle: angle, zoom: workspace.zoom, pan: workspace.pan)
        let tolerance = 8 * paper.size.width / (size.width * paper.detailGeometry(angle: angle).fit * workspace.zoom)
        if workspace.mode == .risk, workspace.project.hitSafetySign(at: raw, tolerance: tolerance)?.safetySigns?.count ?? 0 > 1 {
            return []
        }
        let hit = workspace.visibleProject.pick(at: raw, tolerance: tolerance)
        if selecting, let hit, !workspace.selections.contains(where: { $0.owner == hit.owner }) {
            workspace.select(hit)
        }
        var entries = selecting ? [ClipboardCommand.cut, .copy, .paste].map { command in
            CanvasMenuEntry(title: command.title, key: command.rawValue,
                            enabled: workspace.canUseClipboard(command, pasteboard: elementPasteboard)) {
                workspace.useClipboard(command, pasteboard: elementPasteboard)
            }
        } : []
        if workspace.mode == .evacuation, case .mark(let id) = hit,
           workspace.project.marks.contains(where: { $0.id == id && $0.tool == .route }) {
            entries.append(CanvasMenuEntry(title: "路线反向", key: "", enabled: true) {
                workspace.reverseRoute(id)
            })
        }
        if selecting, workspace.project.hitFacility(at: raw, tolerance: tolerance)?.tool == .signGroup {
            entries.append(CanvasMenuEntry(title: "切换消防设施排列", key: "", enabled: true) {
                workspace.rightClick(at: raw, tolerance: tolerance)
            })
        }
        return entries
    }

    private var zoomBar: some View {
        let title = workspace.isOverview ? "总图" : "详图"
        return HStack(spacing: 4) {
            zoomButton("缩小" + title, "minus") { setZoom(workspace.zoom / 1.19) }
            Text("\(title) \(Int((workspace.zoom * 100).rounded()))%")
                .font(.caption).monospacedDigit().frame(minWidth: 65)
            zoomButton("放大" + title, "plus") { setZoom(workspace.zoom * 1.19) }
            zoomButton("重置" + title + "视图", "arrow.up.left.and.down.right.magnifyingglass") {
                setZoom(1)
                workspace.pan = .zero
            }
        }
        .padding(4)
        .background(.white, in: RoundedRectangle(cornerRadius: 7))
        .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(workspace.mode.border))
        .padding(11)
        .help("缩放" + title + "。放大后可滚动或按住空格拖动平移。")
    }

    private func pagePoint(_ point: CGPoint, size: CGSize) -> CGPoint {
        let paper = paperGeometry
        let at = paper.paperPoint(from: point, angle: workspace.project.angle, zoom: workspace.zoom, pan: workspace.pan)
        return CGPoint(x: at.x * size.width / paper.size.width, y: at.y * size.height / paper.size.height)
    }

    private func handlePointer(_ phase: PointerPhase, at point: CGPoint, modifiers: PointerModifiers, size: CGSize) {
        let paper = paperGeometry
        guard size.width > 0, size.height > 0 else { return }
        let layoutPoint = sheetPoint(fromView: point, size: size)
        let raw = paper.logicalPoint(from: layoutPoint, angle: workspace.project.angle, zoom: workspace.zoom, pan: workspace.pan)
        let sheetUnitsPerPoint = paper.size.width / size.width
        let fit = paper.detailGeometry(angle: workspace.project.angle).fit
        let tolerance = 8 * sheetUnitsPerPoint / (fit * workspace.zoom)
        let dragThreshold = 3 * sheetUnitsPerPoint
        let inside = paper.drawingBounds.contains(layoutPoint)
        let baseArea = paper.drawingBounds.insetBy(dx: 0, dy: -24).contains(layoutPoint)

        defer { updateSnapFeedback() }
        switch phase {
        case .begin:
            clearPreview()
            if modifiers.pan && inside {
                interaction = .pan(layoutPoint, workspace.pan)
            } else if !detailOnly, workspace.mode == .evacuation, !workspace.isOverview, workspace.tool == .select, workspace.group != .base,
                      paper.overviewFrame.contains(layoutPoint), !modifiers.pan {
                if workspace.overviewArtwork.hasGraphics { interaction = .highlightOverview(layoutPoint) }
                else { workspace.status = "请先在共用总平面图页绘制厂区图形" }
            } else if baseArea, isEditingBase, let pose = workspace.project.basePose,
                      let operation = pose.operation(at: raw, tolerance: tolerance) {
                interaction = .base(pose, operation, raw)
            } else if baseArea, !modifiers.add, workspace.tool == .select, workspace.group != .base,
                      let item = workspace.selectedMarks.first, workspace.selections.count == 1,
                      let pose = item.symbolPose, let operation = pose.operation(at: raw, tolerance: tolerance) {
                switch operation {
                case .resize, .rotate: interaction = .symbol(item, pose, operation, raw)
                case .move: if inside { begin(at: raw, onSheet: layoutPoint, tolerance: tolerance, modifiers: modifiers) }
                }
            } else if inside {
                begin(at: raw, onSheet: layoutPoint, tolerance: tolerance, modifiers: modifiers)
            } else if workspace.tool == .select && !modifiers.add {
                workspace.selection = nil
            }
        case .change:
            switch interaction {
            case .draw(let start):
                let cursor = drawTarget(raw, from: start, shift: modifiers.shift, tolerance: tolerance)
                ghost = Mark(tool: workspace.tool, points: [start, cursor.point])
                showSnap(cursor)
            case .divide(let first):
                previewDivision(first, at: raw, shift: modifiers.shift, tolerance: tolerance)
            case .select(let chosen, let start, _):
                if raw.distance(to: start) > tolerance * 0.32 {
                    moved = moveEdit(chosen, from: start, to: raw, tolerance: tolerance,
                                     units: sheetUnitsPerPoint, modifiers: modifiers)?.project
                } else {
                    moved = nil
                    alignmentGuides = []
                    smartGuides = []
                }
            case .marquee(let start, _):
                if selectionBox != nil || layoutPoint.distance(to: start) >= dragThreshold {
                    selectionBox = marquee(from: start, to: layoutPoint, within: paper.drawingBounds)
                }
            case .highlightOverview(let start):
                overviewSelectionBox = marquee(from: start, to: layoutPoint, within: paper.overviewFrame)
            case .roomResize(let id, let bounds, let handle, let start):
                moved = resizeRoom(id, bounds: bounds, handle: handle, start: start, end: raw,
                                   units: sheetUnitsPerPoint, modifiers: modifiers)
            case .wallEndpoint(let id, let index, let start, let original):
                moved = resizeWall(id, index: index, start: start, original: original, end: raw,
                                   tolerance: tolerance, units: sheetUnitsPerPoint, modifiers: modifiers)
            case .equipment(let id, let pose, let index, let start):
                moved = resizeEquipment(id, pose: pose, index: index, start: start, end: raw,
                                        units: sheetUnitsPerPoint, modifiers: modifiers)
            case .symbol(let item, let pose, let operation, let start):
                moved = editSymbol(item, pose: pose, operation: operation, start: start, end: raw,
                                   units: sheetUnitsPerPoint, modifiers: modifiers)
            case .base(let pose, let operation, let start):
                posed = editBase(pose, operation: operation, start: start, end: raw,
                                 units: sheetUnitsPerPoint, modifiers: modifiers)
            case .pan(let start, let initial):
                workspace.pan = initial + (layoutPoint - start)
            case .click:
                updateHover(raw, inside: inside, shift: modifiers.shift, tolerance: tolerance)
            case nil: break
            }
        case .end(let clickCount):
            finish(at: raw, onSheet: layoutPoint, inside: inside, modifiers: modifiers, clickCount: clickCount,
                   tolerance: tolerance, dragThreshold: dragThreshold, units: sheetUnitsPerPoint)
            clearPreview()
            if workspace.tool == .route, inside { updateHover(raw, inside: true, shift: modifiers.shift, tolerance: tolerance) }
        case .hover:
            if interaction == nil { updateHover(raw, inside: inside, shift: modifiers.shift, tolerance: tolerance) }
        case .leave:
            if interaction == nil { clearPreview() }
        case .context:
            guard inside else { return }
            workspace.rightClick(at: raw, tolerance: tolerance)
            updateHover(raw, inside: true, shift: modifiers.shift, tolerance: tolerance)
        }
    }

    private func begin(at raw: CGPoint, onSheet sheet: CGPoint, tolerance: CGFloat, modifiers: PointerModifiers) {
        if workspace.tool == .select {
            guard workspace.group != .base else { return }
            if !modifiers.add, workspace.selections.count == 1, let room = workspace.selectedMarks.first, room.tool.isRoom,
               let handle = RoomResizeHandle.hit(raw, box: room.bounds, tolerance: tolerance * 0.78) {
                interaction = .roomResize(room.id, room.bounds, handle, raw)
                return
            }
            if !modifiers.add, let mark = workspace.selectedMarks.first, workspace.selections.count == 1,
               mark.tool == .equipment, let index = mark.bounds.vertices.firstIndex(where: { $0.distance(to: raw) <= tolerance }) {
                let pose = BasePose(center: mark.labelCenter, width: mark.bounds.width, height: mark.bounds.height)
                interaction = .equipment(mark.id, pose, index, raw)
                return
            }
            if !modifiers.add, let selection = workspace.selection, case .wall = selection,
               let mark = workspace.selectedMarks.first, [.wall, .split].contains(mark.tool),
               mark.points.count == 2, mark.cuts?.isEmpty != false,
               let index = mark.points.indices.min(by: { mark.points[$0].distance(to: raw) < mark.points[$1].distance(to: raw) }),
               mark.points[index].distance(to: raw) <= tolerance * 0.75 {
                interaction = .wallEndpoint(mark.id, index, raw, mark.points[index])
                return
            }
            if !modifiers.add, let hit = workspace.visibleProject.pick(at: raw, tolerance: tolerance) {
                workspace.select(hit, keepGroup: true)
                interaction = .select(workspace.selections, raw, hit.owner)
            } else {
                interaction = .marquee(sheet, adding: modifiers.add)
            }
        } else if workspace.tool == .split {
            if let first = workspace.divideStart {
                interaction = .click
                previewDivision(first, at: raw, shift: modifiers.shift, tolerance: tolerance)
            } else if let first = workspace.project.pickWall(at: raw, tolerance: tolerance) {
                interaction = .divide(first)
                showSnap(SnapResult(point: first.point, kind: .segment))
            } else { workspace.status = "请在墙体上选择分割起点" }
        } else if workspace.tool.isStroke {
            let first = workspace.visibleProject.snap(raw, tolerance: tolerance, options: workspace.snap)
            interaction = .draw(first.point)
            showSnap(first)
        } else {
            interaction = .click
            updateHover(raw, inside: true, shift: modifiers.shift, tolerance: tolerance)
        }
    }

    private func finish(at raw: CGPoint, onSheet sheet: CGPoint, inside: Bool, modifiers: PointerModifiers, clickCount: Int,
                        tolerance: CGFloat, dragThreshold: CGFloat, units: CGFloat) {
        switch interaction {
        case .draw(let start):
            guard inside else { return }
            let target = drawTarget(raw, from: start, shift: modifiers.shift, tolerance: tolerance)
            workspace.act(from: start, to: target.point, tolerance: tolerance)
        case .divide(let first):
            if !inside || raw.distance(to: first.point) <= tolerance {
                workspace.divideStart = first
                workspace.status = "已设分割起点，请在另一段墙体上点选终点"
            } else { finishDivision(first, at: raw, shift: modifiers.shift, tolerance: tolerance) }
        case .select(let chosen, let start, let hit):
            if raw.distance(to: start) > tolerance * 0.32 {
                workspace.commitMove(moveEdit(chosen, from: start, to: raw, tolerance: tolerance,
                                              units: units, modifiers: modifiers))
            } else {
                workspace.select(at: raw, tolerance: tolerance)
                if let item = workspace.project.marks.first(where: { $0.id == hit }),
                   item.tool == .label || (item.tool == .equipment && item.labelCenter.distance(to: raw) < tolerance * 1.6) {
                    workspace.startTextEdit(hit)
                }
            }
        case .marquee(let start, let adding):
            if selectionBox != nil || sheet.distance(to: start) >= dragThreshold {
                let view = PaperView(project: workspace.project, zoom: workspace.zoom, pan: workspace.pan,
                                     isOverview: workspace.isOverview, mode: workspace.mode)
                let box = marquee(from: start, to: sheet, within: paperGeometry.drawingBounds)
                workspace.selectContained(view.selections(in: box), adding: adding)
            } else if adding, inside {
                workspace.select(at: raw, tolerance: tolerance, adding: true)
            } else if !adding {
                workspace.select(nil)
            }
        case .highlightOverview(let start):
            let frame = paperGeometry.overviewFrame
            let box = marquee(from: start, to: sheet, within: frame)
            if min(box.width, box.height) >= dragThreshold,
               let highlight = workspace.overviewArtwork.highlight(from: box, in: frame) {
                workspace.setOverviewHighlight(highlight)
            }
        case .roomResize(let id, let bounds, let handle, let start):
            guard raw.distance(to: start) > tolerance * 0.24 else { return }
            workspace.commitRoomResize(resizeRoom(id, bounds: bounds, handle: handle, start: start, end: raw,
                                                  units: units, modifiers: modifiers))
        case .wallEndpoint(let id, let index, let start, let original):
            guard raw.distance(to: start) > tolerance * 0.24 else { return }
            if let result = resizeWall(id, index: index, start: start, original: original, end: raw,
                                       tolerance: tolerance, units: units, modifiers: modifiers) {
                workspace.update(status: "已移动墙体端点 · 可撤销") { $0 = result }
            } else { workspace.status = "调整后墙段过短，或无法容纳原有门窗" }
        case .equipment(let id, let pose, let index, let start):
            let result = resizeEquipment(id, pose: pose, index: index, start: start, end: raw,
                                         units: units, modifiers: modifiers)
            if let result, result != workspace.project { workspace.update(status: "已调整设备尺寸") { $0 = result } }
        case .symbol(let item, let pose, let operation, let start):
            guard raw.distance(to: start) > tolerance * 0.24 else { return }
            if let result = editSymbol(item, pose: pose, operation: operation, start: start, end: raw,
                                       units: units, modifiers: modifiers), result != workspace.project {
                workspace.update(status: "已调整\(item.tool.displayName) · 可撤销") { $0 = result }
            }
        case .base(let initial, let operation, let start):
            let result = editBase(initial, operation: operation, start: start, end: raw, units: units, modifiers: modifiers)
            if result != initial { workspace.commitBase(result, status: "已调整底图 · 可撤销") }
        case .click:
            guard inside else { return }
            if workspace.tool == .route, clickCount >= 2 {
                workspace.completeRoute()
            } else if workspace.tool == .split, let first = workspace.divideStart {
                finishDivision(first, at: raw, shift: modifiers.shift, tolerance: tolerance)
            } else {
                let target = clickTarget(raw, shift: modifiers.shift, tolerance: tolerance)
                if workspace.tool == .riskSign {
                    workspace.placeSafetySign(at: target.point, pointer: raw, tolerance: tolerance)
                } else if workspace.tool.isFacilitySign {
                    workspace.placeFacility(workspace.tool, at: target.point, pointer: raw, tolerance: tolerance)
                } else {
                    workspace.act(from: target.point, to: target.point, tolerance: tolerance)
                }
            }
        case .pan, nil: break
        }
    }

    private func marquee(from start: CGPoint, to end: CGPoint, within bounds: CGRect) -> CGRect {
        CGRect(x: min(start.x, end.x), y: min(start.y, end.y),
               width: abs(end.x - start.x), height: abs(end.y - start.y)).intersection(bounds)
    }

    private func divideTarget(_ raw: CGPoint, first: WallHit, shift: Bool, tolerance: CGFloat) -> WallHit? {
        workspace.project.pickWall(at: raw, tolerance: tolerance, from: first.point, orthogonal: shift)
    }

    private func previewDivision(_ first: WallHit, at raw: CGPoint, shift: Bool, tolerance: CGFloat) {
        if let end = divideTarget(raw, first: first, shift: shift, tolerance: tolerance) {
            showSnap(SnapResult(point: end.point, kind: .segment))
            ghost = Mark(tool: .split, points: [first.point, end.point])
        } else {
            showSnap(nil)
            ghost = nil
        }
    }

    private func finishDivision(_ first: WallHit, at raw: CGPoint, shift: Bool, tolerance: CGFloat) {
        guard let end = divideTarget(raw, first: first, shift: shift, tolerance: tolerance) else {
            workspace.divideStart = first
            workspace.status = "分割终点必须落在墙体上"
            return
        }
        workspace.divideStart = first
        workspace.divideRoom(from: first, to: end)
    }

    private func alignmentView(_ project: Project) -> PaperView {
        PaperView(project: project, zoom: workspace.zoom, pan: workspace.pan,
                  isOverview: workspace.isOverview, mode: workspace.mode)
    }

    private func alignment(excluding owners: Set<UUID>, units: CGFloat) -> SmartAlignment {
        if let alignmentTargets { return SmartAlignment(targets: alignmentTargets, unitsPerPoint: units) }
        let frames = alignmentView(workspace.project).alignmentFrames { mark in
            !owners.contains(mark.id) && (mark.anchor.map { !owners.contains($0.key.owner) } ?? true)
        }.filter { paperGeometry.drawingBounds.intersects($0) }
        alignmentTargets = frames
        return SmartAlignment(targets: frames, unitsPerPoint: units)
    }

    private func frame(of owners: Set<UUID>, in project: Project) -> CGRect {
        alignmentView(project).alignmentFrames { owners.contains($0.id) }.reduce(.null) { $0.union($1) }
    }

    private func sheetPoint(_ logical: CGPoint) -> CGPoint {
        paperGeometry.paperPoint(from: logical, angle: workspace.project.angle, zoom: workspace.zoom, pan: workspace.pan)
    }

    private func logicalPoint(_ sheet: CGPoint) -> CGPoint {
        paperGeometry.logicalPoint(from: sheet, angle: workspace.project.angle, zoom: workspace.zoom, pan: workspace.pan)
    }

    private func moveEdit(_ chosen: [Selection], from start: CGPoint, to raw: CGPoint, tolerance: CGFloat,
                          units: CGFloat, modifiers: PointerModifiers) -> MoveProposal? {
        let delta = raw - start
        smartGuides = []
        let legacy = workspace.movedProject(chosen, by: delta, origin: start, tolerance: tolerance, snapping: !modifiers.option)
        alignmentGuides = legacy?.guides ?? []
        guard !modifiers.option else { return legacy }
        let owners = Set(chosen.map(\.owner))
        let hasStructuralSnap = !alignmentGuides.isEmpty && workspace.project.marks.contains {
            owners.contains($0.id) && ($0.tool.isRoom || [.wall, .split, .stairs].contains($0.tool))
        }
        let smart = alignment(excluding: owners, units: units)
        guard !smart.targets.isEmpty else { return legacy }
        let rawSheet = sheetPoint(raw)
        func move(to sheet: CGPoint, withGeometrySnap: Bool) -> MoveProposal? {
            workspace.movedProject(chosen, by: logicalPoint(sheet) - start, origin: start,
                                   tolerance: tolerance, snapping: withGeometrySnap)
        }
        let slidesOnWall = workspace.project.marks.contains {
            guard owners.contains($0.id), $0.tool.needsWall else { return false }
            if let anchor = $0.anchor { return !owners.contains(anchor.key.owner) }
            return $0.fixtureStyle == nil
        }
        if hasStructuralSnap || slidesOnWall {
            let required = hasStructuralSnap ? alignmentGuides.count : 0
            guard let basis = hasStructuralSnap ? legacy : move(to: rawSheet, withGeometrySnap: false) else { return legacy }
            let (value, guides) = smart.snap(at: rawSheet, initial: (basis, frame(of: owners, in: basis.project)),
                                             resizing: false) { sheet in
                guard let candidate = move(to: sheet, withGeometrySnap: hasStructuralSnap),
                      candidate.guides.count >= required else { return nil }
                return (candidate, frame(of: owners, in: candidate.project))
            }
            if guides.isEmpty { return legacy }
            alignmentGuides = value.guides
            smartGuides = guides
            return value
        }
        let original = startingAlignmentFrame ?? frame(of: owners, in: workspace.project)
        startingAlignmentFrame = original
        let pageDelta = rawSheet - sheetPoint(start)
        let movingFrame = original.offsetBy(dx: pageDelta.x, dy: pageDelta.y)
        let matches = smart.matches(for: movingFrame)
        guard !matches.isEmpty else { return legacy }
        let offset = smart.offset(for: matches)
        guard let result = move(to: rawSheet + offset, withGeometrySnap: false) else { return legacy }
        smartGuides = smart.guides(for: matches, actual: movingFrame.offsetBy(dx: offset.x, dy: offset.y))
        alignmentGuides = []
        return result
    }

    private func alignedResize<Value>(_ raw: CGPoint, excluding owners: Set<UUID>, units: CGFloat,
                                      modifiers: PointerModifiers, make: (CGPoint) -> Value?,
                                      bounds: (Value) -> CGRect) -> Value? {
        smartGuides = []
        guard let initial = make(raw) else { return nil }
        guard !modifiers.option else { return initial }
        let smart = alignment(excluding: owners, units: units)
        guard !smart.targets.isEmpty else { return initial }
        let (value, guides) = smart.snap(at: sheetPoint(raw), initial: (initial, bounds(initial)), resizing: true) { sheet in
            guard let candidate = make(logicalPoint(sheet)) else { return nil }
            return (candidate, bounds(candidate))
        }
        smartGuides = guides
        return value
    }

    private func resizeRoom(_ id: UUID, bounds: CGRect, handle: RoomResizeHandle, start: CGPoint, end: CGPoint,
                            units: CGFloat, modifiers: PointerModifiers) -> Project? {
        alignedResize(end, excluding: [id], units: units, modifiers: modifiers, make: { raw in
            let point = handle.point(in: bounds) + (raw - start)
            return workspace.project.roomResized(id, to: handle.bounds(from: bounds, to: point, proportional: modifiers.shift))
        }, bounds: { frame(of: [id], in: $0) })
    }

    private func resizeWall(_ id: UUID, index: Int, start: CGPoint, original: CGPoint, end: CGPoint,
                            tolerance: CGFloat, units: CGFloat, modifiers: PointerModifiers) -> Project? {
        showSnap(nil)
        let fixed = workspace.project.marks.first { $0.id == id }?.points[1 - index]
        func resize(to point: CGPoint) -> Project? {
            workspace.project.wallEndpointMoved(id, index: index, to: point)
        }
        let result = alignedResize(end, excluding: [id], units: units, modifiers: modifiers, make: { raw in
            let point = original + (raw - start)
            guard modifiers.shift, let fixed else { return resize(to: point) }
            let delta = point - fixed
            let constrained = abs(delta.x) >= abs(delta.y) ? CGPoint(x: point.x, y: fixed.y) : CGPoint(x: fixed.x, y: point.y)
            return resize(to: constrained)
        }, bounds: { frame(of: [id], in: $0) })
        if modifiers.option || !smartGuides.isEmpty { return result }
        let target = workspace.visibleProject.snap(original + (end - start), tolerance: tolerance, options: workspace.snap,
                                                   from: fixed, orthogonal: modifiers.shift, excluding: [id])
        let snapped = target.hasTarget ? resize(to: target.point) : nil
        if snapped != nil { showSnap(target) }
        return snapped ?? result
    }

    private func resizeEquipment(_ id: UUID, pose: BasePose, index: Int, start: CGPoint, end: CGPoint,
                                 units: CGFloat, modifiers: PointerModifiers) -> Project? {
        guard let item = workspace.project.marks.firstIndex(where: { $0.id == id }) else { return nil }
        showSnap(nil)
        func resize(to point: CGPoint) -> Project {
            let new = pose.transformed(.resize(index), start: start, end: point, shift: modifiers.shift)
            var project = workspace.project
            project.marks[item].points = [new.corners[0], new.corners[2]]
            return project
        }
        let result = alignedResize(end, excluding: [id], units: units, modifiers: modifiers,
                                   make: { resize(to: $0) }, bounds: { frame(of: [id], in: $0) })
        if modifiers.option || !smartGuides.isEmpty { return result }
        let target = workspace.visibleProject.snap(end, tolerance: 7 / workspace.zoom, options: workspace.snap, excluding: [id])
        if !target.hasTarget { return result }
        showSnap(target)
        return resize(to: target.point)
    }

    private func editSymbol(_ item: Mark, pose: BasePose, operation: BaseOperation, start: CGPoint, end: CGPoint,
                            units: CGFloat, modifiers: PointerModifiers) -> Project? {
        func edit(to point: CGPoint) -> Project? {
            let next = transformedSymbol(pose, operation: operation, start: start, end: point, shift: modifiers.shift)
            return workspace.project.symbolTransformed(item.id, to: next)
        }
        if case .resize = operation {
            return alignedResize(end, excluding: [item.id], units: units, modifiers: modifiers,
                                 make: edit, bounds: { frame(of: [item.id], in: $0) })
        }
        return edit(to: end)
    }

    private func editBase(_ pose: BasePose, operation: BaseOperation, start: CGPoint, end: CGPoint,
                          units: CGFloat, modifiers: PointerModifiers) -> BasePose {
        func edit(to point: CGPoint) -> BasePose {
            pose.transformed(operation, start: start, end: point, shift: modifiers.shift)
        }
        func bounds(_ edited: BasePose) -> CGRect {
            edited.corners.map(sheetPoint).reduce(.null) { $0.union(CGRect(origin: $1, size: .zero)) }
        }
        let free = edit(to: end)
        switch operation {
        case .rotate: return free
        case .resize:
            return alignedResize(end, excluding: [], units: units, modifiers: modifiers,
                                 make: { edit(to: $0) }, bounds: bounds) ?? free
        case .move:
            smartGuides = []
            guard !modifiers.option else { return free }
            let smart = alignment(excluding: [], units: units)
            let matches = smart.matches(for: bounds(free))
            let snapped = edit(to: logicalPoint(sheetPoint(end) + smart.offset(for: matches)))
            smartGuides = smart.guides(for: matches, actual: bounds(snapped))
            return smartGuides.isEmpty ? free : snapped
        }
    }

    private func drawTarget(_ raw: CGPoint, from reference: CGPoint, shift: Bool, tolerance: CGFloat) -> SnapResult {
        let constrained = shift && [.rectangle, .ellipse].contains(workspace.tool)
        return workspace.visibleProject.snap(raw, tolerance: tolerance, options: workspace.snap,
                                      from: reference, orthogonal: shift && [.wall, .leader].contains(workspace.tool),
                                      equalSides: constrained)
    }

    private func clickTarget(_ raw: CGPoint, shift: Bool, tolerance: CGFloat) -> SnapResult {
        let tool = workspace.tool
        if tool == .cut {
            let hit = workspace.cutHit(at: raw, tolerance: tolerance)
            return SnapResult(point: hit?.point ?? raw, kind: hit == nil ? nil : .segment)
        }
        if tool.needsWall {
            let anchor = workspace.project.anchor(at: raw, tolerance: tolerance, fitting: workspace.sizeForPlacement(tool))
            let point = anchor.flatMap { workspace.project.curve(for: $0.key)?.point($0.position) }
            return SnapResult(point: point ?? raw, kind: point == nil ? nil : .segment)
        }
        if [.erase, .select, .label, .stairs, .riskFill].contains(tool) { return SnapResult(point: raw) }
        return workspace.visibleProject.snap(raw, tolerance: tolerance, options: workspace.snap,
                                      from: tool == .route ? workspace.draft.last : nil,
                                      orthogonal: tool == .route && shift)
    }

    private func updateHover(_ raw: CGPoint, inside: Bool, shift: Bool, tolerance: CGFloat) {
        let tool = workspace.tool
        cutPreview = inside && tool == .cut ? workspace.cutHit(at: raw, tolerance: tolerance) : nil
        ghost = nil
        routePreview = nil
        alignmentGuides = []
        guard inside, tool != .select else {
            showSnap(nil)
            return
        }
        if tool == .stairs {
            let candidate = workspace.visibleProject.stairPlacement(at: raw, tolerance: tolerance, options: workspace.snap)
            ghost = candidate.mark
            alignmentGuides = candidate.guides
            showSnap(nil)
            return
        }
        if tool == .split {
            if let first = workspace.divideStart { previewDivision(first, at: raw, shift: shift, tolerance: tolerance) }
            else {
                let target = workspace.project.pickWall(at: raw, tolerance: tolerance)
                showSnap(target.map { SnapResult(point: $0.point, kind: .segment) })
            }
            return
        }
        let result = clickTarget(raw, shift: shift, tolerance: tolerance)
        showSnap(result)
        if tool == .riskSign {
            ghost = workspace.safetySignPlacement(at: result.point, pointer: raw, tolerance: tolerance)
        } else if tool.isFacilitySign {
            ghost = workspace.facilityPlacement(tool, at: result.point, pointer: raw, tolerance: tolerance)
        } else if tool == .northArrow || (tool.placementSize != nil && !tool.needsWall) {
            ghost = Mark(tool: tool, points: [result.point], height: workspace.sizeForPlacement(tool))
        }
        if tool == .route, !workspace.draft.isEmpty { routePreview = result.point }
        if tool.needsWall, var anchor = workspace.project.anchor(at: raw, tolerance: tolerance, fitting: workspace.sizeForPlacement(tool)) {
            anchor.reversed = tool.isDoor && workspace.doorReversed
            ghost = Mark(tool: tool, points: [result.point], anchor: anchor)
        }
    }

    private func showSnap(_ result: SnapResult?) {
        snapIndicator = result?.kind == nil ? nil : result?.point
        pointSnapHasTarget = result?.hasTarget ?? false
    }

    private func updateSnapFeedback() {
        if feedbackLatch.enteredSnap(pointSnapHasTarget || !alignmentGuides.isEmpty || !smartGuides.isEmpty) {
            performSnapFeedback()
        }
    }

    private func clearPreview() {
        interaction = nil
        ghost = nil
        moved = nil
        posed = nil
        showSnap(nil)
        cutPreview = nil
        routePreview = nil
        alignmentGuides = []
        smartGuides = []
        alignmentTargets = nil
        startingAlignmentFrame = nil
        selectionBox = nil
        overviewSelectionBox = nil
    }

    private func handleKey(_ key: UInt16) -> Bool {
        switch key {
        case 24, 69: return workspace.adjustPlacementSize(by: 1)
        case 27, 78: return workspace.adjustPlacementSize(by: -1)
        case 51, 117:
            if workspace.tool == .select || workspace.tool == .cut { workspace.deleteSelection() }
            return true
        case 36, 76:
            guard workspace.tool == .route else { return false }
            workspace.completeRoute()
            routePreview = nil
            return true
        case 53:
            let cancelBox = selectionBox != nil || overviewSelectionBox != nil
            let exitFocus = interaction == nil && workspace.canExitFocus
            clearPreview()
            _ = feedbackLatch.enteredSnap(false)
            if cancelBox { return true }
            if exitFocus {
                workspace.detailOnly = false
                return true
            }
            workspace.selection = nil
            workspace.choose(.select)
            return true
        default: return false
        }
    }

    private func sheetPoint(fromView point: CGPoint, size: CGSize) -> CGPoint {
        CGPoint(x: point.x * paperGeometry.size.width / max(1, size.width),
                y: point.y * paperGeometry.size.height / max(1, size.height))
    }

    private func panBy(_ delta: CGPoint, at point: CGPoint, on page: CGSize) {
        guard interaction == nil, workspace.zoom > 1, paperGeometry.drawingBounds.contains(sheetPoint(fromView: point, size: page)) else { return }
        workspace.pan = workspace.pan + sheetPoint(fromView: delta, size: page)
    }

    private func zoomBy(_ factor: CGFloat, at point: CGPoint, on page: CGSize) {
        let sheet = sheetPoint(fromView: point, size: page)
        guard interaction == nil, paperGeometry.drawingBounds.contains(sheet) else { return }
        setZoom(workspace.zoom * factor, pivot: sheet)
    }

    private func setZoom(_ value: CGFloat, pivot: CGPoint? = nil) {
        let drawing = paperGeometry.drawingBounds
        let anchor = pivot ?? CGPoint(x: drawing.midX, y: drawing.midY)
        let projection = paperGeometry.detailGeometry(angle: workspace.project.angle)
        let next = value.clamped(to: 0.45...8)
        workspace.pan = projection.panKeeping(anchor, at: next, from: workspace.zoom, pan: workspace.pan)
        workspace.zoom = next
        clearPreview()
    }

    private func zoomButton(_ name: String, _ symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).frame(width: 26, height: 23) }
            .help(name).accessibilityLabel(name)
    }
}

private struct InlineTextInput: View {
    @Binding var text: String
    @State private var finished = false
    @FocusState private var focused: Bool
    let isConfirmingDeparture: () -> Bool
    let onCommit: (String) -> Void
    let onCancel: () -> Void

    var body: some View {
        TextField("图元文字", text: $text)
            .textFieldStyle(.roundedBorder)
            .frame(width: 160)
            .focused($focused)
            .onAppear { focused = true }
            .onSubmit { commit() }
            .onChange(of: focused) { _, active in
                if !active && !isConfirmingDeparture() { commit() }
            }
            .onExitCommand {
                finished = true
                onCancel()
            }
            .shadow(color: .black.opacity(0.12), radius: 5, y: 2)
    }

    private func commit() {
        guard !finished else { return }
        finished = true
        onCommit(text)
    }
}

private enum PointerPhase { case begin, change, end(clickCount: Int), hover, leave, context }

private struct PointerModifiers {
    let shift: Bool
    let add: Bool
    let pan: Bool
    let option: Bool
}

private struct CanvasMenuEntry {
    let title: String
    let key: String
    let enabled: Bool
    let perform: () -> Void
}

private struct PaperPointer: NSViewRepresentable {
    let crosshair: Bool
    let respond: (PointerPhase, CGPoint, PointerModifiers) -> Void
    let scroll: (CGPoint, CGPoint, Bool) -> Void
    let magnify: (CGFloat, CGPoint) -> Void
    let keyPressed: (UInt16) -> Bool
    let canUseClipboard: (ClipboardCommand) -> Bool
    let clipboard: (ClipboardCommand) -> Bool
    let contextMenu: (CGPoint) -> [CanvasMenuEntry]

    func makeNSView(context: Context) -> TrackingView { TrackingView() }

    func updateNSView(_ view: TrackingView, context: Context) {
        view.respond = respond
        view.scroll = scroll
        view.magnify = magnify
        view.keyPressed = keyPressed
        view.canUseClipboard = canUseClipboard
        view.clipboard = clipboard
        view.contextMenu = contextMenu
        if view.crosshair != crosshair {
            view.crosshair = crosshair
            view.window?.invalidateCursorRects(for: view)
        }
    }

    final class TrackingView: NSView, NSUserInterfaceValidations {
        var respond: ((PointerPhase, CGPoint, PointerModifiers) -> Void)?
        var scroll: ((CGPoint, CGPoint, Bool) -> Void)?
        var magnify: ((CGFloat, CGPoint) -> Void)?
        var keyPressed: ((UInt16) -> Bool)?
        var canUseClipboard: ((ClipboardCommand) -> Bool)?
        var clipboard: ((ClipboardCommand) -> Bool)?
        var contextMenu: ((CGPoint) -> [CanvasMenuEntry])?
        var crosshair = false
        private var tracking: NSTrackingArea?
        private var pointer: CGPoint?
        private var down = false
        private var space = false
        private var middle = false

        override var acceptsFirstResponder: Bool { true }
        override var isFlipped: Bool { true }
        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            NotificationCenter.default.removeObserver(self, name: NSWindow.didBecomeKeyNotification, object: nil)
            if let window {
                NotificationCenter.default.addObserver(self, selector: #selector(focusCanvasIfNeeded),
                                                       name: NSWindow.didBecomeKeyNotification, object: window)
                focusCanvasIfNeeded()
            }
        }

        @objc private func focusCanvasIfNeeded() {
            if let window, window.firstResponder == nil || window.firstResponder === window {
                window.makeFirstResponder(self)
            }
        }

        override func updateTrackingAreas() {
            super.updateTrackingAreas()
            if let tracking { removeTrackingArea(tracking) }
            let region = NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeInKeyWindow, .inVisibleRect],
                                        owner: self, userInfo: nil)
            addTrackingArea(region)
            tracking = region
        }

        override func resetCursorRects() {
            addCursorRect(bounds, cursor: crosshair ? .crosshair : .arrow)
        }

        override func mouseDown(with event: NSEvent) {
            window?.makeFirstResponder(self)
            down = true
            deliver(.begin, event)
        }

        override func mouseDragged(with event: NSEvent) { deliver(.change, event) }
        override func mouseUp(with event: NSEvent) { down = false; deliver(.end(clickCount: event.clickCount), event) }
        override func mouseMoved(with event: NSEvent) { deliver(.hover, event) }
        override func mouseExited(with event: NSEvent) { deliver(.leave, event); if !down { pointer = nil } }
        override func rightMouseDown(with event: NSEvent) {
            if let menu = menu(for: event) {
                window?.makeFirstResponder(self)
                NSMenu.popUpContextMenu(menu, with: event, for: self)
            } else { deliver(.context, event) }
        }

        override func menu(for event: NSEvent) -> NSMenu? {
            let point = convert(event.locationInWindow, from: nil)
            guard let entries = contextMenu?(point), !entries.isEmpty else { return nil }
            let menu = NSMenu()
            menu.autoenablesItems = false
            for entry in entries {
                let item = NSMenuItem(title: entry.title, action: #selector(invokeContextAction(_:)), keyEquivalent: entry.key)
                item.target = self
                item.representedObject = entry.perform
                item.isEnabled = entry.enabled
                menu.addItem(item)
            }
            return menu
        }

        @objc private func invokeContextAction(_ item: NSMenuItem) { (item.representedObject as? () -> Void)?() }

        @objc func copy(_ sender: Any?) { _ = clipboard?(.copy) }
        @objc func paste(_ sender: Any?) { _ = clipboard?(.paste) }
        @objc func cut(_ sender: Any?) { _ = clipboard?(.cut) }

        func validateUserInterfaceItem(_ item: NSValidatedUserInterfaceItem) -> Bool {
            guard let action = item.action, let command = ClipboardCommand(selector: action) else { return true }
            return canUseClipboard?(command) == true
        }

        override func performKeyEquivalent(with event: NSEvent) -> Bool {
            if window?.firstResponder === self, handleClipboardKey(event) { return true }
            return super.performKeyEquivalent(with: event)
        }
        override func scrollWheel(with event: NSEvent) {
            let point = convert(event.locationInWindow, from: nil)
            let gesture = event.hasPreciseScrollingDeltas && (!event.phase.isEmpty || !event.momentumPhase.isEmpty)
            let scale: CGFloat = event.hasPreciseScrollingDeltas && !gesture ? 0.2 : 1
            scroll?(CGPoint(x: event.scrollingDeltaX * scale, y: event.scrollingDeltaY * scale), point, gesture)
        }

        override func magnify(with event: NSEvent) {
            magnify?(event.magnification, convert(event.locationInWindow, from: nil))
        }

        override func otherMouseDown(with event: NSEvent) {
            guard event.buttonNumber == 2 else { super.otherMouseDown(with: event); return }
            middle = true
            deliver(.begin, event)
        }

        override func otherMouseDragged(with event: NSEvent) {
            if middle { deliver(.change, event) } else { super.otherMouseDragged(with: event) }
        }

        override func otherMouseUp(with event: NSEvent) {
            guard middle else { super.otherMouseUp(with: event); return }
            deliver(.end(clickCount: event.clickCount), event)
            middle = false
        }

        override func flagsChanged(with event: NSEvent) {
            if let pointer { respond?(down ? .change : .hover, pointer, modifiers(event)) }
            else { super.flagsChanged(with: event) }
        }

        override func keyDown(with event: NSEvent) {
            if handleClipboardKey(event) { return }
            if event.keyCode == 49 { space = true; return }
            if [24, 27, 69, 78].contains(event.keyCode) {
                let shortcutModifiers = event.modifierFlags.intersection([.command, .control, .option])
                if shortcutModifiers.isEmpty, keyPressed?(event.keyCode) == true {
                    if let pointer, !down { respond?(.hover, pointer, modifiers(event)) }
                    return
                }
                super.keyDown(with: event)
                return
            }
            if keyPressed?(event.keyCode) != true { super.keyDown(with: event) }
        }

        private func handleClipboardKey(_ event: NSEvent) -> Bool {
            let modifiers = event.modifierFlags.intersection([.command, .control, .shift, .option])
            guard modifiers == .command || modifiers == .control,
                  let key = event.charactersIgnoringModifiers?.lowercased(), let command = ClipboardCommand(rawValue: key) else { return false }
            return clipboard?(command) == true
        }

        override func keyUp(with event: NSEvent) {
            if event.keyCode == 49 { space = false }
            else { super.keyUp(with: event) }
        }

        override func resignFirstResponder() -> Bool {
            space = false
            return super.resignFirstResponder()
        }

        private func modifiers(_ event: NSEvent) -> PointerModifiers {
            PointerModifiers(shift: event.modifierFlags.contains(.shift),
                             add: event.modifierFlags.contains(.command), pan: space || middle,
                             option: event.modifierFlags.contains(.option))
        }

        private func deliver(_ phase: PointerPhase, _ event: NSEvent) {
            let position = convert(event.locationInWindow, from: nil)
            pointer = position
            respond?(phase, position, modifiers(event))
            if case .hover = phase, window?.firstResponder !== self, window?.firstResponder is NSWindow {
                // Keep the canvas eligible for modifier-only changes when no field is active.
                window?.makeFirstResponder(self)
            }
        }
    }
}

struct Rulers: View {
    let origin: CGPoint
    let page: CGSize
    let physical: CGSize
    let width: CGFloat
    let height: CGFloat
    var mode: PlanMode = .evacuation

    var body: some View {
        Canvas { context, size in
            let stage = CGRect(origin: .zero, size: size)
            context.fill(Path(stage), with: .color(mode.stageColor))
            context.fill(Path(CGRect(x: 0, y: 0, width: size.width, height: height)), with: .color(mode.rulerColor))
            context.fill(Path(CGRect(x: 0, y: height, width: width, height: size.height - height)), with: .color(mode.rulerColor))
            text(context, "mm", x: width / 2, y: height / 2)
            tick(context, x: width, y: 0, endX: width, endY: size.height)
            tick(context, x: 0, y: height, endX: size.width, endY: height)
            for axis in 0...1 {
                let horizontal = axis == 0
                let length = horizontal ? Int(physical.width) : Int(physical.height)
                let major = length >= 550 ? 100 : length < 250 ? 25 : 50
                for mm in Swift.stride(from: 0, through: length, by: major / 5) {
                    let labeled = mm % major == 0
                    let fraction = CGFloat(mm) / CGFloat(length)
                    if horizontal {
                        let x = origin.x + fraction * page.width
                        tick(context, x: x, y: height - (labeled ? 7 : 3), endX: x, endY: height)
                        if labeled { text(context, String(mm), x: x, y: height / 2 - 1) }
                    } else {
                        let y = origin.y + fraction * page.height
                        tick(context, x: width - (labeled ? 6 : 3), y: y, endX: width, endY: y)
                        if labeled { text(context, String(mm), x: width / 2 - 3, y: y) }
                    }
                }
            }
        }
        .accessibilityHidden(true)
    }

    private func tick(_ g: GraphicsContext, x: CGFloat, y: CGFloat, endX: CGFloat, endY: CGFloat) {
        var path = Path()
        path.move(to: CGPoint(x: x, y: y))
        path.addLine(to: CGPoint(x: endX, y: endY))
        g.stroke(path, with: .color(mode.border.opacity(0.9)), lineWidth: 1)
    }

    private func text(_ g: GraphicsContext, _ value: String, x: CGFloat, y: CGFloat) {
        g.draw(Text(value).font(.system(size: 9, design: .monospaced)).foregroundColor(Theme.muted),
               at: CGPoint(x: x, y: y))
    }
}
