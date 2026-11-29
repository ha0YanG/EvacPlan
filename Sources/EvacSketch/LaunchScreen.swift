import AppKit
import SwiftUI
import UniformTypeIdentifiers

@MainActor
struct ProjectWindow: View {
    @ObservedObject var session: ProjectSession
    var lifecycle: ProjectApplicationDelegate? = nil

    var body: some View {
        Group {
            if session.isEditing {
                Workbench(workspace: session.workspace, session: session)
            } else {
                LaunchScreen(session: session, recents: session.recents)
            }
        }
        .preferredColorScheme(.light)
        .background { ProjectWindowConnection(session: session, lifecycle: lifecycle).allowsHitTesting(false) }
        .sheet(isPresented: $session.showingNewProject) {
            NewProjectForm(create: session.create)
        }
    }
}

@MainActor
struct LaunchScreen: View {
    @ObservedObject var session: ProjectSession
    @ObservedObject var recents: RecentProjects
    @State private var query = ""
    @State private var receivingDrop = false
    @FocusState private var searching: Bool

    var body: some View {
        HStack(spacing: 0) {
            launchActions.frame(width: 254)
            Rectangle().fill(Theme.border).frame(width: 1)
            library
        }
        .foregroundStyle(Theme.ink)
        .background(Color(nsColor: .windowBackgroundColor))
        .overlay {
            if receivingDrop {
                RoundedRectangle(cornerRadius: 10)
                    .strokeBorder(Theme.control, style: StrokeStyle(lineWidth: 2, dash: [7, 5]))
                    .padding(5)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
        }
        .onDrop(of: [.fileURL], isTargeted: $receivingDrop, perform: session.openDroppedFile)
        .onAppear { recents.refresh() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in recents.refresh() }
        .navigationTitle(AppBrand.fullName)
        .alert("无法打开项目", isPresented: Binding(get: { session.error != nil }, set: { if !$0 { session.error = nil } })) {
            Button("好") { session.error = nil }
        } message: {
            Text(session.error ?? "")
        }
    }

    private var launchActions: some View {
        VStack(alignment: .leading, spacing: 0) {
            Group {
                if let icon = AppBrand.icon {
                    Image(nsImage: icon).resizable().scaledToFit()
                } else {
                    Image(systemName: "map")
                        .font(.system(size: 25, weight: .medium))
                        .foregroundStyle(.white)
                }
            }
                .frame(width: 50, height: 50)
                .background(Theme.control, in: RoundedRectangle(cornerRadius: 11))
                .clipShape(RoundedRectangle(cornerRadius: 11))
                .accessibilityHidden(true)
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(AppBrand.name).font(.system(size: 25, weight: .semibold))
                Text(AppBrand.englishName).font(.system(size: 15, weight: .medium)).foregroundStyle(Theme.muted)
            }
            .padding(.top, 14)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            .fixedSize(horizontal: true, vertical: false)

            VStack(spacing: 9) {
                Button(action: session.requestNewProject) { actionLabel("新建项目", "plus") }
                    .buttonStyle(LaunchPrimaryButton())
                    .keyboardShortcut("n")
                Button { session.requestOpenPanel() } label: { actionLabel("打开本地项目 (.evac)", "folder") }
                    .buttonStyle(.bordered)
                    .tint(Theme.ink)
                    .keyboardShortcut("o")
            }
            .padding(.top, 27)

            Spacer()

            HStack(spacing: 9) {
                Image(systemName: "arrow.down.to.line")
                    .accessibilityHidden(true)
                Text(receivingDrop ? "松开以打开工程" : "将 .evac 文件拖入此窗口")
            }
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(receivingDrop ? Theme.control : Theme.muted)
            .frame(maxWidth: .infinity, minHeight: 58)
            .background(receivingDrop ? .white : .clear, in: RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8)
                .strokeBorder(receivingDrop ? Theme.control : Theme.border, style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
        }
        .padding(.horizontal, 24)
        .padding(.top, 39)
        .padding(.bottom, 26)
        .background(Theme.ruler)
    }

    private func actionLabel(_ title: String, _ symbol: String) -> some View {
        Label(title, systemImage: symbol)
            .font(.system(size: 13, weight: .semibold))
            .frame(maxWidth: .infinity, minHeight: 35, alignment: .leading)
            .padding(.horizontal, 5)
    }

    private var library: some View {
        let matches = recents.search(query)
        return VStack(spacing: 0) {
            HStack(spacing: 18) {
                Text("最近的项目")
                    .font(.system(size: 25, weight: .semibold))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                searchField.frame(width: 264)
            }
            .padding(.horizontal, 30)
            .padding(.top, 38)
            .padding(.bottom, 22)

            if let error = recents.error {
                Label(error, systemImage: "exclamationmark.circle")
                    .font(.callout)
                    .foregroundStyle(Theme.warning)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 30)
                    .padding(.bottom, 14)
            }

            if matches.isEmpty {
                VStack(spacing: 12) {
                    Image(systemName: recents.projects.isEmpty ? "folder" : "magnifyingglass")
                        .font(.system(size: 28, weight: .light))
                        .foregroundStyle(Theme.control)
                        .frame(width: 64, height: 64)
                        .background(Theme.highlight, in: RoundedRectangle(cornerRadius: 14))
                        .accessibilityHidden(true)
                    Text(recents.projects.isEmpty ? "暂无最近项目" : "没有匹配的项目")
                        .font(.system(size: 16, weight: .semibold))
                    if !recents.projects.isEmpty {
                        Button("清除搜索") { query = "" }
                            .buttonStyle(.link)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 226, maximum: 380), spacing: 16, alignment: .top)], spacing: 16) {
                        ForEach(matches) { project in
                            RecentProjectCard(project: project, missing: recents.missingPaths.contains(project.path),
                                              open: { session.open(project.url) }, reveal: { session.reveal(project) },
                                              relocate: { session.requestOpenPanel(replacing: project) },
                                              remove: { recents.remove(project) })
                        }
                    }
                    .padding(.horizontal, 30)
                    .padding(.vertical, 4)
                    .padding(.bottom, 20)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var searchField: some View {
        HStack(spacing: 9) {
            Image(systemName: "magnifyingglass").accessibilityHidden(true)
            TextField("搜索项目或标签页", text: $query)
                .textFieldStyle(.plain)
                .focused($searching)
                .accessibilityLabel("搜索项目或标签页")
            if !query.isEmpty {
                Button { query = "" } label: {
                    Image(systemName: "xmark.circle.fill").frame(width: 22, height: 24)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("清除搜索")
            }
        }
        .font(.system(size: 13))
        .padding(.horizontal, 11)
        .frame(height: 35)
        .foregroundStyle(Theme.muted)
        .background(.white, in: RoundedRectangle(cornerRadius: 7))
        .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(searching ? Theme.control : Theme.border))
    }
}

private struct LaunchPrimaryButton: ButtonStyle {
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(enabled ? .white : Theme.muted)
            .padding(.horizontal, 11)
            .frame(minHeight: 43)
            .background(enabled ? Theme.control.opacity(configuration.isPressed ? 0.82 : 1) : Theme.highlight,
                        in: RoundedRectangle(cornerRadius: 7))
            .contentShape(RoundedRectangle(cornerRadius: 7))
    }
}

@MainActor
private struct RecentProjectCard: View {
    let project: RecentProject
    let missing: Bool
    let open: () -> Void
    let reveal: () -> Void
    let relocate: () -> Void
    let remove: () -> Void
    @State private var hovering = false

    var body: some View {
        Group {
            if missing {
                VStack(alignment: .leading, spacing: 0) {
                    thumbnail
                    details
                    HStack(spacing: 9) {
                        Button("重新定位", action: relocate)
                        Button("移除记录", action: remove)
                    }
                    .controlSize(.small)
                    .padding(.horizontal, 13)
                    .padding(.bottom, 12)
                }
            } else {
                Button(action: open) {
                    VStack(alignment: .leading, spacing: 0) {
                        thumbnail
                        details
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(project.name + "，" + project.subtitle)
                .accessibilityHint("打开工程")
            }
        }
        .background(missing ? Theme.ruler : .white)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(hovering && !missing ? Theme.control : Theme.border))
        .overlay(alignment: .topTrailing) {
            if !missing {
                Menu { actions } label: {
                    Image(systemName: "ellipsis")
                        .frame(width: 28, height: 26)
                        .background(.white, in: RoundedRectangle(cornerRadius: 5))
                        .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Theme.border))
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .controlSize(.small)
                .fixedSize()
                .accessibilityLabel("\(project.name)的更多操作")
                .padding(8)
            }
        }
        .contextMenu { actions }
        .onHover { hovering = $0 }
        .help(project.path)
    }

    private var thumbnail: some View {
        ZStack {
            Theme.ruler
            if let data = project.thumbnail, let image = NSImage(data: data) {
                Image(nsImage: image)
                    .resizable()
                    .scaledToFit()
                    .padding(12)
                    .saturation(missing ? 0 : 1)
                    .opacity(missing ? 0.6 : 1)
            } else {
                Image(systemName: "map").font(.system(size: 24, weight: .light)).foregroundStyle(Theme.muted)
            }
        }
        .frame(height: 136)
        .accessibilityHidden(true)
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(project.name)
                .font(.system(size: 14, weight: .semibold))
                .lineLimit(1)
            Text(project.subtitle)
                .font(.system(size: 12))
                .lineLimit(1)
                .foregroundStyle(Theme.muted)
            if missing {
                Label("原文件已移动", systemImage: "exclamationmark.circle")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundStyle(Theme.muted)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(13)
    }

    @ViewBuilder
    private var actions: some View {
        if missing {
            Button("重新定位", action: relocate)
        } else {
            Button("在文件夹中显示", action: reveal)
        }
        Button(missing ? "移除记录" : "从最近列表移除", action: remove)
    }
}

@MainActor
struct NewProjectForm: View {
    let create: (NewProjectSetup) -> Void
    @State private var setup = NewProjectSetup()
    @FocusState private var enteringName: Bool
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("新建项目").font(.title2.weight(.semibold)).accessibilityAddTraits(.isHeader)
            VStack(alignment: .leading, spacing: 7) {
                Text("项目 / 建筑名称").fontWeight(.medium)
                TextField("例如 一号生产厂房", text: $setup.name)
                    .focused($enteringName)
                    .accessibilityLabel("项目或建筑名称")
            }
            VStack(alignment: .leading, spacing: 7) {
                Text("默认疏散图画幅").fontWeight(.medium)
                HStack(spacing: 9) {
                    Picker("纸张大小", selection: $setup.format.paper) {
                        ForEach(Paper.allCases) { Text($0.rawValue).tag($0) }
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                    Picker("纸张方向", selection: $setup.format.portrait) {
                        Text("横版").tag(false)
                        Text("竖版").tag(true)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 140)
                    Spacer()
                }
            }
            VStack(alignment: .leading, spacing: 7) {
                Text("首张疏散图名称（可选）").fontWeight(.medium)
                TextField(NewProjectSetup.firstSheetName, text: $setup.firstSheetName)
                    .accessibilityLabel("首张疏散图名称（可选）")
            }
            HStack {
                Spacer()
                Button("取消") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("创建项目", action: submit)
                    .keyboardShortcut(.defaultAction)
                    .buttonStyle(LaunchPrimaryButton())
                    .disabled(setup.cleanedName.isEmpty)
            }
        }
        .textFieldStyle(.roundedBorder)
        .controlSize(.large)
        .padding(24)
        .frame(width: 438)
        .foregroundStyle(Theme.ink)
        .background(Color(nsColor: .windowBackgroundColor))
        .onSubmit(submit)
        .onAppear { enteringName = true }
    }

    private func submit() {
        if !setup.cleanedName.isEmpty { create(setup) }
    }
}
