import AppKit
import SwiftUI
import Testing
@testable import PhDProjectManager

struct LocalizationTests {
    @Test func languageChoiceSurvivesRelaunch() throws {
        let suite = "PhDProjectManagerTests.language.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let preferences = LanguagePreferences(defaults: defaults)
        #expect(preferences.language == .english)
        preferences.language = .simplifiedChinese
        #expect(LanguagePreferences(defaults: defaults).language == .simplifiedChinese)
        defaults.set("unknown", forKey: Keys.language)
        #expect(LanguagePreferences(defaults: defaults).language == .english)
    }

    @MainActor @Test func openViewChangesLanguageWithoutRecreation() async throws {
        let suite = "PhDProjectManagerTests.view.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let preferences = LanguagePreferences(defaults: defaults)
        let view = NSHostingView(rootView: Text("Daily Report").fixedSize().appLanguage(preferences))

        func expectedWidth(_ translation: String, in language: AppLanguage) -> CGFloat {
            NSHostingView(rootView: Text(verbatim: translation).fixedSize()
                .environment(\.locale, language.locale)).fittingSize.width
        }

        let english = expectedWidth("Daily Report", in: .english)
        let chinese = expectedWidth("每日汇报", in: .simplifiedChinese)
        try #require(english != chinese)
        #expect(view.fittingSize.width == english)
        preferences.language = .simplifiedChinese
        for _ in 0..<20 where view.fittingSize.width != chinese {
            try await Task.sleep(for: .milliseconds(25))
        }
        #expect(view.fittingSize.width == chinese)
        preferences.language = .english
        for _ in 0..<20 where view.fittingSize.width != english {
            try await Task.sleep(for: .milliseconds(25))
        }
        #expect(view.fittingSize.width == english)
    }

    @Test func stringsAndDatesUseTheSelectedLanguage() throws {
        let title = "User's Seminar 研讨会"
        #expect(L10n.text("Daily Report", language: .simplifiedChinese) == "每日汇报")
        #expect(L10n.text("Daily Report", language: .english) == "Daily Report")
        let reminder = L10n.text("Time is up: \(title)", language: .simplifiedChinese)
        #expect(reminder.contains(title) && !reminder.contains("Time is up"))
        let date = try #require(Calendar.app.date(from: DateComponents(year: 2026, month: 12, day: 11)))
        #expect(Fmt.fullDay(date, language: .simplifiedChinese).contains("2026年12月11日"))
        #expect(Fmt.fullDay(date, language: .english).contains("December 11, 2026"))
    }
}
