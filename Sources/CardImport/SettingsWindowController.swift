import AppKit
import SwiftUI

enum SettingsTab: String, CaseIterable, Identifiable {
    case cameras
    case folders
    case workflow
    case updates

    var id: String { rawValue }

    var title: String {
        switch self {
        case .cameras: return "Cameras"
        case .folders: return "Folders & Backup"
        case .workflow: return "Workflow"
        case .updates: return "Updates & App"
        }
    }

    var icon: String {
        switch self {
        case .cameras: return "camera"
        case .folders: return "folder"
        case .workflow: return "slider.horizontal.3"
        case .updates: return "arrow.triangle.2.circlepath"
        }
    }
}

/// Owns the standalone, non-transient macOS Settings window (680 × 470, Candidate A).
@MainActor
final class SettingsWindowController: NSObject, NSWindowDelegate {
    private unowned let app: AppController
    private var window: NSWindow?

    init(app: AppController) {
        self.app = app
        super.init()
    }

    var isVisible: Bool { window?.isVisible == true }

    func show(tab: SettingsTab? = nil) {
        if let tab { app.selectedSettingsTab = tab }
        let win = ensureWindow()
        NSApp.activate(ignoringOtherApps: true)
        win.makeKeyAndOrderFront(nil)
    }

    func close() {
        window?.close()
    }

    private func ensureWindow() -> NSWindow {
        if let window { return window }
        let size = NSSize(width: 680, height: 470)
        let hosting = NSHostingController(rootView: SettingsView(app: app))
        let win = NSWindow(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        win.title = "CardDock Settings"
        win.contentViewController = hosting
        win.setContentSize(size)
        win.minSize = size
        win.maxSize = size
        win.isReleasedWhenClosed = false
        win.delegate = self
        win.center()
        win.setFrameAutosaveName("CardDockSettingsWindow")
        self.window = win
        return win
    }
}
