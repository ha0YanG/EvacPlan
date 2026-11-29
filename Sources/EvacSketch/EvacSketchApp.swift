import SwiftUI

@main
@MainActor
struct EvacSketchApp: App {
    @NSApplicationDelegateAdaptor(ProjectApplicationDelegate.self) private var lifecycle

    var body: some Scene {
        WindowGroup(AppBrand.fullName, id: "project") {
            ProjectWindowHost(lifecycle: lifecycle)
                .frame(minWidth: 1030, minHeight: 640)
        }
        .defaultSize(width: 1230, height: 770)
        .commands { ProjectWindowCommands() }
    }
}

private struct ProjectWindowCommands: Commands {
    @Environment(\.openWindow) private var openWindow

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("新建窗口") { openWindow(id: "project") }
                .keyboardShortcut("n", modifiers: [.command, .shift])
        }
    }
}

@MainActor
private struct ProjectWindowHost: View {
    @StateObject private var session = ProjectSession(recents: .shared)
    let lifecycle: ProjectApplicationDelegate

    var body: some View { ProjectWindow(session: session, lifecycle: lifecycle) }
}
