import SwiftUI
import AppKit

enum Palette {
    /// Project colors, stored as their light-mode step. This order passes the dataviz color-vision checks
    /// in light and dark mode. Orange and red are left out: they mean "awaiting review" and "overdue".
    static let colors = ["#2a78d6", "#1baf7a", "#eda100", "#e87ba4", "#008300", "#6250d6"]
    static let neutral = "#8A94A6"

    private static let darkSteps: [String: String] = [
        "#2a78d6": "#3987e5", "#1baf7a": "#199e70", "#eda100": "#c98500",
        "#e87ba4": "#d55181", "#008300": "#0ca30c", "#6250d6": "#9085e9",
    ]

    /// A project color that switches to its dark-mode step automatically.
    static func color(_ hex: String) -> Color {
        let key = hex.lowercased()
        if let dark = darkSteps[key] { return Color(light: key, dark: dark) }
        return Color(hex: hex)
    }

    /// Colors from the first palette, mapped to the nearest validated hue.
    private static let legacy: [String: String] = [
        "#5b8def": "#2a78d6", "#e8735a": "#e87ba4", "#4cb782": "#1baf7a", "#b07ce8": "#6250d6",
        "#e8b04b": "#eda100", "#4bb5c9": "#1baf7a", "#e86a9a": "#e87ba4",
    ]

    /// New colors for projects in display order: palette colors are kept; anything else moves to its
    /// nearest validated hue, or to the first unused palette color when that hue is already taken.
    static func migrated(_ hexes: [String]) -> [String] {
        var used = Set(hexes.map { $0.lowercased() }.filter { colors.contains($0) })
        return hexes.map { hex in
            let key = hex.lowercased()
            if colors.contains(key) { return key }
            var choice = legacy[key] ?? colors[0]
            if used.contains(choice), let free = colors.first(where: { !used.contains($0) }) { choice = free }
            used.insert(choice)
            return choice
        }
    }
}

/// Chart colors adapt to the system appearance.
enum ChartPalette {
    static let planned = Color(light: "#2a78d6", dark: "#3987e5")   // Blue.
    static let actual = Color(light: "#1baf7a", dark: "#199e70")    // Teal.
}

extension Color {
    /// Resolve colors against the system appearance.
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
    /// Reporting weeks and saved review notes always start on Monday.
    static var app: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.locale = Locale(identifier: "en_US_POSIX")
        c.timeZone = .current
        c.firstWeekday = 2
        return c
    }

    /// Number of calendar days between dates.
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
    private struct DateLabel {
        let english: DateFormatter
        let chinese: DateFormatter

        init(_ englishPattern: String, _ chinesePattern: String) {
            func make(_ pattern: String, language: AppLanguage) -> DateFormatter {
                let formatter = DateFormatter()
                formatter.locale = language.locale
                formatter.dateFormat = pattern
                return formatter
            }
            english = make(englishPattern, language: .english)
            chinese = make(chinesePattern, language: .simplifiedChinese)
        }

        func string(_ date: Date, language: AppLanguage = .current) -> String {
            switch language {
            case .english: english.string(from: date)
            case .simplifiedChinese: chinese.string(from: date)
            }
        }
    }

    private static let timeLabel = DateLabel("HH:mm", "HH:mm")
    private static let dayLabel = DateLabel("EEE, MMM d", "M月d日 EEE")
    private static let dayTimeLabel = DateLabel("MMM d, HH:mm", "M月d日 HH:mm")
    private static let weekdayLabel = DateLabel("EEE", "EEE")
    private static let dayNumberLabel = DateLabel("d", "d")
    private static let fullDayLabel = DateLabel("EEEE, MMMM d, yyyy", "yyyy年M月d日 EEEE")
    private static let monthDayLabel = DateLabel("MMM d", "M月d日")
    private static let monthYearLabel = DateLabel("MMMM yyyy", "yyyy年M月")

    static func weekRange(starting start: Date) -> String {
        let end = Calendar.app.date(byAdding: .day, value: 6, to: start) ?? start
        return "\(monthDay(start)) – \(monthDay(end))"
    }

    static func time(_ d: Date) -> String { timeLabel.string(d) }
    static func day(_ d: Date) -> String { dayLabel.string(d) }
    static func dayTime(_ d: Date) -> String { dayTimeLabel.string(d) }
    static func weekday(_ d: Date) -> String { weekdayLabel.string(d) }
    static func dayNumber(_ d: Date) -> String { dayNumberLabel.string(d) }
    static func fullDay(_ d: Date, language: AppLanguage = .current) -> String { fullDayLabel.string(d, language: language) }
    static func monthDay(_ d: Date) -> String { monthDayLabel.string(d) }
    static func monthYear(_ d: Date, language: AppLanguage = .current) -> String { monthYearLabel.string(d, language: language) }

    /// Include dates when an interval crosses midnight.
    static func range(_ s: Date, _ e: Date) -> String {
        if Calendar.app.isDate(s, inSameDayAs: e) {
            return "\(time(s))–\(time(e))"
        }
        return "\(dayTime(s)) – \(dayTime(e))"
    }

    static func minutes(_ m: Int) -> String {
        let h = m / 60, r = m % 60
        if h == 0 { return L10n.text("\(r) min") }
        if r == 0 { return L10n.text("\(h) hr") }
        return L10n.text("\(h) hr \(r) min")
    }

    static func duration(_ t: TimeInterval) -> String {
        minutes(Int((t / 60).rounded()))
    }
}


// MARK: - Type scale

/// SwiftUI's dynamic type does not resize fonts on macOS, so the app scales its own type.
enum TextSize: String, CaseIterable, Identifiable {
    case standard, large, extraLarge
    var id: Self { self }

    var title: String {
        switch self {
        case .standard: return L10n.text("Standard")
        case .large: return L10n.text("Large")
        case .extraLarge: return L10n.text("Extra Large")
        }
    }

    var scale: CGFloat {
        switch self {
        case .standard: return 1.05
        case .large: return 1.15
        case .extraLarge: return 1.3
        }
    }

    static var current: TextSize {
        TextSize(rawValue: UserDefaults.standard.string(forKey: Keys.textSize) ?? "") ?? .large
    }
}

extension Font {
    /// A system font scaled by the Text Size setting. Base sizes are one point above macOS defaults.
    static func app(size: CGFloat, weight: Font.Weight = .regular, design: Font.Design = .default) -> Font {
        .system(size: (size * TextSize.current.scale).rounded(), weight: weight, design: design)
    }

    static var appLargeTitle: Font { .app(size: 28, weight: .bold) }
    static var appTitle: Font { .app(size: 24) }
    static var appTitle2: Font { .app(size: 19) }
    static var appTitle3: Font { .app(size: 16) }
    static var appHeadline: Font { .app(size: 14, weight: .semibold) }
    static var appBody: Font { .app(size: 14) }
    static var appCallout: Font { .app(size: 13) }
    static var appSubheadline: Font { .app(size: 12) }
    static var appFootnote: Font { .app(size: 11) }
    static var appCaption: Font { .app(size: 11) }

    /// Sidebar rows: the system sidebar style ignores the inherited font, so rows set it explicitly.
    static var appSidebar: Font { .app(size: 15) }
    static var appSidebarTitle: Font { .system(size: (17 * TextSize.current.scale).rounded() - 1) }
    static var appSidebarHeader: Font { .app(size: 12, weight: .semibold) }
}
