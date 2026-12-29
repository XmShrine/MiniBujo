import SwiftUI

struct HabitsLeft: View {
    @Environment(BujoStore.self) private var store
    @FocusState private var nameFocus: String?

    var body: some View {
        let mon = Dates.mondayOf(store.date), W = store.peekWeek(mon)
        let ti = Dates.mondayOf(Dates.today()) == mon ? Dates.wdIdx(Dates.today()) : -1
        VStack(alignment: .leading, spacing: 0) {
            PageHeader("habits", sub: "week \(Dates.weekNo(mon)) · \(Dates.fmtMD(mon)) – \(Dates.fmtMD(Dates.addDays(mon, 6)))")

            GridTable(rows: W.habits.map(\.id), today: ti) { id in
                TextField("习惯名", text: habitName(mon, id)).focused($nameFocus, equals: id)
            } cell: { id, i in
                let v = W.habits.first { $0.id == id }?.marks[i] ?? ""
                Button {
                    store.editWeek(mon) { w in
                        if let k = w.habits.firstIndex(where: { $0.id == id }) {
                            w.habits[k].marks[i] = ["": "X", "X": "/", "/": ""][w.habits[k].marks[i]] ?? ""
                        }
                    }
                } label: {
                    Text(v).font(.hand(22)).foregroundStyle(C.ink)
                        .lineLimit(1).minimumScaleFactor(0.6)
                        .frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } onDelete: { id in
                store.editWeek(mon) { $0.habits.removeAll { $0.id == id } }
            }
            HStack(spacing: 8) {
                Button("+ 习惯") {
                    let h = Habit()
                    store.editWeek(mon) { $0.habits.append(h) }
                    nameFocus = h.id
                }
                .buttonStyle(.pill)
                Text("点格子：X 完成 → / 做了一点 → 空").font(.ui(12.5)).foregroundStyle(C.ink3)
            }
            .padding(.top, 14)

            SectionTitle("打分 1–7")
            GridTable(rows: W.scores.map(\.id), today: ti) { id in
                TextField("打分项", text: scoreBind(mon, id, nil)).focused($nameFocus, equals: id)
            } cell: { id, i in
                TextField("", text: scoreBind(mon, id, i))
                    .multilineTextAlignment(.center)
                    .font(.hand(20))
                    #if os(iOS)
                    .keyboardType(.numberPad)
                    #endif
            } onDelete: { id in
                store.editWeek(mon) { $0.scores.removeAll { $0.id == id } }
            }
            Button("+ 打分项") {
                let sc = Score()
                store.editWeek(mon) { $0.scores.append(sc) }
                nameFocus = sc.id
            }
            .buttonStyle(.pill)
            .padding(.top, 14)

            SectionTitle("SLEEP · 睡眠 & 身体记录")
            Hint("点 ＋ 追加睡眠时段。跨午夜记在起床日，重叠时间只算一次。")
            SleepTable(mon: mon)
            SleepChart(sleep: W.sleep)
        }
    }

    private func habitName(_ mon: String, _ id: String) -> Binding<String> {
        Binding(get: { store.peekWeek(mon).habits.first { $0.id == id }?.name ?? "" },
                set: { v in store.editWeek(mon) { w in if let k = w.habits.firstIndex(where: { $0.id == id }) { w.habits[k].name = v } } })
    }

    private func scoreBind(_ mon: String, _ id: String, _ i: Int?) -> Binding<String> {
        Binding(get: {
            let sc = store.peekWeek(mon).scores.first { $0.id == id }
            return i.map { sc?.vals[$0] ?? "" } ?? sc?.name ?? ""
        }, set: { v in
            store.editWeek(mon) { w in
                guard let k = w.scores.firstIndex(where: { $0.id == id }) else { return }
                if let i { w.scores[k].vals[i] = String(v.prefix(2)) } else { w.scores[k].name = v }
            }
        })
    }
}

/// 习惯 / 打分共用的表格：左边名字，中间 7 格（粗框），右边删除
struct GridTable<Name: View, Cell: View>: View {
    let rows: [String]
    let today: Int
    @ViewBuilder let name: (String) -> Name
    @ViewBuilder let cell: (String, Int) -> Cell
    let onDelete: (String) -> Void
    @Environment(\.layout) private var layout

    private var cw: CGFloat { layout.narrow ? 29 : 32 }
    private let ch: CGFloat = 28

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                Spacer(minLength: 0)
                ForEach(0..<7, id: \.self) {
                    Text(Dates.WD[$0]).font(.hand(15)).foregroundStyle(C.ink2)
                        .lineLimit(1).minimumScaleFactor(0.55).allowsTightening(true)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(width: cw)
                }
                Color.clear.frame(width: 24, height: 1)
            }
            .fixedSize(horizontal: false, vertical: true)
            .padding(.bottom, 2)
            ForEach(Array(rows.enumerated()), id: \.element) { r, id in
                HStack(spacing: 0) {
                    name(id)
                        .textFieldStyle(.plain).font(.ui(13.5)).foregroundStyle(C.ink)
                        .padding(.trailing, 6)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    HStack(spacing: 0) {
                        ForEach(0..<7, id: \.self) { i in
                            cell(id, i)
                                .textFieldStyle(.plain)
                                .frame(width: cw, height: ch)
                                .background(i == today ? C.yellow.opacity(0.18) : .clear)
                                .overlay(alignment: .leading) { if i > 0 { Rectangle().fill(C.line).frame(width: 1) } }
                        }
                    }
                    .overlay(EdgeBorder(edges: [.leading, .trailing] + (r == 0 ? [.top] : []) + (r == rows.count - 1 ? [.bottom] : []))
                        .stroke(C.ink, lineWidth: 1.8))
                    XButton { onDelete(id) }.opacity(0.6).frame(width: 24)
                }
                .overlay(alignment: .bottom) { Rectangle().fill(C.line).frame(height: 1) }
            }
        }
    }
}

private struct SleepTable: View {
    @Environment(BujoStore.self) private var store
    let mon: String

    var body: some View {
        ViewThatFits(in: .horizontal) {
            table(compact: false).frame(minWidth: 500)
            table(compact: true)
        }
    }

    private func table(compact: Bool) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Color.clear.frame(width: 38, height: 1)
                ForEach(compact ? ["入睡", "起床"] : ["入睡", "起床", "体重", "静息心率"], id: \.self) {
                    Text($0).font(.ui(12, .medium)).foregroundStyle(C.ink3).frame(maxWidth: .infinity, alignment: .leading)
                }
                Color.clear.frame(width: 30, height: 1)
            }
            .padding(.bottom, 2)
            ForEach(0..<7, id: \.self) { i in
                VStack(spacing: compact ? 5 : 0) {
                    HStack(spacing: 8) {
                        Text(Dates.WD[i]).font(.hand(17)).foregroundStyle(C.ink).lineLimit(1).minimumScaleFactor(0.6).allowsTightening(true).frame(width: 38, alignment: .leading)
                        TimePickerField(value: bind(\.bed, i), title: "\(Dates.WD[i]) 入睡", fallback: "23:00")
                            .frame(maxWidth: .infinity, alignment: .leading)
                        TimePickerField(value: bind(\.wake, i), title: "\(Dates.WD[i]) 起床", fallback: "07:00")
                            .frame(maxWidth: .infinity, alignment: .leading)
                        if !compact {
                            weightCell(i)
                            heartRateCell(i)
                        }
                        Button {
                            store.editWeek(mon) { $0.sleep.segments[i].append(SleepSegment()) }
                        } label: {
                            Image(systemName: "plus.circle").frame(width: 30, height: 32).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).foregroundStyle(C.ink2)
                        .accessibilityLabel("\(Dates.WD[i]) 添加睡眠时段")
                    }
                    extraRows(i, compact: compact)
                    if compact {
                        HStack(spacing: 8) {
                            Color.clear.frame(width: 38, height: 1)
                            HStack(spacing: 4) {
                                Text("体重").foregroundStyle(C.ink3).fixedSize()
                                weightCell(i)
                            }.frame(maxWidth: .infinity, alignment: .leading)
                            HStack(spacing: 4) {
                                Text("静息心率").foregroundStyle(C.ink3).fixedSize()
                                heartRateCell(i)
                            }.frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .font(.ui(11.5))
                    }
                }
                .padding(.vertical, compact ? 6 : 2)
                .overlay(alignment: .bottom) { Rectangle().fill(C.line).frame(height: 1) }
            }
        }
    }

    private func extraRows(_ i: Int, compact: Bool) -> some View {
        let sleep = store.peekWeek(mon).sleep
        let parts = sleep.segments[i]
        return VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(parts.enumerated()), id: \.element.id) { index, part in
                let title = "\(Dates.WD[i]) 第\(index + 2)段"
                HStack(spacing: 8) {
                    Text("第\(index + 2)段").font(.ui(11)).foregroundStyle(C.ink3).frame(width: 38)
                    TimePickerField(value: segment(i, part.id, \.bed), title: title + " 入睡", fallback: "03:00")
                        .frame(maxWidth: .infinity, alignment: .leading)
                    TimePickerField(value: segment(i, part.id, \.wake), title: title + " 起床", fallback: "07:00")
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if !compact {
                        Color.clear.frame(maxWidth: .infinity).frame(height: 1)
                        Color.clear.frame(maxWidth: .infinity).frame(height: 1)
                    }
                    Button {
                        store.editWeek(mon) { $0.sleep.segments[i].removeAll { $0.id == part.id } }
                    } label: {
                        Image(systemName: "minus.circle").frame(width: 30, height: 32).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).foregroundStyle(C.ink3)
                    .accessibilityLabel(title + " 删除时段")
                }
            }
            if !parts.isEmpty {
                let minutes = SleepDay(sleep, i).minutes
                Text(minutes > 0 ? "合计 \(minutes / 60) 小时 \(minutes % 60) 分" : "请填写不同的入睡和起床时间")
                    .font(.ui(12, .medium)).foregroundStyle(C.ink2).padding(.leading, 46)
            }
        }
    }

    private func segment(_ i: Int, _ id: String, _ key: WritableKeyPath<SleepSegment, String>) -> Binding<String> {
        Binding(get: {
            store.peekWeek(mon).sleep.segments[i].first { $0.id == id }?[keyPath: key] ?? ""
        }, set: { value in
            store.editWeek(mon) { week in
                guard let j = week.sleep.segments[i].firstIndex(where: { $0.id == id }) else { return }
                week.sleep.segments[i][j][keyPath: key] = value
            }
        })
    }

    private func weightCell(_ i: Int) -> some View {
        TextField("—", text: bind(\.wt, i))
            .textFieldStyle(.plain).font(.ui(13)).foregroundStyle(C.ink)
            .accessibilityLabel("\(Dates.WD[i]) 体重")
            #if os(iOS)
            .keyboardType(.decimalPad)
            #endif
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func heartRateCell(_ i: Int) -> some View {
        HStack(spacing: 3) {
            TextField("—", text: bind(\.rhr, i))
                .textFieldStyle(.plain).font(.ui(13)).foregroundStyle(C.ink)
                .accessibilityLabel("\(Dates.WD[i]) 静息心率，每分钟心跳次数")
                #if os(iOS)
                .keyboardType(.numberPad)
                #endif
                .frame(maxWidth: 44, alignment: .leading)
            Text("bpm").font(.ui(10)).foregroundStyle(C.ink3).fixedSize()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func bind(_ kp: WritableKeyPath<Sleep, [String]>, _ i: Int) -> Binding<String> {
        Binding(get: { store.peekWeek(mon).sleep[keyPath: kp][i] },
                set: { v in store.editWeek(mon) { $0.sleep[keyPath: kp][i] = v } })
    }
}

struct HabitsRight: View {
    @Environment(BujoStore.self) private var store
    @FocusState private var titleFocus: String?

    var body: some View {
        let mon = Dates.mondayOf(store.date), W = store.peekWeek(mon)
        VStack(alignment: .leading, spacing: 0) {
            PageHeader("lists", sub: "每周可以换；没做完的条目会自动带到下周")
            ForEach(W.lists) { l in
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        TextField("清单名", text: listTitle(mon, l.id))
                            .textFieldStyle(.plain).font(.hand(22)).foregroundStyle(C.ink)
                            .focused($titleFocus, equals: l.id)
                        XButton(help: "删除清单") {
                            let del = { store.editWeek(mon) { $0.lists.removeAll { $0.id == l.id } } }
                            if l.items.isEmpty { del() }
                            else { store.confirm = ConfirmRequest(title: "删除清单「\(l.title.isEmpty ? "未命名" : l.title)」？", action: del) }
                        }
                    }
                    .overlay(alignment: .bottom) { Rectangle().fill(C.ink).frame(height: 1.8) }
                    BulletList(ref: .wl(mon, l.id), placeholder: "")
                }
                .padding(.bottom, 14)
            }
            Button("+ 清单") {
                let l = WList()
                store.editWeek(mon) { $0.lists.append(l) }
                titleFocus = l.id
            }
            .buttonStyle(.pill)
            SectionTitle("thoughts & summary · 本周小结")
            GrowingEditor(text: Binding(get: { store.peekWeek(mon).thoughts }, set: { v in store.editWeek(mon) { $0.thoughts = v } }),
                          placeholder: "（可选）这周怎么样…", minHeight: 90, ruled: true)
        }
    }

    private func listTitle(_ mon: String, _ id: String) -> Binding<String> {
        Binding(get: { store.peekWeek(mon).lists.first { $0.id == id }?.title ?? "" },
                set: { v in store.editWeek(mon) { w in if let k = w.lists.firstIndex(where: { $0.id == id }) { w.lists[k].title = v } } })
    }
}
