import AppKit
import os

struct Item: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var kind: Kind
    var total: TimeInterval
    var end: Date
    /// Seconds left while paused.
    var held: TimeInterval?
    var ringing = false

    func left(_ now: Date) -> TimeInterval { held ?? end.timeIntervalSince(now) }
}

/// Owns the timers, saves them, and rings each one at its end time.
@MainActor
final class Store: ObservableObject {
    static let snoozeLength: TimeInterval = 300

    @Published private(set) var items: [Item] = []
    @Published private(set) var now = Date()
    @Published private(set) var muted = false
    /// The dropdown refreshes several times a second; the menu bar alone only needs one update a second.
    var isMenuOpen = false { didSet { refresh() } }
    var onChange: (() -> Void)?

    private let log = Logger(subsystem: "local.timers", category: "ring")
    private let notifier: Notifier
    private let sound = RingSound()
    private var fire: DispatchSourceTimer?
    private var tick: DispatchSourceTimer?
    private var activity: NSObjectProtocol?

    private static let file: URL = {
        let folder = URL.applicationSupportDirectory.appending(path: "Timers", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appending(path: "timers.json")
    }()

    init(notifier: Notifier) {
        self.notifier = notifier
        if let data = try? Data(contentsOf: Self.file), let saved = try? JSONDecoder().decode([Item].self, from: data) {
            items = saved
        }
        for (center, name) in [(NSWorkspace.shared.notificationCenter, NSWorkspace.didWakeNotification),
                               (NotificationCenter.default, Notification.Name.NSSystemClockDidChange)] {
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.changed() }
            }
        }
    }

    var sorted: [Item] {
        items.sorted { ($0.ringing ? -1 : $0.left(now)) < ($1.ringing ? -1 : $1.left(now)) }
    }

    func add(_ entry: Entry) {
        let name = entry.label.isEmpty ? (entry.kind == .timer ? "\(Format.length(entry.total)) timer" : "Alarm") : entry.label
        items.append(Item(name: name, kind: entry.kind, total: entry.total, end: entry.end))
        changed()
    }

    func remove(_ id: UUID) {
        items.removeAll { $0.id == id }
        notifier.clear(id)
        changed()
    }

    func togglePause(_ id: UUID) {
        update(id) { item in
            if let held = item.held {
                item.end = Date().addingTimeInterval(held)
                item.held = nil
            } else {
                item.held = max(0.1, item.end.timeIntervalSinceNow)
            }
        }
    }

    func snooze(_ id: UUID) {
        notifier.clear(id)
        update(id) { item in
            item.kind = .timer
            item.total = Self.snoozeLength
            item.end = Date().addingTimeInterval(Self.snoozeLength)
            item.ringing = false
        }
    }

    private func update(_ id: UUID, _ change: (inout Item) -> Void) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        change(&items[index])
        changed()
    }

    /// Call after any change to the list, the clock, or after waking from sleep.
    func changed() {
        ringDue()
        if let data = try? JSONEncoder().encode(items) { try? data.write(to: Self.file, options: .atomic) }
        armFire()
        sound.set(ringing: items.contains(where: \.ringing))
        // Keeps macOS from slowing the app down in the background. The Mac can still go to sleep.
        let running = items.contains { !$0.ringing && $0.held == nil }
        if running, activity == nil {
            activity = ProcessInfo.processInfo.beginActivity(
                options: [.userInitiatedAllowingIdleSystemSleep, .latencyCritical], reason: "Timers are running")
        } else if !running, let current = activity {
            ProcessInfo.processInfo.endActivity(current)
            activity = nil
        }
        refresh()
    }

    private func ringDue() {
        let time = Date()
        for i in items.indices where !items[i].ringing && items[i].held == nil && items[i].end <= time {
            items[i].ringing = true
            let late = Int(time.timeIntervalSince(items[i].end) * 1000)
            log.notice("rang \(late, privacy: .public) ms after its end, muted: \(OutputDevice.isMuted, privacy: .public)")
            notifier.ring(items[i])
        }
    }

    private func armFire() {
        fire?.cancel()
        fire = nil
        guard let next = items.filter({ !$0.ringing && $0.held == nil }).map(\.end).min() else { return }
        // Wall-clock based, so the time spent asleep counts, and strict, so macOS may not delay it to save power.
        fire = after(next.timeIntervalSinceNow, strict: true) { [weak self] in self?.changed() }
    }

    private func refresh() {
        now = Date()
        if items.contains(where: \.ringing) { muted = OutputDevice.isMuted }
        onChange?()
        tick?.cancel()
        tick = nil
        guard !items.isEmpty else { return }
        var delay = 0.2
        if !isMenuOpen {
            guard let next = sorted.first, !next.ringing, next.held == nil else { return }
            let left = next.left(now)
            delay = left - left.rounded(.down) + 0.005
        }
        tick = after(delay, strict: false) { [weak self] in self?.refresh() }
    }

    private func after(_ seconds: TimeInterval, strict: Bool, _ action: @escaping @MainActor () -> Void) -> DispatchSourceTimer {
        let timer = DispatchSource.makeTimerSource(flags: strict ? .strict : [], queue: .main)
        timer.schedule(wallDeadline: .now() + max(0, seconds), leeway: strict ? .nanoseconds(0) : .milliseconds(20))
        timer.setEventHandler { MainActor.assumeIsolated(action) }
        timer.resume()
        return timer
    }
}
