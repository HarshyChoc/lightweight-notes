import AppKit
import ServiceManagement

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate {
    let panel = NotesPanel()
    private(set) var notes: NotesViewController!
    private var monitor: ModifierMonitor?
    private var statusItem: NSStatusItem?
    private var wasVisibleBeforeSleep = false
    private var ready = false
    private var lastApplication: NSRunningApplication?
    private var launchURL: URL?
    var history = NoteHistory()
    var navigating = false
    weak var recentMenu: NSMenu?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let args = ProcessInfo.processInfo.arguments
        var directory: URL?
        if let index = args.firstIndex(of: "--library"), index + 1 < args.count {
            directory = URL(fileURLWithPath: args[index + 1], isDirectory: true)
        }
        let library = NotesLibrary(directory: directory)
        if library.lastError == nil, library.notes.isEmpty, library.scope == .all {
            library.createNote()
        }
        notes = NotesViewController(library: library)
        connectNavigation()
        panel.delegate = self
        panel.contentViewController = notes
        notes.installToolbar(on: panel)
        let frameName = directory == nil ? "Lightweight Notes" : "Lightweight Notes Development"
        let restored = panel.setFrameUsingName(frameName)
        if !restored { panel.setFrame(NSRect(x: 0, y: 0, width: 1000, height: 661), display: false) }
        panel.setFrameAutosaveName(frameName)
        panel.placeOnActiveScreen(center: !restored)
        NSApp.mainMenu = makeMainMenu()
        installStatusItem()
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.screensDidSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            workspace.addObserver(self, selector: #selector(suspend), name: name, object: nil)
        }
        for name in [NSWorkspace.screensDidWakeNotification, NSWorkspace.sessionDidBecomeActiveNotification] {
            workspace.addObserver(self, selector: #selector(resume), name: name, object: nil)
        }
        monitor = ModifierMonitor { [weak self] in self?.togglePanel(nil) }
        monitor?.start()
        ready = true
        if let url = launchURL { handle(url) }
        else if !args.contains("--hidden") { showPanel(nil) }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if ready { showPanel(nil) }
        return false
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        guard let url = urls.first, url.scheme == "lightweightnotes" else { return }
        if ready { handle(url) } else { launchURL = url }
    }

    private func handle(_ url: URL) {
        if let id = NoteEditorController.linkedID(in: url) {
            openNote(id)
            return
        }
        switch url.host {
        case "toggle": togglePanel(nil)
        case "show": showPanel(nil)
        case "hide": hidePanel(nil)
        default: break
        }
    }

    func applicationDidHide(_ notification: Notification) { notes?.prepareToHide() }

    func applicationDidChangeScreenParameters(_ notification: Notification) {
        if panel.isVisible, !NSScreen.screens.contains(where: { $0.frame.intersects(panel.frame) }) {
            panel.placeOnActiveScreen(center: true)
        }
    }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let notes else { return .terminateNow }
        notes.library.flush()
        guard notes.library.hasUnsavedChanges else { return .terminateNow }
        showPanel(nil)
        // A failed first attempt may already be presenting the library error.
        guard panel.attachedSheet == nil else { return .terminateCancel }
        let warning = NSAlert()
        warning.alertStyle = .warning
        warning.messageText = "Your latest edits haven’t been saved."
        warning.informativeText = (notes.library.lastError ?? "There was a problem saving your changes.")
            + " Keep the app open to copy your work or try saving again."
        warning.addButton(withTitle: "Cancel")
        warning.addButton(withTitle: "Quit Without Saving").hasDestructiveAction = true
        warning.window.level = panel.level
        return warning.runModal() == .alertSecondButtonReturn ? .terminateNow : .terminateCancel
    }

    func applicationWillTerminate(_ notification: Notification) {
        monitor?.stop()
        notes?.prepareToHide()
        NSWorkspace.shared.notificationCenter.removeObserver(self)
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        hidePanel(nil)
        return false
    }

    func windowWillMiniaturize(_ notification: Notification) { notes.prepareToHide() }
    func windowDidDeminiaturize(_ notification: Notification) { notes.focusEditor() }

    @objc private func suspend() {
        wasVisibleBeforeSleep = wasVisibleBeforeSleep || isShowing
        monitor?.stop()
        notes.prepareToHide()
    }

    @objc private func resume() {
        monitor?.start()
        if wasVisibleBeforeSleep { panel.placeOnActiveScreen() }
        wasVisibleBeforeSleep = false
    }

    var isShowing: Bool { panel.isVisible && !panel.isMiniaturized && !NSApp.isHidden }

    @objc func togglePanel(_ sender: Any?) {
        if isShowing { hidePanel(sender) } else { showPanel(sender) }
    }

    @objc func showPanel(_ sender: Any?) {
        let current = NSWorkspace.shared.frontmostApplication
        if current?.processIdentifier != ProcessInfo.processInfo.processIdentifier {
            lastApplication = current
        }
        if NSApp.isHidden { NSApp.unhideWithoutActivation() }
        if panel.isMiniaturized { panel.deminiaturize(nil) }
        panel.placeOnActiveScreen()
        panel.orderFrontRegardless()
        panel.makeKeyAndOrderFront(nil)
        if let sheet = panel.attachedSheet { sheet.makeKeyAndOrderFront(nil) }
        else { notes.focusEditor() }
    }

    @objc func hidePanel(_ sender: Any?) {
        guard NSApp.modalWindow == nil || NSApp.modalWindow === panel.attachedSheet else {
            NSSound.beep()
            return
        }
        let sheet = panel.attachedSheet
        notes.prepareToHide()
        // A newly presented save error needs to stay visible. An existing
        // sheet can travel with its panel without discarding the user's input.
        guard panel.attachedSheet === sheet else { return }
        if sheet != nil {
            NSApp.hide(nil)
        } else {
            panel.orderOut(nil)
        }
        if NSApp.isActive, let previous = lastApplication, !previous.isTerminated {
            previous.activate(options: [])
        } else if NSApp.isActive {
            NSApp.hide(nil)
        }
        lastApplication = nil
    }

    @objc func captureNote(_ sender: Any?) {
        showPanel(nil)
        if panel.attachedSheet == nil { notes.newNote(sender) }
    }

    @objc func quickNote(_ sender: Any?) {
        showPanel(nil)
        guard panel.attachedSheet == nil else { return }
        notes.showList(nil)
        notes.search.endSearchInteraction()
        notes.library.createQuickNote()
        notes.focusEditor()
    }

    private func installStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "note.text", accessibilityDescription: "Lightweight Notes")
        item.button?.toolTip = "Lightweight Notes (⌥⌘)"
        let menu = NSMenu()
        menu.delegate = self
        item.menu = menu
        statusItem = item
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        if menu === recentMenu {
            populateRecent(menu)
            return
        }
        menu.removeAllItems()
        let title = isShowing ? "Hide Notes" : "Show Notes"
        menu.command(title + "     ⌥⌘", #selector(togglePanel(_:)), self)
        menu.command("New Note", #selector(captureNote(_:)), self)
        menu.command("New Quick Note", #selector(quickNote(_:)), self)
        menu.addItem(.separator())
        let service = SMAppService.mainApp
        let login = menu.command(service.status == .requiresApproval ? "Allow in Login Items…" : "Open at Login",
                                 #selector(toggleLogin(_:)), self)
        login.state = service.status == .enabled ? .on : .off
        menu.addItem(.separator())
        menu.command("Quit Lightweight Notes", #selector(NSApplication.terminate(_:)), NSApp, "q")
    }

    @objc func toggleLogin(_ sender: Any?) {
        let service = SMAppService.mainApp
        do {
            switch service.status {
            case .enabled: try service.unregister()
            case .requiresApproval: SMAppService.openSystemSettingsLoginItems()
            default: try service.register()
            }
        } catch {
            showPanel(nil)
            notes.presentProblem(error.localizedDescription)
        }
    }
}
