import Foundation

enum Kind: String, Codable { case timer, alarm }

struct Entry: Equatable {
    var kind: Kind
    var end: Date
    /// Length of a timer in seconds; 0 for an alarm.
    var total: TimeInterval
    var label: String
}

struct ParseError: Error, Equatable { let message: String }

/// Turns `5m "tea"`, `1h30 laundry`, `11:20 "call mom"` or `tomorrow 8am gym` into an exact end time.
enum Parser {
    private static let num = #"(\d+(?:\.\d+)?)"#
    private static let hours = "(?:hours|hour|hrs|hr|h)"
    private static let mins = "(?:minutes|minute|mins|min|m)"
    private static let secs = "(?:seconds|second|secs|sec|s)"

    private static let duration = regex(
        #"(?:^|\s)(?:in\s+)?(?:"# + [
            #"\#(num)\s*\#(hours)(?:\s*(\d+)\s*\#(mins))?(?:\s*(\d+)\s*\#(secs))?"#,
            #"(\d+)\s*\#(hours)\s*(\d{1,2})"#,
            #"\#(num)\s*\#(mins)(?:\s*(\d+)\s*\#(secs))?"#,
            #"(\d+)\s*\#(secs)"#,
        ].joined(separator: "|") + #")(?=\s|$)"#)

    // hour, minute, second, "a.m.", "a" | hour, "a.m.", "a" | hour after "at" | noon or midnight
    private static let clock = regex(
        #"(?:^|\s)(?:(?:at|@)\s*)?(\d{1,2}):(\d{2})(?::(\d{2}))?(?:\s*([ap])\.?m\.?|([ap]))?(?=\s|$)"#
            + #"|(?:^|\s)(?:(?:at|@)\s*)?(\d{1,2})(?:\s*([ap])\.?m\.?|([ap]))(?=\s|$)"#
            + #"|(?:^|\s)(?:at|@)\s*(\d{1,2})(?=\s|$)"#
            + #"|(?:^|\s)(?:at\s+)?(noon|midnight)(?=\s|$)"#)

    private static let day = regex(
        #"(?:^|\s)(?:on\s+)?(today|tonight|tomorrow|tmrw|(?:sun|mon|tues?|wed(?:nes)?|thu(?:rs)?|fri|sat(?:ur)?)(?:day)?)(?=\s|$)"#)

    static func parse(_ input: String, now: Date = Date(), calendar: Calendar = .current) -> Result<Entry, ParseError> {
        // Quotes only mark the label; the words are found without them.
        let text = input
            .replacingOccurrences(of: #"["“”„«»]"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return .failure(ParseError(message: "Type a time, like 5m or 11:20")) }

        if let m = match(duration, text) {
            let n = m.groups.map { Double($0 ?? "0") ?? 0 }
            let seconds = ((n[0] + n[3]) * 3600 + (n[1] + n[4] + n[5]) * 60 + n[2] + n[6] + n[7]).rounded()
            guard seconds > 0 else { return .failure(ParseError(message: "That time is now")) }
            guard seconds <= 30 * 86400 else { return .failure(ParseError(message: "That's more than 30 days")) }
            return .success(Entry(kind: .timer, end: now.addingTimeInterval(seconds), total: seconds,
                                  label: label(text, without: m.range)))
        }

        guard let m = match(clock, text) else {
            return .failure(ParseError(message: "Start with a time, like 5m or 11:20"))
        }
        let g = m.groups
        var hour: Int, minute = 0, second = 0
        var meridiem = (g[3] ?? g[4] ?? g[6] ?? g[7])?.lowercased()
        if let word = g[9]?.lowercased() {
            hour = 12
            meridiem = word == "noon" ? "p" : "a"
        } else {
            hour = Int(g[0] ?? g[5] ?? g[8] ?? "") ?? 99
            minute = Int(g[1] ?? "0") ?? 99
            second = Int(g[2] ?? "0") ?? 99
        }
        guard hour <= 23, minute <= 59, second <= 59, meridiem == nil || (1...12).contains(hour) else {
            return .failure(ParseError(message: "That isn't a valid time"))
        }

        var rest = (text as NSString).replacingCharacters(in: m.range, with: " ")
        let dayMatch = match(day, rest)
        let dayWord = dayMatch?.groups[0]?.lowercased()
        if let dayMatch { rest = (rest as NSString).replacingCharacters(in: dayMatch.range, with: " ") }

        let candidates: [Int]
        if let meridiem {
            candidates = [hour % 12 + (meridiem == "p" ? 12 : 0)]
        } else if (1...12).contains(hour) {
            // With no am or pm, "11:20" is whichever 11:20 comes first. A named day later than today means the
            // written hour, and tonight means the evening.
            if dayWord == "tonight" { candidates = [hour == 12 ? 0 : hour + 12] }
            else if dayWord == nil || dayWord == "today" { candidates = [hour % 12, hour % 12 + 12] }
            else { candidates = [hour] }
        } else {
            candidates = [hour]
        }

        let today = calendar.startOfDay(for: now)
        var offsets = [0, 1]
        switch dayWord {
        case nil: break
        case "today": offsets = [0]
        case "tonight": offsets = candidates == [0] ? [1] : [0]
        case "tomorrow", "tmrw": offsets = [1]
        case let name?:
            let index = ["su", "mo", "tu", "we", "th", "fr", "sa"].firstIndex(of: String(name.prefix(2))) ?? 0
            let ahead = (index + 1 - calendar.component(.weekday, from: now) + 7) % 7
            offsets = [ahead, ahead + 7]
        }
        let ends = offsets.flatMap { offset in
            candidates.compactMap { h -> Date? in
                guard let date = calendar.date(byAdding: .day, value: offset, to: today) else { return nil }
                return calendar.date(bySettingHour: h, minute: minute, second: second, of: date)
            }
        }
        guard let end = ends.filter({ $0 > now }).min() else {
            return .failure(ParseError(message: "That time has passed"))
        }
        return .success(Entry(kind: .alarm, end: end, total: 0, label: clean(rest)))
    }

    private static func label(_ text: String, without range: NSRange) -> String {
        clean((text as NSString).replacingCharacters(in: range, with: " "))
    }

    private static func clean(_ text: String) -> String {
        var s = text.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespaces)
        for pattern in [
            #"^(?:(?:set|create|add|start)\s+)?(?:an?\s+)?(?:alarm|timer)\b\s*"#,
            #"^(?:remind me|wake me(?: up)?)\b\s*"#,
            #"^(?:(?:to|for|called|named|labell?ed)\s+)+"#,
            #"\s+(?:at|in|for)$"#,
            #"^(?:at|in|for)$"#,
        ] {
            s = s.replacingOccurrences(of: pattern, with: "", options: [.regularExpression, .caseInsensitive])
        }
        return s.trimmingCharacters(in: .whitespaces)
    }

    private static func regex(_ pattern: String) -> NSRegularExpression {
        try! NSRegularExpression(pattern: pattern, options: .caseInsensitive)
    }

    private static func match(_ regex: NSRegularExpression, _ text: String) -> (range: NSRange, groups: [String?])? {
        let ns = text as NSString
        guard let m = regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) else { return nil }
        let groups = (1..<m.numberOfRanges).map { i -> String? in
            m.range(at: i).location == NSNotFound ? nil : ns.substring(with: m.range(at: i))
        }
        return (m.range, groups)
    }
}

enum Format {
    /// "4:32" or "2:12:28", rounded up so a timer reads 0:01 until the moment it ends.
    static func countdown(_ seconds: TimeInterval) -> String {
        let s = max(0, Int((seconds - 0.001).rounded(.up)))
        return s >= 3600
            ? String(format: "%d:%02d:%02d", s / 3600, s % 3600 / 60, s % 60)
            : String(format: "%d:%02d", s / 60, s % 60)
    }

    static func length(_ seconds: TimeInterval) -> String {
        let s = Int(seconds.rounded())
        return [(s / 3600, "h"), (s % 3600 / 60, "m"), (s % 60, "s")]
            .filter { $0.0 > 0 }.map { "\($0.0)\($0.1)" }.joined(separator: " ")
    }

    static func time(_ date: Date, now: Date = Date()) -> String {
        let hasSeconds = Calendar.current.component(.second, from: date) != 0
        let time = date.formatted(date: .omitted, time: hasSeconds ? .standard : .shortened)
        if Calendar.current.isDate(date, inSameDayAs: now) || date.timeIntervalSince(now) < 12 * 3600 { return time }
        return date.formatted(.dateTime.weekday(.abbreviated)) + " " + time
    }
}
