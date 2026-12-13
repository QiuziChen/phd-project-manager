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

        var date = new DateTime(2026,12,1,0,0,0,DateTimeKind.Local);
        PlannerEvent Event(long id, int from, int to, EventStatus status = EventStatus.Planned) =>
            new(id,null,"Entry",new DateTimeOffset(date.AddHours(from)),new DateTimeOffset(date.AddHours(to)),
                status,null,null,"");
        var grid = new MonthLayout(date,[
            Event(1,-1,2), Event(2,14,15,EventStatus.Skipped), Event(3,6,7,EventStatus.Cancelled),
            Event(4,8,10,EventStatus.Completed), Event(5,23,24), Event(6,31*24-1,31*24+1),
            Event(7,-25,-24), Event(8,34*24,34*24+1)
        ]);
        Check(grid.Days[0].Single().TimeLabel == "23:00–24:00" && grid.Days[1][0].TimeLabel == "00:00–02:00",
            "overnight time labels");
        Check(grid.Days[1].Select(s => s.Event.Id).SequenceEqual([1L,4L,2L,5L]),
            "all visible events in chronological order, including completed and skipped work");
        Check(grid.Days[2].Length == 0 && grid.Days[31].Single().Event == grid.Days[32].Single().Event,
            "exclude an exact midnight end and preserve identity across New Year");
        Check(grid.Days.Sum(d => d.Length) == 7, "only visible days are populated");
    }
}
