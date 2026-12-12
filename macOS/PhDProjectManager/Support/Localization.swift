import SwiftUI

enum AppLanguage: String, CaseIterable {
    case english = "en"
    case simplifiedChinese = "zh-Hans"

    var name: String {
        switch self {
        case .english: "English"
        case .simplifiedChinese: "简体中文"
        }
    }

    var locale: Locale {
        switch self {
        case .english: Locale(identifier: "en_US")
        case .simplifiedChinese: Locale(identifier: "zh_CN")
        }
    }

    static var current: AppLanguage { LanguagePreferences.shared.language }

    fileprivate var bundle: Bundle {
        Self.bundles[self] ?? .main
    }

    private static let bundles = Dictionary(uniqueKeysWithValues: allCases.compactMap { language -> (AppLanguage, Bundle)? in
        guard let url = Bundle.main.url(forResource: language.rawValue, withExtension: "lproj"),
              let bundle = Bundle(url: url) else { return nil }
        return (language, bundle)
    })
}

@Observable
final class LanguagePreferences {
    static let shared = LanguagePreferences()
    private let defaults: UserDefaults

    var language: AppLanguage {
        didSet { defaults.set(language.rawValue, forKey: Keys.language) }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        language = defaults.string(forKey: Keys.language).flatMap(AppLanguage.init(rawValue:)) ?? .english
    }
}

enum L10n {
    /// Foundation and AppKit strings do not inherit the SwiftUI environment.
    static func text(_ value: String.LocalizationValue, language: AppLanguage = .current) -> String {
        String(localized: value, bundle: language.bundle, locale: language.locale)
    }
}

extension View {
    func appLanguage(_ preferences: LanguagePreferences = .shared) -> some View {
        modifier(AppLocale(preferences: preferences))
    }
}

private struct AppLocale: ViewModifier {
    let preferences: LanguagePreferences

    func body(content: Content) -> some View {
        content.environment(\.locale, preferences.language.locale)
    }
}
