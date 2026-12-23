import Foundation

var calendar = Calendar(identifier: .gregorian)
calendar.timeZone = TimeZone(identifier: "America/Los_Angeles")!
let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 22, hour: 16, minute: 3, second: 10))! // Tuesday
var failures = 0, count = 0

func check(_ input: String, _ expected: String) {
    count += 1
    let actual: String
    switch Parser.parse(input, now: now, calendar: calendar) {
    case .failure: actual = "error"
    case .success(let e):
        let c = calendar.dateComponents([.day, .hour, .minute, .second], from: e.end)
        actual = e.kind == .timer ? "\(Int(e.total))s|\(e.label)"
            : String(format: "%d %02d:%02d:%02d|", c.day!, c.hour!, c.minute!, c.second!) + e.label
    }
    if actual != expected { failures += 1; print("FAIL \(input): got \(actual), wanted \(expected)") }
}

for (input, expected) in [
    ("5m", "300s|"), ("90s", "90s|"), ("1m30s", "90s|"), ("1h30", "5400s|"), ("1h 30m", "5400s|"), ("1h", "3600s|"),
    ("1.5 hours", "5400s|"), ("in 20 minutes", "1200s|"), ("set a timer for 10 min", "600s|"),
    ("5m \"tea\"", "300s|tea"), ("5m “tea”", "300s|tea"), ("5m tea", "300s|tea"), ("tea 5m", "300s|tea"),
    ("5m\"tea\"", "300s|tea"), ("1h30 laundry", "5400s|laundry"), ("1h 3 loads", "3600s|3 loads"),
    ("in 20 minutes check oven", "1200s|check oven"), ("5m tea for two", "300s|tea for two"),
    ("set a timer for 10 min called pasta", "600s|pasta"), ("5m \"Mom's pie\"", "300s|Mom's pie"),
    ("11:20", "22 23:20:00|"), ("11:20 \"call mom\"", "22 23:20:00|call mom"), ("11:20am call mom", "23 11:20:00|call mom"),
    ("4:02", "23 04:02:00|"), ("16:30 standup", "22 16:30:00|standup"), ("0:15", "23 00:15:00|"),
    ("4:03:30 x", "22 16:03:30|x"), ("7pm dinner", "22 19:00:00|dinner"), ("dinner at 7", "22 19:00:00|dinner"),
    ("11:20 apples", "22 23:20:00|apples"), ("11:20 a nap", "22 23:20:00|a nap"), ("7a run", "23 07:00:00|run"),
    ("set an alarm for 6:45 am called gym", "23 06:45:00|gym"), ("tomorrow 8am gym", "23 08:00:00|gym"),
    ("8:00 gym tomorrow", "23 08:00:00|gym"), ("wake me up tomorrow at 7:30am", "23 07:30:00|"),
    ("noon lunch", "23 12:00:00|lunch"), ("remind me to call mom at 5pm", "22 17:00:00|call mom"),
    ("friday 9am dentist", "25 09:00:00|dentist"), ("tuesday 9am", "29 09:00:00|"), ("tonight 9:30", "22 21:30:00|"),
    ("", "error"), ("tea", "error"), ("25:00", "error"), ("11:75", "error"), ("13pm", "error"), ("0m", "error"),
    ("tomorrow", "error"), ("today 9am", "error"),
] { check(input, expected) }

for (seconds, expected) in [(300.0, "5:00"), (299.4, "5:00"), (0.2, "0:01"), (0, "0:00"), (3600, "1:00:00")] {
    count += 1
    let actual = Format.countdown(seconds)
    if actual != expected { failures += 1; print("FAIL countdown \(seconds): \(actual)") }
}
print("\(count - failures) of \(count) passed")
exit(failures == 0 ? 0 : 1)
