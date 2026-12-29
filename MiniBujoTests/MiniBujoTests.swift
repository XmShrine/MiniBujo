import XCTest
@testable import MiniBujo

final class ModelTests: XCTestCase {
    /// 网页版导出的 JSON（节选，字段缺失 / 多余都有）
    let webJSON = """
    {
     "app": "mini-bujo", "v": 1, "updatedAt": 1762841520000,
     "settings": { "sym": "dot" },
     "moodLabels": { "red": "很烦" },
     "days": {
      "2026-11-10": { "dot": "red", "mood": "green", "main": [ { "id": "a1", "t": "task", "s": "started", "x": "写报告", "p": true } ],
                      "light": [], "note": "", "mlog": "15:30 牙医", "times": { "09": "开会" }, "showTime": true, "cards": [] },
      "2026-11-11": { "dot": null, "main": [ { "id": "b1", "t": "event", "s": "open", "x": "生日" } ] }
     },
     "weeks": {
      "2026-11-09": { "serious": [], "light": [], "track": [],
        "habits": [ { "id": "h1", "name": "运动", "marks": ["X", "", "/"] } ],
        "scores": [], "sleep": { "bed": ["23:30"], "wake": ["07:15"], "wt": [""] },
        "lists": [ { "id": "l1", "title": "reading list", "items": [ { "id": "i1", "t": "task", "s": "done", "x": "书 A" }, { "id": "i2", "t": "task", "s": "open", "x": "书 B" } ] } ],
        "thoughts": "" }
     },
     "months": { "2026-11": { "goals": [] } },
     "cols": [ { "id": "c1", "title": "open emails", "items": [] } ],
     "futureField": 42
    }
    """

    func testDecodesWebExport() throws {
        let d = try XCTUnwrap(Doc.parse(Data(webJSON.utf8)))
        XCTAssertEqual(d.settings.sym, "dot")
        XCTAssertEqual(d.moodLabels["red"], "很烦")
        XCTAssertEqual(d.moodLabels["blue"], Doc.defaultMoodLabels["blue"], "缺的心情标签用默认值")
        XCTAssertEqual(d.days["2026-11-10"]?.main.first?.pri, true)
        XCTAssertEqual(d.days["2026-11-11"]?.times, [:], "缺的字段补齐")
        XCTAssertEqual(d.weeks["2026-11-09"]?.habits.first?.marks.count, 7, "不足 7 天的数组补齐")
        XCTAssertEqual(d.weeks["2026-11-09"]?.sleep.bed[0], "23:30")
        XCTAssertEqual(d.weeks["2026-11-09"]?.sleep.rhr, Array(repeating: "", count: 7), "旧数据缺少静息心率时补空白")
    }

    func testRestingHeartRateWebRoundTrip() throws {
        let json = #"{"weeks":{"2026-11-09":{"sleep":{"wt":["52.4"],"rhr":["62","","58"]}}}}"#
        let doc = try XCTUnwrap(Doc.parse(Data(json.utf8)))
        let sleep = try XCTUnwrap(doc.weeks["2026-11-09"]?.sleep)
        XCTAssertEqual(sleep.rhr, ["62", "", "58", "", "", "", ""])
        XCTAssertEqual(sleep.wt[0], "52.4")
        let output = try XCTUnwrap(JSONSerialization.jsonObject(with: doc.serialized()) as? [String: Any])
        let weeks = try XCTUnwrap(output["weeks"] as? [String: [String: Any]])
        let exported = try XCTUnwrap(weeks["2026-11-09"]?["sleep"] as? [String: Any])
        XCTAssertEqual(exported["rhr"] as? [String], sleep.rhr)
        XCTAssertEqual(Doc.parse(doc.serialized())?.weeks["2026-11-09"]?.sleep, sleep)
        XCTAssertTrue(doc.newWeek("2026-11-16").sleep.rhr.allSatisfy(\.isEmpty), "新周不沿用测量值")
    }

    func testRestingHeartRateChartData() {
        let model = RestingHeartRateModel(["62", "", "58", "0", "-1", "60.5", "NaN"])
        XCTAssertEqual(model.values, [62, nil, 58, nil, nil, nil, nil])
        XCTAssertFalse(model.isEmpty)
        XCTAssertTrue(RestingHeartRateModel([]).isEmpty)
        for raw in [["60"], Array(repeating: "60", count: 7), ["1", "999"]] {
            let chart = RestingHeartRateModel(raw)
            XCTAssertGreaterThan(chart.upper, chart.lower)
            for value in chart.values.compactMap({ $0 }) {
                XCTAssertGreaterThanOrEqual(value, chart.lower)
                XCTAssertLessThanOrEqual(value, chart.upper)
            }
        }
    }

    func testRejectsForeignJSON() {
        XCTAssertNil(Doc.parse(Data(#"{"hello": 1}"#.utf8)))
        XCTAssertNil(Doc.parse(Data("not json".utf8)))
    }

    func testRoundTripKeepsWebShape() throws {
        var d = try XCTUnwrap(Doc.parse(Data(webJSON.utf8)))
        d.days["2026-12-01"] = Day()   // 空的日子不应写进文件
        let obj = try XCTUnwrap(JSONSerialization.jsonObject(with: d.serialized()) as? [String: Any])
        let days = try XCTUnwrap(obj["days"] as? [String: Any])
        XCTAssertNil(days["2026-12-01"])
        let day = try XCTUnwrap(days["2026-11-11"] as? [String: Any])
        // 网页版 bindSet 会直接写 o.times[...]、o.cards.push(...)，这些字段必须存在
        for k in ["main", "light", "note", "mlog", "times", "showTime", "cards"] { XCTAssertNotNil(day[k], k) }
        XCTAssertEqual(obj["app"] as? String, "mini-bujo")
        XCTAssertEqual(Doc.parse(d.serialized())?.days["2026-11-10"], d.days["2026-11-10"])
    }

    func testParseNewPrefixes() {
        XCTAssertEqual(Item.parseNew("o 生日").t, "event")
        XCTAssertEqual(Item.parseNew("- 想法").t, "note")
        let p = Item.parseNew("！交房租")
        XCTAssertEqual(p.t, "task"); XCTAssertEqual(p.p, true); XCTAssertEqual(p.x, "交房租")
        let ep = Item.parseNew("o !面试")
        XCTAssertEqual(ep.t, "event"); XCTAssertEqual(ep.p, true); XCTAssertEqual(ep.x, "面试")
    }

    func testCycle() {
        var t = Item(); t.cycle(); XCTAssertEqual(t.s, "started"); t.cycle(); XCTAssertEqual(t.s, "done"); t.cycle(); XCTAssertEqual(t.s, "open")
        var e = Item(t: "event"); e.cycle(); XCTAssertEqual(e.s, "done"); e.cycle(); XCTAssertEqual(e.s, "open")
        var n = Item(t: "note"); n.cycle(); XCTAssertEqual(n.s, "open")
    }

    func testDates() {
        XCTAssertEqual(Dates.wdIdx("2026-11-09"), 0)   // 周一
        XCTAssertEqual(Dates.wdIdx("2026-11-15"), 6)   // 周日
        XCTAssertEqual(Dates.mondayOf("2026-11-15"), "2026-11-09")
        XCTAssertEqual(Dates.weekNo("2026-11-11"), 46)
        XCTAssertEqual(Dates.weekNo("2027-01-01"), 53)
        XCTAssertEqual(Dates.addMonths("2026-01-31", 1), "2026-02-01")
        XCTAssertEqual(Dates.daysInMonth(2028, 2), 29)
    }

    func testTimeHelpersRoundTripAndFallback() {
        XCTAssertEqual(Dates.hhmm(minutes: 0), "00:00")
        XCTAssertEqual(Dates.hhmm(minutes: 21 * 60 + 5), "21:05")
        XCTAssertEqual(Dates.hhmm(minutes: 24 * 60 + 30), "00:30")
        XCTAssertEqual(Dates.minutes(from: "00:40"), 40)
        XCTAssertEqual(Dates.minutes(from: "23:59"), 23 * 60 + 59)
        XCTAssertNil(Dates.minutes(from: ""))
        XCTAssertNil(Dates.minutes(from: "25:00"))
        XCTAssertNil(Dates.minutes(from: "12:60"))
        XCTAssertEqual(Dates.hhmm(Dates.timeDate(from: "07:45", fallback: "07:00")), "07:45")
        XCTAssertEqual(Dates.hhmm(Dates.timeDate(from: "", fallback: "23:00")), "23:00")
        XCTAssertEqual(Dates.hhmm(Dates.timeDate(from: "bad", fallback: "08:15")), "08:15")
    }

    func testNewWeekCarriesOverOpenListItems() throws {
        let d = try XCTUnwrap(Doc.parse(Data(webJSON.utf8)))
        let w = d.newWeek("2026-11-16")
        XCTAssertEqual(w.habits.map(\.name), ["运动"])
        XCTAssertEqual(w.lists.first?.items.map(\.x), ["书 B"])
        XCTAssertNotEqual(w.lists.first?.items.first?.id, "i2", "带过去的条目换新 id")
    }

    @MainActor
    func testMigrateAndPeek() throws {
        let store = BujoStore(doc: try XCTUnwrap(Doc.parse(Data(webJSON.utf8))))
        _ = store.peekWeek("2026-11-23")
        XCTAssertNil(store.doc.weeks["2026-11-23"], "只是翻看不落盘")
        store.migrateAll([.day("2026-11-10", "main")])
        XCTAssertEqual(store.doc.days["2026-11-10"]?.main.first?.s, "migrated")
        XCTAssertEqual(store.doc.days["2026-11-11"]?.main.last?.x, "写报告")
        XCTAssertEqual(store.doc.days["2026-11-11"]?.main.last?.s, "open")
        store.addItem(.wk("2026-11-23", "serious"), "o 交作业")
        XCTAssertEqual(store.doc.weeks["2026-11-23"]?.serious.first?.t, "event")
        XCTAssertEqual(store.doc.weeks["2026-11-23"]?.habits.map(\.name), ["运动"])
    }

    @MainActor
    func testToggleOverviewDoneMigratesAndUndoesCleanly() throws {
        let store = BujoStore(doc: Doc())
        let thisWeek: ListRef = .wk("2026-11-23", "serious")
        let nextWeek: ListRef = .wk("2026-11-30", "serious")
        store.addItem(thisWeek, "马原征文")
        let id = try XCTUnwrap(store.items(thisWeek).first?.id)

        // open -> done (X): 不迁移
        store.toggleOverviewDone(thisWeek, id)
        XCTAssertEqual(store.items(thisWeek).first?.s, "done")
        XCTAssertTrue(store.items(nextWeek).isEmpty)

        // done -> migrated (>): 真正复制到下周
        store.toggleOverviewDone(thisWeek, id)
        XCTAssertEqual(store.items(thisWeek).first?.s, "migrated")
        XCTAssertEqual(store.items(nextWeek).map(\.x), ["马原征文"])
        XCTAssertEqual(store.items(nextWeek).first?.s, "open")

        // migrated -> open: 撤销未动过的迁移副本，不留下重复项
        store.toggleOverviewDone(thisWeek, id)
        XCTAssertEqual(store.items(thisWeek).first?.s, "open")
        XCTAssertTrue(store.items(nextWeek).isEmpty)

        // 再次迁移，如果下周已经开始做了，撤销时不应删掉下周进度
        store.toggleOverviewDone(thisWeek, id) // done
        store.toggleOverviewDone(thisWeek, id) // migrated
        let copiedID = try XCTUnwrap(store.items(nextWeek).first?.id)
        store.editItem(nextWeek, copiedID) { $0.st = true }
        store.toggleOverviewDone(thisWeek, id) // open
        XCTAssertEqual(store.items(thisWeek).first?.s, "open")
        XCTAssertEqual(store.items(nextWeek).count, 1)
    }
}

final class ReminderTests: XCTestCase {
    func date(_ s: String, _ h: Int, _ m: Int = 0) -> Date { ReminderPlanner.at(s, minutes: h * 60 + m) }

    func testFindsTimesInText() {
        XCTAssertEqual(ReminderPlanner.times(in: "15:30 牙医，21：05 电话"), [15 * 60 + 30, 21 * 60 + 5])
        XCTAssertEqual(ReminderPlanner.times(in: "比分 3:2:1 / 版本 1.2 / 125:30"), [])
        XCTAssertEqual(ReminderPlanner.times(in: "9:00"), [540])
    }

    func testPlan() {
        var d = Doc()
        var day = Day()
        day.dot = "red"; day.mlog = "15:30 牙医"; day.times = ["09": "开会"]
        day.main = [Item(x: "交报告"), Item(t: "note", x: "- 10:00 只是备注")]
        d.days["2026-11-12"] = day
        var prefs = ReminderPrefs()
        prefs.checkin = false; prefs.weekly = false
        let plan = ReminderPlanner.plan(doc: d, prefs: prefs, now: date("2026-11-11", 12))
        let byID = Dictionary(uniqueKeysWithValues: plan.map { ($0.id, $0) })
        XCTAssertEqual(byID["bujo.eve.2026-11-12"]?.fire, date("2026-11-11", 21))
        XCTAssertEqual(byID["bujo.morning.2026-11-12"]?.fire, date("2026-11-12", 8))
        XCTAssertEqual(byID["bujo.morning.2026-11-12"]?.body, "15:30 牙医")
        XCTAssertEqual(byID["bujo.tl.2026-11-12.09"]?.fire, date("2026-11-12", 8, 50))
        XCTAssertTrue(plan.contains { $0.title == "15:30 牙医" && $0.fire == date("2026-11-12", 15, 20) })
        XCTAssertFalse(plan.contains { $0.title.contains("只是备注") }, "备注不提醒")
        XCTAssertEqual(plan.map(\.fire), plan.map(\.fire).sorted())
    }

    func testPastAndDisabled() {
        var d = Doc()
        var day = Day(); day.times = ["08": "早会"]
        d.days["2026-11-11"] = day
        var prefs = ReminderPrefs(); prefs.checkin = false; prefs.weekly = false
        XCTAssertTrue(ReminderPlanner.plan(doc: d, prefs: prefs, now: date("2026-11-11", 12)).isEmpty, "过去的时间不排")
        prefs.enabled = false
        XCTAssertTrue(ReminderPlanner.plan(doc: d, prefs: prefs, now: date("2026-11-10", 12)).isEmpty)
    }

    func testCheckinSkipsWhenTodayIsDone() {
        var d = Doc()
        var w = Week(); var h = Habit(name: "运动"); h.marks[2] = "X"; w.habits = [h]
        d.weeks["2026-11-09"] = w
        var day = Day(); day.mood = "green"
        d.days["2026-11-11"] = day
        var prefs = ReminderPrefs(); prefs.dotDays = false; prefs.weekly = false
        let plan = ReminderPlanner.plan(doc: d, prefs: prefs, now: date("2026-11-11", 12))
        XCTAssertNil(plan.first { $0.id == "bujo.checkin.2026-11-11" })
        XCTAssertNotNil(plan.first { $0.id == "bujo.checkin.2026-11-12" })

        d.days["2026-11-11"]?.mood = nil
        let plan2 = ReminderPlanner.plan(doc: d, prefs: prefs, now: date("2026-11-11", 12))
        XCTAssertEqual(plan2.first { $0.id == "bujo.checkin.2026-11-11" }?.body, "心情还没记")
    }

    func testCapsAt60() {
        var d = Doc()
        for k in 0..<14 {
            var day = Day()
            day.times = Dictionary(uniqueKeysWithValues: (6..<24).map { (Dates.pad($0), "事 \($0)") })
            d.days[Dates.addDays("2026-11-12", k)] = day
        }
        let plan = ReminderPlanner.plan(doc: d, prefs: ReminderPrefs(), now: date("2026-11-11", 12))
        XCTAssertEqual(plan.count, ReminderPlanner.maxCount)
    }
}

final class AppearanceTests: XCTestCase {
    func testPaperFormFallbackAndCases() {
        XCTAssertEqual(PaperForm.allCases.count, 4, "点阵 / 横线 / 方格 / 空白")
        XCTAssertEqual(PaperForm.from("lines"), .lines)
        XCTAssertEqual(PaperForm.from("grid"), .grid)
        XCTAssertEqual(PaperForm.from("nope"), .dots, "未知值回落到原来的点阵纸")
        XCTAssertEqual(PaperForm.from(nil), .dots)
    }

    func testDisplayFontFallback() {
        XCTAssertEqual(DisplayFont.from("serif"), .serif)
        XCTAssertEqual(DisplayFont.from("handwriting"), .handwriting)
        XCTAssertEqual(DisplayFont.from(""), .handwriting, "未知字体回落到原来的手写体")
        XCTAssertEqual(DisplayFont.handwriting.bodyDesign, .default, "手写体只用于标题，正文保持系统设计")
        XCTAssertEqual(DisplayFont.mono.bodyDesign, .monospaced)
    }

    func testTextSizeScalesAreOrdered() {
        let scales = DisplayTextSize.allCases.map(\.scale)
        XCTAssertEqual(scales, scales.sorted(), "小 < 标准 < 大 < 特大")
        XCTAssertEqual(DisplayTextSize.standard.scale, 1.0, "标准就是原来的字号")
        XCTAssertEqual(DisplayTextSize.from("extraLarge"), .extraLarge)
        XCTAssertEqual(DisplayTextSize.from(nil), .standard)
    }

    func testPaperPaletteFallbackAndSwatches() {
        XCTAssertEqual(PaperPalette.from("cream"), .cream)
        XCTAssertEqual(PaperPalette.from("bogus"), .classic)
        XCTAssertEqual(PaperPalette.classic.paper.0, 0xfbfaf6, "经典配色就是原来的纸色")
        XCTAssertEqual(PaperPalette.classic.paper.1, 0x22211f, "经典配色就是原来的深色纸面")
        let swatches = PaperPalette.allCases.map(\.swatch)
        XCTAssertEqual(Set(swatches).count, swatches.count, "每种背景颜色的纸面色都不同")
    }

    func testUserDefaultsCurrentReadsAndRestores() {
        let ud = UserDefaults.standard
        let old = [
            AppearanceKeys.paperForm: ud.object(forKey: AppearanceKeys.paperForm),
            AppearanceKeys.font: ud.object(forKey: AppearanceKeys.font),
            AppearanceKeys.textSize: ud.object(forKey: AppearanceKeys.textSize),
            AppearanceKeys.palette: ud.object(forKey: AppearanceKeys.palette)
        ]
        defer {
            for (k, v) in old {
                if let v { ud.set(v, forKey: k) } else { ud.removeObject(forKey: k) }
            }
        }

        ud.set("grid", forKey: AppearanceKeys.paperForm)
        ud.set("rounded", forKey: AppearanceKeys.font)
        ud.set("large", forKey: AppearanceKeys.textSize)
        ud.set("mint", forKey: AppearanceKeys.palette)

        XCTAssertEqual(PaperForm.current, .grid)
        XCTAssertEqual(DisplayFont.current, .rounded)
        XCTAssertEqual(DisplayTextSize.current, .large)
        XCTAssertEqual(DisplayTextSize.currentScale, 1.14, accuracy: 0.0001)
        XCTAssertEqual(PaperPalette.current, .mint)
    }

    func testWeekdayLabelsFitOneLineGuard() {
        // 星期栏用的就是这 7 个词，版面按单行处理
        XCTAssertEqual(Dates.WD, ["Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun"])
        XCTAssertTrue(Dates.WD.allSatisfy { $0.count == 3 })
    }

    @MainActor
    func testDayNavTitleSeparatesChineseWeekdayFromHandwritingDate() {
        let store = BujoStore(doc: Doc())
        store.go(.day, "2026-11-27")
        XCTAssertEqual(store.navTitle, BujoStore.NavTitle(main: "11/27", sub: "周五"))
        XCTAssertEqual(store.navLabel, "11/27 周五")

        store.go(.month, "2026-11-27")
        XCTAssertEqual(store.navTitle, BujoStore.NavTitle(main: "November 2026", sub: nil))
    }

    func testPageTurnModeFallback() {
        XCTAssertEqual(PageTurnMode.allCases, [.sameView, .bookFlow])
        XCTAssertEqual(PageTurnMode.from("bookFlow"), .bookFlow)
        XCTAssertEqual(PageTurnMode.from("sameView"), .sameView)
        XCTAssertEqual(PageTurnMode.from("unknown"), .sameView)
        XCTAssertEqual(PageTurnMode.from(nil), .sameView)
    }

    @MainActor
    func testSameViewDayPagingNarrowAndWide() {
        let store = BujoStore(doc: Doc())
        store.go(.day, "2026-11-09") // Monday

        // Narrow: +1 / -1
        store.nav(1, wide: false, mode: .sameView)
        XCTAssertEqual(store.view, .day)
        XCTAssertEqual(store.date, "2026-11-10")
        XCTAssertEqual(store.navDirection, 1)

        store.nav(-1, wide: false, mode: .sameView)
        XCTAssertEqual(store.date, "2026-11-09")
        XCTAssertEqual(store.navDirection, -1)

        // Wide: +2 / -2
        store.nav(1, wide: true, mode: .sameView)
        XCTAssertEqual(store.view, .day)
        XCTAssertEqual(store.date, "2026-11-11")
        XCTAssertEqual(store.navDirection, 1)

        store.nav(-1, wide: true, mode: .sameView)
        XCTAssertEqual(store.date, "2026-11-09")
        XCTAssertEqual(store.navDirection, -1)
    }

    @MainActor
    func testBookFlowNarrowRoundTrip() {
        let store = BujoStore(doc: Doc())
        store.go(.week, "2026-11-09") // Monday of Week 46

        // Week -> Habits -> Mon..Sun -> Next Week
        store.nav(1, wide: false, mode: .bookFlow)
        XCTAssertEqual(store.view, .habits)
        XCTAssertEqual(store.date, "2026-11-09")

        store.nav(1, wide: false, mode: .bookFlow)
        XCTAssertEqual(store.view, .day)
        XCTAssertEqual(store.date, "2026-11-09")

        for day in 10...15 {
            store.nav(1, wide: false, mode: .bookFlow)
            XCTAssertEqual(store.view, .day)
            XCTAssertEqual(store.date, "2026-11-\(day)")
        }

        store.nav(1, wide: false, mode: .bookFlow)
        XCTAssertEqual(store.view, .week)
        XCTAssertEqual(store.date, "2026-11-16")

        // Reverse: Next Week -> Sun -> ... -> Mon -> Habits -> Week
        store.nav(-1, wide: false, mode: .bookFlow)
        XCTAssertEqual(store.view, .day)
        XCTAssertEqual(store.date, "2026-11-15")

        for day in stride(from: 14, through: 9, by: -1) {
            store.nav(-1, wide: false, mode: .bookFlow)
            XCTAssertEqual(store.view, .day)
            XCTAssertEqual(store.date, "2026-11-\(Dates.pad(day))")
        }

        store.nav(-1, wide: false, mode: .bookFlow)
        XCTAssertEqual(store.view, .habits)
        XCTAssertEqual(store.date, "2026-11-09")

        store.nav(-1, wide: false, mode: .bookFlow)
        XCTAssertEqual(store.view, .week)
        XCTAssertEqual(store.date, "2026-11-09")
    }

    @MainActor
    func testBookFlowWideRoundTrip() {
        let store = BujoStore(doc: Doc())
        store.go(.week, "2026-11-09") // Monday

        store.nav(1, wide: true, mode: .bookFlow)
        XCTAssertEqual(store.view, .habits)
        XCTAssertEqual(store.date, "2026-11-09")

        // Mon/Tue -> Wed/Thu -> Fri/Sat -> Sun -> Next Week
        store.nav(1, wide: true, mode: .bookFlow)
        XCTAssertEqual(store.view, .day); XCTAssertEqual(store.date, "2026-11-09")
        store.nav(1, wide: true, mode: .bookFlow)
        XCTAssertEqual(store.view, .day); XCTAssertEqual(store.date, "2026-11-11")
        store.nav(1, wide: true, mode: .bookFlow)
        XCTAssertEqual(store.view, .day); XCTAssertEqual(store.date, "2026-11-13")
        store.nav(1, wide: true, mode: .bookFlow)
        XCTAssertEqual(store.view, .day); XCTAssertEqual(store.date, "2026-11-15")
        store.nav(1, wide: true, mode: .bookFlow)
        XCTAssertEqual(store.view, .week); XCTAssertEqual(store.date, "2026-11-16")

        // Reverse from Next Week -> Sat/Sun (11-14) -> Thu/Fri (11-12) -> Tue/Wed (11-10) -> Mon/Tue (11-09) -> Habits -> Week
        store.nav(-1, wide: true, mode: .bookFlow)
        XCTAssertEqual(store.view, .day); XCTAssertEqual(store.date, "2026-11-14")
        store.nav(-1, wide: true, mode: .bookFlow)
        XCTAssertEqual(store.view, .day); XCTAssertEqual(store.date, "2026-11-12")
        store.nav(-1, wide: true, mode: .bookFlow)
        XCTAssertEqual(store.view, .day); XCTAssertEqual(store.date, "2026-11-10")
        store.nav(-1, wide: true, mode: .bookFlow)
        XCTAssertEqual(store.view, .day); XCTAssertEqual(store.date, "2026-11-09")
        store.nav(-1, wide: true, mode: .bookFlow)
        XCTAssertEqual(store.view, .habits); XCTAssertEqual(store.date, "2026-11-09")
        store.nav(-1, wide: true, mode: .bookFlow)
        XCTAssertEqual(store.view, .week); XCTAssertEqual(store.date, "2026-11-09")
    }

    @MainActor
    func testColsAndIndexNav() {
        var doc = Doc()
        let c1 = Col(id: "c1", title: "One"), c2 = Col(id: "c2", title: "Two")
        doc.cols = [c1, c2]
        let store = BujoStore(doc: doc)
        store.colID = "c1"
        store.go(.cols)

        XCTAssertFalse(store.canNav(dir: -1))
        XCTAssertTrue(store.canNav(dir: 1))
        store.nav(1)
        XCTAssertEqual(store.colID, "c2")
        XCTAssertTrue(store.canNav(dir: -1))
        XCTAssertFalse(store.canNav(dir: 1))

        store.go(.index)
        XCTAssertFalse(store.canNav(dir: 1))
        XCTAssertFalse(store.canNav(dir: -1))
    }

    func testCalendarSlotsContainAllDaysWithLeadingBlanks() {
        // 2026-11-01 是周日（lead = 6），不能因前置空格与日期 ID 冲突而丢失 1~5 号
        let nov2026 = MonthLeft.calendarSlots(year: 2026, month: 11)
        XCTAssertEqual(nov2026.count, 36)
        XCTAssertEqual(nov2026.prefix(6).compactMap { $0 }, [])
        XCTAssertEqual(nov2026.dropFirst(6).compactMap { $0 }, Array(1...30))

        for m in 1...12 {
            let slots = MonthLeft.calendarSlots(year: 2026, month: m)
            let days = slots.compactMap { $0 }
            XCTAssertEqual(days, Array(1...Dates.daysInMonth(2026, m)), "2026-\(m) 天数必须完整")
        }
    }
}

#if os(macOS)
final class IOSInstallerTests: XCTestCase {
    func testParseSigningTeamsExtractsOUAndDeduplicates() {
        let sample = """
        subject=UID=Q8HAU7WGPT, CN=Apple Development: alice@example.com (VA76MM3DW6), OU=WLA23K8VAC, O=Alice, C=US
        subject=UID=Q8HAU7WGPT, CN=Apple Development: alice@example.com (VA76MM3DW6), OU=WLA23K8VAC, O=Alice, C=US
        subject=CN=Apple Development: bob@example.com (BB11223344), OU=AB12CD34EF, O=Bob, C=US
        subject=CN=Invalid Cert, OU=short
        """
        let teams = IOSInstallerCore.parseSigningTeams(from: sample)
        XCTAssertEqual(teams.map(\.id), ["WLA23K8VAC", "AB12CD34EF"])
        XCTAssertTrue(teams[0].label.contains("alice@example.com"))
    }

    func testParseDevicesFiltersPhysicalIOSOnly() {
        let json = """
        {
          "result": {
            "devices": [
              {
                "identifier": "core-1",
                "connectionProperties": { "pairingState": "paired", "transportType": "localNetwork" },
                "deviceProperties": { "name": "My iPhone", "osVersionNumber": "18.2", "developerModeStatus": "enabled" },
                "hardwareProperties": { "reality": "physical", "platform": "iOS", "udid": "00008140-1234", "marketingName": "iPhone 16 Pro" }
              },
              {
                "identifier": "sim-1",
                "connectionProperties": { "pairingState": "paired", "transportType": "localNetwork" },
                "deviceProperties": { "name": "Simulator", "osVersionNumber": "18.2" },
                "hardwareProperties": { "reality": "simulated", "platform": "iOS", "udid": "SIM-1" }
              }
            ]
          }
        }
        """
        let devices = IOSInstallerCore.parseDevices(from: Data(json.utf8))
        XCTAssertEqual(devices.count, 1)
        XCTAssertEqual(devices[0].udid, "00008140-1234")
        XCTAssertEqual(devices[0].name, "My iPhone")
        XCTAssertEqual(devices[0].transportLabel, "Wi-Fi")
        XCTAssertTrue(devices[0].paired)
    }

    func testDefaultBundleIDAndXcodebuildArgs() {
        let bid = IOSInstallerCore.defaultBundleID(forTeamID: "WLA23K8VAC")
        XCTAssertEqual(bid, "com.minibujo.wla23k8vac")
        let args = IOSInstallerCore.xcodebuildArguments(
            projectPath: "/tmp/MiniBujo.xcodeproj", udid: "00008140-1234",
            derivedDataPath: "/tmp/dd", teamID: "WLA23K8VAC", bundleID: bid
        )
        XCTAssertTrue(args.contains("-allowProvisioningUpdates"))
        XCTAssertTrue(args.contains("DEVELOPMENT_TEAM=WLA23K8VAC"))
        XCTAssertTrue(args.contains("APP_BUNDLE_IDENTIFIER=com.minibujo.wla23k8vac"))
        XCTAssertEqual(IOSInstallerCore.sourceArchiveURLs(appVersion: "1.4").count, 2)
    }

    @MainActor
    func testFriendlyErrorDetectsFreeProfileAppLimit() {
        let log = "This device has reached the maximum number of installed apps using a free developer profile"
        let msg = IOSInstaller.friendlyError(from: log, fallback: "fallback")
        XCTAssertTrue(msg.contains("3 个自签 App"))
        XCTAssertTrue(msg.contains("包含 iOS 桌面小组件"))

        let appGroupsLog = "Personal development teams, including \"Alice\", do not support the App Groups capability."
        let appGroupsMsg = IOSInstaller.friendlyError(from: appGroupsLog, fallback: "fallback")
        XCTAssertTrue(appGroupsMsg.contains("App Groups"))
        XCTAssertTrue(appGroupsMsg.contains("包含 iOS 桌面小组件"))
    }

    func testStripWidgetExtensionRemovesDependencyEmbedAndIOSEntitlements() throws {
        let fm = FileManager.default
        let tmp = fm.temporaryDirectory.appendingPathComponent("minibujo-widget-strip-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: tmp) }
        let projDir = tmp.appendingPathComponent("MiniBujo.xcodeproj", isDirectory: true)
        try fm.createDirectory(at: projDir, withIntermediateDirectories: true)

        let sample = """
        \t\t\tdependencies = (
        \t\t\t\tB20000000000000000000002 /* PBXTargetDependency */,
        \t\t\t);
        \t\t\tfiles = (
        \t\t\t\tE10000000000000000000001 /* MiniBujoWidget.appex in Embed Foundation Extensions */,
        \t\t\t);
        \t\t\t\t"CODE_SIGN_ENTITLEMENTS[sdk=iphoneos*]" = Config/MiniBujoIOS.entitlements;
        \t\t\t\t"CODE_SIGN_ENTITLEMENTS[sdk=iphonesimulator*]" = Config/MiniBujoIOS.entitlements;
        \t\t\t\t"CODE_SIGN_ENTITLEMENTS[sdk=macosx*]" = Config/MiniBujo.entitlements;
        """
        let pbx = projDir.appendingPathComponent("project.pbxproj")
        try sample.write(to: pbx, atomically: true, encoding: .utf8)

        try IOSInstallerCore.stripWidgetExtension(in: tmp)

        let updated = try String(contentsOf: pbx, encoding: .utf8)
        XCTAssertFalse(updated.contains("B20000000000000000000002"))
        XCTAssertFalse(updated.contains("MiniBujoWidget.appex"))
        XCTAssertFalse(updated.contains("MiniBujoIOS.entitlements"))
        XCTAssertTrue(updated.contains("Config/MiniBujo.entitlements"), "macOS entitlements 必须保留")
    }

    func testStripMacOnlyPackageDependenciesRemovesSparkleAndResolvedFiles() throws {
        let fm = FileManager.default
        let tmp = fm.temporaryDirectory.appendingPathComponent("minibujo-ios-strip-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: tmp) }

        let pkgDir = tmp.appendingPathComponent("Packages/MiniBujoUpdates", isDirectory: true)
        let spmDir = tmp.appendingPathComponent("MiniBujo.xcodeproj/project.xcworkspace/xcshareddata/swiftpm", isDirectory: true)
        try fm.createDirectory(at: pkgDir, withIntermediateDirectories: true)
        try fm.createDirectory(at: spmDir, withIntermediateDirectories: true)

        let manifest = pkgDir.appendingPathComponent("Package.swift")
        try "dependencies: [.package(url: \"https://github.com/sparkle-project/Sparkle\", exact: \"2.10.1\")]"
            .write(to: manifest, atomically: true, encoding: .utf8)
        let projResolved = spmDir.appendingPathComponent("Package.resolved")
        let pkgResolved = pkgDir.appendingPathComponent("Package.resolved")
        try "{}".write(to: projResolved, atomically: true, encoding: .utf8)
        try "{}".write(to: pkgResolved, atomically: true, encoding: .utf8)

        try IOSInstallerCore.stripMacOnlyPackageDependencies(in: tmp)

        let updated = try String(contentsOf: manifest, encoding: .utf8)
        XCTAssertFalse(updated.contains("Sparkle"))
        XCTAssertTrue(updated.contains(".target(name: \"MiniBujoUpdates\")"))
        XCTAssertFalse(fm.fileExists(atPath: projResolved.path))
        XCTAssertFalse(fm.fileExists(atPath: pkgResolved.path))
    }
}
#endif

final class WidgetTests: XCTestCase {
    @MainActor
    func testWidgetSnapshotAndPendingOpsReplay() throws {
        let fm = FileManager.default
        let tmp = fm.temporaryDirectory.appendingPathComponent("minibujo-widget-io-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: tmp, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: tmp) }

        let today = "2026-12-13"
        let mon = Dates.mondayOf(today)
        let wdIdx = Dates.wdIdx(today)

        var doc = Doc()
        var day = Day()
        day.main = [Item(id: "t1", t: "task", s: "open", x: "写周报", p: true)]
        day.times = ["15": "产品评审"]
        doc.days[today] = day
        var week = Week()
        week.habits = [Habit(id: "h1", name: "运动")]
        doc.weeks[mon] = week

        let store = BujoStore(doc: doc)
        let snap = WidgetBridge.makeSnapshot(from: store, today: today)
        XCTAssertTrue(WidgetStoreIO.saveSnapshot(snap, base: tmp))
        XCTAssertEqual(snap.nextTimedEvent(for: today, nowMinutes: 14 * 60)?.title, "产品评审")

        // 模拟用户在桌面小组件上：勾任务、打卡、选心情
        _ = WidgetStoreIO.performWidgetOp(.toggleTask(day: today, bucket: "main", itemID: "t1"), base: tmp)
        _ = WidgetStoreIO.performWidgetOp(.cycleHabit(mon: mon, habitID: "h1", dayIdx: wdIdx), base: tmp)
        _ = WidgetStoreIO.performWidgetOp(.setMood(day: today, mood: "green"), base: tmp)

        let updatedSnap = try XCTUnwrap(WidgetStoreIO.loadSnapshot(base: tmp))
        XCTAssertEqual(updatedSnap.day(for: today).main.first?.s, "started")
        XCTAssertEqual(updatedSnap.habits(for: today).first?.marks[wdIdx], "X")
        XCTAssertEqual(updatedSnap.day(for: today).mood, "green")

        // 主 App 回到前台回放操作队列
        let applied = WidgetBridge.applyPendingOps(to: store, base: tmp)
        XCTAssertTrue(applied)
        XCTAssertEqual(store.doc.days[today]?.main.first?.s, "started")
        XCTAssertEqual(store.doc.weeks[mon]?.habits.first?.marks[wdIdx], "X")
        XCTAssertEqual(store.doc.days[today]?.mood, "green")
        XCTAssertTrue(WidgetStoreIO.loadPendingOps(base: tmp).isEmpty)
    }

    func testWidgetDeepLinkParsing() {
        let dayURL = WidgetDeepLink(tab: "day", date: "2026-12-13").url
        XCTAssertEqual(WidgetDeepLink.parse(dayURL), WidgetDeepLink(tab: "day", date: "2026-12-13"))

        let habitsURL = WidgetDeepLink(tab: "habits", date: nil).url
        XCTAssertEqual(WidgetDeepLink.parse(habitsURL), WidgetDeepLink(tab: "habits", date: nil))

        XCTAssertNil(WidgetDeepLink.parse(URL(string: "https://example.com/day/2026-12-13")!))
    }
}

final class MigrationUndoTests: XCTestCase {
    @MainActor func testUndoAcrossDaysAndLists() throws {
        let store = BujoStore(doc: Doc())
        let main = ListRef.day("2026-12-31", "main"), light = ListRef.day("2026-12-31", "light")
        let next = ListRef.day("2027-01-01", "main")
        let original = Item(s: "started", x: "读书", p: true)
        let duplicate = Item(x: "读书")
        store.editList(main) { $0 = [original] }
        store.addItem(light, "散步")
        store.migrateAll([main, light])
        store.editList(next) { $0.append(duplicate) }
        store.migrateAll([main, light])
        try XCTUnwrap(store.undoMigration)()
        XCTAssertEqual(store.items(next), [duplicate])
        XCTAssertEqual(store.items(main), [original])
        XCTAssertEqual(store.items(light).first?.state, "open")
        XCTAssertTrue(store.items(.day("2027-01-01", "light")).isEmpty)
        XCTAssertNil(store.undoMigration)
    }

    @MainActor func testEditedCopyAndReplacement() throws {
        let store = BujoStore(doc: Doc())
        let ref = ListRef.wk("2026-12-21", "serious"), target = ListRef.wk("2026-12-28", "serious")
        store.addItem(ref, "读书")
        store.addItem(ref, "运动")
        store.migrateAll([ref])
        store.editList(target) { $0[0].s = "done" }
        try XCTUnwrap(store.undoMigration)()
        XCTAssertEqual(store.items(target).map(\.state), ["done"])
        XCTAssertEqual(store.items(ref).map(\.state), ["migrated", "open"])
        store.migrate(ref, store.items(ref)[1].id)
        XCTAssertNotNil(store.undoMigration)
        store.replace(with: Doc())
        XCTAssertNil(store.undoMigration)
    }
}

final class SwipeAndSleepTests: XCTestCase {
    func testPageSwipeUsesFinalTranslation() {
        XCTAssertEqual(PageSwipe.direction(CGSize(width: -160, height: 7), predictedX: -165), 1)
        XCTAssertEqual(PageSwipe.direction(CGSize(width: 40, height: 5), predictedX: 210), -1)
        XCTAssertNil(PageSwipe.direction(CGSize(width: 95, height: 170), predictedX: 230))
        XCTAssertNil(PageSwipe.direction(CGSize(width: -25, height: 2), predictedX: -180))
        XCTAssertNil(PageSwipe.direction(CGSize(width: -41, height: 2), predictedX: 180))
    }

    func testSegmentedSleepImportAndTotals() throws {
        let json = #"{"weeks":{"2026-12-28":{"sleep":{"bed":["23:00"],"wake":["02:00"],"segments":[[{"id":"a","bed":"03:00","wake":"06:30"},{"bed":"06:00","wake":"07:00"},{"bed":"15:00","wake":"15:30"},{"bed":"23:30","wake":"01:00"},{"bed":"08:00"}]]}}}}"#
        let doc = try XCTUnwrap(Doc.parse(Data(json.utf8)))
        let sleep = try XCTUnwrap(doc.weeks["2026-12-28"]?.sleep)
        XCTAssertEqual(sleep.segments.count, 7)
        XCTAssertEqual(sleep.segments[0].first?.id, "a")
        let day = SleepModel(sleep).days[0]
        XCTAssertEqual(day.minutes, 450)
        XCTAssertEqual(day.ranges, [1380..<1560, 1620..<1860, 2340..<2370])
        XCTAssertEqual(day.points, [1920])
        XCTAssertEqual(Doc.parse(doc.serialized())?.weeks["2026-12-28"]?.sleep, sleep)
        XCTAssertTrue(doc.newWeek("2027-01-04").sleep.segments.allSatisfy(\.isEmpty))
    }

    func testMidnightAndPartialTimes() {
        var sleep = Sleep()
        sleep.bed[0] = "22:00"
        sleep.wake[0] = "00:00"
        sleep.segments[0] = [SleepSegment(bed: "00:00", wake: "02:00"),
                             SleepSegment(bed: "07:00", wake: "07:00"),
                             SleepSegment(bed: "25:00", wake: "08:00")]
        XCTAssertEqual(SleepDay(sleep, 0).ranges, [1320..<1560])
        XCTAssertEqual(SleepDay(sleep, 0).minutes, 240)
        XCTAssertEqual(SleepDay(sleep, 1).minutes, 0)
    }
}
