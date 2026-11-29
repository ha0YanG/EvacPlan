import AppKit
import SwiftUI

@MainActor
private func afterWindowEvent(_ action: @escaping @MainActor () -> Void) {
    // AppKit can wait for a termination reply while running the modal loop.
    RunLoop.main.perform(inModes: [.default, .modalPanel]) {
        MainActor.assumeIsolated { action() }
    }
}

@MainActor
final class ProjectApplicationDelegate: NSObject, NSApplicationDelegate {
    private var windows: [ObjectIdentifier: ProjectWindowBinding] = [:]
    private(set) var isResolvingTermination = false

    func register(_ binding: ProjectWindowBinding, for window: NSWindow) {
        windows[ObjectIdentifier(window)] = binding
    }

    func unregister(_ binding: ProjectWindowBinding, for window: NSWindow) {
        let id = ObjectIdentifier(window)
        if windows[id] === binding { windows.removeValue(forKey: id) }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        requestTermination(orderedWindows: sender.orderedWindows) { shouldQuit in
            sender.reply(toApplicationShouldTerminate: shouldQuit)
        }
    }

    func requestTermination(orderedWindows: [NSWindow], completion: @escaping (Bool) -> Void) -> NSApplication.TerminateReply {
        if isResolvingTermination { return .terminateLater }
        let orderedIDs = orderedWindows.map(ObjectIdentifier.init)
        let remaining = windows.keys.filter { !orderedIDs.contains($0) }
        let sessions = (orderedIDs + remaining).compactMap { id -> ProjectSession? in
            guard let binding = windows[id], binding.window != nil else { return nil }
            return binding.session
        }
        if sessions.contains(where: { $0.workspace.isConfirmingDeparture }) { return .terminateCancel }
        let unsaved = sessions.filter(\.hasUnsavedChanges)
        guard !unsaved.isEmpty else { return .terminateNow }
        isResolvingTermination = true
        afterWindowEvent {
            self.resolve(unsaved[...]) { shouldQuit in
                self.isResolvingTermination = false
                completion(shouldQuit)
            }
        }
        return .terminateLater
    }

    private func resolve(_ sessions: ArraySlice<ProjectSession>, completion: @escaping (Bool) -> Void) {
        guard let session = sessions.first else {
            completion(true)
            return
        }
        session.confirmDeparture { proceed in
            if proceed {
                afterWindowEvent { self.resolve(sessions.dropFirst(), completion: completion) }
            } else {
                completion(false)
            }
        }
    }
}

@MainActor
final class ProjectWindowBinding: NSObject, NSWindowDelegate, NSUserInterfaceValidations {
    weak var window: NSWindow?
    weak var session: ProjectSession?
    private weak var lifecycle: ProjectApplicationDelegate?
    private weak var priorDelegate: (any NSWindowDelegate)?
    private weak var closedWindow: NSWindow?
    private var closeApproved = false

    init(session: ProjectSession, lifecycle: ProjectApplicationDelegate?) {
        self.session = session
        self.lifecycle = lifecycle
    }

    func attach(to window: NSWindow?) {
        if let window, closedWindow === window { return }
        if self.window !== window {
            detach()
            self.window = window
            session?.window = window
            if let window { lifecycle?.register(self, for: window) }
        }
        if let window, window.delegate !== self {
            priorDelegate = window.delegate
            window.delegate = self
        }
    }

    func detach() {
        if let window {
            lifecycle?.unregister(self, for: window)
            if window.delegate === self { window.delegate = priorDelegate }
            if session?.window === window { session?.window = nil }
        }
        priorDelegate = nil
        window = nil
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        guard lifecycle?.isResolvingTermination != true else { return false }
        guard let session, !closeApproved, session.hasUnsavedChanges || session.workspace.isConfirmingDeparture else {
            return priorDelegate?.windowShouldClose?(sender) ?? true
        }
        session.confirmDeparture { [weak self, weak sender] proceed in
            guard proceed, let self, let sender else { return }
            afterWindowEvent {
                self.closeApproved = true
                sender.performClose(nil)
                self.closeApproved = false
            }
        }
        return false
    }

    func windowWillClose(_ notification: Notification) {
        let previous = priorDelegate
        closedWindow = window
        session?.rememberCurrentPage()
        detach()
        previous?.windowWillClose?(notification)
    }

    @objc func copy(_ sender: Any?) { useClipboard(.copy) }
    @objc func cut(_ sender: Any?) { useClipboard(.cut) }
    @objc func paste(_ sender: Any?) { useClipboard(.paste) }

    func validateUserInterfaceItem(_ item: NSValidatedUserInterfaceItem) -> Bool {
        if let action = item.action, let command = ClipboardCommand(selector: action) {
            guard let session, session.isEditing else { return false }
            return session.workspace.canUseClipboard(command)
        }
        return (priorDelegate as? NSUserInterfaceValidations)?.validateUserInterfaceItem(item) ?? true
    }

    private func useClipboard(_ command: ClipboardCommand) {
        if let session, session.isEditing { session.workspace.useClipboard(command) }
    }

    // Keep the window's SwiftUI delegate available for its other callbacks.
    nonisolated override func responds(to selector: Selector!) -> Bool {
        super.responds(to: selector) || MainActor.assumeIsolated { priorDelegate?.responds(to: selector) == true }
    }

    nonisolated override func forwardingTarget(for selector: Selector!) -> Any? {
        MainActor.assumeIsolated {
            if let priorDelegate, priorDelegate.responds(to: selector) { return priorDelegate }
            return super.forwardingTarget(for: selector)
        }
    }
}

@MainActor
struct ProjectWindowConnection: NSViewRepresentable {
    let session: ProjectSession
    let lifecycle: ProjectApplicationDelegate?

    func makeCoordinator() -> ProjectWindowBinding { ProjectWindowBinding(session: session, lifecycle: lifecycle) }

    func makeNSView(context: Context) -> ConnectionView {
        let view = ConnectionView()
        view.binding = context.coordinator
        return view
    }

    func updateNSView(_ view: ConnectionView, context: Context) {
        context.coordinator.attach(to: view.window)
    }

    static func dismantleNSView(_ view: ConnectionView, coordinator: ProjectWindowBinding) {
        coordinator.detach()
    }

    final class ConnectionView: NSView {
        weak var binding: ProjectWindowBinding?

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            binding?.attach(to: window)
            if window != nil {
                afterWindowEvent { [weak self] in
                    if let self { self.binding?.attach(to: self.window) }
                }
            }
        }
    }
}
