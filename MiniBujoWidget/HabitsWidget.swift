import SwiftUI
import WidgetKit

struct HabitsWidget: Widget {
    static let kind = "MiniBujoHabitsWidget"

    var body: some WidgetConfiguration {
        StaticConfiguration(kind: Self.kind, provider: BujoTimelineProvider()) { entry in
            HabitsWidgetView(entry: entry)
        }
        .configurationDisplayName("今日打卡与心情")
        .description("在桌面直接勾选今日习惯并记录心情。")
        .contentMarginsDisabled()
        .supportedFamilies([.systemMedium, .accessoryCircular])
    }
}

private struct HabitsWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: BujoTimelineEntry

    private var theme: WidgetTheme { WidgetTheme(appearance: entry.snapshot.appearance) }
    private var mon: String { WidgetDateUtil.mondayOf(entry.dayKey) }
    private var wdIdx: Int { WidgetDateUtil.wdIdx(entry.dayKey) }
    private var habits: [WidgetHabit] { entry.snapshot.habits(for: entry.dayKey).filter { !$0.name.isEmpty } }
    private var day: WidgetDay { entry.snapshot.day(for: entry.dayKey) }

    private var checkedCount: Int {
        habits.filter { h in
            wdIdx < h.marks.count && !h.marks[wdIdx].isEmpty
        }.count
    }

    var body: some View {
        Group {
            switch family {
            case .accessoryCircular:
                accessoryCircularView
            default:
                mediumView
            }
        }
        .widgetURL(WidgetDeepLink(tab: "habits", date: entry.dayKey).url)
    }

    private var mediumView: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("habits")
                    .font(theme.hand(19))
                    .foregroundStyle(theme.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                    .layoutPriority(1)
                Text("周\(WidgetDateUtil.wdCN[wdIdx])")
                    .font(theme.ui(11.5, .medium))
                    .foregroundStyle(theme.ink2)
                    .lineLimit(1)
                    .fixedSize(horizontal: true, vertical: false)
                Spacer(minLength: 2)
                if !habits.isEmpty {
                    Text("\(checkedCount)/\(habits.count)")
                        .font(theme.ui(11.5, .semibold).monospacedDigit())
                        .foregroundStyle(theme.ink2)
                        .lineLimit(1)
                        .fixedSize(horizontal: true, vertical: false)
                }
            }

            if habits.isEmpty {
                Spacer(minLength: 0)
                Text(entry.hasSharedData ? "本周还没有习惯项" : "打开 Mini Bujo 同步打卡项")
                    .font(theme.ui(12.5))
                    .foregroundStyle(theme.ink3)
                Spacer(minLength: 0)
            } else {
                let shown = Array(habits.prefix(6))
                let cols = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]
                LazyVGrid(columns: cols, alignment: .leading, spacing: 5) {
                    ForEach(shown) { habit in
                        let mark = wdIdx < habit.marks.count ? habit.marks[wdIdx] : ""
                        Button(intent: CycleHabitIntent(mon: mon, habitID: habit.id, dayIdx: wdIdx)) {
                            HStack(spacing: 6) {
                                Text(mark)
                                    .font(theme.hand(14))
                                    .foregroundStyle(theme.ink)
                                    .frame(width: 18, height: 18)
                                    .background(RoundedRectangle(cornerRadius: 3).fill(mark.isEmpty ? .clear : WidgetTheme.yellow.opacity(0.24)))
                                    .overlay(RoundedRectangle(cornerRadius: 3).stroke(theme.ink, lineWidth: 1.4))
                                Text(habit.name)
                                    .font(theme.ui(12))
                                    .foregroundStyle(mark == "X" ? theme.ink2 : theme.ink)
                                    .lineLimit(1)
                                Spacer(minLength: 0)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                Spacer(minLength: 2)
            }

            Rectangle().fill(theme.line).frame(height: 1)

            HStack(spacing: 8) {
                Text("今日心情")
                    .font(theme.ui(11.5))
                    .foregroundStyle(theme.ink3)
                ForEach(WidgetTheme.allMoods, id: \.self) { m in
                    let on = day.mood == m
                    Button(intent: SetMoodIntent(day: entry.dayKey, mood: m)) {
                        Circle()
                            .fill(WidgetTheme.moodColor(m) ?? theme.ink3)
                            .frame(width: 15, height: 15)
                            .opacity(on ? 1 : 0.35)
                            .overlay {
                                if on {
                                    Circle().stroke(theme.ink, lineWidth: 1.5).padding(-2.5)
                                }
                            }
                            .padding(1.5)
                            .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                }
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
        .containerBackground(for: .widget) { WidgetPaperBackground(theme: theme) }
    }

    private var accessoryCircularView: some View {
        let total = max(habits.count, 1)
        let progress = habits.isEmpty ? 0 : Double(checkedCount) / Double(total)
        return Gauge(value: progress) {
            Text("打卡")
        } currentValueLabel: {
            Text("\(checkedCount)/\(habits.count)")
                .font(.system(size: 12, weight: .bold, design: .rounded))
                .minimumScaleFactor(0.7)
        }
        .gaugeStyle(.accessoryCircular)
        .containerBackground(for: .widget) { Color.clear }
    }
}
