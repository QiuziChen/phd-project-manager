using PhDProjectManager.Core;

internal static class Program
{
    // Use local midnights for reporting and absolute times for durations, like the desktop client.
    private static readonly DateTimeOffset Midnight = new(new DateTime(2026, 1, 16, 0, 0, 0, DateTimeKind.Local));
    private static readonly DateTimeOffset Now = Midnight.AddHours(12);
    private sealed class FixedClock : TimeProvider
    {
        public override DateTimeOffset GetUtcNow() => Now.ToUniversalTime();
    }

    private static void Main()
    {
        StorageTests.Run();
        ProjectOrderTests.Run();
        CheckReviewRules();
        CheckCalendarLayout();
        MonthTests.Run();
        var path = Path.Combine(Path.GetTempPath(), "phd-pm-tests-" + Guid.NewGuid().ToString("N"), "data.db");
        try
        {
            long projectId, workId;
            using (var store = new PlannerStore(path, new FixedClock()))
            {
                var project = store.SaveProject(null, "Research", "  R  ");
                var milestone = store.SaveMilestone(null, project, "Submission");
                var task = store.SaveTask(null, milestone, "Paper", 70, Now.Date, "First draft");
                var work = store.SaveEvent(null, null, "Personal note", Midnight.AddHours(-1), Midnight.AddMinutes(30));
                Assert(store.Read().Events.Single().Title == "Personal note", "standalone title");

                store.SaveEvent(work, task, "", Midnight.AddHours(-1), Midnight.AddMinutes(30));
                var future = store.SaveEvent(null, task, "", Now.AddHours(1), Now.AddHours(2));
                var past = store.SaveEvent(null, task, "", Now.AddHours(-3), Now.AddHours(-2));
                store.RecordWork(work, Midnight.AddMinutes(-30), Midnight.AddMinutes(20), "  Submitted  ", true);

                var snapshot = store.Read();
                var eventById = snapshot.Events.ToDictionary(e => e.Id);
                Assert(snapshot.Tasks.Single().CompletedAt == Midnight.AddMinutes(20), "completion uses actual end");
                Assert(snapshot.Tasks.Single().EstimatedMinutes == 70, "estimate independent of event duration");
                Assert(eventById[work].Title == "R · Paper" && eventById[work].Note == "Submitted", "linked event title and progress");
                Assert(eventById[future].Status == EventStatus.Cancelled && eventById[past].Status == EventStatus.Planned,
                    "only future work cancelled");
                Reject(() => store.SaveEvent(null, task, "", Now, Now.AddHours(1)), "scheduling a completed task");
                Reject(() => store.DeleteEvent(work), "deleting recorded work");
                Reject(() => store.SaveEvent(past, null, "New", Now, Now.AddHours(1)), "editing a completed task's plan");
                var before = snapshot.Stats(Midnight.AddDays(-1), Midnight);
                var after = snapshot.Stats(Midnight, Now);
                Assert(before.Actual.TotalMinutes == 30 && after.Actual.TotalMinutes == 20, "actual interval clipped to each day");
                Assert(before.Planned.TotalMinutes == 60 && after.Planned.TotalMinutes == 90, "planned interval clipping");
                Assert(after.Completed == 1 && after.OnTime == 1 && after.Rated == 1, "calendar-day due date");
                store.SetTaskCompleted(task, true);
                Assert(store.Read().Tasks.Single().CompletedAt == Midnight.AddMinutes(20), "retry preserves completion time");
                store.SetTaskCompleted(task, false);
                Assert(store.Read().Events.Single(e => e.Id == future).Status == EventStatus.Planned, "future work reopened");
                store.Skip(past);
                Assert(store.Read().Events.Single(e => e.Id == past).ActualStart == null, "skipped time is zero");

                var independent = store.SaveEvent(null, null, "Teaching", Now.AddHours(-1), Now);
                Reject(() => store.RecordWork(independent, Now.AddMinutes(-15), Now, "", true), "standalone completion");
                Reject(() => store.RecordWork(independent, Now, Now.AddMinutes(2), "", false), "future work");
                store.RecordWork(independent, Now.AddMinutes(-15), Now, "Office hours", false);
                Reject(() => store.Skip(independent), "duplicate response");
                Assert(store.Read().Stats(Midnight, Now).Standalone.TotalMinutes == 15, "standalone contribution");
                store.SetReview("week", new DateOnly(2026, 1, 12), "回顾");
                store.SetSetting("language", "zh-Hans");
                projectId = project;
                workId = independent;
            }
            using (var store = new PlannerStore(path, new FixedClock()))
            {
                Assert(store.GetSetting("language") == "zh-Hans", "language survives restart");
                Assert(store.GetReview("week", new DateOnly(2026, 1, 12)) == "回顾", "review survives restart");
                store.SetReview("week", new DateOnly(2026, 1, 12), " ");
                Assert(store.GetReview("week", new DateOnly(2026, 1, 12)) == "", "empty review removed");
                Assert(store.Read().Events.Count == 4, "events survive restart");
                store.DeleteProject(projectId);
                var snapshot = store.Read();
                Assert(snapshot.Milestones.Count == 0 && snapshot.Tasks.Count == 0, "project deletion cascades");
                Assert(snapshot.Events.Single().Id == workId, "standalone work survives project deletion");
            }
            Console.WriteLine("All Windows planner core checks passed.");
        }
        finally
        {
            var testDirectory = Path.GetDirectoryName(path)!;
            if (Directory.Exists(testDirectory)) Directory.Delete(testDirectory, recursive: true);
        }
    }

    private static void CheckReviewRules()
    {
        using var store = new PlannerStore(":memory:", new FixedClock());
        var project = store.SaveProject(null, "Research", "");
        var milestone = store.SaveMilestone(null, project, "Submission");
        var task = store.SaveTask(null, milestone, "Paper", 60, null, "");
        foreach (var start in new[] { Now.AddHours(1), Now })
        {
            var id = store.SaveEvent(null, task, "", start, start.AddHours(1));
            Reject(() => store.RecordWork(id, Now.AddMinutes(-10), Now, "", true), "logging an unstarted event");
            Reject(() => store.Skip(id), "skipping an unstarted event");
            var snapshot = store.Read();
            var entry = snapshot.Events.Single(e => e.Id == id);
            Assert(!entry.CanReviewAt(Now) && entry.Status == EventStatus.Planned && entry.ActualStart == null &&
                snapshot.Tasks.Single().CompletedAt == null, "rejecting an early review preserves the event and task");
        }

        var running = store.SaveEvent(null, task, "", Now.AddMinutes(-15), Now.AddHours(1));
        var stopped = store.SaveEvent(null, null, "Meeting", Now.AddMinutes(-20), Now.AddMinutes(30));
        Assert(store.Read().Events.Single(e => e.Id == running).CanReviewAt(Now), "a running event is reviewable");
        store.RecordWork(running, Now.AddMinutes(-15), Now, "", false);
        store.Skip(stopped);
        var reviewed = store.Read().Events.Where(e => e.Id == running || e.Id == stopped).ToArray();
        Assert(reviewed.All(e => !e.CanReviewAt(Now)) && reviewed.Single(e => e.Id == running).ActualEnd == Now &&
            reviewed.Single(e => e.Id == stopped).Status == EventStatus.Skipped, "reviewing before the planned end");
    }

    private static void CheckCalendarLayout()
    {
        static PlannerEvent Entry(long id, int start, int end, EventStatus status = EventStatus.Planned) =>
            new(id, null, "Event", Midnight.AddMinutes(start), Midnight.AddMinutes(end), status, null, null, "");

        var clipped = CalendarLayout.Arrange([
            Entry(1, -60, 0), Entry(2, -60, 30, EventStatus.Completed), Entry(3, 60, 90, EventStatus.Cancelled),
            Entry(4, 1410, 1440), Entry(5, 2850, 2910), Entry(6, 3240, 5000), Entry(7, 4320, 4400)
        ], Midnight.Date, 3);
        Assert(clipped.Select(s => (s.Event.Id, s.DayIndex, s.StartMinute, s.EndMinute)).SequenceEqual([
            (2L, 0, 0d, 30d), (4L, 0, 1410d, 1440d), (5L, 1, 1410d, 1440d),
            (5L, 2, 0d, 30d), (6L, 2, 360d, 1440d)
        ]), "days are clipped at local midnight, excluding cancelled and out-of-range events");

        var overnight = Entry(8, 23 * 60, 26 * 60);
        var week = CalendarLayout.Arrange([overnight], Midnight.Date, 7, 26);
        Assert(week.Select(s => s.TimeLabel).SequenceEqual(["23:00–24:00", "00:00–02:00"]) &&
            week.Select(s => s.StartLabel).SequenceEqual(["23:00", "00:00"]) &&
            week.All(s => s.Event == overnight), "overnight labels reflect each segment but preserve event details");
        var nextDay = Midnight.Date.AddDays(1);
        Assert(CalendarLayout.Arrange([overnight], nextDay, 1).Single().TimeLabel == "00:00–02:00" &&
            CalendarLayout.Arrange([Entry(9, -60, 2880)], nextDay, 1).Single().TimeLabel == "00:00–24:00",
            "single-day view clips events entering from a previous date and ending at midnight");

        var overlaps = CalendarLayout.Arrange([
            Entry(4, 120, 180), Entry(3, 90, 130), Entry(5, 180, 240), Entry(2, 60, 120), Entry(1, 60, 150)
        ], Midnight.Date, 1);
        Assert(overlaps.Select(s => (s.Event.Id, s.Column, s.ColumnCount)).SequenceEqual([
            (1L, 0, 3), (2L, 1, 3), (3L, 2, 3), (4L, 1, 3), (5L, 0, 1)
        ]), "overlaps share width, adjacent events reuse columns, separate groups reset");

        var shortEvents = CalendarLayout.Arrange([Entry(1, 1421, 1422), Entry(2, 1439, 1440)], Midnight.Date, 1, 15);
        Assert(shortEvents[0].EndMinute == 1436 && shortEvents[1].StartMinute == 1425 &&
            shortEvents[1].EndMinute == 1440 && shortEvents[1].Column == 1 &&
            shortEvents[1].Event.Start == Midnight.AddMinutes(1439), "minimum height affects collision but not stored times");
        Assert(shortEvents.Select(s => s.TimeLabel).SequenceEqual(["23:41–23:42", "23:59–24:00"]),
            "minimum height does not change either endpoint of a short event label");

        var repeatedHour = new DateTime(2026, 10, 25, 2, 0, 0, DateTimeKind.Unspecified);
        if (TimeZoneInfo.Local.IsAmbiguousTime(repeatedHour))
        {
            var offsets = TimeZoneInfo.Local.GetAmbiguousTimeOffsets(repeatedHour);
            var repeated = Entry(1, 0, 60) with {
                Start = new DateTimeOffset(repeatedHour, offsets.Max()),
                End = new DateTimeOffset(repeatedHour, offsets.Min())
            };
            var slot = CalendarLayout.Arrange([repeated], repeatedHour, 1).Single();
            Assert(slot.EndMinute - slot.StartMinute == (repeated.End - repeated.Start).TotalMinutes,
                "an event in the repeated daylight-saving hour remains visible");
        }
    }

    private static void Reject(Action operation, string name)
    {
        try { operation(); }
        catch (InvalidOperationException) { return; }
        catch (ArgumentException) { return; }
        throw new Exception("Expected rejection: " + name);
    }

    private static void Assert(bool value, string name)
    {
        if (!value) throw new Exception("Check failed: " + name);
    }
}
