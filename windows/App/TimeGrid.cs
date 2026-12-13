using System;
using System.Collections.Generic;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Media;
using PhDProjectManager.Core;

namespace PhDProjectManager.Windows;

public partial class MainWindow
{
    private const double HourHeight = 56;
    private const double TimeGutter = 53;
    private double? calendarOffset;
    private FrameworkElement? timeIndicator;

    private void UpdateTimeIndicator()
    {
        if (timeIndicator != null)
            timeIndicator.Margin = new Thickness(0, DateTime.Now.TimeOfDay.TotalHours * HourHeight - 3, 0, 0);
    }

    private FrameworkElement TimeGrid(DateTime first, int days, PlannerEvent[] events)
    {
        var slots = CalendarLayout.Arrange(events,first,days,26);
        var milestones = data.Milestones.ToDictionary(m => m.Id,m => m.ProjectId);
        var projects = data.Tasks.ToDictionary(t => t.Id,t => milestones[t.MilestoneId]);
        var header = new Grid { Height = 52 };
        var grid = new Grid { Height = 24 * HourHeight, ClipToBounds = true };
        foreach (var row in new[] { header,grid })
        {
            row.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(TimeGutter) });
            for (int d = 0; d < days; d++) row.ColumnDefinitions.Add(new ColumnDefinition());
        }
        for (int i = 0; i < days; i++)
        {
            var day = first.AddDays(i);
            var label = DayHeader(day);
            Grid.SetColumn(label,i+1);
            header.Children.Add(label);

            var column = new Grid { Background = day == DateTime.Today ? ColorBrush("#F1F7FE") : Brushes.Transparent };
            Grid.SetColumn(column,i+1);
            grid.Children.Add(column);
            column.Children.Add(new Border { BorderBrush = ColorBrush("#E8EBEF"), BorderThickness = new Thickness(1,0,0,0) });
            column.MouseLeftButtonDown += (_,e) =>
            {
                if (e.ClickCount != 2) return;
                var quarter = Math.Floor(e.GetPosition(column).Y * 4 / HourHeight);
                Run(() =>
                {
                    var local = DateTime.SpecifyKind(day.AddMinutes(quarter*15),DateTimeKind.Unspecified);
                    if (TimeZoneInfo.Local.IsInvalidTime(local))
                        throw new ArgumentException(T("This local time does not exist on the selected date.","所选日期没有这个本地时间。"));
                    EditEvent(suggestedStart:At(local));
                });
            };
        }
        for (int h = 0; h < 24; h++)
        {
            var top = h * HourHeight;
            grid.Children.Add(new TextBlock { Text = $"{h:D2}:00", Foreground = (Brush)FindResource("Muted"),
                FontSize = 12, HorizontalAlignment = HorizontalAlignment.Right, VerticalAlignment = VerticalAlignment.Top,
                Margin = new Thickness(0,Math.Max(0,top-9),8,0) });
            var rule = new Border { Background = ColorBrush("#E7EAF0"), Height = 1, VerticalAlignment = VerticalAlignment.Top,
                Margin = new Thickness(0,top,0,0), IsHitTestVisible = false };
            Grid.SetColumn(rule,1);
            Grid.SetColumnSpan(rule,days);
            grid.Children.Add(rule);
        }

        // One grid per overlap width lets WPF resize parallel events with the window.
        foreach (var group in slots.GroupBy(s => (s.DayIndex,s.ColumnCount)))
        {
            var layer = new Grid();
            for (int i = 0; i < group.Key.ColumnCount; i++) layer.ColumnDefinitions.Add(new ColumnDefinition());
            Grid.SetColumn(layer,group.Key.DayIndex + 1);
            grid.Children.Add(layer);
            foreach (var slot in group)
            {
                var id = slot.Event.TaskId is long task ? projects[task] : (long?)null;
                var card = EventBlock(slot,ProjectBrush(id));
                Grid.SetColumn(card,slot.Column);
                layer.Children.Add(card);
            }
        }

        int today = (DateTime.Today-first).Days;
        if (today >= 0 && today < days)
        {
            var red = ColorBrush("#D13438");
            var marker = new Grid { IsHitTestVisible = false, VerticalAlignment = VerticalAlignment.Top };
            marker.Children.Add(new Border { Background = red, Height = 2 });
            marker.Children.Add(new Border { Background = red, Width = 7, Height = 7, CornerRadius = new CornerRadius(4),
                HorizontalAlignment = HorizontalAlignment.Left });
            Grid.SetColumn(marker,today+1);
            grid.Children.Add(marker);
            timeIndicator = marker;
            UpdateTimeIndicator();
        }

        var scroller = Scroll(grid);
        scroller.VerticalScrollBarVisibility = ScrollBarVisibility.Visible;
        var earliest = slots.Select(s => s.StartMinute/60).DefaultIfEmpty(8).Min();
        var initial = calendarOffset ?? Math.Max(0,(earliest > 16 ? earliest-2 : Math.Min(8,earliest)) * HourHeight - 12);
        scroller.ScrollToVerticalOffset(initial);
        scroller.ScrollChanged += (_,e) =>
        {
            if (e.VerticalChange != 0) calendarOffset = e.VerticalOffset;
            if (e.ViewportWidth > 0) header.Margin = new Thickness(0,0,Math.Max(0,scroller.ActualWidth - e.ViewportWidth),0);
        };
        var area = new DockPanel { MinWidth = days == 1 ? 180 : 540 };
        DockPanel.SetDock(header,Dock.Top);
        area.Children.Add(header);
        area.Children.Add(scroller);
        var viewport = new ScrollViewer { Content = area, HorizontalScrollBarVisibility = ScrollBarVisibility.Auto,
            VerticalScrollBarVisibility = ScrollBarVisibility.Disabled };
        // Without a bounded width, the longest title can push the weekend off screen.
        viewport.SizeChanged += (_,e) => area.Width = e.NewSize.Width;
        return ReportCard(viewport,0);
    }

    private Button DayHeader(DateTime day)
    {
        var today = day == DateTime.Today;
        var row = new StackPanel { Orientation = Orientation.Horizontal };
        row.Children.Add(new TextBlock { Text = day.ToString("ddd"), FontSize = 13,
            Foreground = (Brush)FindResource(today ? "Accent" : "Muted"), VerticalAlignment = VerticalAlignment.Center });
        row.Children.Add(new Border { Width = 30, Height = 30, CornerRadius = new CornerRadius(15),
            Margin = new Thickness(3,0,0,0), Background = today ? (Brush)FindResource("Accent") : Brushes.Transparent,
            Child = new TextBlock { Text = day.Day.ToString(), FontSize = 17, FontWeight = FontWeights.SemiBold,
                Foreground = today ? Brushes.White : (Brush)FindResource("Ink"),
                HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center } });
        var button = FlatButton(Day(day),() => { SetCalendarDate(day); period = CalendarPeriod.Day; Refresh(); });
        button.ToolTip = Day(day);
        button.HorizontalContentAlignment = HorizontalAlignment.Center;
        button.Content = row;
        return button;
    }

    private string EventSummary(PlannerEvent entry)
    {
        var summary = $"{entry.Title}\n{Stamp(entry.Start)} – {Stamp(entry.End)}\n{Status(entry)}";
        if (entry.ActualStart is { } actual && entry.ActualEnd is { } end)
            summary += "\n" + T("Actual time ","实际工时 ") + Hours(end - actual);
        if (entry.Note.Length > 0) summary += "\n" + entry.Note;
        return summary;
    }

    private IEnumerable<(string Label, Action Run)> EventActions(PlannerEvent entry)
    {
        if (entry.Status != EventStatus.Planned) yield break;
        if (CanEdit(entry)) yield return (T("Edit event","编辑事件"),() => EditEvent(entry));
        yield return (T("Record work","记录投入"),() => RecordEvent(entry));
        yield return (T("Skip","本次未做"),() => SkipEvent(entry));
        if (CanEdit(entry)) yield return (T("Delete","删除"),() => DeleteEvent(entry));
    }

    private static TextBlock? EventMark(PlannerEvent entry)
    {
        bool recorded = entry.Status == EventStatus.Completed;
        bool skipped = entry.Status == EventStatus.Skipped;
        if (!recorded && !skipped && entry.End > DateTimeOffset.Now) return null;
        var mark = Symbol(recorded ? "\uE73E" : skipped ? "\uE711" : "\uE823",12);
        mark.Foreground = ColorBrush(recorded ? "#05704A" : skipped ? "#626262" : "#9E4800");
        return mark;
    }

    private Button EventBlock(CalendarSlot slot, SolidColorBrush color)
    {
        var entry = slot.Event;
        var height = (slot.EndMinute-slot.StartMinute)*HourHeight/60 - 3;
        var summary = EventSummary(entry);
        var menu = new ContextMenu { Placement = PlacementMode.Bottom };
        var button = FlatButton(summary,() => menu.IsOpen = true);
        button.VerticalAlignment = VerticalAlignment.Top;
        button.VerticalContentAlignment = VerticalAlignment.Top;
        button.Height = height;
        button.Margin = new Thickness(2,slot.StartMinute*HourHeight/60+1,1,0);
        button.Background = new SolidColorBrush(Color.FromArgb(34,color.Color.R,color.Color.G,color.Color.B));
        button.BorderThickness = new Thickness(3,0,0,0);
        button.BorderBrush = color;
        button.Padding = new Thickness(5,height > 45 ? 5 : 1,3,0);
        button.ClipToBounds = true;
        var text = new StackPanel();
        var title = new DockPanel();
        if (EventMark(entry) is { } mark)
        {
            mark.Margin = new Thickness(0,2,4,0);
            mark.VerticalAlignment = VerticalAlignment.Top;
            title.Children.Add(mark);
        }
        title.Children.Add(new TextBlock { Text = entry.Title, FontSize = 13, FontWeight = FontWeights.SemiBold,
            TextTrimming = TextTrimming.CharacterEllipsis, TextWrapping = TextWrapping.Wrap, MaxHeight = height >= 63 ? 36 : 19 });
        text.Children.Add(title);
        if (height >= 40)
        {
            var when = slot.TimeLabel;
            var time = new TextBlock { Text = when, FontSize = 12, Margin = new Thickness(0,2,0,0),
                Foreground = ColorBrush("#404C5D"), TextTrimming = TextTrimming.CharacterEllipsis };
            text.Children.Add(time);
            button.SizeChanged += (_,e) =>
                time.Text = e.NewSize.Width >= 86 ? when : slot.StartLabel;
        }
        button.Content = text;
        button.ToolTip = summary;
        menu.PlacementTarget = button;
        button.ContextMenu = menu;
        menu.Items.Add(new TextBlock { Text = summary, Margin = new Thickness(10,6,10,6),
            TextWrapping = TextWrapping.Wrap, MaxWidth = 300 });
        if (entry.Status == EventStatus.Planned)
        {
            menu.Items.Add(new Separator());
            foreach (var (label,action) in EventActions(entry))
            {
                var item = new MenuItem { Header = label };
                item.Click += (_,_) => Run(action);
                menu.Items.Add(item);
            }
        }
        return button;
    }
}
