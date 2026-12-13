import AppIntents
import WidgetKit

/// 桌面直接切换任务/事件状态（open → started → done → open）
struct ToggleTaskIntent: AppIntent {
    static var title: LocalizedStringResource = "切换任务状态"
    static var description = IntentDescription("在桌面小组件上直接更新手帐任务状态")

    @Parameter(title: "日期") var day: String
    @Parameter(title: "列表") var bucket: String
    @Parameter(title: "条目 ID") var itemID: String

    init() {}

    init(day: String, bucket: String, itemID: String) {
        self.day = day
        self.bucket = bucket
        self.itemID = itemID
    }

    func perform() async throws -> some IntentResult {
        _ = WidgetStoreIO.performWidgetOp(.toggleTask(day: day, bucket: bucket, itemID: itemID))
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

/// 桌面直接循环习惯打卡（空 → X → / → 空）
struct CycleHabitIntent: AppIntent {
    static var title: LocalizedStringResource = "习惯打卡"
    static var description = IntentDescription("在桌面小组件上直接为今日习惯打卡")

    @Parameter(title: "周一日期") var mon: String
    @Parameter(title: "习惯 ID") var habitID: String
    @Parameter(title: "星期索引") var dayIdx: Int

    init() {}

    init(mon: String, habitID: String, dayIdx: Int) {
        self.mon = mon
        self.habitID = habitID
        self.dayIdx = dayIdx
    }

    func perform() async throws -> some IntentResult {
        _ = WidgetStoreIO.performWidgetOp(.cycleHabit(mon: mon, habitID: habitID, dayIdx: dayIdx))
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}

/// 桌面直接记录/取消今日心情
struct SetMoodIntent: AppIntent {
    static var title: LocalizedStringResource = "记录今日心情"
    static var description = IntentDescription("在桌面小组件上直接选择今日心情颜色")

    @Parameter(title: "日期") var day: String
    @Parameter(title: "心情") var mood: String

    init() {}

    init(day: String, mood: String) {
        self.day = day
        self.mood = mood
    }

    func perform() async throws -> some IntentResult {
        _ = WidgetStoreIO.performWidgetOp(.setMood(day: day, mood: mood))
        WidgetCenter.shared.reloadAllTimelines()
        return .result()
    }
}
