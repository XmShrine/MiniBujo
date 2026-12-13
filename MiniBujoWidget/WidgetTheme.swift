import SwiftUI
import UIKit

/// 小组件侧的纸面配色与字体，与主 App 的 Theme.swift / Appearance.swift 保持一致。
struct WidgetTheme {
    let appearance: WidgetAppearance

    private static func dynamicColor(light: UInt32, dark: UInt32) -> Color {
        func comps(_ h: UInt32) -> (CGFloat, CGFloat, CGFloat) {
            (CGFloat((h >> 16) & 0xff) / 255, CGFloat((h >> 8) & 0xff) / 255, CGFloat(h & 0xff) / 255)
        }
        let (lr, lg, lb) = comps(light), (dr, dg, db) = comps(dark)
        return Color(uiColor: UIColor { t in
            t.userInterfaceStyle == .dark
                ? UIColor(red: dr, green: dg, blue: db, alpha: 1)
                : UIColor(red: lr, green: lg, blue: lb, alpha: 1)
        })
    }

    private var paletteColors: (paper: (UInt32, UInt32), line: (UInt32, UInt32), grid: (UInt32, UInt32)) {
        switch appearance.palette {
        case "cream": return ((0xfdf6e0, 0x2e2718), (0xded0ac, 0x4a4030), (0xdccfa9, 0x47402f))
        case "mint":  return ((0xf2f7ee, 0x232d24), (0xc9d6c2, 0x40503f), (0xc6d4bd, 0x3d4f3c))
        case "sky":   return ((0xeef4fb, 0x222c36), (0xc2d2e2, 0x3d4c5c), (0xbccfe0, 0x3a4a5a))
        case "rose":  return ((0xfbf1ee, 0x2e2326), (0xe0c8c0, 0x50403e), (0xdec4bb, 0x4e3e3c))
        default:      return ((0xfbfaf6, 0x22211f), (0xd9d4c9, 0x3a3834), (0xd6d1c5, 0x383631))
        }
    }

    var paper: Color { let p = paletteColors.paper; return Self.dynamicColor(light: p.0, dark: p.1) }
    var line: Color  { let p = paletteColors.line;  return Self.dynamicColor(light: p.0, dark: p.1) }
    var grid: Color  { let p = paletteColors.grid;  return Self.dynamicColor(light: p.0, dark: p.1) }

    var ink: Color  { Self.dynamicColor(light: 0x1e1e1c, dark: 0xecebe6) }
    var ink2: Color { Self.dynamicColor(light: 0x5d5b56, dark: 0xb5b2aa) }
    var ink3: Color { Self.dynamicColor(light: 0xa29f97, dark: 0x78756e) }

    static let red    = Color(red: 0xd9 / 255, green: 0x47 / 255, blue: 0x3b / 255)
    static let blue   = Color(red: 0x3b / 255, green: 0x63 / 255, blue: 0xc4 / 255)
    static let yellow = Color(red: 0xe6 / 255, green: 0xbe / 255, blue: 0x22 / 255)
    static let green  = Color(red: 0x3c / 255, green: 0x96 / 255, blue: 0x57 / 255)
    static let orange = Color(red: 0xe9 / 255, green: 0x8b / 255, blue: 0x2f / 255)

    static let allMoods = ["red", "orange", "yellow", "green", "blue"]

    static func moodColor(_ raw: String?) -> Color? {
        switch raw {
        case "red": red
        case "orange": orange
        case "yellow": yellow
        case "green": green
        case "blue": blue
        default: nil
        }
    }

    static func dotColor(_ raw: String?) -> Color? {
        raw == "red" ? red : raw == "blue" ? blue : nil
    }

    func hand(_ size: CGFloat) -> Font {
        switch appearance.font {
        case "rounded": .system(size: size, weight: .bold, design: .rounded)
        case "serif":   .system(size: size, weight: .bold, design: .serif)
        case "system":  .system(size: size, weight: .bold)
        case "mono":    .system(size: size, weight: .bold, design: .monospaced)
        default:        .custom("BradleyHandITCTT-Bold", fixedSize: size)
        }
    }

    func ui(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        let design: Font.Design = switch appearance.font {
        case "rounded": .rounded
        case "serif":   .serif
        case "mono":    .monospaced
        default:        .default
        }
        return .system(size: size, weight: weight, design: design)
    }
}

/// 还原手帐纸面底纹（点阵 / 横线 / 方格 / 空白）
struct WidgetPaperBackground: View {
    let theme: WidgetTheme

    var body: some View {
        Canvas { ctx, size in
            switch theme.appearance.paperForm {
            case "blank":
                break
            case "lines":
                let step: CGFloat = 22
                var y: CGFloat = 22
                while y < size.height {
                    ctx.fill(Path(CGRect(x: 0, y: y, width: size.width, height: 1)), with: .color(theme.grid.opacity(0.75)))
                    y += step
                }
            case "grid":
                let step: CGFloat = 16
                var x: CGFloat = 8
                while x < size.width {
                    ctx.fill(Path(CGRect(x: x, y: 0, width: 1, height: size.height)), with: .color(theme.grid.opacity(0.65)))
                    x += step
                }
                var y: CGFloat = 8
                while y < size.height {
                    ctx.fill(Path(CGRect(x: 0, y: y, width: size.width, height: 1)), with: .color(theme.grid.opacity(0.65)))
                    y += step
                }
            default: // dots
                let step: CGFloat = 16
                var y: CGFloat = 8
                while y < size.height {
                    var x: CGFloat = 8
                    while x < size.width {
                        ctx.fill(Path(ellipseIn: CGRect(x: x - 0.9, y: y - 0.9, width: 1.8, height: 1.8)), with: .color(theme.grid))
                        x += step
                    }
                    y += step
                }
            }
        }
        .background(theme.paper)
    }
}

/// 任务 / 事件 / 备注符号（与主 App BulletList.swift 保持一致）
struct WidgetSymView: View {
    let task: WidgetTask
    let sym: String
    let theme: WidgetTheme
    var size: CGFloat = 11

    var body: some View {
        Group {
            if task.t == "note" {
                Text("–").font(theme.hand(16)).foregroundStyle(theme.ink2)
            } else if task.t == "event" {
                Circle()
                    .fill(task.s == "done" ? theme.ink : .clear)
                    .overlay(Circle().stroke(theme.ink, lineWidth: 1.5))
                    .frame(width: size - 1, height: size - 1)
            } else if task.s == "migrated" {
                Text(">").font(theme.hand(16)).foregroundStyle(theme.ink)
            } else if sym == "dot" {
                let ch = ["open": "•", "started": "/", "done": "×", "cancelled": "•"][task.s] ?? "•"
                Text(ch).font(theme.hand(16)).foregroundStyle(theme.ink)
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius: 2).fill(task.s == "done" ? theme.ink : .clear)
                    if task.s == "started" {
                        Path { p in
                            p.move(to: .zero)
                            p.addLine(to: CGPoint(x: size, y: 0))
                            p.addLine(to: CGPoint(x: 0, y: size))
                            p.closeSubpath()
                        }
                        .fill(theme.ink)
                        .clipShape(RoundedRectangle(cornerRadius: 2))
                    }
                    RoundedRectangle(cornerRadius: 2).stroke(theme.ink, lineWidth: 1.5)
                }
                .frame(width: size, height: size)
                .opacity(task.s == "cancelled" ? 0.45 : 1)
            }
        }
        .frame(width: 15, height: 16)
    }
}
