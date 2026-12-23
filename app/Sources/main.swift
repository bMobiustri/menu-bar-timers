import AppKit

/// Passes a parsed timer from the command line to the running app, starting the app if needed.
enum Handoff {
    static func url(for entry: Entry) -> URL {
        var parts = URLComponents()
        parts.scheme = "local-timers"
        parts.host = "add"
        parts.queryItems = [
            URLQueryItem(name: "kind", value: entry.kind.rawValue),
            URLQueryItem(name: "end", value: String(entry.end.timeIntervalSince1970)),
            URLQueryItem(name: "total", value: String(entry.total)),
            URLQueryItem(name: "label", value: entry.label),
        ]
        return parts.url!
    }

    static func entry(from url: URL) -> Entry? {
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let value = { (name: String) in items.first { $0.name == name }?.value }
        guard let kind = value("kind").flatMap(Kind.init), let end = value("end").flatMap(Double.init), end.isFinite,
              let total = value("total").flatMap(Double.init), total.isFinite, total >= 0 else { return nil }
        return Entry(kind: kind, end: Date(timeIntervalSince1970: end), total: total, label: value("label") ?? "")
    }

    /// Returns a problem to show, or nil once the app has the address.
    static func send(_ url: URL) -> String? {
        let config = NSWorkspace.OpenConfiguration()
        config.activates = false
        var problem: String? = "Timers didn't respond"
        let finished = DispatchSemaphore(value: 0)
        NSWorkspace.shared.open([url], withApplicationAt: Bundle.main.bundleURL, configuration: config) { _, error in
            problem = error?.localizedDescription
            finished.signal()
        }
        _ = finished.wait(timeout: .now() + 10)
        return problem
    }
}

/// `Timers add <text>`, `Timers manage` and `Timers parse <text>` print one line of JSON.
func runCommand(_ arguments: [String]) -> Never {
    var reply: [String: String] = [:]
    switch arguments[0] {
    case "manage":
        reply["error"] = Handoff.send(URL(string: "local-timers://manage")!)
    default:
        switch Parser.parse(arguments.dropFirst().joined(separator: " ")) {
        case .failure(let problem):
            reply["error"] = problem.message
        case .success(let entry):
            let name = entry.label.isEmpty ? (entry.kind == .timer ? "\(Format.length(entry.total)) timer" : "Alarm") : entry.label
            reply["message"] = "\(name) rings at \(Format.time(entry.end))"
            if arguments[0] == "add" { reply["error"] = Handoff.send(Handoff.url(for: entry)) }
        }
    }
    let data = try! JSONSerialization.data(withJSONObject: reply, options: .sortedKeys)
    print(String(decoding: data, as: UTF8.self))
    exit(reply["error"] == nil ? 0 : 1)
}

let arguments = Array(CommandLine.arguments.dropFirst())
if let command = arguments.first, ["add", "manage", "parse"].contains(command) { runCommand(arguments) }

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    withExtendedLifetime(delegate) { app.run() }
}
