import SwiftUI

@MainActor
struct SheetTabs: View {
    @ObservedObject var workspace: Workspace
    @FocusState private var focusedID: UUID?

    var body: some View {
        HStack(spacing: 6) {
            if workspace.mode == .evacuation {
                Button { workspace.openSheet(workspace.book.overview.id) } label: {
                    tabLabel(workspace.book.overview, isOverview: true)
                }
                .buttonStyle(.plain)
                .help("整个工程共用的总平面图")
                .accessibilityAddTraits(workspace.isOverview ? .isSelected : [])
                Divider().frame(height: 19)
            }
            ScrollViewReader { scroll in
                ScrollView(.horizontal) {
                    HStack(spacing: 5) {
                        ForEach(workspace.book.evacuations) { sheet in
                            evacuationTab(sheet).id(sheet.id)
                        }
                    }
                }
                .scrollIndicators(.hidden)
                .onChange(of: workspace.activeSheetID) { _, id in
                    if !workspace.isOverview { scroll.scrollTo(id, anchor: .center) }
                }
            }
            Button { workspace.addEvacuation() } label: {
                Image(systemName: "plus").frame(width: 26, height: 26)
            }
            .buttonStyle(.bordered)
            .help("新增楼层图纸")
            .accessibilityLabel("新增楼层图纸")
        }
        .padding(.horizontal, 9)
        .frame(height: 38)
        .background(workspace.mode.panelColor)
        .onChange(of: focusedID) { previous, current in
            if let previous, current == nil, !workspace.isConfirmingDeparture { workspace.finishSheetRename(previous) }
        }
    }

    @ViewBuilder
    private func evacuationTab(_ sheet: PlanSheet) -> some View {
        if workspace.editingSheetID == sheet.id {
            TextField("标签名称", text: $workspace.editingSheetName)
                .textFieldStyle(.roundedBorder)
                .frame(width: 148)
                .focused($focusedID, equals: sheet.id)
                .onAppear { focusedID = sheet.id }
                .onSubmit { workspace.finishSheetRename(sheet.id) }
                .onExitCommand { workspace.editingSheetID = nil }
                .accessibilityLabel("疏散图标签名称")
        } else {
            Button { workspace.openSheet(sheet.id) } label: { tabLabel(sheet, isOverview: false) }
                .buttonStyle(.plain)
                .simultaneousGesture(TapGesture(count: 2).onEnded { startRenaming(sheet) })
                .contextMenu {
                    Button("重命名") { startRenaming(sheet) }
                    Button("复制此页") { workspace.duplicateEvacuation(sheet.id) }
                    Button("删除此页", role: .destructive) { workspace.deleteEvacuation(sheet.id) }
                }
                .help(sheet.name + " · 双击重命名，右键复制或删除")
                .accessibilityAddTraits(workspace.activeSheetID == sheet.id ? .isSelected : [])
        }
    }

    private func tabLabel(_ sheet: PlanSheet, isOverview: Bool) -> some View {
        let active = workspace.activeSheetID == sheet.id
        return HStack(spacing: 5) {
            if isOverview {
                Image(systemName: "map.fill")
                    .font(.caption).foregroundStyle(Theme.control).accessibilityHidden(true)
            }
            Text(sheet.name)
                .fontWeight(active ? .semibold : .regular)
                .lineLimit(1)
            if isOverview {
                Text("共用")
                    .font(.system(size: 10, weight: .medium))
                    .padding(.horizontal, 4)
                    .padding(.vertical, 2)
                    .background(Theme.highlight, in: RoundedRectangle(cornerRadius: 3))
                    .foregroundStyle(Theme.control)
            }
        }
        .padding(.horizontal, 9)
        .frame(height: 27)
        .frame(width: isOverview ? 128 : nil)
        .frame(maxWidth: isOverview ? 128 : 184)
        .background(active ? .white : workspace.mode.rulerColor, in: RoundedRectangle(cornerRadius: 5))
        .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(active ? workspace.mode.accent : workspace.mode.border))
        .contentShape(Rectangle())
    }

    private func startRenaming(_ sheet: PlanSheet) {
        workspace.openSheet(sheet.id)
        workspace.editingSheetName = sheet.name
        workspace.editingSheetID = sheet.id
    }
}
