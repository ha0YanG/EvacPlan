import AppKit
import SwiftUI
import UniformTypeIdentifiers

@MainActor
struct Workbench: View {
    @ObservedObject var workspace: Workspace
    let session: ProjectSession
    @FocusState private var titleFocus: TitleField?
    @State private var meters = "2.40"
    @State private var customAngle = "0"
    @State private var baseAngle = "0"
    @State private var exportAll = false
    @State private var hideExportPositionMarkers = false

    private let architecturalTools: [Tool] = [.rectangle, .ellipse, .wall, .split, .cut, .erase, .select]
    private let features: [Tool] = [.door, .doubleDoor, .window, .stairs, .elevator, .equipment, .label, .leader, .northArrow]
    private let symbols: [Tool] = [.exit, .extinguisher, .hydrant, .alarm, .firstAid]

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            Divider()
            HStack(spacing: 0) {
                tooling.frame(width: 209)
                Divider()
                stage
                Divider()
                inspector.frame(width: 290)
            }
            Divider()
            statusBar
        }
        .font(.system(size: 13))
        .background(workspace.mode == .risk ? workspace.mode.panelColor : Color(nsColor: .windowBackgroundColor))
        .tint(workspace.mode.accent)
        .preferredColorScheme(.light)
        .navigationTitle(workspace.filename)
        .onDisappear(perform: session.rememberCurrentPage)
        .sheet(isPresented: $workspace.calibration, onDismiss: {
            if workspace.tool == .measure { workspace.draft.removeAll() }
        }) {
            calibrationSheet
        }
        .alert("无法完成操作", isPresented: Binding(
            get: { workspace.alert != nil },
            set: { if !$0 { workspace.alert = nil } }
        )) {
            Button("好") { workspace.alert = nil }
        } message: {
            Text(workspace.alert ?? "")
        }
        .onChange(of: workspace.editingTitle) { _, selection in titleFocus = selection }
        .onChange(of: workspace.project.angle, initial: true) { _, value in customAngle = value.formatted() }
        .onChange(of: workspace.project.basePose?.angle, initial: true) { _, value in
            baseAngle = value.map { String((($0 * 10).rounded()) / 10) } ?? "0"
        }
        .onExitCommand {
            if workspace.canExitFocus {
                workspace.detailOnly = false
                return
            }
            workspace.selection = nil
            workspace.choose(.select)
        }
    }

    private var toolbar: some View {
        ViewThatFits(in: .horizontal) {
            toolbarItems(compact: false)
            toolbarItems(compact: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .buttonStyle(.bordered)
        .controlSize(.regular)
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(workspace.mode == .risk ? workspace.mode.rulerColor : .clear)
    }

    private func toolbarItems(compact: Bool) -> some View {
        HStack(spacing: 9) {
            iconButton("返回启动页", "house", session.returnToStart)
            toolbarDivider
            Button(action: session.requestNewProject) {
                Label("新建", systemImage: "doc.badge.plus")
            }
            .keyboardShortcut("n")
            Button { session.requestOpenPanel() } label: { Label("打开", systemImage: "folder") }
                .keyboardShortcut("o")
            Button { session.requestSave() } label: { Label("保存", systemImage: "square.and.arrow.down") }
                .keyboardShortcut("s")
            Button("另存为") { session.requestSave(asNew: true) }
                .keyboardShortcut("s", modifiers: [.command, .shift])
            toolbarDivider
            iconButton("撤销", "arrow.uturn.backward", workspace.undo)
                .keyboardShortcut("z")
                .disabled(!workspace.canUndo)
            iconButton("重做", "arrow.uturn.forward", workspace.redo)
                .keyboardShortcut("z", modifiers: [.command, .shift])
                .disabled(!workspace.canRedo)
            toolbarDivider
            Picker("画幅", selection: Binding(get: { workspace.project.paper }, set: { size in
                workspace.update { $0.paper = size }
            })) {
                ForEach(Paper.allCases) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.menu)
            .fixedSize()
            Button {
                workspace.update { $0.portrait.toggle() }
            } label: {
                Label(workspace.project.portrait ? "竖向" : "横向",
                      systemImage: workspace.project.portrait ? "rectangle.portrait" : "rectangle")
            }
            Menu {
                Toggle("线段吸附", isOn: $workspace.snap.segments)
                Toggle("拐角吸附", isOn: $workspace.snap.corners)
            } label: { Label("吸附", systemImage: "dot.scope") }
            .fixedSize()
            if compact {
                modePicker.pickerStyle(.menu).fixedSize()
            } else {
                modePicker.pickerStyle(.segmented).frame(width: 178)
            }
            Spacer(minLength: 8)
            if workspace.mode == .evacuation {
                if compact {
                    iconButton("合规体检", "checklist") { workspace.inspection = true }
                        .disabled(workspace.isOverview)
                } else {
                    Button { workspace.inspection = true } label: {
                        Label("合规体检", systemImage: "checklist")
                    }
                    .disabled(workspace.isOverview)
                }
            }
            Menu {
                Toggle(workspace.mode == .risk ? "导出全部楼层风险四色图" : "导出本项目全部疏散图", isOn: $exportAll)
                Toggle("隐藏「您在此」标记", isOn: $hideExportPositionMarkers)
                Divider()
                ForEach(PlanFormat.allCases) { format in
                    Button(format.title) { exportPlan(format) }
                        .disabled(workspace.isOverview && !exportAll)
                }
            } label: { Label("导出", systemImage: "square.and.arrow.up") }
            .disabled(workspace.book.evacuations.isEmpty)
            .fixedSize()
            .tint(workspace.mode.accent)
        }
    }

    private var modePicker: some View {
        Picker("图纸模式", selection: Binding(get: { workspace.mode }, set: { workspace.setMode($0) })) {
            ForEach(PlanMode.allCases) { mode in Text(mode.rawValue).tag(mode) }
        }
        .labelsHidden()
        .disabled(workspace.book.evacuations.isEmpty)
        .accessibilityLabel("图纸模式")
    }

    private var toolbarDivider: some View { Divider().frame(height: 19).padding(.horizontal, 2) }

    private var tooling: some View {
        VStack(alignment: .leading, spacing: 0) {
            paneHeader("绘图工具", "slider.horizontal.3")
            HStack(spacing: 5) {
                ForEach(ToolGroup.allCases.filter { $0 != .risk || workspace.mode == .risk }) { group in
                    Button {
                        workspace.group = group
                        workspace.choose(.select)
                    } label: {
                        VStack(spacing: 6) {
                            Image(systemName: group.icon).font(.system(size: 15))
                                .frame(width: 22, height: 22)
                            Text(workspace.isOverview && group == .fire ? "安全标志" : group.rawValue)
                                .font(.system(size: 12, weight: .medium))
                                .lineLimit(1)
                                .frame(height: 16)
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 51)
                        .background(workspace.group == group ? workspace.mode.highlight : .clear, in: RoundedRectangle(cornerRadius: 7))
                        .foregroundStyle(workspace.group == group ? workspace.mode.accent : .secondary)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(workspace.group == group ? .isSelected : [])
                }
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 12)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    switch workspace.group {
                    case .base:
                        referenceTools
                    case .architecture:
                        toolSection(workspace.isOverview ? "建筑与道路轮廓" : "房间与墙体", architecturalTools)
                        roomOperations
                        toolSection("图元与标注", features)
                        VStack(alignment: .leading, spacing: 5) {
                            Text("照片描图").fontWeight(.semibold)
                            Text("Cmd 多选图元。Shift 临时正交，房间绘制时按住 Shift 可画正方形或正圆。")
                                .foregroundStyle(.secondary)
                        }
                        .font(.callout)
                        .padding(9)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(workspace.mode.rulerColor, in: RoundedRectangle(cornerRadius: 6))
                    case .fire:
                        if workspace.mode == .risk {
                            toolSection("定位", [.select, .you])
                            toolSection("消防设施标志", symbols)
                        } else if workspace.isOverview {
                            sectionTitle("总平面图安全标志")
                            toolButton(.assembly)
                        } else {
                            toolSection("路线与定位", [.route, .you])
                            routePicker
                            if workspace.tool == .route {
                                Button("完成路线", action: workspace.completeRoute)
                                    .disabled(workspace.draft.count < 2)
                                    .keyboardShortcut(.return, modifiers: [])
                            }
                            toolSection("消防设施标志", symbols)
                            routeOperations
                        }
                    case .risk:
                        RiskTools(workspace: workspace)
                    }
                }
                .padding(12)
            }
            Spacer(minLength: 0)
        }
        .background(workspace.mode.panelColor)
    }

    private var roomOperations: some View {
        VStack(alignment: .leading, spacing: 6) {
            sectionTitle("房间处理")
            HStack(spacing: 5) {
                operationButton("合并房间", workspace.mergeSelectedRooms)
                operationButton("合成房间", workspace.assembleSelectedWalls)
            }
            operationButton("转换为墙体", workspace.convertSelectedRoom)
                .disabled(workspace.selections.count != 1 || workspace.selectedMarks.first?.tool.isRoom != true ||
                          workspace.selectedMarks.first?.tool == .ellipse)
                .help("选择一个非圆形房间，将其边界转换为独立墙段")
        }
    }

    private var routeOperations: some View {
        VStack(alignment: .leading, spacing: 6) {
            sectionTitle("路线编辑")
            toolButton(.select)
            HStack(spacing: 5) {
                operationButton("路线拆分", workspace.splitSelectedRoute)
                    .disabled(workspace.splittableRoute == nil)
                    .help("选中一条多段路线，在折点处拆分")
                operationButton("路线合并", workspace.mergeSelectedRoutes)
                    .disabled(workspace.selectedRoutes.count < 2)
                    .help("合并相接或相交的路线，沿用首选路线的粗细")
            }
        }
    }

    private func operationButton(_ title: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(.system(size: 12)).frame(maxWidth: .infinity, minHeight: 27)
        }
    }

    private var routePicker: some View {
        let selectedRoute = workspace.singleSelectedRoute
        let weight = selectedRoute.map { $0.routeWeight ?? .medium } ?? workspace.routeWeight
        let multiplier = selectedRoute == nil ? workspace.customRouteMultiplier : selectedRoute?.customRouteMultiplier
        return VStack(alignment: .leading, spacing: 7) {
            HStack {
                sectionTitle("路线粗细")
                Spacer(minLength: 4)
                Button(multiplier == nil ? "自定义" : "返回预设") {
                    workspace.setRouteThickness(weight, custom: multiplier == nil ? Double(weight.multiplier) : nil)
                }
                .buttonStyle(.plain)
                .foregroundStyle(workspace.mode.accent)
            }
            if let multiplier {
                InspectorNumber(title: "倍数（中为 1×）", value: multiplier, range: RouteWeight.customRange) {
                    workspace.setRouteThickness(weight, custom: $0)
                }
                .id(selectedRoute?.id)
            } else {
                Picker("路线粗细", selection: Binding(
                    get: { weight },
                    set: { workspace.setRouteThickness($0) }
                )) {
                    ForEach(RouteWeight.allCases) { weight in Text(weight.rawValue).tag(weight) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
        }
    }

    @ViewBuilder
    private var referenceTools: some View {
        sectionTitle("参考底图")
        Button(action: importReference) {
            Label("导入 JPG 或 PNG", systemImage: "photo.badge.plus")
        }
        if let pose = workspace.project.basePose, workspace.reference != nil {
            Toggle("显示底图", isOn: referenceVisibility)
            Toggle("冻结底图", isOn: Binding(
                get: { workspace.project.basePose?.frozen ?? true },
                set: { frozen in
                    workspace.update(status: frozen ? "底图已冻结" : "底图可移动、旋转和缩放") { $0.basePose?.frozen = frozen }
                    workspace.choose(.select)
                    workspace.status = frozen ? "底图已冻结" : "底图可移动、旋转和缩放"
                }
            ))
            Slider(value: Binding(get: { workspace.project.referenceOpacity }, set: { opacity in
                workspace.update { $0.referenceOpacity = opacity }
            }), in: 0.1...1) {
                Text("透明度")
            }
            if !pose.frozen {
                Button {
                    workspace.update { $0.referenceVisible = true }
                    workspace.choose(.select)
                    workspace.status = "拖动底图、圆形旋转手柄或四角缩放手柄"
                } label: {
                    Label("编辑底图", systemImage: "rectangle.hand.point.up.left")
                }
                HStack {
                    Text("旋转角度")
                    TextField("底图角度", text: $baseAngle)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit {
                            guard var updated = workspace.project.basePose,
                                  let angle = Double(baseAngle), angle.isFinite else {
                                baseAngle = pose.angle.formatted()
                                return
                            }
                            updated.angle = (angle.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360)
                            workspace.commitBase(updated, status: "已旋转底图")
                        }
                        .accessibilityLabel("底图旋转角度")
                    Text("°")
                }
                Text("拖动圆形手柄旋转，拖动四角缩放。按住 Shift 保持比例。")
                    .font(.callout).foregroundStyle(.secondary)
            }
            Button(role: .destructive, action: workspace.clearBase) {
                Label("清除底图", systemImage: "trash")
            }
            Divider()
        }
        toolButton(.measure)
        Text("点选两个位置，再输入实际距离。").font(.callout).foregroundStyle(.secondary)
    }

    private var stage: some View {
        VStack(spacing: 0) {
            HStack(spacing: 9) {
                Image(systemName: "square.3.layers.3d").foregroundStyle(workspace.mode.accent)
                Text(workspace.book.activeSheet.name)
                    .fontWeight(.semibold)
                    .lineLimit(1)
                Text(dimensionsText).font(.caption).foregroundStyle(.secondary).monospacedDigit()
                Spacer()
                Button(workspace.detailOnly ? "退出专注" : "专注模式") { workspace.detailOnly.toggle() }
                    .help(workspace.detailOnly ? "恢复完整图纸版面，也可按 Esc" : "放大中间绘图区")
                Toggle("参考底图", isOn: referenceVisibility)
                    .toggleStyle(.button)
                    .disabled(workspace.reference == nil)
            }
            .frame(height: 42)
            .padding(.horizontal, 13)
            .background(workspace.mode.panelColor)
            Divider()
            DrawingStage(workspace: workspace)
                .id(workspace.activeSheetID)
            Divider()
            SheetTabs(workspace: workspace)
        }
    }

    private var dimensionsText: String {
        let size = workspace.project.paper.dimensions(portrait: workspace.project.portrait)
        return "\(Int(size.width)) × \(Int(size.height)) mm"
    }

    private var referenceVisibility: Binding<Bool> {
        Binding(get: { workspace.project.referenceVisible }, set: { visible in
            workspace.update { $0.referenceVisible = visible }
        })
    }

    private var inspector: some View {
        VStack(spacing: 0) {
            paneHeader("检查器", "slider.vertical.3")
            if !workspace.isOverview, workspace.mode == .evacuation {
                Picker("检查器", selection: $workspace.inspection) {
                    Text("属性").tag(false)
                    Text("合规体检").tag(true)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .padding(.horizontal, 12)
                .padding(.bottom, 12)
            }
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 13) {
                    if workspace.mode == .evacuation, workspace.inspection { inspectionBody } else { properties }
                }
                .padding(13)
            }
        }
        .background(workspace.mode.panelColor)
    }

    @ViewBuilder
    private var properties: some View {
        if let mark = workspace.selectedMarks.first, workspace.selections.count == 1 {
            elementProperties(mark).id(mark.id)
        } else if workspace.selections.count > 1 {
            batchProperties
        } else {
            pageProperties
        }
    }

    @ViewBuilder
    private var pageProperties: some View {
        sectionTitle(workspace.isOverview ? "总图方向" : "详图方向")
        HStack(spacing: 5) {
            ForEach([0, 90, 180, 270], id: \.self) { angle in
                Button { workspace.update { $0.angle = Double(angle) } } label: {
                    Text("\(angle)°").frame(maxWidth: .infinity)
                }
                .tint(workspace.project.angle == Double(angle) ? workspace.mode.accent : .secondary)
            }
        }
        HStack {
            Text("自定义角度（°）")
                .foregroundStyle(.secondary)
            Spacer()
            TextField("角度", text: $customAngle)
                .textFieldStyle(.roundedBorder)
                .frame(width: 77)
                .onSubmit {
                    guard let value = Double(customAngle), value.isFinite else {
                        customAngle = workspace.project.angle.formatted()
                        return
                    }
                    workspace.update { $0.angle = (value.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360) }
                }
        }
        if !workspace.isOverview {
            Divider()
            if workspace.mode == .evacuation {
                overviewProperties
                Divider()
            }
            titleProperties
        }
    }

    @ViewBuilder
    private var batchProperties: some View {
        let marks = workspace.selectedMarks
        sectionTitle("已选 \(workspace.selections.count) 个图元")
        if marks.count >= 2 {
            if marks.allSatisfy({ $0.tool.isRoom }) {
                Button("合并房间", action: workspace.mergeSelectedRooms)
            } else if marks.count >= 3, marks.allSatisfy({ [.wall, .split].contains($0.tool) && $0.cuts?.isEmpty != false }) {
                Button("合成房间", action: workspace.assembleSelectedWalls)
            } else if workspace.mode == .evacuation, marks.allSatisfy({ $0.tool == .route }) {
                Button("路线合并", action: workspace.mergeSelectedRoutes)
            }
        }
        Button("删除所选图元", role: .destructive) { workspace.deleteSelection() }
    }

    @ViewBuilder
    private func elementProperties(_ mark: Mark) -> some View {
        if case .wall(let wall) = workspace.selection, let part = workspace.project.visiblePart(wall) {
            sectionTitle("墙段")
            wallSegmentProperties(mark, parts: [part])
        } else {
            sectionTitle(mark.tool.displayName)
            markProperties(mark)
        }
    }

    @ViewBuilder
    private func markProperties(_ mark: Mark) -> some View {
        switch mark.tool {
        case .rectangle, .ellipse, .room:
            dimensions(mark.bounds)
            wallProperties(mark)
            riskProperties(mark)
            Button("转换为墙体", action: workspace.convertSelectedRoom).disabled(mark.tool == .ellipse)
        case .wall, .split:
            wallSegmentProperties(mark, parts: workspace.project.wallParts().filter { $0.key.owner == mark.id })
        case .door, .doubleDoor, .window:
            fixtureProperties(mark)
        case .stairs, .elevator, .northArrow:
            if let pose = mark.symbolPose { poseProperties(mark, pose: pose) }
        case .equipment:
            textInspector(mark)
            dimensions(mark.bounds)
            riskProperties(mark)
        case .label:
            textInspector(mark)
        case .route:
            if workspace.mode == .risk {
                riskProperties(mark)
                if mark.riskLevel != nil {
                    Button("清除风险等级") { workspace.editRisk(for: mark.id, to: nil) }
                }
            } else {
                routePicker
                Button("路线反向") { workspace.reverseRoute(mark.id) }
                Button("路线拆分", action: workspace.splitSelectedRoute).disabled(workspace.splittableRoute == nil)
            }
        case .leader:
            InspectorNumber(title: "线宽", value: mark.wallWidth ?? 1.45, range: 0.1...100) { width in
                workspace.editMark(mark.id) { $0.wallWidth = width }
            }
        case .you:
            TextField("点位名称", text: Binding(
                get: { workspace.project.marks.first(where: { $0.id == mark.id })?.text ?? "" },
                set: { name in workspace.editMark(mark.id) { $0.text = name.isEmpty ? nil : name } }
            ))
            .textFieldStyle(.roundedBorder)
            .help("用于区分多点位导出的文件")
            signSizeProperties(mark)
        case .exit, .extinguisher, .hydrant, .firstAid, .alarm, .signGroup, .riskSign, .assembly:
            if mark.facilityItems.contains(where: { $0.tool == .exit }) { exitArrowProperties(mark) }
            signSizeProperties(mark)
            signLayoutProperties(mark)
        default:
            EmptyView()
        }
    }

    private func dimensions(_ rect: CGRect) -> some View {
        let format = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(0...2))
        return LabeledContent("宽 × 高", value: Double(rect.width).formatted(format) + " × " + Double(rect.height).formatted(format))
    }

    @ViewBuilder
    private func wallSegmentProperties(_ mark: Mark, parts: [WallPart]) -> some View {
        let length = parts.reduce(CGFloat(0)) { total, part in
            let points = part.curve.points(in: part.span)
            return total + zip(points, points.dropFirst()).reduce(0) { $0 + $1.0.distance(to: $1.1) }
        }
        LabeledContent("墙段长度", value: Double(length).formatted(.number.precision(.fractionLength(0...2))))
        wallProperties(mark)
        Button("裁断墙体") { workspace.choose(.cut) }
        Button("删除墙段", role: .destructive) { workspace.deleteSelection() }
    }

    @ViewBuilder
    private func wallProperties(_ mark: Mark) -> some View {
        HStack {
            ForEach([("外墙", 4.0), ("内墙", 2.6), ("细节", 1.45)], id: \.0) { title, width in
                Button(title) { workspace.editMark(mark.id) { $0.wallWidth = width } }
            }
        }
        InspectorNumber(title: "墙体线宽", value: mark.wallWidth ?? 2.6, range: 0.1...100) { width in
            workspace.editMark(mark.id) { $0.wallWidth = width }
        }
    }

    @ViewBuilder
    private func riskProperties(_ mark: Mark) -> some View {
        if workspace.mode == .risk {
            Picker(mark.tool == .route && mark.riskLevel == nil ? "转换为风险区域" : "风险等级", selection: Binding(
                get: { workspace.project.marks.first(where: { $0.id == mark.id })?.riskLevel },
                set: { workspace.editRisk(for: mark.id, to: $0) }
            )) {
                Text(mark.tool == .route ? "灰色虚线参考" : "清除填色").tag(Optional<RiskLevel>.none)
                ForEach(RiskLevel.allCases) { Text($0.title).tag(Optional($0)) }
            }
        }
    }

    @ViewBuilder
    private func fixtureProperties(_ mark: Mark) -> some View {
        let style = workspace.project.fixtureStyle(for: mark)
        InspectorNumber(title: mark.tool.isDoor ? "门宽" : "窗宽", value: style.length, range: mark.tool.sizeRange) {
            workspace.editFixture(mark.id, length: $0)
        }
        if mark.tool.isDoor {
            Picker("门型", selection: Binding(
                get: { mark.tool },
                set: { workspace.editFixture(mark.id, doorTool: $0) }
            )) {
                Text("单开门").tag(Tool.door)
                Text("双开门").tag(Tool.doubleDoor)
            }
            Button("翻转开启方向") { workspace.editFixture(mark.id, flip: true) }
        }
    }

    @ViewBuilder
    private func poseProperties(_ mark: Mark, pose: BasePose) -> some View {
        InspectorNumber(title: "宽", value: pose.width, range: 8...4_000) { width in
            editPose(mark.id) { $0.width = width }
        }
        InspectorNumber(title: "高", value: pose.height, range: 8...4_000) { height in
            editPose(mark.id) { $0.height = height }
        }
        HStack(spacing: 5) {
            ForEach([0, 90, 180, 270], id: \.self) { angle in
                Button("\(angle)°") { editPose(mark.id) { $0.angle = Double(angle) } }
            }
        }
        InspectorNumber(title: "旋转角度（°）", value: pose.angle) { angle in
            editPose(mark.id) { $0.angle = (angle.truncatingRemainder(dividingBy: 360) + 360).truncatingRemainder(dividingBy: 360) }
        }
    }

    private func editPose(_ id: UUID, _ edit: (inout BasePose) -> Void) {
        guard var pose = workspace.project.marks.first(where: { $0.id == id })?.symbolPose else { return }
        edit(&pose)
        if let project = workspace.project.symbolTransformed(id, to: pose) { workspace.update { $0 = project } }
    }

    @ViewBuilder
    private func signSizeProperties(_ mark: Mark) -> some View {
        InspectorNumber(title: mark.tool == .signGroup ? "组合大小（mm）" : "标志大小（mm）",
                        value: mark.signSize, range: mark.tool.sizeRange) { workspace.resizeSign(mark.id, to: $0) }
        if mark.facilityItems.contains(where: { $0.tool.isFacilitySign && $0.height < 7 }) {
            Text("消防设施标志低于 7 mm").font(.caption).foregroundStyle(Theme.warning)
        }
    }

    @ViewBuilder
    private func signLayoutProperties(_ mark: Mark) -> some View {
        if mark.tool == .signGroup {
            Picker("排列方式", selection: Binding(
                get: { mark.signLayout ?? .row },
                set: { layout in workspace.editMark(mark.id) { $0.signLayout = layout } }
            )) {
                ForEach(SignLayout.allCases, id: \.self) { Text($0.title).tag($0) }
            }
        } else if mark.tool == .riskSign, let signs = mark.safetySigns, signs.count > 1 {
            Picker("排列方式", selection: Binding(
                get: { mark.safetySignLayout ?? .row },
                set: { layout in workspace.editMark(mark.id) { $0.safetySignLayout = layout } }
            )) {
                ForEach(SafetySignLayout.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            Text(signs.map { SafetySignLibrary.shared.sign($0)?.name ?? $0 }.joined(separator: "、"))
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private var overviewProperties: some View {
        VStack(alignment: .leading, spacing: 7) {
            sectionTitle("总平面图 · 本页建筑")
            if workspace.overviewArtwork.hasGraphics {
                Text("使用「选择图元」在右下角总图上拖框，标记本页所在建筑。")
                    .font(.callout).foregroundStyle(.secondary)
            } else {
                Text("先在共用总平面图页绘制厂区图形。")
                    .font(.callout).foregroundStyle(.secondary)
                Button("打开总平面图") { workspace.openSheet(workspace.book.overview.id) }
            }
            if workspace.overviewHighlight != nil {
                Button("清除本页建筑高亮") { workspace.setOverviewHighlight(nil) }
            }
        }
    }

    @ViewBuilder
    private var titleProperties: some View {
        HStack(spacing: 7) {
            sectionTitle("图签")
            Text("6 项必填").font(.caption).foregroundStyle(.secondary)
        }
        VStack(spacing: 7) {
            ForEach(workspace.mode == .risk ? TitleField.risk : TitleField.evacuation) { field in
                HStack {
                    Text(field.displayName).frame(width: workspace.mode == .risk ? 94 : 58, alignment: .leading)
                    Text("*").foregroundStyle(Theme.warning).accessibilityHidden(true)
                    TextField(field.displayName, text: Binding(get: { workspace.project[field] }, set: { value in
                        workspace.update { $0[field] = value }
                    }))
                    .textFieldStyle(.roundedBorder)
                    .focused($titleFocus, equals: field)
                    .accessibilityLabel(field.displayName + "，必填")
                }
            }
        }
        if workspace.mode == .evacuation {
            Divider()
            sectionTitle("安全通告")
            Stepper(value: Binding(get: { workspace.project.effectiveNoticeTextHeight }, set: { value in
                workspace.update { $0.noticeTextHeight = value == Project.defaultNoticeTextHeight ? nil : value }
            }), in: Project.noticeTextHeightRange, step: 0.5) {
                Text("字号 \(workspace.project.effectiveNoticeTextHeight.formatted()) mm")
            }
            TextEditor(text: Binding(get: { workspace.project.notice }, set: { value in
                workspace.update { $0.notice = value }
            }))
            .font(.system(size: 12))
            .frame(minHeight: 78)
            .overlay(RoundedRectangle(cornerRadius: 4).strokeBorder(workspace.mode.border))
            .accessibilityLabel("安全通告")
            if EvacuationSidebarLayout(project: workspace.project,
                                       paper: PaperGeometry(portrait: workspace.project.portrait),
                                       sharedAssembly: workspace.book.overview.snapshot.project.hasAssemblyPoint).isTruncated {
                Text("图纸空间不足，安全通告末尾已省略。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func exitArrowProperties(_ mark: Mark) -> some View {
        let items = mark.facilityItems
        let exits = items.indices.filter { items[$0].tool == .exit }
        let viewAngle = workspace.project.angle
        return VStack(alignment: .leading, spacing: 7) {
            if mark.tool == .signGroup { sectionTitle("组合内的安全出口") }
            ForEach(Array(exits.enumerated()), id: \.element) { number, member in
                let label = exits.count == 1 ? "指示箭头" : "安全出口 \(number + 1)"
                let current = items[member].arrowDirection.turned(by: viewAngle)
                Text(label)
                HStack(spacing: 4) {
                    ForEach(ExitArrowDirection.allCases, id: \.self) { direction in
                        Button {
                            workspace.setExitArrow(direction.turned(by: -viewAngle), on: mark.id, member: member)
                        } label: {
                            Text(direction.title)
                                .font(.system(size: 12))
                                .lineLimit(1)
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 5)
                                .foregroundStyle(direction == current ? .white : Theme.ink)
                                .background(direction == current ? workspace.mode.accent : workspace.mode.highlight,
                                            in: RoundedRectangle(cornerRadius: 5))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(label + "，" + direction.title)
                        .accessibilityAddTraits(direction == current ? .isSelected : [])
                    }
                }
                .help("按当前视图设置方向。旋转详图后，箭头随底图转向。")
            }
        }
    }

    private func textInspector(_ mark: Mark) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Button("编辑文字") { workspace.startTextEdit(mark.id) }
            Picker("字号", selection: Binding(
                get: { workspace.project.marks.first(where: { $0.id == mark.id })?.labelHeight ?? 3.5 },
                set: { size in
                    if let index = workspace.project.marks.firstIndex(where: { $0.id == mark.id }) {
                        workspace.update { $0.marks[index].textHeight = size }
                    }
                }
            )) {
                ForEach(Array(Set([2.0, 2.5, 3, 3.5, 4, 5, 6, 7, 8, 10, 12, mark.labelHeight])).sorted(), id: \.self) { height in
                    Text(height.formatted() + " mm").tag(height)
                }
            }
            Picker("方向", selection: Binding(
                get: { workspace.project.marks.first(where: { $0.id == mark.id })?.verticalText ?? false },
                set: { vertical in
                    if let index = workspace.project.marks.firstIndex(where: { $0.id == mark.id }) {
                        workspace.update { $0.marks[index].verticalText = vertical }
                    }
                }
            )) {
                Text("横排").tag(false)
                Text("竖排").tag(true)
            }
            .pickerStyle(.segmented)
        }
    }

    @ViewBuilder
    private var inspectionBody: some View {
        Text("可点击检查项定位")
            .font(.callout).foregroundStyle(.secondary)
        VStack(spacing: 6) {
            ForEach(workspace.checks) { check in
                Button { focus(check) } label: {
                    HStack(alignment: .top, spacing: 9) {
                        Image(systemName: check.previewOnly ? "circle.dotted" : check.warning ? "exclamationmark.triangle.fill" : "checkmark.circle")
                            .foregroundStyle(check.warning ? Theme.warning : workspace.mode.accent)
                            .frame(width: 18)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(check.title).fontWeight(.semibold)
                            Text(check.detail + (check.previewOnly ? " · 待校验" : ""))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(8)
                    .contentShape(Rectangle())
                    .background(.white, in: RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(check.warning ? Theme.warning.opacity(0.55) : workspace.mode.border))
                }
                .buttonStyle(.plain)
            }
        }
        Button("一键修复标志高度") {
            workspace.update(status: "低于 7 mm 的标志高度字段已调为 7 mm") {
                for index in $0.marks.indices {
                    if $0.marks[index].tool.isSign && $0.marks[index].height < 7 { $0.marks[index].height = 7 }
                    if var members = $0.marks[index].signs {
                        for position in members.indices { members[position].height = max(7, members[position].height) }
                        $0.marks[index].signs = members
                    }
                }
            }
        }
        .disabled(!workspace.checks.contains { $0.id == .sign && $0.warning })
        Button("忽略警告强制导出 PDF") { exportPlan(.pdf) }
    }

    private var statusBar: some View {
        HStack(spacing: 12) {
            Label("本地工作台", systemImage: "circle.fill")
                .fontWeight(.semibold).foregroundStyle(workspace.mode.accent)
            Text(workspace.status).lineLimit(1)
            Spacer(minLength: 0)
            Text(workspace.project.scale.map { "比例尺 1:\($0)" } ?? "比例尺待标定")
                .monospacedDigit()
            Divider().frame(height: 13)
            Text(snapSummary).help("绘图工具栏的「吸附」可分别开关")
            Text("Shift 临时正交").help("墙段、房间分割及疏散路线适用")
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 13)
        .frame(height: 29)
    }

    private var snapSummary: String {
        let modes = [(workspace.snap.segments, "线段"), (workspace.snap.corners, "拐角")]
            .compactMap { $0.0 ? $0.1 : nil }
        return modes.isEmpty ? "吸附关闭" : "吸附  " + modes.joined(separator: " · ")
    }

    private var calibrationSheet: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("两点比例尺标定").font(.headline)
            TextField("实际距离（米）", text: $meters)
                .textFieldStyle(.roundedBorder)
            HStack {
                Spacer()
                Button("取消") { workspace.calibration = false }
                    .keyboardShortcut(.cancelAction)
                Button("应用标定", action: applyCalibration)
                    .keyboardShortcut(.defaultAction)
                    .disabled(calibrationScale == nil)
            }
        }
        .padding(20)
        .frame(width: 320)
    }

    private var calibrationScale: Int? {
        guard workspace.draft.count == 2, let value = Double(meters), value.isFinite, value > 0 else { return nil }
        let project = workspace.project
        let paper = PaperGeometry(portrait: project.portrait, isOverview: workspace.isOverview)
        let converted = workspace.draft[0].distance(to: workspace.draft[1]) *
            paper.detailGeometry(angle: project.angle).fit * paper.millimetersPerPageUnit(for: project.paper)
        let ratio = (value * 1_000 / converted).rounded()
        guard ratio.isFinite, ratio >= 1, ratio <= Double(Int32.max) else { return nil }
        return Int(ratio)
    }

    private func applyCalibration() {
        guard let ratio = calibrationScale else { return }
        workspace.update(status: "比例尺已设为 1:\(ratio)") { $0.scale = ratio }
        workspace.calibration = false
    }

    private func paneHeader(_ name: String, _ symbol: String) -> some View {
        HStack {
            Text(name).font(.system(size: 14, weight: .semibold))
            Spacer()
            Image(systemName: symbol).foregroundStyle(.secondary).accessibilityHidden(true)
        }
        .padding(.horizontal, 13)
        .frame(height: 44)
    }

    private func sectionTitle(_ name: String) -> some View { Text(name).fontWeight(.semibold) }

    private func toolSection(_ title: String, _ tools: [Tool]) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            sectionTitle(title)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 5), GridItem(.flexible(), spacing: 5)], spacing: 5) {
                ForEach(tools, content: toolButton)
            }
        }
    }

    private func toolButton(_ tool: Tool) -> some View {
        Button { workspace.choose(tool) } label: {
            let foreground = workspace.tool == tool ? workspace.mode.accent : Color.primary
            HStack(spacing: 4) {
                if tool.isFacilitySign || tool == .assembly {
                    Canvas { context, size in
                        FireSymbol.draw(tool, in: CGRect(origin: .zero, size: size), context: PlanCanvas(context))
                    }
                    .frame(width: 14, height: 14)
                    .accessibilityHidden(true)
                } else if tool == .elevator {
                    Canvas { context, size in
                        let frame = CGRect(origin: .zero, size: size).insetBy(dx: 1, dy: 2.5)
                        ElevatorSymbol.draw(PlanCanvas(context), in: frame, outline: foreground, lineWidth: 1.2)
                    }
                    .frame(width: 14, height: 14)
                    .accessibilityHidden(true)
                } else if tool == .northArrow {
                    Canvas { context, size in
                        let frame = CGRect(x: size.width / 2 - 4, y: 0, width: 8, height: size.height)
                        NorthArrowSymbol.draw(PlanCanvas(context), in: frame)
                    }
                    .frame(width: 14, height: 14)
                    .accessibilityHidden(true)
                } else {
                    Image(systemName: tool.icon)
                        .foregroundStyle(tool == .you && workspace.mode == .risk ? workspace.mode.positionColor : foreground)
                        .accessibilityHidden(true)
                }
                Text(tool.displayName).minimumScaleFactor(0.9)
            }
                .font(.system(size: 12))
                .lineLimit(1)
                .foregroundStyle(foreground)
                .padding(.horizontal, 3)
                .frame(maxWidth: .infinity, minHeight: 35)
                .background(workspace.tool == tool ? workspace.mode.highlight : .white, in: RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(workspace.mode.border))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(tool.hint)
        .accessibilityAddTraits(workspace.tool == tool ? .isSelected : [])
    }

    private func iconButton(_ title: String, _ symbol: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol) }
            .help(title)
            .accessibilityLabel(title)
    }

    private func focus(_ item: CheckItem) {
        workspace.highlighted = item.id
        switch item.id {
        case .fields:
            workspace.inspection = false
            workspace.selection = nil
            workspace.editingTitle = workspace.project.missingFields.first
            if let first = workspace.project.missingFields.first {
                DispatchQueue.main.async { titleFocus = first }
            }
        case .scale:
            workspace.group = .base
            workspace.choose(.measure)
        case .noticeSize:
            break
        default:
            workspace.status = item.detail
        }
    }

    private func importReference() {
        let sheetID = workspace.activeSheetID
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.jpeg, .png]
        panel.allowsMultipleSelection = false
        panel.begin { response in
            guard response == .OK, let url = panel.url, workspace.activeSheetID == sheetID else { return }
            do {
                var current = workspace.snapshot
                let data = try ProjectFile.image(url)
                guard let image = NSImage(data: data) else { throw ProjectFileError.invalidImage }
                current.baseData = data
                var pose = BasePose.fitted(to: image.size)
                if workspace.isOverview { pose.center = DetailGeometry(angle: 0, isOverview: true).pivot }
                current.project.basePose = pose
                current.project.referenceVisible = true
                current.project.scale = nil
                workspace.replace(current)
                workspace.choose(.select)
                workspace.status = "已导入底图 · 可拖动手柄调整"
            } catch { workspace.alert = error.localizedDescription }
        }
    }

    private func exportPlan(_ format: PlanFormat) {
        let mode = workspace.mode
        let overview = mode == .evacuation ? workspace.overviewArtwork : nil
        let all = exportAll
        guard all || !workspace.isOverview else { return }
        let sheets = all ? workspace.book.evacuations : [workspace.book.activeSheet]
        guard let sheet = sheets.first else { return }
        let includePositionMarkers = !hideExportPositionMarkers
        let multiplePositions = includePositionMarkers && sheets.contains(where: \.hasMultiplePositionMarkers)
        let proceed = {
            if all || (multiplePositions && format != .pdf) {
                self.exportAllPlans(format, sheets: sheets, overview: overview, mode: mode,
                                    includePositionMarkers: includePositionMarkers)
            } else {
                self.exportSinglePlan(format, sheet: sheet, overview: overview, mode: mode,
                                      includePositionMarkers: includePositionMarkers)
            }
        }
        guard multiplePositions else { proceed(); return }
        let confirmation = NSAlert()
        confirmation.messageText = "图纸包含多个「您在此」标记"
        confirmation.informativeText = format == .pdf ? "PDF 将为各点位分别生成一页。" : "将按点位分别导出\(mode.rawValue)。"
        confirmation.addButton(withTitle: "继续导出")
        confirmation.addButton(withTitle: "取消").keyEquivalent = "\u{1b}"
        if let window = NSApp.keyWindow {
            confirmation.beginSheetModal(for: window) { response in
                if response == .alertFirstButtonReturn { DispatchQueue.main.async(execute: proceed) }
            }
        } else if confirmation.runModal() == .alertFirstButtonReturn {
            proceed()
        }
    }

    private func exportSinglePlan(_ format: PlanFormat, sheet: PlanSheet, overview: OverviewArtwork?, mode: PlanMode,
                                  includePositionMarkers: Bool) {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [format.contentType]
        panel.nameFieldStringValue = format.fileStem(sheet.name, mode: mode) + "." + format.rawValue
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            do {
                try format.write(sheet, overview: overview, mode: mode, includePositionMarkers: includePositionMarkers, to: url)
                workspace.status = "已导出 " + url.lastPathComponent
            } catch { workspace.alert = error.localizedDescription }
        }
    }

    private func exportAllPlans(_ format: PlanFormat, sheets: [PlanSheet], overview: OverviewArtwork?, mode: PlanMode,
                                includePositionMarkers: Bool) {
        guard !sheets.isEmpty else { return }
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = "导出到此文件夹"
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            do {
                let files = try format.write(sheets, overview: overview, mode: mode, includePositionMarkers: includePositionMarkers, in: url)
                workspace.status = "已导出 \(files.count) 张\(mode.rawValue) · \(format.title)"
            } catch { workspace.alert = error.localizedDescription }
        }
    }
}

private struct InspectorNumber: View {
    let title: String
    let value: Double
    var range: ClosedRange<Double>?
    let apply: (Double) -> Void
    @State private var draft = ""
    @FocusState private var active: Bool

    var body: some View {
        HStack {
            Text(title)
            Spacer()
            TextField(title, text: $draft)
                .labelsHidden()
                .textFieldStyle(.roundedBorder)
                .multilineTextAlignment(.trailing)
                .frame(width: 83)
                .focused($active)
                .onSubmit { commit() }
        }
        .onChange(of: value, initial: true) { _, _ in reset() }
        .onChange(of: active) { previous, current in
            if previous && !current { commit() }
        }
    }

    private func commit() {
        if let requested = Double(draft.trimmingCharacters(in: .whitespaces)), requested.isFinite, requested != value {
            apply(range.map { min(max($0.lowerBound, requested), $0.upperBound) } ?? requested)
        }
        reset()
    }

    private func reset() { draft = value.formatted(.number.grouping(.never).precision(.fractionLength(0...3))) }
}
