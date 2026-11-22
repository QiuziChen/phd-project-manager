import Foundation
import SwiftData
import Testing
@testable import PhDProjectManager

@MainActor
struct ReviewNoteTests {
    let container: ModelContainer
    let context: ModelContext
    let week: DateInterval
    let month: DateInterval

    init() throws {
        container = try Persistence.makeInMemoryContainer()
        context = container.mainContext
        let day = DateComponents(calendar: Calendar.app, year: 2026, month: 11, day: 18).date!
        week = StatsPeriod.week.interval(containing: day)
        month = StatsPeriod.month.interval(containing: day)
    }

    private func count() throws -> Int {
        try context.fetchCount(FetchDescriptor<ReviewNote>())
    }

    @Test func emptyTextCreatesNothing() throws {
        #expect(ReviewNoteStore.save("  \n ", for: .week, in: week, context: context) == nil)
        #expect(try count() == 0)
    }

    @Test func saveCreatesThenUpdatesSameNote() throws {
        let t0 = Date(timeIntervalSince1970: 1_000)
        let first = try #require(ReviewNoteStore.save("第一版", for: .week, in: week, context: context, now: t0))
        #expect(first.periodStart == week.start)

        let t1 = Date(timeIntervalSince1970: 2_000)
        let second = ReviewNoteStore.save("第二版", for: .week, in: week, context: context, now: t1)
        #expect(second?.uid == first.uid)
        #expect(first.text == "第二版")
        #expect(first.updatedAt == t1)
        #expect(first.createdAt == t0)
        #expect(try count() == 1)

        // 内容不变不更新时间
        ReviewNoteStore.save("第二版", for: .week, in: week, context: context, now: Date(timeIntervalSince1970: 3_000))
        #expect(first.updatedAt == t1)
    }

    @Test func clearingTextDeletesNote() throws {
        ReviewNoteStore.save("要删掉", for: .week, in: week, context: context)
        #expect(try count() == 1)
        ReviewNoteStore.save("", for: .week, in: week, context: context)
        #expect(try count() == 0)
    }

    @Test func weekAndMonthNotesAreSeparate() throws {
        ReviewNoteStore.save("周", for: .week, in: week, context: context)
        ReviewNoteStore.save("月", for: .month, in: month, context: context)
        #expect(ReviewNoteStore.note(for: .week, in: week, context: context)?.text == "周")
        #expect(ReviewNoteStore.note(for: .month, in: month, context: context)?.text == "月")

        let nextWeek = StatsPeriod.week.interval(containing: week.end)
        #expect(ReviewNoteStore.note(for: .week, in: nextWeek, context: context) == nil)
    }

    @Test func templateAndSummary() throws {
        #expect(ReviewNoteStore.template(for: .week).contains("下周重点"))
        #expect(ReviewNoteStore.template(for: .month).contains("下月重点"))

        let stats = PeriodStats(tasks: [], blocks: [], interval: week,
                                next: StatsPeriod.week.interval(containing: week.end))
        let summary = ReviewNoteStore.summary(stats)
        #expect(summary.contains("完成 0 项"))
        #expect(!summary.contains("按时完成率"))   // 没有可评估任务时不写比率
    }
}
