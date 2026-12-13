import Foundation

/// 主 App 与 iOS 小组件共享的数据层（不依赖 SwiftUI / WidgetKit，两端及单测共用）。
enum WidgetAppGroup {
    static var identifier: String? {
        if let raw = Bundle.main.object(forInfoDictionaryKey: "MiniBujoAppGroupID") as? String {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty, !trimmed.contains("$(") { return trimmed }
        }
        guard var bid = Bundle.main.bundleIdentifier, !bid.isEmpty else { return nil }
        if bid.hasSuffix(".widget") { bid = String(bid.dropLast(".widget".count)) }
        return "group.\(bid)"
    }

    static var containerURL: URL? {
        guard let id = identifier else { return nil }
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: id)
    }
}

enum WidgetDateUtil {
    static let cal: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = .current
        return c
    }()

    static func pad(_ n: Int) -> String { n < 10 ? "0\(n)" : "\(n)" }

    static func dayKey(_ date: Date = Date()) -> String {
        let c = cal.dateComponents([.year, .month, .day], from: date)
        return "\(c.year!)-\(pad(c.month!))-\(pad(c.day!))"
    }

    static func parseDay(_ s: String) -> Date {
        let p = s.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3 else { return Date() }
        return cal.date(from: DateComponents(year: p[0], month: p[1], day: p[2], hour: 0)) ?? Date()
    }

    static func addDays(_ s: String, _ n: Int) -> String {
        dayKey(cal.date(byAdding: .day, value: n, to: parseDay(s)) ?? parseDay(s))
    }

    /// 周一 = 0 … 周日 = 6
    static func wdIdx(_ s: String) -> Int { (cal.component(.weekday, from: parseDay(s)) + 5) % 7 }

    static func mondayOf(_ s: String) -> String { addDays(s, -wdIdx(s)) }

    static func nextMidnight(after date: Date = Date()) -> Date {
        let start = cal.startOfDay(for: date)
        return cal.date(byAdding: .day, value: 1, to: start) ?? date.addingTimeInterval(3600)
    }

    static func minutesOfDay(_ date: Date = Date()) -> Int {
        let c = cal.dateComponents([.hour, .minute], from: date)
        return (c.hour ?? 0) * 60 + (c.minute ?? 0)
    }

    static let wdShort = ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"]
    static let wdCN = ["一", "二", "三", "四", "五", "六", "日"]
    static let monthsShort = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
}

// MARK: - Snapshot Models

struct WidgetAppearance: Codable, Equatable {
    var paperForm: String = "dots"
    var font: String = "handwriting"
    var palette: String = "classic"
}

struct WidgetTask: Codable, Identifiable, Equatable {
    var id: String
    var t: String       // "task" / "event" / "note"
    var s: String       // "open" / "started" / "done" / "cancelled" / "migrated"
    var x: String
    var pri: Bool

    var isClosed: Bool { s == "done" || s == "cancelled" || s == "migrated" }
    var isOpenTask: Bool { t == "task" && (s == "open" || s == "started") }

    mutating func cycle() {
        if t == "note" { return }
        if t == "event" {
            s = s == "done" ? "open" : "done"
            return
        }
        s = ["open": "started", "started": "done"][s] ?? "open"
    }
}

struct WidgetDay: Codable, Equatable {
    var dot: String? = nil
    var mood: String? = nil
    var main: [WidgetTask] = []
    var light: [WidgetTask] = []
    var note: String = ""
    var mlog: String = ""
    var times: [String: String] = [:]
}

struct WidgetHabit: Codable, Identifiable, Equatable {
    var id: String
    var name: String
    var marks: [String] // 长度 7，周一到周日："" / "X" / "/"

    mutating func cycleMark(at idx: Int) {
        guard (0..<7).contains(idx) else { return }
        while marks.count < 7 { marks.append("") }
        marks[idx] = ["": "X", "X": "/", "/": ""][marks[idx]] ?? ""
    }
}

struct WidgetTimedEvent: Equatable {
    let minutes: Int
    let timeText: String
    let title: String
}

struct WidgetSnapshot: Codable, Equatable {
    var generatedAt: Double = 0
    var docUpdatedAt: Double = 0
    var sym: String = "box"
    var appearance = WidgetAppearance()
    var days: [String: WidgetDay] = [:]
    var weeks: [String: [WidgetHabit]] = [:]
    var moodLabels: [String: String] = [:]

    func day(for key: String) -> WidgetDay {
        days[key] ?? WidgetDay()
    }

    func habits(for dayKey: String) -> [WidgetHabit] {
        let mon = WidgetDateUtil.mondayOf(dayKey)
        if let exact = weeks[mon] { return exact }
        let prev = weeks.keys.filter { $0 < mon }.max()
        if let prev, let prevHabits = weeks[prev] {
            return prevHabits.map { WidgetHabit(id: $0.id, name: $0.name, marks: Array(repeating: "", count: 7)) }
        }
        return []
    }

    private static let timeRE = try! NSRegularExpression(pattern: "(?<![\\d:：.])([01]?\\d|2[0-3])[:：]([0-5]\\d)(?![\\d:：])")

    /// 查找当天接下来最近的一条带时间安排（时间轴整点 + 月记/任务里的 HH:MM）
    func nextTimedEvent(for dayKey: String, nowMinutes: Int) -> WidgetTimedEvent? {
        let d = day(for: dayKey)
        var events: [WidgetTimedEvent] = []

        for (hk, text) in d.times {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, let h = Int(hk), (0..<24).contains(h) else { continue }
            events.append(WidgetTimedEvent(minutes: h * 60, timeText: "\(WidgetDateUtil.pad(h)):00", title: trimmed))
        }

        var lines: [String] = d.mlog.split(whereSeparator: \.isNewline).map(String.init)
        for it in d.main + d.light where it.t != "note" && !it.isClosed {
            lines.append(it.x)
        }
        for line in lines {
            let ns = line as NSString
            let matches = Self.timeRE.matches(in: line, range: NSRange(location: 0, length: ns.length))
            for m in matches {
                guard let h = Int(ns.substring(with: m.range(at: 1))),
                      let min = Int(ns.substring(with: m.range(at: 2))) else { continue }
                let total = h * 60 + min
                let hm = "\(WidgetDateUtil.pad(h)):\(WidgetDateUtil.pad(min))"
                events.append(WidgetTimedEvent(minutes: total, timeText: hm, title: line.trimmingCharacters(in: .whitespaces)))
            }
        }

        return events
            .filter { $0.minutes >= nowMinutes - 15 }
            .sorted { $0.minutes < $1.minutes }
            .first
    }

    mutating func apply(_ op: WidgetOp) {
        switch op.kind {
        case let .toggleTask(dayKey, bucket, itemID):
            var d = days[dayKey] ?? WidgetDay()
            if bucket == "light" {
                if let i = d.light.firstIndex(where: { $0.id == itemID }) { d.light[i].cycle() }
            } else {
                if let i = d.main.firstIndex(where: { $0.id == itemID }) { d.main[i].cycle() }
            }
            days[dayKey] = d
        case let .cycleHabit(mon, habitID, dayIdx):
            guard var list = weeks[mon] ?? weeks.values.first else { return }
            if weeks[mon] == nil {
                list = list.map { WidgetHabit(id: $0.id, name: $0.name, marks: Array(repeating: "", count: 7)) }
            }
            if let i = list.firstIndex(where: { $0.id == habitID }) {
                list[i].cycleMark(at: dayIdx)
            }
            weeks[mon] = list
        case let .setMood(dayKey, mood):
            var d = days[dayKey] ?? WidgetDay()
            d.mood = (d.mood == mood) ? nil : mood
            days[dayKey] = d
        }
        generatedAt = (Date().timeIntervalSince1970 * 1000).rounded()
    }
}

// MARK: - Pending Widget Operations (Widget -> Main App replay log)

struct WidgetOp: Codable, Equatable {
    enum Kind: Codable, Equatable {
        case toggleTask(day: String, bucket: String, itemID: String)
        case cycleHabit(mon: String, habitID: String, dayIdx: Int)
        case setMood(day: String, mood: String?)
    }

    var id: String = UUID().uuidString
    var timestamp: Double = (Date().timeIntervalSince1970 * 1000).rounded()
    var kind: Kind
}

// MARK: - Shared File IO

enum WidgetStoreIO {
    static let snapshotFileName = "widget-snapshot.json"
    static let opsFileName = "widget-pending-ops.json"

    static func snapshotURL(base: URL? = WidgetAppGroup.containerURL) -> URL? {
        base?.appendingPathComponent(snapshotFileName)
    }

    static func opsURL(base: URL? = WidgetAppGroup.containerURL) -> URL? {
        base?.appendingPathComponent(opsFileName)
    }

    static func loadSnapshot(base: URL? = WidgetAppGroup.containerURL) -> WidgetSnapshot? {
        guard let url = snapshotURL(base: base),
              let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(WidgetSnapshot.self, from: data)
    }

    @discardableResult
    static func saveSnapshot(_ snapshot: WidgetSnapshot, base: URL? = WidgetAppGroup.containerURL) -> Bool {
        guard let url = snapshotURL(base: base) else { return false }
        let enc = JSONEncoder()
        guard let data = try? enc.encode(snapshot) else { return false }
        return (try? data.write(to: url, options: .atomic)) != nil
    }

    static func loadPendingOps(base: URL? = WidgetAppGroup.containerURL) -> [WidgetOp] {
        guard let url = opsURL(base: base),
              let data = try? Data(contentsOf: url),
              let ops = try? JSONDecoder().decode([WidgetOp].self, from: data) else { return [] }
        return ops
    }

    @discardableResult
    static func appendOp(_ op: WidgetOp, base: URL? = WidgetAppGroup.containerURL) -> Bool {
        guard let url = opsURL(base: base) else { return false }
        var ops = loadPendingOps(base: base)
        ops.append(op)
        guard let data = try? JSONEncoder().encode(ops) else { return false }
        return (try? data.write(to: url, options: .atomic)) != nil
    }

    static func clearPendingOps(base: URL? = WidgetAppGroup.containerURL) {
        guard let url = opsURL(base: base) else { return }
        try? FileManager.default.removeItem(at: url)
    }

    /// 小组件交互专用：同时更新本地快照（界面立刻刷新）并追加待同步操作（主 App 启动时回放并同步 iCloud）
    @discardableResult
    static func performWidgetOp(_ kind: WidgetOp.Kind, base: URL? = WidgetAppGroup.containerURL) -> WidgetSnapshot? {
        let op = WidgetOp(kind: kind)
        _ = appendOp(op, base: base)
        var snap = loadSnapshot(base: base) ?? WidgetSnapshot()
        snap.apply(op)
        _ = saveSnapshot(snap, base: base)
        return snap
    }
}

// MARK: - Deep Link

struct WidgetDeepLink: Equatable {
    let tab: String
    let date: String?

    var url: URL {
        if let date, !date.isEmpty {
            return URL(string: "minibujo://\(tab)/\(date)")!
        }
        return URL(string: "minibujo://\(tab)")!
    }

    static func parse(_ url: URL) -> WidgetDeepLink? {
        guard url.scheme?.lowercased() == "minibujo",
              let host = url.host?.lowercased(), !host.isEmpty else { return nil }
        let pathParts = url.pathComponents.filter { $0 != "/" }
        let date = pathParts.first.flatMap { s -> String? in
            s.range(of: "^\\d{4}-\\d{2}-\\d{2}$", options: .regularExpression) != nil ? s : nil
        }
        return WidgetDeepLink(tab: host, date: date)
    }
}
