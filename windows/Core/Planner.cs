namespace PhDProjectManager.Core;

public sealed record Project(long Id, string Title, string Abbreviation);
public sealed record Milestone(long Id, long ProjectId, string Title);
public sealed record PlannerTask(long Id, long MilestoneId, string Title, int EstimatedMinutes,
    DateTimeOffset? Due, DateTimeOffset? CompletedAt, string Notes);

public enum EventStatus { Planned, Completed, Skipped, Cancelled }

public sealed record PlannerEvent(long Id, long? TaskId, string Title, DateTimeOffset Start,
    DateTimeOffset End, EventStatus Status, DateTimeOffset? ActualStart, DateTimeOffset? ActualEnd, string Note)
{
    public bool CanReviewAt(DateTimeOffset now) => Status == EventStatus.Planned && Start < now;
}

public sealed record PeriodStats(TimeSpan Planned, TimeSpan Actual, TimeSpan Standalone,
    int Sessions, int Completed, int OnTime, int Rated);

public sealed record Snapshot(IReadOnlyList<Project> Projects, IReadOnlyList<Milestone> Milestones,
    IReadOnlyList<PlannerTask> Tasks, IReadOnlyList<PlannerEvent> Events)
{
    public PeriodStats Stats(DateTimeOffset start, DateTimeOffset end)
    {
        if (end <= start) throw new ArgumentException("The reporting interval must have positive length.");
        var planned = TimeSpan.Zero;
        var actual = TimeSpan.Zero;
        var standalone = TimeSpan.Zero;
        var sessions = 0;
        foreach (var item in Events)
        {
            if (item.Status != EventStatus.Cancelled)
                planned += Overlap(item.Start, item.End, start, end);
            if (item.ActualStart is not {} workStart || item.ActualEnd is not {} workEnd)
                continue;
            var duration = Overlap(workStart, workEnd, start, end);
            if (duration == TimeSpan.Zero) continue;
            actual += duration;
            if (item.TaskId == null) standalone += duration;
            sessions++;
        }

        var done = Tasks.Where(t => t.CompletedAt >= start && t.CompletedAt < end).ToList();
        var rated = done.Where(t => t.Due.HasValue).ToList();
        var onTime = rated.Count(t => t.CompletedAt!.Value.LocalDateTime.Date <= t.Due!.Value.LocalDateTime.Date);
        return new(planned, actual, standalone, sessions, done.Count, onTime, rated.Count);
    }

    private static TimeSpan Overlap(DateTimeOffset from, DateTimeOffset to, DateTimeOffset start, DateTimeOffset end)
    {
        var left = from > start ? from : start;
        var right = to < end ? to : end;
        return right > left ? right - left : TimeSpan.Zero;
    }
}
