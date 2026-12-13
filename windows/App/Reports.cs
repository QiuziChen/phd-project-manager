using System;
using System.Collections.Generic;
using System.Linq;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Media;
using PhDProjectManager.Core;

namespace PhDProjectManager.Windows;

public partial class MainWindow
{
    private int timelineDays = 28;
    private sealed record ActivityRow(DateTimeOffset At,string When,string Kind,string Name,string Detail);

    private Border ReportCard(UIElement child, double padding = 16) => new()
    {
        Child = child, Padding = new Thickness(padding), Background = Brushes.White,
        BorderBrush = (Brush)FindResource("Line"), BorderThickness = new Thickness(1), CornerRadius = new CornerRadius(8)
    };

    private FrameworkElement ReportHeader(string title, string dates, Action<int> shift, string resetText,
        Action reset, params UIElement[] options)
    {
        var controls = Bar(IconButton("\uE76B", T("Previous period","上一期"), () => shift(-1)),
            Btn(resetText, reset), IconButton("\uE76C", T("Next period","下一期"), () => shift(1)));
        foreach (var option in options) controls.Children.Add(option);
        controls.Margin = new Thickness(0, 0, -6, 0);
        controls.VerticalAlignment = VerticalAlignment.Center;
        DockPanel.SetDock(controls, Dock.Right);
        var heading = new StackPanel();
        heading.Children.Add(new TextBlock { Text = title, FontSize = 20, FontWeight = FontWeights.SemiBold });
        var range = Hint(dates);
        range.Margin = new Thickness(0, 2, 0, 0);
        heading.Children.Add(range);
        var header = new DockPanel { Margin = new Thickness(0, 0, 0, 16) };
        header.Children.Add(controls);
        header.Children.Add(heading);
        return header;
    }

    private FrameworkElement TimelinePage()
    {
        var durations = new[] { 1,7,28 };
        var size = new ComboBox { ItemsSource = new[] { T("Day","日"), T("Week","周"), T("Four weeks","四周") },
            SelectedIndex = Array.IndexOf(durations,timelineDays), Margin = new Thickness(0,0,7,6) };
        size.SelectionChanged += (_,_) => { if (size.SelectedIndex >= 0) { timelineDays = durations[size.SelectedIndex]; Run(Refresh); } };
        void Shift(int step) { timelineDate = timelineDate.AddDays(step * timelineDays); Refresh(); }
        var from = At(timelineDate.Date.AddDays(1-timelineDays));
        var to = At(timelineDate.Date.AddDays(1));
        var top = ReportHeader(T("Activity history", "活动记录"),
            timelineDays == 1 ? Day(timelineDate) : Day(from.LocalDateTime) + " – " + Day(timelineDate),
            Shift, T("Today","今天"), () => { timelineDate = DateTime.Today; Refresh(); }, size);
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
        area.Children.Add(ReportCard(rows.Count == 0 ? Hint(T("No recorded work or completed tasks in this period.","此时段没有工时记录或已完成任务。"))
            : Table(rows.OrderByDescending(r => r.At),(T("When","时间"),"When",188),(T("Activity","活动"),"Kind",92),
                (T("Project / event","项目 / 事件"),"Name",0),(T("Work / note","工时 / 备注"),"Detail",130)), 10));
        return area;
    }

    private sealed record DayTotal(DateTime Date,PeriodStats Stats);
    private FrameworkElement StatisticsPage()
    {
        var month = monthStatistics;
        // Weekly notes are keyed by Monday, independent of the calendar display preference.
        var start = month ? new DateTime(statisticsDate.Year,statisticsDate.Month,1)
            : CalendarLayout.StartOfWeek(statisticsDate,DayOfWeek.Monday);
        var end = month ? start.AddMonths(1) : start.AddDays(7);
        var key = month ? "month" : "week";
        var total = data.Stats(At(start),At(end));
        var review = store.GetReview(key,DateOnly.FromDateTime(start));
        var content = new StackPanel();
        void Move(int n) { statisticsDate = month ? statisticsDate.AddMonths(n) : statisticsDate.AddDays(7*n); Refresh(); }
        var dateFormat = T("MMM d","M月d日");
        var range = month ? start.ToString(T("MMMM yyyy","yyyy年M月"))
            : start.ToString(dateFormat) + " – " + end.AddDays(-1).ToString(dateFormat);
        content.Children.Add(ReportHeader(month ? T("Monthly Review","每月回顾") : T("Weekly Review","每周回顾"),
            range, Move, month ? T("This month","本月") : T("This week","本周"),
            () => { statisticsDate = DateTime.Today; Refresh(); },
            Btn(T("Week","周"),() => { monthStatistics = false; Refresh(); },!month),
            Btn(T("Month","月"),() => { monthStatistics = true; Refresh(); },month)));
        content.Children.Add(ReportMetrics(total));
        var days = Enumerable.Range(0,(end-start).Days).Select(i => start.AddDays(i))
            .Select(d => new DayTotal(d,data.Stats(At(d),At(d.AddDays(1))))).ToArray();
        content.Children.Add(DailyHoursChart(days));

        var notes = new StackPanel();
        var heading = new DockPanel();
        var edit = Btn(review.Length > 0 ? T("Edit note","编辑笔记") : T("Write a note","写回顾笔记"),() =>
        {
            var dialog = new FormDialog(this,T("Review note","回顾笔记"));
            dialog.Extra(Hint(range));
            var note = Input(dialog,T("Notes","笔记"),review,true);
            if (dialog.Save(() => store.SetReview(key,DateOnly.FromDateTime(start),note.Text))) Refresh();
        });
        edit.Margin = new Thickness(0);
        DockPanel.SetDock(edit, Dock.Right);
        heading.Children.Add(edit);
        heading.Children.Add(new TextBlock { Text = T("Review note","回顾笔记"), FontSize = 16,
            FontWeight = FontWeights.SemiBold, VerticalAlignment = VerticalAlignment.Center });
        notes.Children.Add(heading);
        if (review.Length > 0) notes.Children.Add(Hint(review));
        content.Children.Add(ReportCard(notes));
        return Scroll(content);
    }

    private FrameworkElement ReportMetrics(PeriodStats total)
    {
        var metrics = new UniformGrid { Columns = 4, Margin = new Thickness(-5, 0, -5, 4) };
        metrics.SizeChanged += (_, _) => metrics.Columns = metrics.ActualWidth < 660 ? 2 : 4;
        void Metric(string label, string value, string detail = "")
        {
            var tile = new StackPanel();
            var caption = Hint(label);
            caption.Margin = new Thickness(0, 0, 0, 3);
            tile.Children.Add(caption);
            tile.Children.Add(new TextBlock { Text = value, FontSize = 24, FontWeight = FontWeights.SemiBold });
            if (detail.Length > 0)
            {
                var line = Hint(detail);
                line.Margin = new Thickness(0, 3, 0, 0);
                line.FontSize = 12;
                tile.Children.Add(line);
            }
            var card = ReportCard(tile, 13);
            card.Margin = new Thickness(5, 0, 5, 10);
            metrics.Children.Add(card);
        }
        Metric(T("Tasks completed","已完成任务"), total.Completed.ToString());
        Metric(T("On-time rate","按时完成率"), total.Rated == 0 ? "—" : ((double)total.OnTime / total.Rated).ToString("P0"),
            total.Rated == 0 ? "" : $"{total.OnTime}/{total.Rated}" + T(" on time"," 按时完成"));
        Metric(T("Actual time","实际工时"), Hours(total.Actual), T("Planned: ","计划：") + Hours(total.Planned));
        Metric(T("Work sessions","工作次数"), total.Sessions.ToString(), T("Standalone: ","独立事件：") + Hours(total.Standalone));
        return metrics;
    }

    private FrameworkElement DailyHoursChart(DayTotal[] days)
    {
        var planned = T("Planned","计划");
        var actual = T("Actual","实际");
        var blue = ColorBrush("#2878D4");
        var green = ColorBrush("#129568");
        var panel = new StackPanel();
        var title = new StackPanel { Orientation = Orientation.Horizontal };
        title.Children.Add(new TextBlock { Text = T("Daily hours","每日工时"), FontSize = 16, FontWeight = FontWeights.SemiBold });
        foreach (var (name, color) in new[] { (planned, blue), (actual, green) })
        {
            title.Children.Add(new Border { Width = 9, Height = 9, CornerRadius = new CornerRadius(5),
                Background = color, Margin = new Thickness(16, 0, 5, 0) });
            title.Children.Add(new TextBlock { Text = name, FontSize = 13, VerticalAlignment = VerticalAlignment.Center,
                Foreground = (Brush)FindResource("Muted") });
        }
        panel.Children.Add(title);

        const double height = 160, axis = 50, labelHeight = 20;
        var peak = days.Max(d => Math.Max(d.Stats.Planned.TotalHours, d.Stats.Actual.TotalHours));
        var step = peak <= 1 ? 0.25 : peak <= 2 ? 0.5 : Math.Ceiling(peak / 4);
        var chart = new Grid { Margin = new Thickness(0, 5, 0, 8), Height = labelHeight + height + 22 };
        for (var i = 0; i <= 4; i++)
        {
            var y = labelHeight + height * (1 - i / 4.0);
            chart.Children.Add(new Border { Background = (Brush)FindResource("Line"), Height = 1,
                VerticalAlignment = VerticalAlignment.Top, Margin = new Thickness(axis, y, 0, 0) });
            chart.Children.Add(new TextBlock { Text = Hours(TimeSpan.FromHours(step * i)), FontSize = 11,
                Foreground = (Brush)FindResource("Muted"), VerticalAlignment = VerticalAlignment.Top,
                Margin = new Thickness(0, y - 8, 0, 0) });
        }
        var week = days.Length == 7;
        var columns = new UniformGrid { Rows = 1, Margin = new Thickness(axis, 0, 0, 0) };
        foreach (var day in days)
        {
            var tip = $"{Day(day.Date)}\n{planned}  {Hours(day.Stats.Planned)}\n{actual}  {Hours(day.Stats.Actual)}";
            var column = new StackPanel { ToolTip = tip, Background = Brushes.Transparent };
            AutomationProperties.SetName(column, tip);
            var pair = new UniformGrid { Rows = 1, Height = height + labelHeight, MaxWidth = week ? 72 : 28 };
            void AddBar(TimeSpan time, Brush color)
            {
                var bar = new StackPanel { VerticalAlignment = VerticalAlignment.Bottom };
                // The monthly view keeps exact values in the tooltip and the expandable table.
                if (week && time > TimeSpan.Zero)
                    bar.Children.Add(new TextBlock { Text = time.TotalHours.ToString("0.##"), FontSize = 11,
                        TextAlignment = TextAlignment.Center, Margin = new Thickness(0, 0, 0, 2) });
                var gap = week ? 3 : 0.75;
                bar.Children.Add(new Border { Background = color, Height = height * time.TotalHours / (step * 4),
                    Margin = new Thickness(gap, 0, gap, 0), CornerRadius = new CornerRadius(2, 2, 0, 0) });
                pair.Children.Add(bar);
            }
            AddBar(day.Stats.Planned, blue);
            AddBar(day.Stats.Actual, green);
            column.Children.Add(pair);
            var number = day.Date.Day;
            if (week || number == 1 || number % 5 == 0)
                column.Children.Add(new TextBlock { Text = week ? day.Date.ToString("ddd") : number.ToString(),
                    TextAlignment = TextAlignment.Center, FontSize = 11, Foreground = (Brush)FindResource("Muted"),
                    Margin = new Thickness(0, 4, 0, 0) });
            columns.Children.Add(column);
        }
        chart.Children.Add(columns);
        if (peak == 0)
        {
            var empty = Hint(T("No planned or recorded hours in this period.", "本期暂无计划或实际工时。"));
            empty.Margin = new Thickness(axis, 0, 0, 0);
            empty.Padding = new Thickness(10, 4, 10, 4);
            empty.Background = Brushes.White;
            empty.IsHitTestVisible = false;
            empty.HorizontalAlignment = HorizontalAlignment.Center;
            empty.VerticalAlignment = VerticalAlignment.Center;
            chart.Children.Add(empty);
        }
        panel.Children.Add(chart);
        var table = Table(days.Select(d => new { Date = Day(d.Date), Planned = Hours(d.Stats.Planned), Actual = Hours(d.Stats.Actual) }),
            (T("Date","日期"), "Date", 0), (planned,"Planned",130), (actual,"Actual",130));
        table.MaxHeight = 280;
        panel.Children.Add(new Expander { Header = T("View data","查看数据"), Content = table,
            HorizontalContentAlignment = HorizontalAlignment.Stretch });
        var card = ReportCard(panel);
        card.Margin = new Thickness(0, 0, 0, 14);
        return card;
    }
}
