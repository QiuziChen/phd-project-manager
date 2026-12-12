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
