import SwiftUI
import WidgetKit

struct BujoTimelineEntry: TimelineEntry {
    let date: Date
    let dayKey: String
    let snapshot: WidgetSnapshot
    let hasSharedData: Bool

    static func current(for date: Date = Date()) -> BujoTimelineEntry {
        let loaded = WidgetStoreIO.loadSnapshot()
        return BujoTimelineEntry(
            date: date,
            dayKey: WidgetDateUtil.dayKey(date),
            snapshot: loaded ?? WidgetSnapshot(),
            hasSharedData: loaded != nil
        )
    }

    static var placeholder: BujoTimelineEntry {
        let today = WidgetDateUtil.dayKey()
        let mon = WidgetDateUtil.mondayOf(today)
        var snap = WidgetSnapshot()
        snap.days[today] = WidgetDay(
            dot: "red",
            mood: "green",
            main: [
                WidgetTask(id: "p1", t: "task", s: "started", x: "完成周报整理", pri: true),
                WidgetTask(id: "p2", t: "task", s: "open", x: "15:30 看牙医", pri: false),
                WidgetTask(id: "p3", t: "task", s: "done", x: "晨跑 5 公里", pri: false),
            ],
            light: [
                WidgetTask(id: "p4", t: "task", s: "open", x: "给绿植浇水", pri: false),
            ],
            note: "今天状态不错"
        )
        snap.weeks[mon] = [
            WidgetHabit(id: "h1", name: "exercise 运动", marks: ["X", "X", "/", "", "", "", ""]),
            WidgetHabit(id: "h2", name: "reading 阅读", marks: ["X", "", "X", "", "", "", ""]),
            WidgetHabit(id: "h3", name: "journal 日记", marks: ["/", "X", "", "", "", "", ""]),
            WidgetHabit(id: "h4", name: "study 学习", marks: ["X", "X", "X", "", "", "", ""]),
        ]
        return BujoTimelineEntry(date: Date(), dayKey: today, snapshot: snap, hasSharedData: true)
    }
}

struct BujoTimelineProvider: TimelineProvider {
    func placeholder(in context: Context) -> BujoTimelineEntry {
        .placeholder
    }

    func getSnapshot(in context: Context, completion: @escaping (BujoTimelineEntry) -> Void) {
        if context.isPreview && WidgetStoreIO.loadSnapshot() == nil {
            completion(.placeholder)
        } else {
            completion(.current())
        }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<BujoTimelineEntry>) -> Void) {
        let now = Date()
        let current = BujoTimelineEntry.current(for: now)
        let midnight = WidgetDateUtil.nextMidnight(after: now)
        let tomorrowEntry = BujoTimelineEntry(
            date: midnight,
            dayKey: WidgetDateUtil.dayKey(midnight),
            snapshot: current.snapshot,
            hasSharedData: current.hasSharedData
        )
        completion(Timeline(entries: [current, tomorrowEntry], policy: .after(midnight)))
    }
}

// MARK: - TodayWidget

struct TodayWidget: Widget {
    static let kind = "MiniBujoTodayWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: BujoTimelineProvider()) { entry in
            TodayWidgetView(entry: entry)
        }
        .configurationDisplayName("今日手帐")
        .description("查看今天的待办与安排，支持在桌面直接打勾。")
        .contentMarginsDisabled()
        .supportedFamilies([
            .systemSmall,
            .systemMedium,
            .systemLarge,
            .accessoryCircular,
            .accessoryRectangular,
        ])
    }
}

private struct TodayWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: BujoTimelineEntry

    private var theme: WidgetTheme { WidgetTheme(appearance: entry.snapshot.appearance) }
    private var day: WidgetDay { entry.snapshot.day(for: entry.dayKey) }
    private var openMainCount: Int { day.main.filter(\.isOpenTask).count }
    private var totalTasks: Int { (day.main + day.light).filter { $0.t == "task" && $0.s != "cancelled" && $0.s != "migrated" }.count }
    private var doneTasks: Int { (day.main + day.light).filter { $0.t == "task" && $0.s == "done" }.count }

    /// 未完成优先、重要优先，兼顾最近完成项
    private func sortedItems(_ items: [WidgetTask], limit: Int) -> [WidgetTask] {
        let open = items.filter { !$0.isClosed }.sorted { $0.pri && !$1.pri }
        let closed = items.filter(\.isClosed)
        return Array((open + closed).prefix(limit))
    }

    var body: some View {
        Group {
            switch family {
            case .systemSmall:
                smallView
            case .systemMedium:
                mediumView
            case .systemLarge:
                largeView
            case .accessoryCircular:
                accessoryCircularView
            case .accessoryRectangular:
                accessoryRectangularView
            default:
                smallView
            }
        }
        .widgetURL(WidgetDeepLink(tab: "day", date: entry.dayKey).url)
    }

    // MARK: Small

    private var smallView: some View {
        VStack(alignment: .leading, spacing: 6) {
            dateHeader(compact: true)
            Rectangle().fill(theme.line).frame(height: 1)
            let rows = sortedItems(day.main, limit: 4)
            if rows.isEmpty {
                Spacer(minLength: 0)
                Text(entry.hasSharedData ? "今天还没有任务" : "打开 Mini Bujo 同步")
                    .font(theme.ui(12))
                    .foregroundStyle(theme.ink3)
                Spacer(minLength: 0)
            } else {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(rows) { item in
                        taskRow(item, bucket: "main", fontSize: 12.5)
                    }
                }
                Spacer(minLength: 0)
            }
        }
        .padding(14)
        .containerBackground(for: .widget) { WidgetPaperBackground(theme: theme) }
    }

    // MARK: Medium

    private var mediumView: some View {
        HStack(alignment: .top, spacing: 12) {
            // 左侧日期摘要栏
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 5) {
                    Text(monthDayTitle)
                        .font(theme.hand(24))
                        .foregroundStyle(theme.ink)
                        .lineLimit(1)
                        .minimumScaleFactor(0.75)
                    if let c = WidgetTheme.dotColor(day.dot) {
                        Circle().fill(c).frame(width: 9, height: 9)
                    }
                }
                HStack(spacing: 5) {
                    Text(weekdayText)
                        .font(theme.ui(12, .medium))
                        .foregroundStyle(theme.ink2)
                    if let mc = WidgetTheme.moodColor(day.mood) {
                        Circle().fill(mc).frame(width: 8, height: 8)
                    }
                }
                Spacer(minLength: 4)
                if let next = entry.snapshot.nextTimedEvent(for: entry.dayKey, nowMinutes: WidgetDateUtil.minutesOfDay(entry.date)) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(next.timeText)
                            .font(theme.ui(10.5, .semibold).monospacedDigit())
                            .foregroundStyle(WidgetTheme.blue)
                        Text(next.title)
                            .font(theme.ui(11))
                            .foregroundStyle(theme.ink2)
                            .lineLimit(2)
                    }
                } else {
                    Text(totalTasks > 0 ? "\(doneTasks)/\(totalTasks) 已完成" : "今日留白")
                        .font(theme.ui(11))
                        .foregroundStyle(theme.ink3)
                }
            }
            .frame(width: 92, alignment: .topLeading)

            Rectangle().fill(theme.line).frame(width: 1)

            // 右侧任务列表
            VStack(alignment: .leading, spacing: 5) {
                let rows = sortedItems(day.main, limit: 5)
                if rows.isEmpty {
                    Spacer(minLength: 0)
                    Text(entry.hasSharedData ? "点这里写下今天的重要事项…" : "打开 Mini Bujo 同步数据")
                        .font(theme.ui(12.5))
                        .foregroundStyle(theme.ink3)
                    Spacer(minLength: 0)
                } else {
                    ForEach(rows) { item in
                        taskRow(item, bucket: "main", fontSize: 13)
                    }
                    Spacer(minLength: 0)
                }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .containerBackground(for: .widget) { WidgetPaperBackground(theme: theme) }
    }

    // MARK: Large

    private var largeView: some View {
        VStack(alignment: .leading, spacing: 6) {
            dateHeader(compact: false)
            Rectangle().fill(theme.line).frame(height: 1)

            Text("重要 · main")
                .font(theme.ui(11, .semibold))
                .foregroundStyle(theme.ink2)
                .padding(.top, 2)

            let mainRows = sortedItems(day.main, limit: 6)
            if mainRows.isEmpty {
                Text(entry.hasSharedData ? "暂无重要任务" : "打开 Mini Bujo 同步数据")
                    .font(theme.ui(12.5))
                    .foregroundStyle(theme.ink3)
                    .padding(.vertical, 4)
            } else {
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(mainRows) { item in
                        taskRow(item, bucket: "main", fontSize: 13.5)
                    }
                }
            }

            let lightRows = sortedItems(day.light, limit: 4)
            if !lightRows.isEmpty {
                Rectangle().fill(theme.line.opacity(0.8)).frame(height: 1).padding(.vertical, 3)
                Text("轻松 · light")
                    .font(theme.ui(11, .semibold))
                    .foregroundStyle(theme.ink2)
                VStack(alignment: .leading, spacing: 5) {
                    ForEach(lightRows) { item in
                        taskRow(item, bucket: "light", fontSize: 13)
                    }
                }
            }

            Spacer(minLength: 0)

            let trimmedNote = day.note.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedNote.isEmpty {
                Rectangle().fill(theme.line.opacity(0.7)).frame(height: 1)
                Text(trimmedNote)
                    .font(theme.ui(11.5))
                    .foregroundStyle(theme.ink2)
                    .lineLimit(2)
            }
        }
        .padding(16)
        .containerBackground(for: .widget) { WidgetPaperBackground(theme: theme) }
    }

    // MARK: Lock Screen

    private var accessoryCircularView: some View {
        let progress = totalTasks > 0 ? Double(doneTasks) / Double(totalTasks) : 0
        return Gauge(value: progress) {
            Text("任务")
        } currentValueLabel: {
            Text("\(openMainCount)")
                .font(.system(size: 16, weight: .bold, design: .rounded))
        }
        .gaugeStyle(.accessoryCircular)
        .containerBackground(for: .widget) { Color.clear }
    }

    private var accessoryRectangularView: some View {
        VStack(alignment: .leading, spacing: 2) {
            if let next = entry.snapshot.nextTimedEvent(for: entry.dayKey, nowMinutes: WidgetDateUtil.minutesOfDay(entry.date)) {
                Text("\(next.timeText) · 今日安排")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                Text(next.title)
                    .font(.caption.weight(.medium))
                    .lineLimit(2)
            } else {
                Text("今日待办 · \(monthDayTitle)")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                let top = sortedItems(day.main.filter { !$0.isClosed }, limit: 2)
                if top.isEmpty {
                    Text("今天没有待办任务")
                        .font(.caption)
                } else {
                    ForEach(top) { item in
                        Text("\(item.pri ? "★ " : "• ")\(item.x)")
                            .font(.caption)
                            .lineLimit(1)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .containerBackground(for: .widget) { Color.clear }
    }

    // MARK: Helpers

    private var monthDayTitle: String {
        let p = entry.dayKey.split(separator: "-")
        guard p.count == 3, let m = Int(p[1]), let d = Int(p[2]) else { return entry.dayKey }
        return "\(m)/\(d)"
    }

    private var weekdayText: String {
        let idx = WidgetDateUtil.wdIdx(entry.dayKey)
        return "\(WidgetDateUtil.wdShort[idx]) · 周\(WidgetDateUtil.wdCN[idx])"
    }

    private func dateHeader(compact: Bool) -> some View {
        HStack(alignment: .center, spacing: compact ? 4 : 6) {
            Text(monthDayTitle)
                .font(theme.hand(compact ? 20 : 25))
                .foregroundStyle(theme.ink)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
                .allowsTightening(true)
                .layoutPriority(1)
            Text("周\(WidgetDateUtil.wdCN[WidgetDateUtil.wdIdx(entry.dayKey)])")
                .font(theme.ui(compact ? 11.5 : 13, .medium))
                .foregroundStyle(theme.ink2)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
            if let c = WidgetTheme.dotColor(day.dot) {
                Circle().fill(c).frame(width: 8, height: 8)
            }
            Spacer(minLength: 2)
            if let mc = WidgetTheme.moodColor(day.mood) {
                Circle().fill(mc).frame(width: 9, height: 9)
            } else if totalTasks > 0 {
                Text("\(doneTasks)/\(totalTasks)")
                    .font(theme.ui(11, .medium).monospacedDigit())
                    .foregroundStyle(theme.ink3)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
            }
        }
    }

    private func taskRow(_ item: WidgetTask, bucket: String, fontSize: CGFloat) -> some View {
        Button(intent: ToggleTaskIntent(day: entry.dayKey, bucket: bucket, itemID: item.id)) {
            HStack(alignment: .center, spacing: 5) {
                WidgetSymView(task: item, sym: entry.snapshot.sym, theme: theme, size: fontSize - 1.5)
                if item.pri {
                    Text("★")
                        .font(theme.ui(fontSize - 2))
                        .foregroundStyle(WidgetTheme.red)
                }
                Text(item.x)
                    .font(theme.ui(fontSize, item.pri ? .semibold : .regular))
                    .foregroundStyle(item.isClosed ? theme.ink3 : theme.ink)
                    .strikethrough(item.s == "cancelled", color: theme.ink3)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
