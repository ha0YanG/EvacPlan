import SwiftUI

@MainActor
struct RiskTools: View {
    @ObservedObject var workspace: Workspace
    @State private var query = ""
    @State private var category: SafetySignCategory?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Menu("本页路线统一定级") {
                ForEach(RiskLevel.allCases) { level in
                    Button(level.title) { workspace.setPageRouteRisk(level) }
                }
            }
            .disabled(!workspace.project.marks.contains { $0.tool == .route })

            Text("区域风险填色").fontWeight(.semibold)
            ForEach(RiskLevel.allCases) { level in
                option(level.title, selected: workspace.tool == .riskFill && workspace.riskChoice == level) {
                    workspace.chooseRisk(level)
                } icon: {
                    Swatch(level: level)
                }
            }
            option("清除填色", selected: workspace.tool == .riskFill && workspace.riskChoice == nil) {
                workspace.chooseRisk(nil)
            } icon: {
                Image(systemName: "eraser")
            }
            option("选择图元", selected: workspace.tool == .select) {
                workspace.choose(.select)
            } icon: {
                Image(systemName: "cursorarrow")
            }
            Divider().padding(.vertical, 4)
            Text("安全标志库").fontWeight(.semibold)
            Picker("标志分类", selection: $category) {
                Text("全部分类").tag(nil as SafetySignCategory?)
                ForEach(SafetySignCategory.allCases) { item in Text(item.rawValue).tag(Optional(item)) }
            }
            .labelsHidden()
            TextField("按名称或编号搜索", text: $query)
                .textFieldStyle(.roundedBorder)
                .accessibilityLabel("搜索安全标志")
            libraryResults
        }
    }

    private var libraryResults: some View {
        let matches = SafetySignLibrary.shared.search(query, category: category)
        return LazyVStack(alignment: .leading, spacing: 5) {
            if matches.isEmpty {
                Text("未找到匹配的标志").font(.caption).foregroundStyle(.secondary)
            }
            ForEach(matches) { sign in
                option(sign.name, selected: workspace.tool == .riskSign && workspace.pendingSafetySign == sign.id) {
                    workspace.chooseSafetySign(sign)
                } icon: {
                    if let image = SafetySignLibrary.shared.image(for: sign.id) {
                        Image(nsImage: image).resizable().scaledToFit().frame(width: 25, height: 28)
                    }
                }
                .help(sign.url.deletingPathExtension().lastPathComponent)
            }
        }
    }

    private func option<Icon: View>(_ title: String, selected: Bool, action: @escaping () -> Void,
                                    @ViewBuilder icon: () -> Icon) -> some View {
        Button(action: action) {
            HStack(spacing: 7) {
                icon().frame(width: 25).accessibilityHidden(true)
                Text(title).font(.system(size: 12)).lineLimit(2)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 7)
            .frame(minHeight: 29)
            .background(selected ? PlanMode.risk.highlight : .white, in: RoundedRectangle(cornerRadius: 5))
            .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(PlanMode.risk.border))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private struct Swatch: View {
        let level: RiskLevel
        var body: some View {
            Canvas { context, size in
                let box = CGRect(origin: .zero, size: size)
                context.fill(Path(box), with: .color(level.color))
                if level == .notApplicable {
                    var clipped = context
                    clipped.clip(to: Path(box))
                    var lines = Path()
                    for x in stride(from: -box.height, through: box.width, by: 4) {
                        lines.move(to: CGPoint(x: x, y: box.maxY))
                        lines.addLine(to: CGPoint(x: x + box.height, y: 0))
                    }
                    clipped.stroke(lines, with: .color(.gray), lineWidth: 0.8)
                }
            }
            .frame(width: 22, height: 13)
            .overlay(Rectangle().strokeBorder(PlanMode.risk.border))
        }
    }
}
