import AppKit
import ServiceManagement
import SwiftUI

@MainActor
final class LoginItem: ObservableObject {
    @Published private(set) var isOn = SMAppService.mainApp.status == .enabled

    func set(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            NSLog("Timers: open at login failed: %@", error.localizedDescription)
        }
        isOn = SMAppService.mainApp.status == .enabled
    }

    /// Alarms need the app running after a restart, so this is on until the person turns it off.
    func turnOnAtFirstLaunch() {
        guard !UserDefaults.standard.bool(forKey: "launchedBefore") else { return }
        UserDefaults.standard.set(true, forKey: "launchedBefore")
        set(true)
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private let notifier = Notifier()
    private let login = LoginItem()
    private lazy var store = Store(notifier: notifier)
    private let popover = NSPopover()
    private var statusItem: NSStatusItem!
    private var shown: (text: String, ringing: Bool)?

    func applicationWillFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let button = statusItem.button!
        button.imagePosition = .imageLeading
        button.target = self
        button.action = #selector(toggleMenu)
        button.wantsLayer = true
        button.layer?.cornerRadius = 5

        let host = NSHostingController(rootView: MenuView(store: store, login: login))
        host.sizingOptions = .preferredContentSize
        popover.contentViewController = host
        popover.behavior = .transient
        popover.animates = false
        popover.delegate = self

        notifier.onAction = { [weak self] action, id in
            guard let self else { return }
            switch (action, id) {
            case (.snooze, let id?): store.snooze(id)
            case (.stop, let id?): store.remove(id)
            default: openMenu()
            }
        }
        notifier.start()
        store.onChange = { [weak self] in self?.updateButton() }
        store.changed()
        login.turnOnAtFirstLaunch()
    }

    /// The command line half of this program hands timers over through these addresses.
    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            switch url.host() {
            case "add": if let entry = Handoff.entry(from: url) { store.add(entry) }
            case "manage": openMenu()
            default: break
            }
        }
    }

    private func updateButton() {
        let next = store.sorted.first
        let ringing = next?.ringing ?? false
        let text = next.map { ringing ? String($0.name.prefix(16)) : Format.countdown($0.left(store.now)) } ?? ""
        guard shown == nil || shown! != (text, ringing) else { return }
        shown = (text, ringing)
        let button = statusItem.button!
        let image = NSImage(systemSymbolName: ringing ? "bell.fill" : "timer", accessibilityDescription: "Timers")
        button.image = image
        button.contentTintColor = ringing ? .black : nil
        var attributes: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedDigitSystemFont(ofSize: 0, weight: .medium)]
        if ringing { attributes[.foregroundColor] = NSColor.black }
        button.attributedTitle = NSAttributedString(string: text.isEmpty ? "" : " \(text)", attributes: attributes)
        button.layer?.backgroundColor = ringing ? NSColor.systemOrange.cgColor : nil
    }

    @objc private func toggleMenu() {
        if popover.isShown { popover.performClose(nil) } else { openMenu() }
    }

    private func openMenu() {
        guard !popover.isShown, let button = statusItem.button else { return }
        NSApp.activate()
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
        store.isMenuOpen = true
    }

    func popoverDidClose(_ notification: Notification) { store.isMenuOpen = false }
}
