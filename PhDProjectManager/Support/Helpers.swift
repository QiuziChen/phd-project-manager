import SwiftUI
import AppKit

enum Palette {
    static let colors = ["#5B8DEF", "#E8735A", "#4CB782", "#B07CE8", "#E8B04B", "#4BB5C9", "#E86A9A", "#8A94A6"]
    static let neutral = "#8A94A6"
}

/// 图表配色：浅色 / 深色模式各自选定的色阶（已用 dataviz 校验脚本检查色盲区分度）
enum ChartPalette {
    static let planned = Color(light: "#2a78d6", dark: "#3987e5")   // 蓝
    static let actual = Color(light: "#1baf7a", dark: "#199e70")    // 青绿
}

extension Color {
    /// 随系统外观切换的颜色
    init(light: String, dark: String) {
        let lightColor = NSColor(Color(hex: light))
        let darkColor = NSColor(Color(hex: dark))
        self.init(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? darkColor : lightColor
        })
    }

    init(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("#") { s.removeFirst() }
        var value: UInt64 = 0
        Scanner(string: s).scanHexInt64(&value)
        self.init(
            .sRGB,
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255,
            opacity: 1
        )
    }
}

extension Calendar {
    /// 周一为一周第一天
    static var app: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.locale = Locale(identifier: "zh_CN")
        c.timeZone = .current
        c.firstWeekday = 2
        return c
    }

    /// 两个日期相差的自然日数（to 晚于 from 为正）
    func daysBetween(_ from: Date, _ to: Date) -> Int {
        dateComponents([.day], from: startOfDay(for: from), to: startOfDay(for: to)).day ?? 0
    }

    func startOfWeek(for date: Date) -> Date {
        let comps = dateComponents([.yearForWeekOfYear, .weekOfYear], from: date)
        return self.date(from: comps) ?? startOfDay(for: date)
    }
}

extension Date {
    func roundedUp(toMinutes m: Int) -> Date {
        let step = Double(m * 60)
        let t = (timeIntervalSinceReferenceDate / step).rounded(.up) * step
        return Date(timeIntervalSinceReferenceDate: t)
    }
}

enum Fmt {
    private static func formatter(_ format: String) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = format
        return f
    }

    private static let timeF = formatter("HH:mm")
    private static let dayF = formatter("M月d日 EEE")
    private static let dayTimeF = formatter("M月d日 HH:mm")
    private static let weekdayF = formatter("EEE")
    private static let dayNumF = formatter("d")
    private static let fullDayF = formatter("yyyy年M月d日 EEEE")
    private static let monthDayF = formatter("M月d日")

    static func time(_ d: Date) -> String { timeF.string(from: d) }
    static func day(_ d: Date) -> String { dayF.string(from: d) }
    static func dayTime(_ d: Date) -> String { dayTimeF.string(from: d) }
    static func weekday(_ d: Date) -> String { weekdayF.string(from: d) }
    static func dayNumber(_ d: Date) -> String { dayNumF.string(from: d) }
    static func fullDay(_ d: Date) -> String { fullDayF.string(from: d) }
    static func monthDay(_ d: Date) -> String { monthDayF.string(from: d) }

    /// 时间段：同一天 "14:00–15:30"，跨天 "11月22日 22:00 – 11月23日 01:00"
    static func range(_ s: Date, _ e: Date) -> String {
        if Calendar.app.isDate(s, inSameDayAs: e) {
            return "\(time(s))–\(time(e))"
        }
        return "\(dayTime(s)) – \(dayTime(e))"
    }

    static func minutes(_ m: Int) -> String {
        let h = m / 60, r = m % 60
        if h == 0 { return "\(r) 分钟" }
        if r == 0 { return "\(h) 小时" }
        return "\(h) 小时 \(r) 分"
    }

    static func duration(_ t: TimeInterval) -> String {
        minutes(Int((t / 60).rounded()))
    }
}
