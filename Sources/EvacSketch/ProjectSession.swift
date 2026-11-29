import AppKit
import Combine
import UniformTypeIdentifiers

@MainActor
final class ProjectSession: ObservableObject {
    let workspace = Workspace()
    let recents: RecentProjects
    @Published private(set) var isEditing = false
    @Published var showingNewProject = false
    @Published var error: String?
    weak var window: NSWindow?

    private var baseline: ProjectBook?
    private var pageChanges: AnyCancellable?

    var hasUnsavedChanges: Bool {
        guard isEditing, let baseline else { return false }
        return workspace.bookForSaving.hasChanges(comparedTo: baseline)
    }

    init(recents: RecentProjects) {
        self.recents = recents
        pageChanges = workspace.$book.map(\.activeID).removeDuplicates().dropFirst().sink { [weak self] id in
            self?.rememberPage(id)
        }
    }

    func requestNewProject() {
        afterResolvingChanges { self.showingNewProject = true }
    }

    func create(_ setup: NewProjectSetup) {
        guard let book = setup.makeBook() else { return }
        showingNewProject = false
        enter(book, url: nil)
    }

    func requestOpenPanel(replacing project: RecentProject? = nil) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [FileKind.evacuation]
        panel.allowsMultipleSelection = false
        if let project {
            panel.prompt = "重新定位"
            panel.directoryURL = project.url.deletingLastPathComponent()
        }
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            self.open(url, replacing: project)
        }
    }

    func open(_ url: URL, replacing project: RecentProject? = nil) {
        guard FileKind.isProjectURL(url) else {
            showError("请选择一个 .evac 工程文件。")
            return
        }
        guard RecentProjects.modificationDate(for: url) != nil else {
            recents.refresh()
            showError("原文件已移动或无法访问。可在最近项目中重新定位。")
            return
        }
        if let current = workspace.url, isEditing, RecentProjects.path(for: current) == RecentProjects.path(for: url) {
            return
        }
        do {
            let book = try ProjectFile.read(url)
            afterResolvingChanges {
                let restored = self.recents.resume(book, at: url, previousPath: project?.path)
                self.enter(restored, url: url)
                self.recents.record(restored, at: url, replacing: project?.path)
            }
        } catch {
            showError(error.localizedDescription)
        }
    }

    func openDroppedFile(_ providers: [NSItemProvider]) -> Bool {
        guard let provider = providers.first(where: { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }) else { return false }
        provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { [weak self] item, _ in
            let url = (item as? URL) ?? (item as? Data).flatMap { URL(dataRepresentation: $0, relativeTo: nil) }
            Task { @MainActor in
                if let url { self?.open(url) }
                else { self?.showError("无法读取拖入的文件。请选择一个 .evac 工程文件。") }
            }
        }
        return true
    }

    func reveal(_ project: RecentProject) {
        guard RecentProjects.modificationDate(for: project.url) != nil else {
            recents.refresh()
            return
        }
        NSWorkspace.shared.activateFileViewerSelecting([project.url])
    }

    func returnToStart() {
        afterResolvingChanges {
            self.rememberCurrentPage()
            self.isEditing = false
            self.baseline = nil
            self.recents.refresh()
        }
    }

    func rememberCurrentPage() { rememberPage(workspace.activeSheetID) }

    func requestSave(asNew: Bool = false, completion: ((Bool) -> Void)? = nil) {
        if !asNew, let url = workspace.url {
            completionAfterSave(workspace.bookForSaving, to: url, completion: completion)
            return
        }
        let panel = NSSavePanel()
        panel.allowedContentTypes = [FileKind.evacuation]
        panel.nameFieldStringValue = workspace.filename
        panel.begin { response in
            guard response == .OK, let url = panel.url else {
                completion?(false)
                return
            }
            self.completionAfterSave(self.workspace.bookForSaving, to: url, completion: completion)
        }
    }

    func write(_ book: ProjectBook, to url: URL) throws {
        try ProjectFile.write(book, to: url)
        workspace.applySavedTextEdits(book)
        baseline = book
        workspace.url = url
        workspace.status = "已保存 " + url.lastPathComponent
        recents.record(book, at: url, saved: true)
        rememberPage(workspace.activeSheetID)
    }

    func showError(_ message: String) {
        if isEditing { workspace.alert = message }
        else { error = message }
    }

    private func enter(_ book: ProjectBook, url: URL?) {
        baseline = nil
        workspace.reset(book, url: url)
        baseline = book
        isEditing = true
    }

    private func rememberPage(_ id: UUID) {
        guard isEditing, let url = workspace.url, let baseline else { return }
        recents.remember(id, at: url, book: baseline)
    }

    private func completionAfterSave(_ book: ProjectBook, to url: URL, completion: ((Bool) -> Void)?) {
        do {
            try write(book, to: url)
            completion?(true)
        } catch {
            showError(error.localizedDescription)
            completion?(false)
        }
    }

    func confirmDeparture(_ completion: @escaping (Bool) -> Void) {
        guard !workspace.isConfirmingDeparture else {
            completion(false)
            return
        }
        guard hasUnsavedChanges else {
            completion(true)
            return
        }
        workspace.isConfirmingDeparture = true
        let alert = NSAlert()
        alert.messageText = "是否保存当前项目？"
        alert.informativeText = "“\(workspace.book.name ?? workspace.filename)”有尚未保存的改动。"
        alert.addButton(withTitle: "是")
        alert.addButton(withTitle: "否")
        alert.addButton(withTitle: "取消").keyEquivalent = "\u{1b}"
        func finish(_ proceed: Bool) {
            workspace.isConfirmingDeparture = false
            completion(proceed)
        }
        func handle(_ response: NSApplication.ModalResponse) {
            switch response {
            case .alertFirstButtonReturn:
                requestSave(completion: finish)
            case .alertSecondButtonReturn:
                finish(true)
            default:
                finish(false)
            }
        }
        if let window, window.isVisible, window.attachedSheet == nil {
            alert.beginSheetModal(for: window, completionHandler: handle)
        } else {
            handle(alert.runModal())
        }
    }

    private func afterResolvingChanges(_ action: @escaping () -> Void) {
        confirmDeparture { proceed in if proceed { action() } }
    }
}
