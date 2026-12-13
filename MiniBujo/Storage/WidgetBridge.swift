import Foundation
#if canImport(WidgetKit) && os(iOS)
import WidgetKit
#endif

/// 主 App 侧小组件桥接：
/// 1. 把 BujoStore 的最新手帐内容 + 显示偏好写入 App Group 共享快照，并通知 WidgetKit 刷新；
/// 2. App 启动 / 回到前台时，回放小组件在桌面产生的打卡/勾任务/记心情操作，写入手帐并同步 iCloud。
enum WidgetBridge {
    /// 生成覆盖今天及未来 2 天的轻量快照（跨零点后小组件可直接切到第二天）
    @MainActor
    static func makeSnapshot(from store: BujoStore, today: String = Dates.today()) -> WidgetSnapshot {
        let doc = store.doc
        var snap = WidgetSnapshot(
            generatedAt: (Date().timeIntervalSince1970 * 1000).rounded(),
            docUpdatedAt: doc.updatedAt,
            sym: doc.settings.sym,
            appearance: WidgetAppearance(
                paperForm: PaperForm.current.rawValue,
                font: DisplayFont.current.rawValue,
                palette: PaperPalette.current.rawValue
            ),
            days: [:],
            weeks: [:],
            moodLabels: doc.moodLabels
        )

        for offset in 0...2 {
            let key = Dates.addDays(today, offset)
            if let d = doc.days[key] {
                snap.days[key] = WidgetDay(
                    dot: d.dot,
                    mood: d.mood,
                    main: d.main.map { WidgetTask(id: $0.id, t: $0.t, s: $0.state, x: $0.x, pri: $0.pri) },
                    light: d.light.map { WidgetTask(id: $0.id, t: $0.t, s: $0.state, x: $0.x, pri: $0.pri) },
                    note: d.note,
                    mlog: d.mlog,
                    times: d.times
                )
            }
        }

        let thisMon = Dates.mondayOf(today)
        let nextMon = Dates.addDays(thisMon, 7)
        for mon in [thisMon, nextMon] {
            let w = store.peekWeek(mon)
            snap.weeks[mon] = w.habits.map { WidgetHabit(id: $0.id, name: $0.name, marks: $0.marks) }
        }

        return snap
    }

    /// 把快照写入共享容器并触发 iOS 小组件刷新（未开启 App Groups 时静默跳过）
    @MainActor
    static func sync(from store: BujoStore, base: URL? = WidgetAppGroup.containerURL) {
        let snap = makeSnapshot(from: store)
        guard WidgetStoreIO.saveSnapshot(snap, base: base) else { return }
        #if canImport(WidgetKit) && os(iOS)
        WidgetCenter.shared.reloadAllTimelines()
        #endif
    }

    /// 回放小组件在后台/桌面产生的操作队列，返回是否应用了改动
    @MainActor
    @discardableResult
    static func applyPendingOps(to store: BujoStore, base: URL? = WidgetAppGroup.containerURL) -> Bool {
        let ops = WidgetStoreIO.loadPendingOps(base: base)
        guard !ops.isEmpty else { return false }
        WidgetStoreIO.clearPendingOps(base: base)

        for op in ops {
            switch op.kind {
            case let .toggleTask(day, bucket, itemID):
                let ref: ListRef = .day(day, bucket == "light" ? "light" : "main")
                store.editItem(ref, itemID) { $0.cycle() }
            case let .cycleHabit(mon, habitID, dayIdx):
                guard (0..<7).contains(dayIdx) else { continue }
                store.editWeek(mon) { w in
                    if let idx = w.habits.firstIndex(where: { $0.id == habitID }) {
                        w.habits[idx].marks[dayIdx] = ["": "X", "X": "/", "/": ""][w.habits[idx].marks[dayIdx]] ?? ""
                    }
                }
            case let .setMood(day, mood):
                store.editDay(day) { d in
                    d.mood = (d.mood == mood) ? nil : mood
                }
            }
        }
        sync(from: store, base: base)
        return true
    }

    @MainActor
    static func handleDeepLink(_ url: URL, store: BujoStore) {
        guard let link = WidgetDeepLink.parse(url),
              let tab = Tab(rawValue: link.tab) else { return }
        store.go(tab, link.date)
    }
}
