import Foundation
import Observation

enum Tab: String, CaseIterable, Identifiable {
    case month, week, day, habits, cols, pixels, index
    var id: String { rawValue }
    var cn: String { ["月", "周", "日", "打卡", "跟踪", "心情", "索引"][Tab.allCases.firstIndex(of: self)!] }
    var en: String { ["month", "week", "day", "habits", "collections", "pixels", "index"][Tab.allCases.firstIndex(of: self)!] }
}

/// 列表引用，对应网页版的 day|日期|main 这类字符串
enum ListRef: Hashable {
    case day(String, String)    // 日期, main / light
    case wk(String, String)     // 周一, serious / light / track
    case wl(String, String)     // 周一, 清单 id
    case col(String)
    case mg(String)             // 年-月

    var migrateTarget: (ref: ListRef, label: String)? {
        switch self {
        case let .day(d, b): return (.day(Dates.addDays(d, 1), b), "明天")
        case let .wk(m, b): return (.wk(Dates.addDays(m, 7), b), "下周")
        default: return nil
        }
    }
}

struct ConfirmRequest: Identifiable {
    let id = UUID()
    let title: String
    var message: String = ""
    var button: String = "删除"
    let action: () -> Void
}

struct SearchHit: Identifiable {
    let id = UUID()
    enum Target { case day(String), week(String), habits(String), col(String) }
    let target: Target
    let where_: String
    let text: String
}

@MainActor
@Observable
final class BujoStore {
    var doc: Doc
    var view: Tab { didSet { defaults.set(view.rawValue, forKey: "view") } }
    var date: String = Dates.today()
    var colID: String? { didSet { defaults.set(colID, forKey: "col") } }
    var query: String { didSet { defaults.set(query, forKey: "q") } }
    var hideBanner: Bool { didSet { defaults.set(hideBanner, forKey: "hideBanner") } }

    var toast: String?
    private(set) var undoMigration: (() -> Void)?
    var confirm: ConfirmRequest?
    /// 每次修改都 +1，外部（存文件、排提醒）据此去抖
    var revision = 0
    /// 翻页动画方向：+1 下一页，-1 上一页，0 切标签或跳到今天
    var navDirection = 0
    /// 当前是否宽屏双页（由 RootView 同步，供日视图 +2 步进与键盘快捷键使用）
    @ObservationIgnored var isWide = false

    @ObservationIgnored private let defaults = UserDefaults.standard
    @ObservationIgnored private var weekTpl: [String: Week] = [:]
    @ObservationIgnored private var toastTask: Task<Void, Never>?
    @ObservationIgnored var onChange: (() -> Void)?
    @ObservationIgnored var onReplace: (() -> Void)?
    @ObservationIgnored private var lastToday = Dates.today()

    init(doc: Doc = Doc()) {
        self.doc = doc
        view = Tab(rawValue: defaults.string(forKey: "view") ?? "") ?? .week
        colID = defaults.string(forKey: "col")
        query = defaults.string(forKey: "q") ?? ""
        hideBanner = defaults.bool(forKey: "hideBanner")
    }

    // MARK: - change tracking

    func mutate(_ f: (inout Doc) -> Void) {
        f(&doc)
        doc.updatedAt = (Date().timeIntervalSince1970 * 1000).rounded()
        revision += 1
        onChange?()
    }

    /// 从文件载入：不改 updatedAt
    func replace(with d: Doc) {
        clearMigrationUndo()
        doc = d
        weekTpl = [:]
        revision += 1
        onReplace?()
    }

    /// App 开着过了零点：原本停在「今天」的话跟着翻到新的今天
    func rollDateIfNeeded() {
        let t = Dates.today()
        if t != lastToday {
            if date == lastToday { date = t }
            lastToday = t
        }
    }

    func clearMigrationUndo() {
        if undoMigration != nil {
            undoMigration = nil
            toast = nil
            toastTask?.cancel()
        }
    }

    func showToast(_ msg: String, undo: (() -> Void)? = nil) {
        undoMigration = undo
        toast = msg
        toastTask?.cancel()
        let duration = undo == nil ? 2.2 : 10.0
        toastTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(duration))
            if !Task.isCancelled {
                self?.toast = nil
                self?.undoMigration = nil
            }
        }
    }

    // MARK: - navigation

    func go(_ tab: Tab, _ d: String? = nil) {
        navDirection = 0
        view = tab
        if let d { date = d }
    }

    func canNav(dir: Int) -> Bool {
        guard dir != 0 else { return true }
        switch view {
        case .month, .week, .day, .habits, .pixels:
            return true
        case .cols:
            guard doc.cols.count > 1, let cur = currentCol,
                  let idx = doc.cols.firstIndex(where: { $0.id == cur.id }) else { return false }
            let next = idx + (dir > 0 ? 1 : -1)
            return next >= 0 && next < doc.cols.count
        case .index:
            return false
        }
    }

    func nav(_ dir: Int, wide: Bool? = nil, mode: PageTurnMode? = nil) {
        let isWide = wide ?? self.isWide
        let turnMode = mode ?? PageTurnMode.current
        if dir == 0 {
            navDirection = 0
            date = Dates.today()
            return
        }
        let step = dir > 0 ? 1 : -1
        if view == .cols {
            guard doc.cols.count > 1, let cur = currentCol,
                  let idx = doc.cols.firstIndex(where: { $0.id == cur.id }) else { return }
            let next = idx + step
            guard next >= 0 && next < doc.cols.count else { return }
            navDirection = step
            colID = doc.cols[next].id
            return
        }
        if view == .index { return }

        navDirection = step

        if turnMode == .bookFlow {
            let mon = Dates.mondayOf(date)
            switch view {
            case .week:
                if step > 0 {
                    view = .habits
                    date = mon
                } else {
                    view = .day
                    date = Dates.addDays(mon, isWide ? -2 : -1)
                }
                return
            case .habits:
                if step > 0 {
                    view = .day
                    date = mon
                } else {
                    view = .week
                    date = mon
                }
                return
            case .day:
                let wd = Dates.wdIdx(date)
                if step > 0 {
                    if isWide {
                        if wd >= 5 {
                            view = .week
                            date = Dates.addDays(mon, 7)
                        } else {
                            date = Dates.addDays(date, 2)
                        }
                    } else {
                        if wd == 6 {
                            view = .week
                            date = Dates.addDays(mon, 7)
                        } else {
                            date = Dates.addDays(date, 1)
                        }
                    }
                } else {
                    if isWide {
                        if wd == 0 {
                            view = .habits
                            date = mon
                        } else if wd == 1 {
                            date = mon
                        } else {
                            date = Dates.addDays(date, -2)
                        }
                    } else {
                        if wd == 0 {
                            view = .habits
                            date = mon
                        } else {
                            date = Dates.addDays(date, -1)
                        }
                    }
                }
                return
            default:
                break
            }
        }

        switch view {
        case .month: date = Dates.addMonths(date, step)
        case .week, .habits: date = Dates.addDays(date, 7 * step)
        case .day: date = Dates.addDays(date, (isWide ? 2 : 1) * step)
        case .pixels: date = "\(Dates.year(date) + step)-01-01"
        default: break
        }
    }

    struct NavTitle: Equatable {
        let main: String
        let sub: String?
    }

    var navTitle: NavTitle? {
        let mon = Dates.mondayOf(date)
        switch view {
        case .month: return NavTitle(main: "\(Dates.MONTHS[Dates.month(date) - 1]) \(Dates.year(date))", sub: nil)
        case .week, .habits: return NavTitle(main: "week \(Dates.weekNo(mon)) · \(Dates.fmtMD(mon))–\(Dates.fmtMD(Dates.addDays(mon, 6)))", sub: nil)
        case .day: return NavTitle(main: Dates.fmtMD(date), sub: "周\(Dates.WD_CN[Dates.wdIdx(date)])")
        case .pixels: return NavTitle(main: String(date.prefix(4)), sub: nil)
        default: return nil
        }
    }

    var navLabel: String? {
        guard let t = navTitle else { return nil }
        return t.sub.map { "\(t.main) \($0)" } ?? t.main
    }

    // MARK: - weeks（只是翻看时不写入；第一次编辑才落盘）

    func peekWeek(_ mon: String) -> Week {
        if let w = doc.weeks[mon] { return w }
        if let t = weekTpl[mon] { return t }
        let t = doc.newWeek(mon)
        weekTpl[mon] = t
        return t
    }

    func editWeek(_ mon: String, _ f: (inout Week) -> Void) {
        let tpl = weekTpl.removeValue(forKey: mon)
        mutate { d in
            if d.weeks[mon] == nil { d.weeks[mon] = tpl ?? d.newWeek(mon) }
            f(&d.weeks[mon]!)
        }
    }

    func editDay(_ s: String, _ f: (inout Day) -> Void) {
        mutate { f(&$0.days[s, default: Day()]) }
    }

    // MARK: - lists

    func items(_ ref: ListRef) -> [Item] {
        switch ref {
        case let .day(d, b): let o = doc.days[d]; return (b == "main" ? o?.main : o?.light) ?? []
        case let .wk(m, b):
            let w = peekWeek(m)
            return b == "serious" ? w.serious : b == "light" ? w.light : w.track
        case let .wl(m, id): return peekWeek(m).lists.first { $0.id == id }?.items ?? []
        case let .col(id): return doc.cols.first { $0.id == id }?.items ?? []
        case let .mg(k): return doc.months[k]?.goals ?? []
        }
    }

    func editList(_ ref: ListRef, _ f: (inout [Item]) -> Void) {
        switch ref {
        case let .day(d, b):
            editDay(d) { b == "main" ? f(&$0.main) : f(&$0.light) }
        case let .wk(m, b):
            editWeek(m) { w in
                switch b {
                case "serious": f(&w.serious)
                case "light": f(&w.light)
                default: f(&w.track)
                }
            }
        case let .wl(m, id):
            editWeek(m) { w in if let i = w.lists.firstIndex(where: { $0.id == id }) { f(&w.lists[i].items) } }
        case let .col(id):
            mutate { d in if let i = d.cols.firstIndex(where: { $0.id == id }) { f(&d.cols[i].items) } }
        case let .mg(k):
            mutate { f(&$0.months[k, default: Month()].goals) }
        }
    }

    func editItem(_ ref: ListRef, _ id: String, _ f: (inout Item) -> Void) {
        editList(ref) { arr in if let i = arr.firstIndex(where: { $0.id == id }) { f(&arr[i]) } }
    }

    func addItem(_ ref: ListRef, _ raw: String) {
        let v = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !v.isEmpty else { return }
        editList(ref) { $0.append(Item.parseNew(v)) }
    }

    func deleteItem(_ ref: ListRef, _ id: String) {
        editList(ref) { $0.removeAll { $0.id == id } }
    }

    func moveItem(_ ref: ListRef, _ id: String, to slot: String) {
        guard let it = items(ref).first(where: { $0.id == id }) else { return }
        let dest: ListRef
        switch ref {
        case let .day(d, _): dest = .day(d, slot)
        case let .wk(m, _): dest = .wk(m, slot)
        default: return
        }
        deleteItem(ref, id)
        editList(dest) { $0.append(it) }
    }

    private struct Migration {
        let source: ListRef
        let original: Item
        let target: ListRef
        let copy: Item
    }

    private func transfer(_ item: Item, from ref: ListRef, to target: ListRef) -> Migration {
        var copy = item
        copy.id = uid(); copy.s = "open"; copy.st = false
        editList(target) { $0.append(copy) }
        editItem(ref, item.id) { $0.s = "migrated" }
        return Migration(source: ref, original: item, target: target, copy: copy)
    }

    private func offerUndo(_ batch: [Migration], message: String) {
        showToast(message) { [weak self] in
            guard let self else { return }
            var count = 0
            for move in batch {
                // 只回滚仍匹配的任务对，保留迁移后的其他编辑和同名任务。
                guard self.items(move.source).contains(where: {
                    $0.id == move.original.id && $0.state == "migrated"
                }), self.items(move.target).contains(move.copy) else { continue }
                self.deleteItem(move.target, move.copy.id)
                self.editItem(move.source, move.original.id) { $0.s = move.original.s }
                count += 1
            }
            self.showToast(count == batch.count ? "已撤销迁移" : "已撤销 \(count) 项，其余任务已有变动")
        }
    }

    func migrate(_ ref: ListRef, _ id: String) {
        guard let tg = ref.migrateTarget, let it = items(ref).first(where: { $0.id == id }) else { return }
        offerUndo([transfer(it, from: ref, to: tg.ref)], message: "已迁移到\(tg.label)")
    }

    /// 撤销迁移：如果目标列表里还有对应的未动过条目，一并移除，避免误点 X → > → 空 在目标页留下重复项
    func unmigrate(_ ref: ListRef, _ id: String) {
        guard let it = items(ref).first(where: { $0.id == id }) else { return }
        if let tg = ref.migrateTarget {
            let targetItems = items(tg.ref)
            if let idx = targetItems.lastIndex(where: {
                $0.t == it.t && $0.x == it.x && $0.state == "open" && ($0.st ?? false) == false
            }) {
                deleteItem(tg.ref, targetItems[idx].id)
            }
        }
        editItem(ref, id) { $0.s = "open" }
    }

    /// 周视图 overview 第二栏：open → X 完成 → > 迁移到下周 → open（撤销迁移）
    func toggleOverviewDone(_ ref: ListRef, _ id: String) {
        guard let it = items(ref).first(where: { $0.id == id }) else { return }
        switch it.state {
        case "done":
            if ref.migrateTarget != nil {
                migrate(ref, id)
            } else {
                editItem(ref, id) { $0.s = "migrated" }
            }
        case "migrated":
            unmigrate(ref, id)
        default:
            editItem(ref, id) { $0.s = "done" }
        }
    }

    func migrateAll(_ refs: [ListRef]) {
        var batch: [Migration] = []
        for ref in refs {
            guard let tg = ref.migrateTarget else { continue }
            for item in items(ref) where item.isOpenTask {
                batch.append(transfer(item, from: ref, to: tg.ref))
            }
        }
        guard !batch.isEmpty else {
            if undoMigration == nil { showToast("没有需要迁移的任务") }
            return
        }
        offerUndo(batch, message: "已迁移 \(batch.count) 项未完成任务")
    }

    // MARK: - stickers

    func cycleDot(_ s: String) {
        editDay(s) { $0.dot = $0.dot == "red" ? "blue" : $0.dot == "blue" ? nil : "red" }
    }

    func setMood(_ s: String, _ m: Mood?) {
        editDay(s) { $0.mood = m?.rawValue }
    }

    // MARK: - search

    func search(_ raw: String) -> [SearchHit] {
        let q = raw.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return [] }
        func hit(_ s: String?) -> Bool { (s ?? "").lowercased().contains(q) }
        var R: [SearchHit] = []
        for (d, o) in doc.days.sorted(by: { $0.key > $1.key }) {
            for it in o.main + o.light where hit(it.x) { R.append(.init(target: .day(d), where_: d, text: it.x)) }
            if hit(o.mlog) { R.append(.init(target: .day(d), where_: d + " 月记", text: o.mlog)) }
            if hit(o.note) { R.append(.init(target: .day(d), where_: d + " 随手记", text: o.note)) }
            for c in o.cards where hit(c.title) || hit(c.body) {
                R.append(.init(target: .day(d), where_: d + " 卡片", text: hit(c.title) ? c.title : c.body))
            }
            for (_, v) in o.times.sorted(by: { $0.key < $1.key }) where hit(v) {
                R.append(.init(target: .day(d), where_: d + " 时间轴", text: v))
            }
        }
        for (mon, w) in doc.weeks.sorted(by: { $0.key > $1.key }) {
            let wh = "week \(Dates.weekNo(mon)) · \(mon.prefix(4))"
            for it in w.serious + w.light + w.track where hit(it.x) { R.append(.init(target: .week(mon), where_: wh, text: it.x)) }
            for l in w.lists { for it in l.items where hit(it.x) { R.append(.init(target: .habits(mon), where_: "\(wh) \(l.title)", text: it.x)) } }
            if hit(w.thoughts) { R.append(.init(target: .habits(mon), where_: wh, text: w.thoughts)) }
        }
        for c in doc.cols { for it in c.items where hit(it.x) { R.append(.init(target: .col(c.id), where_: c.title.isEmpty ? "跟踪页" : c.title, text: it.x)) } }
        return Array(R.prefix(120))
    }

    func open(_ t: SearchHit.Target) {
        switch t {
        case let .day(d): go(.day, d)
        case let .week(m): go(.week, m)
        case let .habits(m): go(.habits, m)
        case let .col(id): colID = id; go(.cols)
        }
    }
}
