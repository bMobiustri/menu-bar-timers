import AppKit
import CoreAudio
import UserNotifications

/// The speakers or headphones that sound currently goes to.
enum OutputDevice {
    /// True when the output is muted or turned all the way down.
    static var isMuted: Bool {
        guard let device: AudioDeviceID = read(AudioObjectID(kAudioObjectSystemObject),
                                               kAudioHardwarePropertyDefaultOutputDevice,
                                               kAudioObjectPropertyScopeGlobal, 0) else { return false }
        if let mute: UInt32 = read(device, kAudioDevicePropertyMute, kAudioDevicePropertyScopeOutput, 0), mute != 0 {
            return true
        }
        // 'vmvc' is the volume that the volume keys and slider change.
        if let volume: Float32 = read(device, 0x766D_7663, kAudioDevicePropertyScopeOutput, 1), volume <= 0 { return true }
        return false
    }

    private static func read<T>(_ object: AudioObjectID, _ selector: AudioObjectPropertySelector,
                                _ scope: AudioObjectPropertyScope, _ initial: T) -> T? {
        var address = AudioObjectPropertyAddress(mSelector: selector, mScope: scope, mElement: kAudioObjectPropertyElementMain)
        guard AudioObjectHasProperty(object, &address) else { return nil }
        var value = initial
        var size = UInt32(MemoryLayout<T>.size)
        return AudioObjectGetPropertyData(object, &address, 0, nil, &size, &value) == noErr ? value : nil
    }
}

/// Repeats a system sound while something rings. It never plays on a muted Mac and never changes the volume.
@MainActor
final class RingSound {
    private static let longest: TimeInterval = 120
    private let sound = NSSound(contentsOfFile: "/System/Library/Sounds/Glass.aiff", byReference: true)
    private var timer: Timer?
    private var started = Date()

    func set(ringing: Bool) {
        if !ringing {
            timer?.invalidate()
            timer = nil
            sound?.stop()
        } else if timer == nil {
            started = Date()
            play()
            let repeating = Timer(timeInterval: 1.8, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.play() }
            }
            RunLoop.main.add(repeating, forMode: .common)
            timer = repeating
        }
    }

    private func play() {
        guard Date().timeIntervalSince(started) < Self.longest, !OutputDevice.isMuted else { return }
        sound?.stop()
        sound?.play()
    }
}

/// Standard Mac notifications with Snooze and Stop. They carry no sound of their own.
@MainActor
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    enum Action: String { case snooze, stop, open }
    var onAction: ((Action, UUID?) -> Void)?
    private let center = UNUserNotificationCenter.current()

    func start() {
        center.delegate = self
        center.setNotificationCategories([UNNotificationCategory(
            identifier: "ring",
            actions: [UNNotificationAction(identifier: Action.stop.rawValue, title: "Stop"),
                      UNNotificationAction(identifier: Action.snooze.rawValue, title: "Snooze 5m")],
            intentIdentifiers: [], options: .customDismissAction)])
        center.requestAuthorization(options: [.alert]) { granted, error in
            if !granted { NSLog("Timers: notifications not allowed: %@", error?.localizedDescription ?? "turned off") }
        }
    }

    func ring(_ item: Item) {
        let content = UNMutableNotificationContent()
        content.title = item.name
        content.body = item.kind == .timer ? "\(Format.length(item.total)) timer is done" : "It’s \(Format.time(item.end))"
        content.categoryIdentifier = "ring"
        center.add(UNNotificationRequest(identifier: item.id.uuidString, content: content, trigger: nil)) { error in
            if let error { NSLog("Timers: notification failed: %@", error.localizedDescription) }
        }
    }

    func clear(_ id: UUID) {
        center.removeDeliveredNotifications(withIdentifiers: [id.uuidString])
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler done: @escaping (UNNotificationPresentationOptions) -> Void) {
        done([.banner, .list])
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler done: @escaping () -> Void) {
        let id = UUID(uuidString: response.notification.request.identifier)
        let action: Action = switch response.actionIdentifier {
        case Action.snooze.rawValue: .snooze
        case Action.stop.rawValue, UNNotificationDismissActionIdentifier: .stop
        default: .open
        }
        DispatchQueue.main.async {
            MainActor.assumeIsolated { self.onAction?(action, id) }
            done()
        }
    }
}
