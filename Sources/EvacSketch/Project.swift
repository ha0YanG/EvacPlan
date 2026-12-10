import AppKit
import SwiftUI

enum Paper: String, CaseIterable, Identifiable, Codable {
    case a4 = "A4", a3 = "A3", a2 = "A2", a1 = "A1", a0 = "A0"

    var id: Self { self }

    var landscape: CGSize {
        switch self {
        case .a4: CGSize(width: 297, height: 210)
        case .a3: CGSize(width: 420, height: 297)
        case .a2: CGSize(width: 594, height: 420)
        case .a1: CGSize(width: 841, height: 594)
        case .a0: CGSize(width: 1189, height: 841)
        }
    }

    func dimensions(portrait: Bool) -> CGSize {
        let size = landscape
        return portrait ? CGSize(width: size.height, height: size.width) : size
    }
}

enum TitleField: String, Codable, CaseIterable, Identifiable {
    case designer = "设计者"
    case facility = "设施名称"
    case floor = "楼层名称"
    case date = "设计日期"
    case revision = "修订编号"
    case number = "图编号"
    case safetyLead = "安全负责人"
    case safetyContact = "负责人联系方式"
    case riskDate = "风险图设计日期"
    case riskRevision = "风险图修订编号"

    var id: Self { self }
    static let evacuation: [Self] = [.designer, .facility, .floor, .date, .revision, .number]
    static let risk: [Self] = [.safetyLead, .safetyContact, .facility, .floor, .riskDate, .riskRevision]

    var displayName: String {
        switch self {
        case .riskDate: Self.date.rawValue
        case .riskRevision: Self.revision.rawValue
        default: rawValue
        }
    }
}

enum ToolGroup: String, CaseIterable, Identifiable {
    case base = "底图", architecture = "建筑", fire = "消防", risk = "风险"
    var id: Self { self }

    var icon: String {
        switch self {
        case .base: "photo"
        case .architecture: "square.split.2x2"
        case .fire: "arrow.triangle.turn.up.right.diamond"
        case .risk: "square.grid.2x2"
        }
    }
}

enum Tool: String, Codable, CaseIterable, Identifiable {
    case select = "选择图元"
    case rectangle = "矩形房间"
    case room = "房间"
    case ellipse = "圆形房间"
    case merge = "合并房间"
    case split = "切割房间"
    case wall = "绘制墙段"
    case cut = "裁断墙体"
    case erase = "删除图元"
    case door = "门"
    case doubleDoor = "双开门"
    case equipment = "生产设备"
    case window = "窗"
    case stairs = "楼梯"
    case elevator = "电梯"
    case label = "房间文字"
    case leader = "引出线"
    case northArrow = "指北针"
    case measure = "两点标定"
    case route = "疏散路线"
    case you = "您在此"
    case exit = "安全出口"
    case extinguisher = "灭火器"
    case hydrant = "消火栓"
    case firstAid = "急救箱"
    case alarm = "消防手报按钮"
    case assembly = "紧急集合点"
    case signGroup = "消防设施组合"
    case riskFill = "区域风险填色"
    case riskSign = "安全标志"

    var id: Self { self }

    var icon: String {
        switch self {
        case .select: "cursorarrow"
        case .rectangle: "rectangle"
        case .room: "square.dashed"
        case .ellipse: "circle"
        case .merge: "square.on.square"
        case .split: "rectangle.split.2x1"
        case .wall: "line.diagonal"
        case .cut: "scissors"
        case .erase: "trash"
        case .door: "door.left.hand.open"
        case .doubleDoor: "door.garage.double.bay.open"
        case .equipment: "shippingbox"
        case .window: "rectangle.split.2x1"
        case .stairs: "stairs"
        case .elevator: "rectangle"
        case .label: "textformat"
        case .leader: "line.diagonal.arrow"
        case .northArrow: "location.north.line"
        case .measure: "ruler"
        case .route: "arrow.triangle.turn.up.right.diamond"
        case .you: "location.circle.fill"
        case .exit: "figure.walk"
        case .extinguisher: "flame"
        case .hydrant: "drop"
        case .firstAid: "cross.case"
        case .alarm: "hand.point.up.left"
        case .assembly: "arrow.down.right.and.arrow.up.left"
        case .signGroup: "square.grid.2x2"
        case .riskFill: "paintbrush.pointed"
        case .riskSign: "exclamationmark.triangle"
        }
    }

    var isSign: Bool {
        [.you, .exit, .extinguisher, .hydrant, .firstAid, .alarm].contains(self)
    }

    var isStroke: Bool {
        [.rectangle, .ellipse, .wall, .split, .equipment, .elevator, .leader].contains(self)
    }

    var hint: String {
        switch self {
        case .select: "从空白处拖框选中完整覆盖的图元，按住 Cmd 可追加，拖动已选图元可批量移动"
        case .merge: "依次点击两个共用一条完整边的矩形房间"
        case .cut: "在选中的墙段上依次点击两个裁断点"
        case .erase: "点击要删除的新增图元"
        case .measure: "点击底图上两个位置，输入两点实际距离"
        case .route: "单击添加折点，双击或 Return 完成，Esc 取消，Shift 临时正交"
        case .split: "在房间的两段墙体上依次点选，按住 Shift 临时正交"
        case .rectangle, .ellipse: "按住 Shift 拖动可固定长宽比"
        case .door, .doubleDoor: "沿墙放置，右键切换开启方向"
        case .window: "靠近墙体点击，窗会沿墙定位"
        case .equipment: "拖出矩形设备，选中后可拉动四角调整大小"
        case .stairs: "点击放置楼梯，靠墙可吸附。选中后用手柄缩放或旋转"
        case .elevator: "拖出电梯轮廓，选中后用手柄缩放或旋转"
        case .leader: "从要标注的位置拖出引出线，按住 Shift 临时正交"
        case .riskFill: "点击闭合区域填色"
        case .riskSign: "点击放置标志，点击已有安全标志可成组"
        case .wall: "拖出墙段，按住 Shift 临时正交"
        default: isStroke ? "在详图上按下并拖动" : "点击详图放置" + displayName
        }
    }
}

struct Mark: Identifiable, Codable, Equatable {
    var id = UUID()
    var tool: Tool
    var points: [CGPoint]
    var height: Double = 7
    var text: String?
    var anchor: WallAnchor?
    var cuts: [WallCut]?
    var wallWidth: CGFloat?
    var outlines: [[CGPoint]]?
    var textHeight: Double?
    var verticalText: Bool?
    var signs: [FacilitySign]?
    var signLayout: SignLayout?
    var exitArrow: ExitArrowDirection?
    var routeWeight: RouteWeight?
    var customRouteMultiplier: Double?
    var routeBranches: [[CGPoint]]?
    var rotation: Double?
    var fixtureStyle: FixtureStyle?
    var riskLevel: RiskLevel?
    var safetySigns: [String]?
    var safetySignLayout: SafetySignLayout?

    var bounds: CGRect {
        let vertices = routeBranches.map { points + $0.joined() } ?? points
        guard let first = vertices.first else { return .null }
        return vertices.dropFirst().reduce(CGRect(origin: first, size: .zero)) { box, point in
            box.union(CGRect(origin: point, size: .zero))
        }
    }

    func containsRoom(_ point: CGPoint) -> Bool {
        if tool == .rectangle { return bounds.contains(point) }
        if tool == .room { return RoomTopology.path(roomContours).contains(point, using: .evenOdd) }
        guard tool == .ellipse, bounds.width > 0, bounds.height > 0 else { return false }
        let x = (point.x - bounds.midX) * 2 / bounds.width
        let y = (point.y - bounds.midY) * 2 / bounds.height
        return x * x + y * y <= 1
    }

    func hit(_ point: CGPoint, tolerance: CGFloat = 10) -> Bool {
        switch tool {
        case .stairs, .elevator, .northArrow:
            guard let pose = symbolPose else { return false }
            return pose.localRect.insetBy(dx: -tolerance, dy: -tolerance).contains(pose.toLocal(point))
        case .route:
            let radius = max(tolerance, routeWidth / 2)
            return routeSegments.contains { a, b in point.distance(to: point.projected(on: a, b)) <= radius }
        case .wall, .split, .leader:
            return zip(points, points.dropFirst()).contains { a, b in
                point.distance(to: point.projected(on: a, b)) <= tolerance
            }
        default:
            return bounds.insetBy(dx: -tolerance, dy: -tolerance).contains(point)
        }
    }
}

extension CGPoint {
    func distance(to other: CGPoint) -> CGFloat { hypot(x - other.x, y - other.y) }

    var isValidPlanPoint: Bool { x.isFinite && y.isFinite && abs(x) < 1_000_000 && abs(y) < 1_000_000 }

    func projected(on a: CGPoint, _ b: CGPoint) -> CGPoint {
        let dx = b.x - a.x
        let dy = b.y - a.y
        let norm = dx * dx + dy * dy
        guard norm > 0 else { return a }
        let t = min(1, max(0, ((x - a.x) * dx + (y - a.y) * dy) / norm))
        return CGPoint(x: a.x + t * dx, y: a.y + t * dy)
    }

    func interpolate(to other: CGPoint, at fraction: CGFloat) -> CGPoint {
        CGPoint(x: x + (other.x - x) * fraction, y: y + (other.y - y) * fraction)
    }
}

struct Project: Codable, Equatable {
    var version = 3
    var paper: Paper = .a3
    var portrait = false
    var angle: Double = 0
    var scale: Int?
    var title: [String: String] = [:]
    var notice = ""
    var noticeTextHeight: Double?
    var sample = false
    var referenceVisible = false
    var referenceOpacity = 0.34
    var basePose: BasePose?
    var marks: [Mark] = []
    var wallRiskFills: [WallRiskFill]?

    subscript(field: TitleField) -> String {
        get { title[field.rawValue, default: ""] }
        set { title[field.rawValue] = newValue }
    }

    var missingFields: [TitleField] {
        TitleField.evacuation.filter { self[$0].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    static var example: Project {
        Project(version: 1, scale: 100, title: [
            "设计者": "EHS 设计组", "设施名称": "示例厂房 A 栋", "楼层名称": "一层",
            "设计日期": "2026-11-27", "修订编号": "R00", "图编号": "EV-A-01"
        ], notice: "保持冷静，沿疏散路线就近撤离。\n发生火情时请勿乘坐电梯。\n到达指定集合点后清点人数。",
            sample: true, marks: [
                Mark(tool: .route, points: [CGPoint(x: 286, y: 288), CGPoint(x: 155, y: 288), CGPoint(x: 54, y: 288)]),
                Mark(tool: .route, points: [CGPoint(x: 286, y: 288), CGPoint(x: 443, y: 288), CGPoint(x: 593, y: 288)]),
                Mark(tool: .you, points: [CGPoint(x: 286, y: 288)], height: 8),
                Mark(tool: .exit, points: [CGPoint(x: 52, y: 292)], height: 8),
                Mark(tool: .exit, points: [CGPoint(x: 597, y: 292)], height: 8),
                Mark(tool: .extinguisher, points: [CGPoint(x: 211, y: 316)], height: 8),
                Mark(tool: .extinguisher, points: [CGPoint(x: 462, y: 316)], height: 6),
                Mark(tool: .hydrant, points: [CGPoint(x: 567, y: 267)], height: 8),
                Mark(tool: .alarm, points: [CGPoint(x: 119, y: 316)], height: 8)
            ]).upgraded(referenceSize: nil)
    }

    func safeToOpen() -> Bool {
        (1...3).contains(version) && angle.isFinite && referenceOpacity.isFinite && (basePose?.valid ?? true) &&
            (0...1).contains(referenceOpacity) && (scale.map { $0 > 0 } ?? true) &&
            Self.noticeTextHeightRange.contains(effectiveNoticeTextHeight) &&
            (wallRiskFills?.count ?? 0) <= 10_000 && (wallRiskFills?.allSatisfy(\.isValid) ?? true) &&
            marks.count <= 100_000 && marks.allSatisfy { mark in
                mark.height.isFinite && (0...10_000).contains(mark.height) &&
                    (mark.rotation?.isFinite ?? true) &&
                    (mark.fixtureStyle?.isValid ?? true) &&
                    (mark.wallWidth.map { $0.isFinite && $0 > 0 && $0 <= 100 } ?? true) &&
                    (mark.outlines?.flatMap { $0 }.count ?? 0) <= 10_000 &&
                    (mark.outlines?.allSatisfy { $0.count >= 3 && $0.allSatisfy {
                        $0.x.isFinite && $0.y.isFinite && abs($0.x) < 1_000_000 && abs($0.y) < 1_000_000
                    }} ?? true) && (mark.textHeight.map { $0.isFinite && (1...40).contains($0) } ?? true) &&
                    (mark.signs?.count ?? 0) <= 1_000 &&
                    (mark.exitArrow == nil || mark.tool == .exit) &&
                    (mark.signs?.allSatisfy { $0.tool.isFacilitySign && $0.height.isFinite && (0...200).contains($0.height) &&
                        ($0.exitArrow == nil || $0.tool == .exit) } ?? true) &&
                    (mark.cuts?.count ?? 0) <= 4_000 && validCuts(in: mark) &&
                    (mark.anchor.map { $0.position.isFinite && (0...1).contains($0.position) &&
                        $0.length.isFinite && (1...1_000).contains($0.length) } ?? true) &&
                    (1...10_000).contains(mark.points.count) && mark.points.allSatisfy(\.isValidPlanPoint) &&
                    mark.validRouteBranches && mark.validSafetySigns &&
                    (mark.customRouteMultiplier.map { mark.tool == .route && RouteWeight.customRange.contains($0) } ?? true) &&
                    (mark.tool != .northArrow || mark.symbolPose?.valid == true) &&
                    (mark.riskLevel == nil || mark.canHoldRisk)
            }
    }

    private func validCuts(in mark: Mark) -> Bool {
        guard let cuts = mark.cuts, !cuts.isEmpty else { return true }
        let edges = wallCurves(for: mark).indices
        return cuts.allSatisfy { $0.isValid && edges.contains($0.edge) }
    }

}

struct CheckItem: Identifiable {
    enum ID { case paper, scale, heading, wall, sign, overview, fields, noticeSize }
    let id: ID
    let title: String
    let detail: String
    var warning = false
    var previewOnly = false
}

struct Snapshot: Equatable {
    var project: Project
    var baseData: Data?
}

@MainActor
final class Workspace: ObservableObject {
    @Published private(set) var book = ProjectBook(single: Snapshot(project: .example))
    @Published private(set) var reference: NSImage?
    @Published var url: URL?
    @Published var group: ToolGroup = .architecture
    @Published var tool: Tool = .select
    @Published var mode: PlanMode = .evacuation
    @Published var riskChoice: RiskLevel? = .major
    @Published var pendingSafetySign: String?
    @Published var status = "已载入示例厂房"
    @Published var zoom: CGFloat = 1
    @Published var pan: CGPoint = .zero
    @Published var routeWeight: RouteWeight = .medium
    @Published var customRouteMultiplier: Double?
    @Published var doorReversed = false
    @Published var placementSizes: [Tool: Double] = [:]
    @Published var detailOnly = false
    var canExitFocus: Bool { detailOnly && draft.isEmpty && cutStart == nil && divideStart == nil }
    @Published var editingMark: UUID?
    @Published var editingMarkText = ""
    @Published var editingSheetID: UUID?
    @Published var editingSheetName = ""
    @Published var isConfirmingDeparture = false
    @Published var divideStart: WallHit?
    @Published var draft: [CGPoint] = []
    @Published var highlighted: CheckItem.ID?
    @Published var inspection = false
    @Published var editingTitle: TitleField?
    @Published var selections: [Selection] = []
    var selection: Selection? {
        get { selections.count == 1 ? selections[0] : nil }
        set { selections = newValue.map { [$0] } ?? [] }
    }
    var selectedMarks: [Mark] {
        let ids = Set(selections.map(\.owner))
        return project.marks.filter { ids.contains($0.id) && $0.tool.visible(in: mode) }
    }
    @Published var snap = SnapOptions()
    @Published var cutStart: WallHit?
    @Published var calibration = false
    @Published var alert: String?

    private var history: [ProjectBook] = []
    private var future: [ProjectBook] = []
    private var cachedOverview: OverviewArtwork?
    private var cachedWalls: WallArtwork?
    let clipboardWorkspaceID = UUID()
    var lastElementPaste: (clipID: UUID, sheetID: UUID, count: Int)?
    var suspendedRouteDrafts: [UUID: [CGPoint]] = [:]

    var snapshot: Snapshot { book.activeSheet.snapshot }
    var bookForSaving: ProjectBook {
        var result = book
        if let editingMark, let index = project.marks.firstIndex(where: { $0.id == editingMark }) {
            let text = Self.cleanedMarkText(editingMarkText)
            if text != (project.marks[index].text ?? "") {
                result.activeSheet.snapshot.project.marks[index].text = text
                result.lastEditedID = result.activeID
            }
        }
        if let editingSheetID, let index = result.evacuations.firstIndex(where: { $0.id == editingSheetID }) {
            let name = PlanSheet.cleanedName(editingSheetName)
            if !name.isEmpty { result.evacuations[index].name = name }
        }
        return result
    }
    var project: Project { snapshot.project }
    var isOverview: Bool { book.isOverview }
    var activeSheetID: UUID { book.activeID }
    var overviewHighlight: OverviewHighlight? { book.activeSheet.overviewHighlight }
    var overviewArtwork: OverviewArtwork {
        let project = book.overview.snapshot.project
        if let cachedOverview, cachedOverview.project == project { return cachedOverview }
        let artwork = OverviewArtwork(project: project)
        cachedOverview = artwork
        return artwork
    }
    var wallArtwork: WallArtwork {
        if let cachedWalls { return cachedWalls }
        let artwork = WallArtwork(project.wallParts())
        cachedWalls = artwork
        return artwork
    }
    var canUndo: Bool { !history.isEmpty }
    var canRedo: Bool { !future.isEmpty }
    var filename: String {
        if let url { return url.lastPathComponent }
        let name = book.name ?? (book.evacuations.contains { $0.snapshot.project.sample } ? "示例厂房" : "未命名")
        return FileKind.safeStem(name, fallback: "未命名") + ".evac"
    }

    var checks: [CheckItem] {
        let overviewShare = Double(PaperGeometry(portrait: project.portrait).overviewShare)
        let overviewArea = CheckItem(id: .overview, title: "总平面图占比",
                                     detail: "\(overviewShare.formatted(.percent.precision(.fractionLength(1)))) / ≤ 10%",
                                     warning: overviewShare > 0.1)
        let small = project.marks.reduce(0) { total, mark in
            total + (mark.tool == .you && mark.height < 7 ? 1 : mark.facilityItems.filter { $0.height < 7 }.count)
        }
        let missing = project.missingFields.count
        let hasPosition = project.marks.contains { $0.tool == .you }
        let noticePresent = !project.notice.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return [
            CheckItem(id: .paper, title: "成品幅面", detail: project.paper.rawValue + " · 公共区按 A3 示例",
                      warning: project.paper == .a4),
            CheckItem(id: .scale, title: "图纸比例尺", detail: project.scale.map { "1:\($0) · 场景阈值待校验" } ?? "待两点标定",
                      warning: project.scale == nil),
            CheckItem(id: .heading, title: "图名与字高", detail: "显示图名栏", previewOnly: true),
            CheckItem(id: .wall, title: "墙体线宽", detail: "查看详图墙体", previewOnly: true),
            CheckItem(id: .sign, title: "安全标志高度", detail: small == 0 ? "标志高度字段 ≥ 7 mm" : "\(small) 个标志高度字段低于 7 mm",
                      warning: small > 0),
            overviewArea,
            project.noticeSizeCheck,
            CheckItem(id: .fields, title: "必填要素与安全色",
                      detail: "图签 \(6 - missing)/6 项" + (hasPosition ? "" : " · 缺少您在此") + (noticePresent ? "" : " · 缺少通告"),
                      warning: missing > 0 || !hasPosition || !noticePresent)
        ]
    }

    func update(status message: String? = nil, _ edit: (inout Project) -> Void) {
        var next = snapshot
        edit(&next.project)
        replace(next)
        if let message { status = message }
    }

    func replace(_ proposed: Snapshot, record: Bool = true) {
        var next = proposed
        if (next.project.wallRiskFills?.isEmpty == false || next.project.marks.contains { $0.riskLevel != nil && $0.cuts?.isEmpty == false }),
           next.project.wallRiskFills != project.wallRiskFills || next.project.riskWallGeometry != project.riskWallGeometry {
            next.project.validateRiskFills(previous: project)
        }
        guard next != snapshot else { return }
        var revised = book
        revised.activeSheet.snapshot = next
        if record { revised.lastEditedID = revised.activeID }
        replaceBook(revised, record: record)
    }

    private func replaceBook(_ proposed: ProjectBook, record: Bool = true) {
        var next = proposed
        if mode == .risk, next.isOverview {
            if let floor = next.evacuations.first { next.activeID = floor.id }
            else { mode = .evacuation }
        }
        guard next != book else { return }
        if record {
            history.append(book)
            if history.count > 50 { history.removeFirst() }
            future.removeAll()
        }
        let data = next.activeSheet.snapshot.baseData
        let dataChanged = snapshot.baseData != data
        let changedSheet = activeSheetID != next.activeID
        if changedSheet || next.activeSheet.snapshot.project.marks != project.marks { cachedWalls = nil }
        book = next
        if dataChanged { reference = data.flatMap(NSImage.init(data:)) }
        if changedSheet { resetSheetControls() }
    }

    func reset(_ next: Snapshot, url: URL? = nil) {
        reset(ProjectBook(single: next), url: url)
    }

    func reset(_ next: ProjectBook, url: URL? = nil) {
        mode = .evacuation
        suspendedRouteDrafts.removeAll()
        history.removeAll()
        future.removeAll()
        lastElementPaste = nil
        replaceBook(next, record: false)
        self.url = url
        editingSheetID = nil
        resetSheetControls()
        status = project.sample ? "已载入示例厂房" : "工程已就绪"
    }

    private func resetSheetControls() {
        draft.removeAll()
        editingMark = nil
        editingTitle = nil
        divideStart = nil
        selection = nil
        cutStart = nil
        highlighted = nil
        group = .architecture
        inspection = false
        calibration = false
        zoom = 1
        pan = .zero
        tool = .select
    }

    func openSheet(_ id: UUID) {
        guard id != activeSheetID, book.sheet(id: id) != nil else { return }
        var next = book
        next.activeID = id
        replaceBook(next, record: false)
        status = "已切换到 " + book.activeSheet.name
    }

    func addEvacuation() {
        var next = book
        let names = Set(next.evacuations.map(\.name))
        var number = next.evacuations.count + 1
        while names.contains("疏散图 \(number)") { number += 1 }
        var drawing = Project(paper: next.defaultFormat.paper, portrait: next.defaultFormat.portrait)
        if let name = next.name { drawing[.facility] = name }
        let page = PlanSheet(name: "疏散图 \(number)",
                             snapshot: Snapshot(project: drawing))
        next.evacuations.append(page)
        next.activeID = page.id
        replaceBook(next)
        status = "已新增 " + page.name
    }

    func renameEvacuation(_ id: UUID, to name: String) {
        let cleaned = PlanSheet.cleanedName(name)
        guard !cleaned.isEmpty, let index = book.evacuations.firstIndex(where: { $0.id == id }),
              book.evacuations[index].name != cleaned else { return }
        var next = book
        next.evacuations[index].name = cleaned
        replaceBook(next)
        status = "已重命名为 " + cleaned
    }

    func duplicateEvacuation(_ id: UUID) {
        guard let index = book.evacuations.firstIndex(where: { $0.id == id }) else { return }
        var next = book
        var copy = next.evacuations[index]
        copy.id = UUID()
        let names = Set(next.evacuations.map(\.name))
        let stem = String(copy.name.prefix(47)) + " 副本"
        copy.name = stem
        var number = 2
        while names.contains(copy.name) {
            copy.name = "\(stem) \(number)"
            number += 1
        }
        next.evacuations.insert(copy, at: index + 1)
        next.activeID = copy.id
        replaceBook(next)
        status = "已复制 " + book.evacuations[index].name
    }

    func deleteEvacuation(_ id: UUID) {
        guard let index = book.evacuations.firstIndex(where: { $0.id == id }) else { return }
        var next = book
        let removed = next.evacuations.remove(at: index)
        if next.lastEditedID == id { next.lastEditedID = nil }
        if next.activeID == id {
            next.activeID = next.evacuations.isEmpty ? next.overview.id : next.evacuations[min(index, next.evacuations.count - 1)].id
        }
        replaceBook(next)
        status = "已删除 \(removed.name) · 可撤销"
    }

    func setOverviewHighlight(_ highlight: OverviewHighlight?) {
        guard !isOverview, highlight?.isValid != false else { return }
        var next = book
        guard next.activeSheet.overviewHighlight != highlight else { return }
        next.activeSheet.overviewHighlight = highlight
        next.lastEditedID = next.activeID
        replaceBook(next)
        status = highlight == nil ? "已清除本页建筑高亮" : "已标记本页所在建筑"
    }

    func undo() {
        guard let next = history.popLast() else { return }
        future.append(book)
        replaceBook(next, record: false)
        selection = nil
        cutStart = nil
        divideStart = nil
        editingMark = nil
        if tool == .cut { tool = .select }
        status = "已撤销"
    }

    func redo() {
        guard let next = future.popLast() else { return }
        history.append(book)
        replaceBook(next, record: false)
        selection = nil
        cutStart = nil
        divideStart = nil
        editingMark = nil
        if tool == .cut { tool = .select }
        status = "已重做"
    }

    func choose(_ next: Tool) {
        guard next != .assembly || isOverview else { return }
        guard next.visible(in: mode), next != .route || mode == .evacuation else { return }
        if next == .cut {
            let allowed = selection.map { selection in
                if case .wall(let wall) = selection { return project.visiblePart(wall) != nil }
                return selectedMarks.first?.tool.isRoom == true
            } ?? false
            guard allowed else {
                status = "请先选中一段墙体或一个房间"
                return
            }
        }
        cutStart = nil
        divideStart = nil
        editingMark = nil
        if ![.select, .cut].contains(next) { selection = nil }
        tool = next
        draft.removeAll()
        highlighted = nil
        status = next.hint
        if next == .measure, reference != nil { update { $0.referenceVisible = true } }
    }

    func act(from start: CGPoint, to end: CGPoint, tolerance: CGFloat = 9) {
        if tool.isStroke && tool != .split {
            guard start.distance(to: end) >= 5 else { return }
            if [.rectangle, .ellipse, .equipment, .elevator].contains(tool), min(abs(end.x - start.x), abs(end.y - start.y)) < 2 { return }
            var mark = Mark(tool: tool, points: [start, end])
            if tool == .equipment { mark.text = "生产设备"; mark.textHeight = 3.5 }
            update(status: "已添加" + tool.displayName) { $0.marks.append(mark) }
            if tool == .equipment { startTextEdit(mark.id) }
            return
        }

        switch tool {
        case .measure:
            if draft.count == 2 { draft.removeAll() }
            if let first = draft.first, first.distance(to: end) < 2 {
                status = "两点过近，请重新选择"
                return
            }
            draft.append(end)
            if draft.count == 2 { calibration = true } else { status = "已选第一点，请选择第二点" }
        case .route:
            guard draft.count < Mark.routePointLimit else { status = "路线已达到折点上限，请双击完成"; return }
            if let last = draft.last, last.distance(to: end) < 3 { return }
            draft.append(end)
            status = draft.count < 2 ? "选择下一个路线节点" : "单击添加折点，双击或 Return 完成"
        case .erase:
            selection = visibleProject.pick(at: end, tolerance: tolerance)
            deleteSelection()
        case .cut:
            cut(at: end, tolerance: tolerance)
        case .select:
            select(at: end, tolerance: tolerance)
        case .door, .doubleDoor, .window:
            guard var anchor = project.anchor(at: end, tolerance: tolerance, fitting: sizeForPlacement(tool)),
                  let curve = project.curve(for: anchor.key) else {
                status = "请在有足够宽度的墙体上放置" + tool.displayName
                return
            }
            anchor.reversed = tool.isDoor && doorReversed
            update(status: "已沿墙放置" + tool.displayName) {
                $0.marks.append(Mark(tool: tool, points: [curve.point(anchor.position)], anchor: anchor))
            }
        case .stairs:
            let placement = visibleProject.stairPlacement(at: end, tolerance: tolerance, options: snap)
            update(status: placement.guides.isEmpty ? "已添加楼梯" : "已沿墙放置楼梯") {
                $0.marks.append(placement.mark)
            }
        case .label:
            if let existing = project.hitLabel(at: end, tolerance: tolerance) {
                startTextEdit(existing.id)
            } else {
                let mark = Mark(tool: .label, points: [end], text: isOverview ? "区域名称" : "房间", textHeight: 3.5)
                update { $0.marks.append(mark) }
                startTextEdit(mark.id)
            }
        case .assembly:
            guard isOverview else { return }
            update(status: "已添加" + Tool.assembly.displayName) {
                $0.marks.append(Mark(tool: .assembly, points: [end], height: sizeForPlacement(tool)))
            }
        case .riskFill:
            fillRisk(at: end)
        case .riskSign:
            placeSafetySign(at: end, pointer: end, tolerance: tolerance)
        case .split, .merge, .room, .signGroup:
            break
        default:
            update {
                $0.marks.append(Mark(tool: tool, points: [end], height: sizeForPlacement(tool)))
            }
            status = "已添加" + tool.displayName
        }
    }

    func placeFacility(_ tool: Tool, at snapped: CGPoint, pointer: CGPoint, tolerance: CGFloat) {
        guard let mark = facilityPlacement(tool, at: snapped, pointer: pointer, tolerance: tolerance) else {
            status = "消防设施组合已满"
            return
        }
        commitSignPlacement(mark, added: "已添加" + tool.displayName, grouped: "已加入消防设施组合 · 右键切换排列")
    }

    func facilityPlacement(_ tool: Tool, at snapped: CGPoint, pointer: CGPoint, tolerance: CGFloat) -> Mark? {
        if var group = project.hitFacility(at: pointer, tolerance: tolerance), group.tool != .assembly {
            let items = group.facilityItems
            guard let first = items.first, items.count < 1_000 else { return nil }
            group.tool = .signGroup
            group.signs = items + [FacilitySign(tool: tool, height: first.height)]
            group.exitArrow = nil
            return group
        }
        return Mark(tool: tool, points: [snapped], height: sizeForPlacement(tool))
    }

    func commitSignPlacement(_ mark: Mark, added: String, grouped: String) {
        if let index = project.marks.firstIndex(where: { $0.id == mark.id }) {
            update(status: grouped) { $0.marks[index] = mark }
        } else {
            update(status: added) { $0.marks.append(mark) }
        }
    }

    func setExitArrow(_ direction: ExitArrowDirection, on id: UUID, member: Int) {
        guard let index = project.marks.firstIndex(where: { $0.id == id }) else { return }
        let mark = project.marks[index]
        let items = mark.facilityItems
        guard items.indices.contains(member), items[member].tool == .exit, items[member].arrowDirection != direction else { return }
        let value: ExitArrowDirection? = direction == .none ? nil : direction
        update {
            if mark.tool == .signGroup {
                $0.marks[index].signs?[member].exitArrow = value
            } else {
                $0.marks[index].exitArrow = value
            }
        }
    }

    func rightClick(at point: CGPoint, tolerance: CGFloat) {
        if tool.isDoor {
            doorReversed.toggle()
            status = doorReversed ? "门开启方向已翻转" : "门开启方向已恢复"
        } else if mode == .risk, tool == .select || tool == .riskSign,
                  let item = project.hitSafetySign(at: point, tolerance: tolerance) {
            cycleSafetySignLayout(item.id)
        } else if let item = project.hitFacility(at: point, tolerance: tolerance), item.tool == .signGroup,
                  let index = project.marks.firstIndex(where: { $0.id == item.id }) {
            let layout = (item.signLayout ?? .row).next
            update(status: "组合排列：" + layout.title) { $0.marks[index].signLayout = layout }
        }
    }

    func completeRoute() {
        guard tool == .route, draft.count >= 2 else { return }
        update(status: "已添加疏散路线") {
            $0.marks.append(Mark(tool: .route, points: draft, routeWeight: routeWeight,
                                 customRouteMultiplier: customRouteMultiplier))
        }
        draft.removeAll()
    }

    func select(at point: CGPoint, tolerance: CGFloat, adding: Bool = false) {
        select(visibleProject.pick(at: point, tolerance: tolerance), adding: adding)
    }

    func select(_ hit: Selection?, adding: Bool = false, keepGroup: Bool = false) {
        guard let hit else {
            if !adding { selection = nil }
            updateSelectionStatus()
            return
        }
        if adding {
            if let index = selections.firstIndex(where: { $0.owner == hit.owner }) { selections.remove(at: index) }
            else { selections.append(hit) }
        } else if !keepGroup || !selections.contains(where: { $0.owner == hit.owner }) {
            selection = hit
        }
        updateSelectionStatus()
    }

    func selectContained(_ items: [Selection], adding: Bool) {
        if adding {
            let alreadySelected = Set(selections.map(\.owner))
            selections += items.filter { !alreadySelected.contains($0.owner) }
        } else {
            selections = items
        }
        updateSelectionStatus()
    }

    private func updateSelectionStatus() {
        if selections.count > 1 {
            status = "已选 \(selections.count) 个图元 · 可批量拖动"
        } else if case .wall = selection {
            status = "已选墙段 · 可裁断、移动或删除"
        } else if let mark = selectedMarks.first {
            status = "已选" + mark.tool.displayName
            if mark.symbolPose != nil { status += " · Shift 拖角等比，Shift 旋转每 45°" }
        } else { status = "未选中图元" }
    }

    func startTextEdit(_ id: UUID) {
        guard let mark = project.marks.first(where: { $0.id == id && [.label, .equipment].contains($0.tool) }) else { return }
        selection = .mark(id)
        editingMarkText = mark.text ?? ""
        editingMark = id
        tool = .select
        status = "编辑文字 · Return 完成，Esc 取消"
    }

    func setText(_ text: String, for id: UUID) {
        guard let index = project.marks.firstIndex(where: { $0.id == id }) else { return }
        let clean = Self.cleanedMarkText(text)
        update(status: "已更新文字") {
            $0.marks[index].text = clean
        }
        if editingMark == id { editingMark = nil }
    }

    private static func cleanedMarkText(_ text: String) -> String {
        String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(120))
    }

    func finishSheetRename(_ id: UUID) {
        guard editingSheetID == id else { return }
        editingSheetID = nil
        renameEvacuation(id, to: editingSheetName)
    }

    func applySavedTextEdits(_ saved: ProjectBook) {
        guard saved == bookForSaving else { return }
        replaceBook(saved)
        editingMark = nil
        editingSheetID = nil
    }

    func deleteSelection(cutting: Bool = false) {
        guard !selections.isEmpty else { return }
        var next = project
        let removed = Set(selections.compactMap { item -> UUID? in
            if case .mark(let id) = item { return id }
            return nil
        })
        for item in selections {
            if case .wall(let wall) = item, let part = project.visiblePart(wall) {
                next.removeWallRange(part.span, on: part.key)
            }
        }
        next.marks = next.marks.compactMap { mark in
            if removed.contains(mark.id) { return nil }
            if let anchor = mark.anchor, removed.contains(anchor.key.owner) {
                return cutting ? project.detachedFixture(mark) : nil
            }
            return mark
        }
        update(status: cutting ? "已剪切选中图元 · 可撤销" : "已删除选中图元") { $0 = next }
        selection = nil
        editingMark = nil
        cutStart = nil
        if tool == .cut { tool = .select }
    }

    func movedProject(_ items: [Selection], by delta: CGPoint, origin: CGPoint, tolerance: CGFloat,
                      snapping: Bool = true) -> MoveProposal? {
        let ids = Set(items.map(\.owner))
        guard !ids.isEmpty else { return nil }
        let selected = project.marks.indices.filter { ids.contains(project.marks[$0].id) }
        let movingWalls = selected.contains { index in
            let kind = project.marks[index].tool
            return kind.isRoom || [.wall, .split].contains(kind)
        }
        let alignment: MoveAlignment
        if !snapping {
            alignment = MoveAlignment(delta: delta)
        } else if movingWalls {
            alignment = project.alignMovingWalls(ids, by: delta, tolerance: tolerance, options: snap)
        } else if selected.contains(where: { project.marks[$0].tool == .stairs }) {
            alignment = project.alignMovingStairs(ids, by: delta, tolerance: tolerance, options: snap)
        } else {
            let target = visibleProject.snap(origin + delta, tolerance: tolerance, options: snap, excluding: ids)
            alignment = MoveAlignment(delta: target.point - origin, guides: target.hasTarget ? [[target.point]] : [])
        }
        var result = project
        for index in selected where !project.marks[index].tool.needsWall {
            result.marks[index] = project.marks[index].shifted(by: alignment.delta)
        }
        var guides = alignment.guides
        for index in selected where project.marks[index].tool.needsWall {
            let mark = project.marks[index]
            if let anchor = mark.anchor, ids.contains(anchor.key.owner) { continue }
            if mark.anchor == nil, mark.fixtureStyle != nil {
                result.marks[index] = mark.shifted(by: alignment.delta)
                continue
            }
            guard let original = project.attachedPoint(for: mark),
                  var attached = result.anchor(at: original + alignment.delta, tolerance: tolerance,
                                               fitting: mark.anchor?.length ?? mark.tool.attachmentLength, ignoring: mark.id),
                  let curve = result.curve(for: attached.key) else { return nil }
            attached.reversed = mark.anchor?.reversed ?? false
            let point = curve.point(attached.position)
            result.marks[index].points = [point]
            result.marks[index].anchor = attached
            if snapping && guides.isEmpty { guides = [[point]] }
        }
        return MoveProposal(project: result, guides: guides)
    }

    func commitMove(_ proposed: MoveProposal?) {
        guard let proposed else {
            status = "门窗需在有足够宽度的墙体上"
            return
        }
        let message = selections.count > 1 ? "已批量移动 \(selections.count) 个图元" : "已移动图元"
        let snapMessage = proposed.guides.count >= 2 ? " · 已吸附两条墙体" :
            proposed.guides.first?.count == 2 ? " · 已吸附到墙体" : ""
        update(status: message + snapMessage) { $0 = proposed.project }
    }

    func commitRoomResize(_ proposed: Project?) {
        guard let proposed else {
            status = "拉伸后墙段无法保留门窗，请调整尺寸"
            return
        }
        if proposed != project {
            update(status: "已调整房间大小 · 可撤销") { $0 = proposed }
        }
    }

    func mergeSelectedRooms() {
        let rooms = selectedMarks.filter { $0.tool.isRoom }
        guard rooms.count >= 2,
              let contour = RoomTopology.union(rooms, walls: project.wallParts(includeOpenings: false)) else {
            alert = "合并的房间必须有重合部分"
            return
        }
        var group = Mark.room(contour, lineWidth: rooms.compactMap(\.wallWidth).max())
        if let level = rooms.first?.riskLevel, rooms.allSatisfy({ $0.riskLevel == level }) { group.riskLevel = level }
        replaceSelected(Set(rooms.map(\.id)), with: [group], message: "已合并为一个房间 · 已去除内部墙体")
    }

    func assembleSelectedWalls() {
        let walls = selectedMarks
        let segments: [(CGPoint, CGPoint)] = walls.compactMap { mark in
            guard [.wall, .split].contains(mark.tool), mark.points.count == 2, (mark.cuts ?? []).isEmpty else { return nil }
            return (mark.points[0], mark.points[1])
        }
        guard walls.count == segments.count, let boundary = RoomTopology.closedOutline(from: segments) else {
            alert = "所选墙体未形成闭合图形"
            return
        }
        let ids = Set(walls.map(\.id))
        var room = Mark.room([boundary])
        room.riskLevel = project.riskLevel(forWalls: ids, outline: boundary)
        replaceSelected(ids, with: [room], message: "已合成闭合房间")
    }

    func convertSelectedRoom() {
        guard let room = selectedMarks.first, selections.count == 1,
              room.tool.isRoom, room.tool != .ellipse else { return }
        let walls = room.roomContours.flatMap(RoomTopology.edges).map {
            Mark(tool: .wall, points: [$0.0, $0.1], wallWidth: room.wallWidth)
        }
        replaceSelected([room.id], with: walls, message: "已转换为独立墙体", preserveRiskFrom: room)
    }

    func divideRoom(from first: WallHit, to second: WallHit) {
        guard first.point.distance(to: second.point) > 3 else { return }
        if RoomTopology.crosses(first.point, second.point, walls: project.wallParts()) {
            alert = "分割线不能跨越墙体"
            return
        }
        guard first.part.key != second.part.key ||
              project.marks.contains(where: { $0.id == first.part.key.owner && $0.tool == .ellipse }) else {
            status = "请选择另一段墙体作为终点"
            return
        }
        let candidates = project.marks.filter { $0.tool.isRoom }
        for room in candidates {
            guard let halves = RoomTopology.split(room, from: first.point, to: second.point) else { continue }
            let pieces = halves.map { contours in
                var piece = Mark.room(contours, lineWidth: room.wallWidth)
                piece.riskLevel = room.riskLevel
                return piece
            }
            replaceSelected([room.id], with: pieces, message: "已分割为两个独立房间")
            return
        }
        if let enclosure = RoomTopology.enclosure(in: project.marks, first: first.part.key.owner, second: second.part.key.owner),
           let halves = RoomTopology.split(.room([enclosure.outline]), from: first.point, to: second.point) {
            let level = project.riskLevel(forWalls: enclosure.walls, outline: enclosure.outline)
            let pieces = halves.map { contours in
                var piece = Mark.room(contours)
                piece.riskLevel = level
                return piece
            }
            replaceSelected(enclosure.walls, with: pieces, message: "已分割闭合墙体并生成两个房间")
            return
        }
        alert = "分割线需要将同一个闭合房间分成两个闭合区域"
    }

    private func replaceSelected(_ removed: Set<UUID>, with added: [Mark], message: String, preserveRiskFrom room: Mark? = nil) {
        var next = project
        guard next.replaceGeometry(removed, with: added) else {
            alert = "保留的墙段无法容纳原有门窗，请调整分割线或先移动门窗"
            return
        }
        if let room, let level = room.riskLevel, let face = next.riskFaces().first(where: { $0.matches(room) }) {
            next.setRisk(level, on: face, at: face.probe)
        }
        update(status: message) { $0 = next }
        selections = added.map { .mark($0.id) }
        divideStart = nil
        cutStart = nil
        tool = .select
    }

    func cutHit(at point: CGPoint, tolerance: CGFloat) -> WallHit? {
        if case .mark(let id) = selection, selectedMarks.first?.tool.isRoom == true {
            return project.pickWall(at: point, tolerance: tolerance, owner: id)
        }
        guard case .wall(let wall) = selection,
              let part = project.visiblePart(wall) else { return nil }
        let hit = part.nearest(to: point)
        return hit.point.distance(to: point) <= tolerance ? hit : nil
    }

    private func cut(at point: CGPoint, tolerance: CGFloat) {
        guard let hit = cutHit(at: point, tolerance: tolerance) else {
            status = "请点击已选中的墙段"
            return
        }
        guard let first = cutStart else {
            selection = .wall(WallSelection(key: hit.part.key, position: hit.position))
            cutStart = hit
            status = "已记录第一个点，请在同一墙段上点击第二点"
            return
        }
        guard first.point.distance(to: hit.point) >= 2 else {
            status = "两点过近，请重新选择第二点"
            return
        }
        let span = min(first.position, hit.position)...max(first.position, hit.position)
        update(status: "已移除两点之间的墙体 · 可撤销") {
            $0.removeWallRange(span, on: hit.part.key)
        }
        cutStart = nil
        selection = nil
        tool = .select
    }

    func commitBase(_ pose: BasePose, status message: String) {
        guard let current = project.basePose, !current.frozen, pose.valid else { return }
        update(status: message) {
            $0.basePose = pose
            if abs(pose.width - current.width) > 0.01 || abs(pose.height - current.height) > 0.01 {
                $0.scale = nil
            }
        }
    }

    func clearBase() {
        var next = snapshot
        next.baseData = nil
        next.project.basePose = nil
        next.project.referenceVisible = false
        replace(next)
        if tool == .measure { choose(.select) }
        status = "已清除底图 · 可撤销"
    }
}

extension Project {
    fileprivate mutating func removeWallRange(_ span: ClosedRange<CGFloat>, on key: WallKey) {
        guard let index = marks.firstIndex(where: { $0.id == key.owner }) else { return }
        var cuts = marks[index].cuts ?? []
        cuts.append(WallCut(edge: key.edge, start: span.lowerBound, end: span.upperBound))
        marks[index].cuts = cuts
    }

    func upgraded(referenceSize: CGSize?) -> Project {
        var result = self
        if version == 1, sample { result.addSampleArchitecture() }
        if result.basePose == nil, let referenceSize {
            result.basePose = .fitted(to: referenceSize, frozen: true)
        }
        if version == 1 {
            let originals = result.marks.filter { [.door, .window].contains($0.tool) && $0.anchor == nil }
            for original in originals {
                guard let at = original.points.first,
                      let anchor = result.anchor(at: at, tolerance: 10, fitting: original.tool == .door ? 26 : 28),
                      let index = result.marks.firstIndex(where: { $0.id == original.id }) else { continue }
                result.marks[index].anchor = anchor
            }
        }
        result.version = 3
        result.validateRiskFills()
        return result
    }

    private mutating func addSampleArchitecture() {
        let outline: [CGPoint] = [
            .init(x: 52, y: 156), .init(x: 596, y: 156), .init(x: 596, y: 442), .init(x: 509, y: 442),
            .init(x: 509, y: 469), .init(x: 376, y: 469), .init(x: 376, y: 442), .init(x: 52, y: 442),
            .init(x: 52, y: 156)
        ]
        var building = zip(outline, outline.dropFirst()).map { a, b in
            Mark(tool: .wall, points: [a, b], wallWidth: 4)
        }
        let inner: [[(CGFloat, CGFloat)]] = [
            [(52, 265), (596, 265)], [(52, 333), (596, 333)], [(173, 156), (173, 265)], [(300, 156), (300, 265)],
            [(435, 156), (435, 265)], [(524, 156), (524, 265)], [(155, 333), (155, 442)], [(252, 333), (252, 442)],
            [(344, 333), (344, 442)], [(509, 333), (509, 442)], [(447, 333), (447, 358)],
            [(447, 358), (417, 358)], [(417, 358), (417, 469)]
        ]
        building += inner.map { line in Mark(tool: .wall, points: line.map { CGPoint(x: $0.0, y: $0.1) }) }
        marks.insert(contentsOf: building, at: 0)

        func degree(_ index: Int, _ point: CGPoint, _ length: CGFloat, reversed: Bool = false) -> WallAnchor {
            let curve = WallCurve.line(building[index].points[0], building[index].points[1])
            return WallAnchor(key: WallKey(owner: building[index].id, edge: 0),
                              position: curve.closest(to: point, in: 0...1), length: length, reversed: reversed)
        }
        let windows: [(Int, CGFloat, CGFloat, CGFloat)] = [
            (0,106,156,72),(0,233,156,76),(0,362,156,80),(0,471,156,46),(0,553,156,45),
            (6,99,442,58),(6,203,442,57),(6,300,442,45),(4,452,469,39),
            (1,596,194,43),(1,596,390,42)
        ]
        for (index,x,y,w) in windows {
            let at = CGPoint(x: x, y: y)
            marks.append(Mark(tool: .window, points: [at], anchor: degree(index, at, w)))
        }
        for (index,y,values) in [(8,265,[120,239,363,472,562]), (9,333,[112,202,289,389,475,551])] {
            for x in values {
                let point = CGPoint(x: CGFloat(x), y: CGFloat(y))
                let anchor = degree(index, point, 26, reversed: index == 9)
                marks.append(Mark(tool: .door, points: [point], anchor: anchor))
            }
        }
        let labels: [(CGFloat, CGFloat, String)] = [
            (119,205,"品质检验"), (237,205,"装配区"), (368,205,"测试间"), (479,205,"会议室"), (561,205,"设备间"),
            (105,390,"收货区"), (204,390,"备料间"), (293,390,"耗材间"), (381,390,"维修间"), (477,397,"成品区"),
            (399,416,"西楼梯"), (556,430,"东楼梯")
        ]
        for (x, y, title) in labels {
            marks.append(Mark(tool: .label, points: [CGPoint(x: x, y: y)], height: title.hasSuffix("楼梯") ? 5 : 7,
                              text: title))
        }
        marks += [
            Mark(tool: .stairs, points: [CGPoint(x: 533, y: 350), CGPoint(x: 578, y: 424)]),
            Mark(tool: .stairs, points: [CGPoint(x: 389, y: 423), CGPoint(x: 410, y: 460)])
        ]
    }
}
