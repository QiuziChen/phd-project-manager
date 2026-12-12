using System;
using System.Collections.Generic;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using PhDProjectManager.Core;

namespace PhDProjectManager.Windows;

public partial class MainWindow
{
    private int timelineDays = 28;
    private sealed record ActivityRow(DateTimeOffset At,string When,string Kind,string Name,string Detail);

    private FrameworkElement TimelinePage()
    {
        var top = new StackPanel();
        var durations = new[] { 1,7,28 };
        var size = new ComboBox { ItemsSource = new[] { T("Day","日"), T("Week","周"), T("Four weeks","四周") },
            SelectedIndex = Array.IndexOf(durations,timelineDays), Margin = new Thickness(0,0,7,6) };
        size.SelectionChanged += (_,_) => { if (size.SelectedIndex >= 0) { timelineDays = durations[size.SelectedIndex]; Run(Refresh); } };
        void Shift(int step) { timelineDate = timelineDate.AddDays(step * timelineDays); Refresh(); }
        top.Children.Add(Bar(Btn(T("Previous","上一期"),() => Shift(-1)),size,Btn(T("Next","下一期"),() => Shift(1)),
            Btn(T("Today","今天"),() => { timelineDate = DateTime.Today; Refresh(); })));
        var from = At(timelineDate.Date.AddDays(1-timelineDays));
        var to = At(timelineDate.Date.AddDays(1));
        top.Children.Add(Sub(timelineDays == 1 ? Day(timelineDate) : Day(from.LocalDateTime) + " – " + Day(timelineDate)));
        var area = new DockPanel();
        DockPanel.SetDock(top,Dock.Top);
        area.Children.Add(top);
        var rows = new List<ActivityRow>();
        foreach (var e in data.Events.Where(e => e.ActualStart < to && e.ActualEnd > from))
        {
            var start = e.ActualStart!.Value;
            var end = e.ActualEnd!.Value;
            var group = e.TaskId is long id ? TaskPath(data.Tasks.First(t => t.Id == id)) : T("Standalone event","独立事件") + " › " + e.Title;
            var detail = Hours(end - start) + (e.Note.Length == 0 ? "" : "  ·  " + e.Note);
            rows.Add(new(start,Stamp(start) + " – " + (end.LocalDateTime.Date == start.LocalDateTime.Date ? end.ToString("HH:mm") : Stamp(end)),T("Work","工时"),group,detail));
        }
        foreach (var task in data.Tasks.Where(t => t.CompletedAt >= from && t.CompletedAt < to))
        {
            var at = task.CompletedAt!.Value;
            rows.Add(new(at,Stamp(at),T("Completed","完成"),TaskPath(task),""));
        }
        area.Children.Add(rows.Count == 0 ? Hint(T("No recorded work or completed tasks in this period.","此时段没有工时记录或已完成任务。"))
            : Table(rows.OrderByDescending(r => r.At),(T("When","时间"),"When",210),(T("Activity","活动"),"Kind",85),
                (T("Project / event","项目 / 事件"),"Name",0),(T("Work / note","工时 / 备注"),"Detail",170)));
        return area;
    }

    private sealed record DayTotal(DateTime Date,PeriodStats Stats);
    private FrameworkElement StatisticsPage()
    {
        var month = monthStatistics;
        var start = month ? new DateTime(statisticsDate.Year,statisticsDate.Month,1) : Monday(statisticsDate);
        var end = month ? start.AddMonths(1) : start.AddDays(7);
        var key = month ? "month" : "week";
        var total = data.Stats(At(start),At(end));
        var review = store.GetReview(key,DateOnly.FromDateTime(start));
        var content = new StackPanel();
        void Move(int n) { statisticsDate = month ? statisticsDate.AddMonths(n) : statisticsDate.AddDays(7*n); Refresh(); }
        content.Children.Add(Bar(Btn(T("Previous","上一期"),() => Move(-1)),Btn(T("Next","下一期"),() => Move(1)),
            Btn(T("Current period","本期"),() => { statisticsDate = DateTime.Today; Refresh(); }),
            Btn(T("Week","周"),() => { monthStatistics = false; Refresh(); },!month),
            Btn(T("Month","月"),() => { monthStatistics = true; Refresh(); },month)));
        content.Children.Add(Sub(Day(start) + " – " + Day(end.AddDays(-1))));
        var metrics = new WrapPanel();
        void Metric(string label,string value)
        {
            var tile = new StackPanel { MinWidth = 113, Margin = new Thickness(0,0,16,8) };
            tile.Children.Add(Hint(label));
            tile.Children.Add(new TextBlock { Text = value, FontSize = 22, FontWeight = FontWeights.SemiBold });
            metrics.Children.Add(tile);
        }
        Metric(T("Planned time","计划工时"),Hours(total.Planned));
        Metric(T("Recorded time","实际工时"),Hours(total.Actual));
        Metric(T("Standalone events","独立事件工时"),Hours(total.Standalone));
        Metric(T("Tasks completed","已完成任务"),total.Completed.ToString());
        Metric(T("On time","按时完成率"),total.Rated == 0 ? "—" : ((double)total.OnTime/total.Rated).ToString("P0"));
        content.Children.Add(metrics);
        content.Children.Add(Sub(T("Review note","回顾笔记")));
        if (review.Length > 0) content.Children.Add(Hint(review));
        content.Children.Add(Bar(Btn(review.Length > 0 ? T("Edit note","编辑笔记") : T("Write a note","写回顾笔记"),() =>
        {
            var dialog = new FormDialog(this,T("Review note","回顾笔记"));
            dialog.Extra(Hint(Day(start) + " – " + Day(end.AddDays(-1))));
            var note = Input(dialog,T("Notes","笔记"),review,true);
            if (dialog.Save(() => store.SetReview(key,DateOnly.FromDateTime(start),note.Text))) Refresh();
        })));
        content.Children.Add(Sub(T("Daily recorded time","每日实际工时")));
        var days = Enumerable.Range(0,(end-start).Days).Select(i => start.AddDays(i))
            .Select(d => new DayTotal(d,data.Stats(At(d),At(d.AddDays(1))))).ToArray();
        var maximum = Math.Max(1,days.Max(d => d.Stats.Actual.TotalHours));
        foreach (var day in days)
        {
            var row = new DockPanel { Margin = new Thickness(0,1,0,3) };
            var date = new TextBlock { Text = Day(day.Date), Width = 112 };
            var amount = new TextBlock { Text = Hours(day.Stats.Actual), Width = 90, TextAlignment = TextAlignment.Right };
            DockPanel.SetDock(date,Dock.Left);
            DockPanel.SetDock(amount,Dock.Right);
            row.Children.Add(date);
            row.Children.Add(amount);
            row.Children.Add(new ProgressBar { Height = 8, Maximum = maximum, Value = day.Stats.Actual.TotalHours,
                Foreground = (Brush)FindResource("Accent"), Background = (Brush)FindResource("Line"), BorderThickness = new Thickness(0) });
            content.Children.Add(row);
        }
        return Scroll(content);
    }
}
