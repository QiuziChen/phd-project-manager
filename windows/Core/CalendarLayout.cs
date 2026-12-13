namespace PhDProjectManager.Core;

// Visual minutes are local wall-clock positions on a 24-hour grid. The event retains its exact times.
public sealed record CalendarSlot(PlannerEvent Event, int DayIndex, double StartMinute, double EndMinute,
    int Column, int ColumnCount, TimeSpan SegmentStart, TimeSpan SegmentEnd)
{
    // Keep labels independent of the minimum height and any daylight-saving adjustment.
    public string StartLabel => SegmentStart.ToString(@"hh\:mm");
    public string TimeLabel => StartLabel + "–" +
        (SegmentEnd == TimeSpan.FromDays(1) ? "24:00" : SegmentEnd.ToString(@"hh\:mm"));
}

public static class CalendarLayout
{
    public static DateTime StartOfWeek(DateTime day, DayOfWeek firstDayOfWeek = DayOfWeek.Monday)
    {
        if (!Enum.IsDefined(firstDayOfWeek)) throw new ArgumentOutOfRangeException(nameof(firstDayOfWeek));
        int offset = ((int)day.DayOfWeek - (int)firstDayOfWeek + 7) % 7;
        return day.Date.AddDays(-offset);
    }

    public static IReadOnlyList<CalendarSlot> Arrange(IEnumerable<PlannerEvent> events, DateTime firstDay,
        int dayCount, double minimumMinutes = 0)
    {
        ArgumentOutOfRangeException.ThrowIfNegative(dayCount);
        if (!double.IsFinite(minimumMinutes) || minimumMinutes is < 0 or > 1440)
            throw new ArgumentOutOfRangeException(nameof(minimumMinutes));

        var slots = events.Where(e => e.Status != EventStatus.Cancelled && e.End > e.Start)
            .SelectMany(e => Split(e, firstDay.Date, dayCount, minimumMinutes))
            .OrderBy(s => s.DayIndex).ThenBy(s => s.StartMinute)
            .ThenByDescending(s => s.EndMinute).ThenBy(s => s.Event.Id).ToArray();

        // Share widths only within a connected overlap group. Reuse a column as soon as it ends.
        for (int i = 0; i < slots.Length;)
        {
            int first = i;
            double groupEnd = slots[i].EndMinute;
            var columnEnds = new List<double>();
            do
            {
                var slot = slots[i];
                int column = columnEnds.FindIndex(end => end <= slot.StartMinute);
                if (column < 0)
                {
                    column = columnEnds.Count;
                    columnEnds.Add(slot.EndMinute);
                }
                else columnEnds[column] = slot.EndMinute;
                slots[i++] = slot with { Column = column };
                groupEnd = Math.Max(groupEnd, slot.EndMinute);
            }
            while (i < slots.Length && slots[i].DayIndex == slots[first].DayIndex && slots[i].StartMinute < groupEnd);

            if (columnEnds.Count > 1)
                for (int j = first; j < i; j++)
                    slots[j] = slots[j] with { ColumnCount = columnEnds.Count };
        }
        return slots;
    }

    private static IEnumerable<CalendarSlot> Split(PlannerEvent entry, DateTime firstDay, int dayCount, double minimum)
    {
        var start = entry.Start.LocalDateTime;
        var end = entry.End.LocalDateTime;
        int from = (start.Date - firstDay).Days;
        int to = (end.Date - firstDay).Days;
        for (int day = Math.Max(0, from); day <= to && day < dayCount; day++)
        {
            if (day == to && day > from && end.TimeOfDay == TimeSpan.Zero) break;
            var segmentStart = day == from ? start.TimeOfDay : TimeSpan.Zero;
            var segmentEnd = day == to ? end.TimeOfDay : TimeSpan.FromDays(1);
            double top = segmentStart.TotalMinutes;
            double bottom = segmentEnd.TotalMinutes;
            // When clocks turn back, a positive interval can end at an earlier wall-clock time.
            if (bottom <= top) bottom = top + (entry.End - entry.Start).TotalMinutes;
            bottom = Math.Min(1440, Math.Max(bottom, top + minimum));
            top = Math.Min(top, bottom - minimum);
            yield return new(entry, day, top, bottom, 0, 1, segmentStart, segmentEnd);
        }
    }
}
