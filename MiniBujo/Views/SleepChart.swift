import SwiftUI

/// 同一行按前晚到当日下午排列。按分钟合并相交时段，保留清醒间隔。
struct SleepDay {
    var ranges: [Range<Int>] = []
    var points: [Int] = []
    var minutes: Int { ranges.reduce(0) { $0 + $1.count } }

    init(_ sleep: Sleep, _ day: Int) {
        func time(_ text: String) -> Int? {
            let parts = text.split(separator: ":", omittingEmptySubsequences: false)
            guard parts.count == 2, let h = Int(parts[0]), let m = Int(parts[1]),
                  (0..<24).contains(h), (0..<60).contains(m) else { return nil }
            return h * 60 + m
        }
        var pieces: [Range<Int>] = []
        func record(_ bed: String, _ wake: String) {
            let start = time(bed), end = time(wake)
            guard let b = start, let w = end, b != w else {
                if let t = start ?? end { points.append(t < 1080 ? t + 1440 : t) }
                return
            }
            if b < w { pieces.append(b..<w) }
            else {
                pieces.append(b..<1440)
                if w > 0 { pieces.append(0..<w) }
            }
        }
        record(sleep.bed[day], sleep.wake[day])
        for part in sleep.segments[day] { record(part.bed, part.wake) }
        for part in pieces.sorted(by: { $0.lowerBound < $1.lowerBound }) {
            if let last = ranges.last, last.upperBound >= part.lowerBound {
                ranges[ranges.count - 1] = last.lowerBound..<max(last.upperBound, part.upperBound)
            } else { ranges.append(part) }
        }
        // 午夜两侧连续的片段合成一条，避免跨日断开。
        if ranges.count > 1, ranges.first?.lowerBound == 0, ranges.last?.upperBound == 1440 {
            let first = ranges.removeFirst()
            let last = ranges.removeLast()
            ranges.append(last.lowerBound..<(1440 + first.upperBound))
        }
        ranges = ranges.map { r in
            r.lowerBound < 1080 && r.upperBound < 1440
                ? (r.lowerBound + 1440)..<(r.upperBound + 1440) : r
        }.sorted { $0.lowerBound < $1.lowerBound }
    }
}

/// 坐标和网页版 sleepSVG() 一样按 320 宽算，再整体缩放。
struct SleepModel {
    let days: [SleepDay]
    let wt: [Double?]
    let tv: [Double], wv: [Double]
    let Wd: Double = 320, L: Double = 38, R: Double = 30
    var slot: Double { (Wd - L - R) / 7 }
    var SH: Double { tv.isEmpty ? 0 : 150 }
    var WH: Double { wv.isEmpty ? 0 : 72 }
    var gap: Double { SH > 0 && WH > 0 ? 16 : 0 }
    var H: Double { 8 + SH + gap + WH + 18 }
    var isEmpty: Bool { tv.isEmpty && wv.isEmpty }
    func x(_ i: Int) -> Double { L + (Double(i) + 0.5) * slot }

    init(_ s: Sleep) {
        days = (0..<7).map { SleepDay(s, $0) }
        wt = s.wt.map { Double($0.trimmingCharacters(in: .whitespaces)) }
        tv = days.flatMap { day in
            (day.points + day.ranges.flatMap { [$0.lowerBound, $0.upperBound] }).map { Double($0) / 60 }
        }
        wv = wt.compactMap { $0 }
    }

    static func fmt(_ v: Double) -> String {
        let r = (v * 10).rounded() / 10
        return r == r.rounded() ? String(Int(r)) : String(format: "%.1f", r)
    }
}

struct SleepChart: View {
    let sleep: Sleep

    var body: some View {
        let m = SleepModel(sleep)
        let heart = RestingHeartRateModel(sleep.rhr)
        if m.isEmpty && heart.isEmpty {
            Hint("填入睡、起床时间、体重或静息心率后，这里会画出对应图表。")
        } else {
            VStack(alignment: .leading, spacing: 4) {
                if !m.isEmpty {
                    Canvas { ctx, size in draw(m, in: &ctx, k: size.width / m.Wd) }
                        .aspectRatio(m.Wd / m.H, contentMode: .fit)
                        .padding(.top, 8)
                    HStack(spacing: 14) {
                        HStack(spacing: 5) {
                            Canvas { ctx, size in
                                let r = CGRect(origin: .zero, size: size).insetBy(dx: 0.75, dy: 0.75)
                                hatch(&ctx, r, k: 1)
                                ctx.stroke(Path(r), with: .color(C.ink), lineWidth: 1.5)
                            }
                            .frame(width: 10, height: 12)
                            Text("入睡 → 起床")
                        }
                        HStack(spacing: 5) {
                            Rectangle().fill(C.red).frame(width: 18, height: 2)
                            Text("体重")
                        }
                    }
                    .font(.ui(12)).foregroundStyle(C.ink2)
                }
                if !heart.isEmpty {
                    RestingHeartRateChart(model: heart)
                        .padding(.top, m.isEmpty ? 8 : 16)
                }
            }
        }
    }

    private func hatch(_ ctx: inout GraphicsContext, _ r: CGRect, k: CGFloat) {
        ctx.drawLayer { l in
            l.clip(to: Path(r))
            var p = Path()
            var x = r.minX - r.height
            while x < r.maxX {
                p.move(to: .init(x: x, y: r.maxY)); p.addLine(to: .init(x: x + r.height, y: r.minY))
                x += 5 * k
            }
            l.stroke(p, with: .color(C.ink), lineWidth: 1.2 * k)
        }
    }

    private func draw(_ m: SleepModel, in ctx: inout GraphicsContext, k: CGFloat) {
        func P(_ x: Double, _ y: Double) -> CGPoint { .init(x: x * k, y: y * k) }
        func label(_ s: String, _ x: Double, _ y: Double, _ anchor: UnitPoint, color: Color = C.ink3, bold: Bool = false) {
            ctx.draw(Text(s).font(.system(size: 10 * k, weight: bold ? .semibold : .regular)).foregroundStyle(color),
                     at: P(x, y - 3.5), anchor: anchor)
        }
        func hline(_ y: Double) {
            var p = Path(); p.move(to: P(m.L, y)); p.addLine(to: P(m.Wd - m.R, y))
            ctx.stroke(p, with: .color(C.line), lineWidth: 1)
        }

        for i in 0..<7 { label(Dates.WD[i], m.x(i), m.H - 4, .center) }

        if m.SH > 0 {
            let T = 8.0, ih = m.SH - 14
            let lo = (m.tv.min()!).rounded(.down)
            let span = max((m.tv.max()!).rounded(.up) - lo, 2)
            func y(_ v: Double) -> Double { T + (v - lo) / span * ih }
            let step = span > 10 ? 3.0 : span > 5 ? 2 : 1
            var t = lo
            while t <= lo + span {
                hline(y(t))
                label("\(Int(t) % 24):00", m.L - 5, y(t) + 3.5, .trailing)
                t += step
            }
            let bw = m.slot * 0.5
            for i in 0..<7 {
                let day = m.days[i]
                for range in day.ranges {
                    let b = Double(range.lowerBound) / 60, w = Double(range.upperBound) / 60
                    let r = CGRect(x: (m.x(i) - bw / 2) * k, y: y(b) * k, width: bw * k, height: (y(w) - y(b)) * k)
                    hatch(&ctx, r, k: k)
                    ctx.stroke(Path(roundedRect: r, cornerRadius: 1.5 * k), with: .color(C.ink), lineWidth: 1.5 * k)
                }
                if day.minutes > 0 {
                    ctx.draw(Text(SleepModel.fmt(Double(day.minutes) / 60) + "h").font(.system(size: 10 * k, weight: .semibold)).foregroundStyle(C.ink2),
                             at: P(m.x(i), T + ih + 8), anchor: .center)
                }
                for point in day.points {
                    let v = Double(point) / 60
                    let c = Path(ellipseIn: CGRect(x: (m.x(i) - 3) * k, y: (y(v) - 3) * k, width: 6 * k, height: 6 * k))
                    ctx.fill(c, with: .color(C.paper))
                    ctx.stroke(c, with: .color(C.ink), lineWidth: 1.6 * k)
                }
            }
        }

        if m.WH > 0 {
            let T = 8 + m.SH + m.gap, lo = m.wv.min()!, hi = m.wv.max()!, pad = max((hi - lo) * 0.15, 0.3)
            func y(_ v: Double) -> Double { T + 16 + (hi + pad - v) / (hi - lo + 2 * pad) * (m.WH - 22) }
            hline(T)
            label("体重", m.L - 5, T + 11, .trailing, bold: true)
            var path = Path(), pen = false
            for (i, v) in m.wt.enumerated() {
                guard let v else { pen = false; continue }
                if pen { path.addLine(to: P(m.x(i), y(v))) } else { path.move(to: P(m.x(i), y(v))) }
                pen = true
            }
            ctx.stroke(path, with: .color(C.red), style: StrokeStyle(lineWidth: 1.8 * k, lineCap: .round, lineJoin: .round))
            for (i, v) in m.wt.enumerated() {
                guard let v else { continue }
                let c = Path(ellipseIn: CGRect(x: (m.x(i) - 2.6) * k, y: (y(v) - 2.6) * k, width: 5.2 * k, height: 5.2 * k))
                ctx.fill(c, with: .color(C.paper))
                ctx.stroke(c, with: .color(C.red), lineWidth: 1.6 * k)
                label(SleepModel.fmt(v), m.x(i), y(v) - 6, .center, color: C.red)
            }
        }
    }
}

/// 独立的 bpm 轴；空白、非正整数和非数字不参与绘图，缺测日不连线。
struct RestingHeartRateModel {
    let values: [Double?]
    let lower: Double
    let step: Double
    var upper: Double { lower + 4 * step }
    var isEmpty: Bool { values.allSatisfy { $0 == nil } }

    init(_ raw: [String]) {
        values = Week.seven(raw).map {
            let text = $0.trimmingCharacters(in: .whitespacesAndNewlines)
            guard text.range(of: "^[0-9]{1,3}$", options: .regularExpression) != nil,
                  let value = Double(text), value > 0 else { return nil }
            return value
        }
        let valid = values.compactMap { $0 }
        let lo = valid.min() ?? 60, hi = valid.max() ?? 60
        step = max(5, ceil((hi - lo + 10) / 20) * 5)
        lower = max(0, floor(((lo + hi) / 2 - 2 * step) / 5) * 5)
    }
}

private struct RestingHeartRateChart: View {
    let model: RestingHeartRateModel

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("静息心率 · bpm").font(.ui(12, .medium)).foregroundStyle(C.ink2)
            Canvas { ctx, size in
                let k = size.width / 320
                func point(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: x * k, y: y * k) }
                func x(_ i: Int) -> Double { 38 + (Double(i) + 0.5) * 36 }
                func y(_ value: Double) -> Double { 18 + (model.upper - value) / (model.upper - model.lower) * 76 }
                func label(_ text: String, _ x: Double, _ y: Double, anchor: UnitPoint = .center, color: Color = C.ink3) {
                    ctx.draw(Text(text).font(.system(size: 10 * k)).foregroundStyle(color), at: point(x, y), anchor: anchor)
                }
                for tick in 0...4 {
                    let value = model.lower + Double(tick) * model.step
                    var line = Path()
                    line.move(to: point(38, y(value)))
                    line.addLine(to: point(290, y(value)))
                    ctx.stroke(line, with: .color(C.line), lineWidth: 1)
                    label(String(Int(value)), 33, y(value), anchor: .trailing)
                }
                var line = Path(), pen = false
                for (i, value) in model.values.enumerated() {
                    guard let value else { pen = false; continue }
                    if pen { line.addLine(to: point(x(i), y(value))) }
                    else { line.move(to: point(x(i), y(value))) }
                    pen = true
                }
                ctx.stroke(line, with: .color(C.blue), style: StrokeStyle(lineWidth: 1.8 * k, lineCap: .round, lineJoin: .round))
                for (i, value) in model.values.enumerated() {
                    label(Dates.WD[i], x(i), 113)
                    guard let value else { continue }
                    let circle = Path(ellipseIn: CGRect(x: (x(i) - 2.6) * k, y: (y(value) - 2.6) * k, width: 5.2 * k, height: 5.2 * k))
                    ctx.fill(circle, with: .color(C.paper))
                    ctx.stroke(circle, with: .color(C.blue), lineWidth: 1.6 * k)
                    label(String(Int(value)), x(i), y(value) - 10, color: C.blue)
                }
            }
            .aspectRatio(320.0 / 124, contentMode: .fit)
            .accessibilityLabel("静息心率，每分钟心跳次数")
            .accessibilityValue(model.values.enumerated().compactMap { i, value in
                value.map { "\(Dates.WD[i]) \(Int($0))" }
            }.joined(separator: "，"))
        }
    }
}
