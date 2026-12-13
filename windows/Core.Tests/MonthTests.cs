using PhDProjectManager.Core;

internal static class MonthTests
{
    public static void Run()
    {
        static void Check(bool pass, string scenario)
        {
            if (!pass) throw new Exception("Month calendar: " + scenario);
        }

        foreach (var (month, monday, count) in new[]
        {
            (new DateTime(2026,12,13), new DateTime(2026,11,30),35),
            (new DateTime(2026,11,30), new DateTime(2026,10,26),42),
            (new DateTime(2021,2,1), new DateTime(2021,2,1),28),
            (new DateTime(2024,2,29), new DateTime(2024,1,29),35),
            (new DateTime(2027,1,1), new DateTime(2026,12,28),35)
        })
        {
            var layout = new MonthLayout(month,[]);
            Check(layout.FirstDay == monday && layout.Days.Count == count,
                "complete Monday–Sunday weeks for " + month.ToString("yyyy-MM"));
        }

        var newYear = new DateTime(2027,1,1,12,0,0,DateTimeKind.Local);
        Check(CalendarLayout.StartOfWeek(newYear) == new DateTime(2026,12,28), "default Monday week start");
        foreach (var first in Enum.GetValues<DayOfWeek>())
        {
            var start = CalendarLayout.StartOfWeek(newYear,first);
            Check(start.DayOfWeek == first && start.TimeOfDay == TimeSpan.Zero && start.Kind == newYear.Kind &&
                start <= newYear && newYear < start.AddDays(7), "week containing New Year starts on " + first);
            Check(CalendarLayout.StartOfWeek(start,first) == start &&
                CalendarLayout.StartOfWeek(start.AddDays(7).AddTicks(-1),first) == start,
                "inclusive first day and last instant of a " + first + " week");
            var january = new MonthLayout(newYear,[],first);
            int count = first is DayOfWeek.Saturday or DayOfWeek.Sunday ? 42 : 35;
            Check(january.FirstDay == start && january.Days.Count == count,
                "January 2027 includes only whole weeks starting on " + first);
        }

        var date = new DateTime(2026,12,1,0,0,0,DateTimeKind.Local);
        PlannerEvent Event(long id, int from, int to, EventStatus status = EventStatus.Planned) =>
            new(id,null,"Entry",new DateTimeOffset(date.AddHours(from)),new DateTimeOffset(date.AddHours(to)),
                status,null,null,"");
        PlannerEvent[] entries = [
            Event(1,-1,2), Event(2,14,15,EventStatus.Skipped), Event(3,6,7,EventStatus.Cancelled),
            Event(4,8,10,EventStatus.Completed), Event(5,23,24), Event(6,31*24-1,31*24+1),
            Event(7,-25,-24), Event(8,34*24,34*24+1)
        ];
        var grid = new MonthLayout(date,entries);
        Check(grid.Days[0].Single().TimeLabel == "23:00–24:00" && grid.Days[1][0].TimeLabel == "00:00–02:00",
            "overnight time labels");
        Check(grid.Days[1].Select(s => s.Event.Id).SequenceEqual([1L,4L,2L,5L]),
            "all visible events in chronological order, including completed and skipped work");
        Check(grid.Days[2].Length == 0 && grid.Days[31].Single().Event == grid.Days[32].Single().Event,
            "exclude an exact midnight end and preserve identity across New Year");
        Check(grid.Days.Sum(d => d.Length) == 7, "only visible days are populated");

        var sundayGrid = new MonthLayout(date,entries,DayOfWeek.Sunday);
        Check(sundayGrid.FirstDay == new DateTime(2026,11,29) && sundayGrid.Days.Count == 35 &&
            sundayGrid.Days[0].Single().Event.Id == 7, "Sunday grid includes the preceding Sunday");
        for (int index = 1; index < sundayGrid.Days.Count; index++)
        {
            var expected = grid.Days[index - 1].Select(slot => slot with { DayIndex = index });
            Check(sundayGrid.Days[index].SequenceEqual(expected), "events stay on their original dates");
        }
    }
}
