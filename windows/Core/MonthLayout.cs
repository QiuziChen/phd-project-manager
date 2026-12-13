namespace PhDProjectManager.Core;

/// Whole Monday–Sunday weeks covering a local calendar month, including adjacent dates.
public sealed class MonthLayout
{
    public DateTime FirstDay { get; }
    public IReadOnlyList<CalendarSlot[]> Days { get; }

    public MonthLayout(DateTime date, IEnumerable<PlannerEvent> events)
    {
        var start = new DateTime(date.Year, date.Month, 1);
        int leading = ((int)start.DayOfWeek + 6) % 7;
        FirstDay = start.AddDays(-leading);
        int count = (leading + DateTime.DaysInMonth(date.Year, date.Month) + 6) / 7 * 7;
        // Use the same local-midnight clipping and cancellation rules as the week view.
        var slots = CalendarLayout.Arrange(events, FirstDay, count).ToLookup(s => s.DayIndex);
        Days = Enumerable.Range(0, count).Select(index => slots[index].ToArray()).ToArray();
    }
}
