import AppKit
import ServiceManagement
import SwiftUI
import WidgetKit

@main
@MainActor
final class DiskSpaceApp: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let menu = NSMenu()
    private let notifications = LowSpaceNotifications()
    private let defaults = UserDefaults.standard
    private lazy var panel = FloatingPanel(menu: menu)
    private let history = HistoryRecorder()
    private var historyWindow: HistoryWindow?
    private var disk: DiskSpace?

    static func main() {
        let app = NSApplication.shared
        let delegate = DiskSpaceApp()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        menu.delegate = self
        statusItem.menu = menu
        defaults.register(defaults: ["keepOnTop": true])
        panel.level = defaults.bool(forKey: "keepOnTop") ? .floating : .normal
        refresh()
        if !defaults.bool(forKey: "hidePanel") { panel.orderFrontRegardless() }
        menuNeedsUpdate(menu)

        let timer = Timer.scheduledTimer(timeInterval: 60, target: self,
                                         selector: #selector(refreshOnEvent(_:)), userInfo: nil, repeats: true)
        timer.tolerance = 5
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(refreshOnEvent(_:)), name: NSWorkspace.didWakeNotification, object: nil
        )
        Task { await notifications.start() }
    }

    func applicationWillTerminate(_ notification: Notification) {
        history.flush()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showPanel()
        return false
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls where url.scheme == "diskspace-widget" {
            switch url.host {
            case "show": showPanel()
            case "history": showHistory()
            default: break
            }
        }
    }

    @objc private func refreshOnEvent(_ sender: Any) {
        refresh()
    }

    private func refresh(reloadWidget: Bool = false) {
        let previousLevel = disk?.level
        disk = DiskSpace.read()
        panel.display(disk)
        notifications.update(disk)
        history.sample(disk: disk)
        updateStatusItem()
        if reloadWidget || previousLevel != disk?.level {
            WidgetCenter.shared.reloadTimelines(ofKind: "DiskSpace")
        }
    }

    private func updateStatusItem() {
        guard let button = statusItem.button else { return }
        let critical = disk?.level == .critical
        let icon = critical ? "exclamationmark.triangle.fill" : "externaldrive.fill"
        button.image = NSImage(systemSymbolName: icon, accessibilityDescription: "Disk Space")
        button.imagePosition = .imageLeading
        button.title = disk.flatMap { $0.level == .critical ? " \($0.freeText) GB" : nil } ?? ""
        button.contentTintColor = disk?.level == .normal ? nil : disk.map { NSColor($0.level.color) }
        button.toolTip = disk?.summary ?? "Disk unavailable"
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        func item(_ title: String, _ action: Selector?, key: String = "", checked: Bool = false) {
            let item = menu.addItem(withTitle: title, action: action, keyEquivalent: key)
            item.target = self
            item.state = checked ? .on : .off
        }

        item(disk.map { "\($0.name) · \($0.freeText) GB free" } ?? "Disk unavailable", nil)
        item("Refresh Now", #selector(refreshNow), key: "r")
        item("Hardware History…", #selector(showHistory), key: "y")
        item("Storage Settings…", #selector(openStorage))
        menu.addItem(.separator())
        item(panel.isVisible ? "Hide Floating Widget" : "Show Floating Widget", #selector(togglePanel))
        item("Keep on Top", #selector(toggleLevel), checked: panel.level == .floating)
        let login = SMAppService.mainApp.status
        item(login == .requiresApproval ? "Approve Open at Login…" : "Open at Login",
             #selector(toggleLogin), checked: login == .enabled)
        item("Notification Settings…", #selector(openNotifications))
        menu.addItem(.separator())
        item("Quit Disk Space", #selector(quit), key: "q")
    }

    @objc private func refreshNow() {
        refresh(reloadWidget: true)
    }

    private func showPanel() {
        defaults.set(false, forKey: "hidePanel")
        refresh()
        panel.orderFrontRegardless()
    }

    @objc private func togglePanel() {
        if panel.isVisible {
            defaults.set(true, forKey: "hidePanel")
            panel.orderOut(nil)
        } else {
            showPanel()
        }
    }

    @objc private func toggleLevel() {
        let onTop = panel.level != .floating
        defaults.set(onTop, forKey: "keepOnTop")
        panel.level = onTop ? .floating : .normal
    }

    @objc private func toggleLogin() {
        let service = SMAppService.mainApp
        do {
            switch service.status {
            case .enabled: try service.unregister()
            case .requiresApproval: SMAppService.openSystemSettingsLoginItems()
            default:
                try service.register()
                if service.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
            }
        } catch {
            NSAlert(error: error).runModal()
        }
    }

    @objc private func showHistory() {
        let window = historyWindow ?? HistoryWindow(recorder: history)
        historyWindow = window
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
    }

    @objc private func openStorage() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.settings.Storage")!)
    }

    @objc private func openNotifications() {
        let settings = "x-apple.systempreferences:com.apple.Notifications-Settings.extension"
        let id = Bundle.main.bundleIdentifier ?? ""
        NSWorkspace.shared.open(URL(string: "\(settings)?id=\(id)")!)
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}
