import AppKit

enum PlanMode: String, CaseIterable, Identifiable {
    case evacuation = "消防疏散图"
    case risk = "风险四色图"

    var id: Self { self }
}

extension Tool {
    func visible(in mode: PlanMode) -> Bool {
        switch self {
        case .riskSign, .riskFill: return mode == .risk
        default: return true
        }
    }
}

extension Project {
    var hasRiskData: Bool {
        wallRiskFills?.isEmpty == false || !self[.safetyLead].isEmpty || !self[.safetyContact].isEmpty ||
            !self[.riskDate].isEmpty || !self[.riskRevision].isEmpty ||
            marks.contains { $0.riskLevel != nil || $0.tool == .riskSign }
    }
}

@MainActor
extension Workspace {
    var visibleProject: Project {
        var result = project
        result.marks = result.marks.filter { $0.tool.visible(in: mode) }
        return result
    }

    func setMode(_ target: PlanMode) {
        guard mode != target, target != .risk || !book.evacuations.isEmpty else { return }
        if let id = editingMark { setText(editingMarkText, for: id) }
        if let id = editingSheetID { finishSheetRename(id) }
        if tool == .route, !draft.isEmpty { suspendedRouteDrafts[activeSheetID] = draft }
        mode = target
        if target == .risk, isOverview, let floor = book.evacuations.first { openSheet(floor.id) }
        selection = nil
        highlighted = nil
        inspection = false
        calibration = false
        group = target == .risk ? .risk : .architecture
        choose(.select)
        if target == .evacuation, let draft = suspendedRouteDrafts.removeValue(forKey: activeSheetID) {
            group = .fire
            choose(.route)
            self.draft = draft
        }
        status = "已切换到 " + target.rawValue
    }

    func setPageRouteRisk(_ level: RiskLevel) {
        guard mode == .risk, !isOverview else { return }
        let routes = project.marks.indices.filter { project.marks[$0].tool == .route }
        guard !routes.isEmpty else { return }
        update(status: "已将本页 \(routes.count) 条疏散路线设为" + level.title) {
            for index in routes { $0.marks[index].riskLevel = level }
        }
    }

    func chooseRisk(_ level: RiskLevel?) {
        guard mode == .risk else { return }
        riskChoice = level
        choose(.riskFill)
        status = level.map { "点击闭合区域 · " + $0.title } ?? "点击闭合区域清除填色"
    }

    func fillRisk(at point: CGPoint) {
        guard mode == .risk, !isOverview else { return }
        let level = riskChoice
        let result = level.map { "已填色 · " + $0.title } ?? "已清除区域填色"
        if let equipment = project.marks.lastIndex(where: { $0.tool == .equipment && $0.bounds.contains(point) && $0.riskArea > 1 }) {
            update(status: result) { $0.marks[equipment].riskLevel = level }
            return
        }

        let faces = project.riskFaces()
        let face = faces.filter { $0.contains(point) }.min { $0.area < $1.area }
        let rooms = project.marks.indices.filter { index in
            let room = project.marks[index]
            return room.tool.isRoom && room.containsRoom(point) &&
                (room.cuts?.isEmpty != false || face?.matches(room) == true)
        }
        if let index = rooms.min(by: { project.marks[$0].riskArea < project.marks[$1].riskArea }),
           face.map({ $0.area >= project.marks[index].riskArea * 0.996 }) ?? true {
            let room = project.marks[index]
            update(status: result) {
                $0.marks[index].riskLevel = level
                if let face, face.matches(room) { $0.setRisk(nil, on: face, at: point) }
            }
        } else if let face {
            update(status: result) { $0.setRisk(level, on: face, at: point) }
        } else {
            status = "请点击闭合的房间、墙围区域或生产设备框"
        }
    }

    func chooseSafetySign(_ sign: SafetySign) {
        guard mode == .risk else { return }
        pendingSafetySign = sign.id
        choose(.riskSign)
        status = "点击画布放置 " + sign.name
    }

    func placeSafetySign(at point: CGPoint, pointer: CGPoint, tolerance: CGFloat) {
        guard mode == .risk, let id = pendingSafetySign, let sign = SafetySignLibrary.shared.sign(id) else { return }
        guard let mark = safetySignPlacement(at: point, pointer: pointer, tolerance: tolerance) else {
            status = "安全标志组合已满"
            return
        }
        commitSignPlacement(mark, added: "已添加 " + sign.name, grouped: "已加入安全标志组合 · 右键切换排列")
    }

    func safetySignPlacement(at point: CGPoint, pointer: CGPoint, tolerance: CGFloat) -> Mark? {
        guard mode == .risk, let id = pendingSafetySign, SafetySignLibrary.shared.sign(id) != nil else { return nil }
        if var group = project.hitSafetySign(at: pointer, tolerance: tolerance) {
            guard let signs = group.safetySigns, signs.count < 256 else { return nil }
            group.safetySigns = signs + [id]
            return group
        }
        return Mark(tool: .riskSign, points: [point], height: sizeForPlacement(.riskSign), safetySigns: [id])
    }

    func cycleSafetySignLayout(_ id: UUID) {
        guard mode == .risk, let index = project.marks.firstIndex(where: { $0.id == id && $0.tool == .riskSign }),
              let signs = project.marks[index].safetySigns, signs.count > 1 else { return }
        let layout = (project.marks[index].safetySignLayout ?? .row).next
        update(status: "安全标志排列 · " + layout.title) { $0.marks[index].safetySignLayout = layout }
    }
}

extension Project {
    func wallEndpointMoved(_ id: UUID, index: Int, to target: CGPoint) -> Project? {
        guard (0...1).contains(index), target.isValidPlanPoint,
              let position = marks.firstIndex(where: { $0.id == id && [.wall, .split].contains($0.tool) }),
              marks[position].points.count == 2, marks[position].cuts?.isEmpty != false else { return nil }
        var result = self
        result.marks[position].points[index] = target
        let points = result.marks[position].points
        let length = points[0].distance(to: points[1])
        guard length > 2 else { return nil }
        for other in result.marks.indices {
            guard let anchor = result.marks[other].anchor, anchor.key.owner == id else { continue }
            let half = anchor.length / (2 * length)
            guard anchor.position - half >= -0.00001, anchor.position + half <= 1.00001 else { return nil }
            result.marks[other].points = [points[0].interpolate(to: points[1], at: anchor.position)]
        }
        result.validateRiskFills()
        return result
    }
}
