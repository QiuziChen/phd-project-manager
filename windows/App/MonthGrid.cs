using System;
using System.Linq;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Data;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Threading;
using PhDProjectManager.Core;

namespace PhDProjectManager.Windows;

public partial class MainWindow
{
    private sealed record MonthEntry(CalendarSlot Slot, string Title, string Project, SolidColorBrush Color);
    private Popup? monthDayPopup;

    private FrameworkElement MonthGrid(DateTime month)
    {
        var layout = new MonthLayout(month,data.Events,firstDayOfWeek);
        int weeks = layout.Days.Count / 7;
        var projects = data.Projects.ToDictionary(p => p.Id);
        var milestones = data.Milestones.ToDictionary(m => m.Id,m => projects[m.ProjectId]);
        var tasks = data.Tasks.ToDictionary(t => t.Id);
        MonthEntry Describe(CalendarSlot slot)
        {
            if (slot.Event.TaskId is not long id)
                return new(slot,slot.Event.Title,T("Standalone event","独立事件"),ProjectBrush(null));
            var task = tasks[id];
            var project = milestones[task.MilestoneId];
            return new(slot,task.Title,project.Title,ProjectBrush(project.Id));
        }

        var header = new UniformGrid { Rows = 1, Columns = 7, Height = 38 };
        for (int i = 0; i < 7; i++)
        {
            var day = layout.FirstDay.AddDays(i);
            bool weekend = day.DayOfWeek is DayOfWeek.Saturday or DayOfWeek.Sunday;
            header.Children.Add(new TextBlock { Text = day.ToString("ddd"),
                Foreground = (Brush)FindResource(weekend ? "Muted" : "Ink"), FontWeight = FontWeights.SemiBold,
                HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center });
        }

        var popup = new Popup { Placement = PlacementMode.Right, StaysOpen = false, AllowsTransparency = true };
        popup.Opened += (_,_) => monthDayPopup = popup;
        popup.Closed += (_,_) =>
        {
            if (monthDayPopup != popup) return;
            monthDayPopup = null;
            // Catch up after any deferred timer tick, once the current click has finished.
            Dispatcher.InvokeAsync(() => { if (IsVisible) Run(Tick); },DispatcherPriority.Background);
        };
        var cells = new UniformGrid { Rows = weeks, Columns = 7 };
        cells.Unloaded += (_,_) => popup.IsOpen = false;
        for (int i = 0; i < layout.Days.Count; i++)
            cells.Children.Add(MonthCell(month,layout.FirstDay.AddDays(i),layout.Days[i].Select(Describe).ToArray(),popup));

        // Constrain every column equally even with long titles. At minimum window size
        // there must still be room for the date and a keyboard-accessible overflow row.
        var panel = new DockPanel { MinWidth = 7 * 76, MinHeight = header.Height + weeks * 62 };
        DockPanel.SetDock(header,Dock.Top);
        panel.Children.Add(header);
        panel.Children.Add(cells);
        var viewport = Scroll(panel);
        viewport.HorizontalScrollBarVisibility = ScrollBarVisibility.Auto;
        panel.SetBinding(WidthProperty,new Binding(nameof(viewport.ViewportWidth)) { Source = viewport });
        panel.SetBinding(HeightProperty,new Binding(nameof(viewport.ViewportHeight)) { Source = viewport });
        return ReportCard(viewport,0);
    }

    private Border MonthCell(DateTime month, DateTime date, MonthEntry[] entries, Popup popup)
    {
        bool today = date == DateTime.Today;
        bool weekend = date.DayOfWeek is DayOfWeek.Saturday or DayOfWeek.Sunday;
        bool outside = date.Month != month.Month;
        var cell = new Border
        {
            Background = today ? ColorBrush("#EFF6FF") : outside ? ColorBrush("#F8F9FB")
                : weekend ? ColorBrush("#FAFBFC") : Brushes.White,
            BorderThickness = new Thickness(date.DayOfWeek == firstDayOfWeek ? 0 : 1,1,0,0),
            BorderBrush = (Brush)FindResource("Line"), Padding = new Thickness(5,4,5,2), ClipToBounds = true
        };
        AutomationProperties.SetAutomationId(cell,"Date" + date.ToString("yyyyMMdd"));
        void ShowDay(MonthEntry? selected = null) => ShowMonthDay(popup,cell,date,entries,selected);
        void Add() => EditEvent(suggestedStart:SuggestedStart(date));
        cell.MouseLeftButtonDown += (_,e) =>
        {
            if (e.ClickCount != 2) return;
            e.Handled = true;
            Run(Add);
        };

        var top = new DockPanel { Height = 28, Margin = new Thickness(0,0,0,2), LastChildFill = false };
        var number = FlatButton(Day(date),() => ShowDay());
        number.Content = new Border
        {
            MinWidth = 26, Height = 26, CornerRadius = new CornerRadius(13), Padding = new Thickness(3,0,3,0),
            Background = today ? (Brush)FindResource("Accent") : Brushes.Transparent,
            Child = new TextBlock { Text = date.Day == 1 && outside ? date.ToString(T("MMM d","M月d日")) : date.Day.ToString(),
                Foreground = today ? Brushes.White : outside ? ColorBrush("#8993A1") : (Brush)FindResource(weekend ? "Muted" : "Ink"),
                FontWeight = FontWeights.SemiBold, FontSize = outside ? 14 : 16,
                HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center }
        };
        top.Children.Add(number);
        var add = FlatButton(T("New event","新建事件") + " · " + Day(date),Add);
        add.Content = Symbol("\uE710",13);
        add.Foreground = (Brush)FindResource("Accent");
        add.HorizontalContentAlignment = HorizontalAlignment.Center;
        add.Width = 22;
        add.Opacity = 0;
        DockPanel.SetDock(add,Dock.Right);
        top.Children.Add(add);
        cell.MouseEnter += (_,_) => add.Opacity = 1;
        cell.MouseLeave += (_,_) => add.Opacity = add.IsKeyboardFocused ? 1 : 0;
        add.IsKeyboardFocusedChanged += (_,_) => add.Opacity = add.IsKeyboardFocused || cell.IsMouseOver ? 1 : 0;
        if (today)
        {
            var label = new TextBlock { Text = T("Today","今天"), FontSize = 12, Margin = new Thickness(4,0,0,0),
                Foreground = (Brush)FindResource("Accent"), VerticalAlignment = VerticalAlignment.Center };
            top.Children.Add(label);
            top.SizeChanged += (_,e) => label.Visibility = e.NewSize.Width >= 100 ? Visibility.Visible : Visibility.Collapsed;
        }
        var content = new DockPanel();
        DockPanel.SetDock(top,Dock.Top);
        content.Children.Add(top);
        // Canvas reports no desired height. The old row count must never hold the
        // cell open when the user shrinks the window or opens the task pane.
        var rows = new Canvas { ClipToBounds = true };
        content.Children.Add(rows);
        cell.Child = content;
        if (entries.Length == 0) return cell;

        const int rowHeight = 25;
        void AddRow(Button button)
        {
            button.Height = rowHeight - 2;
            button.SetBinding(WidthProperty,new Binding(nameof(rows.ActualWidth)) { Source = rows });
            Canvas.SetTop(button,rows.Children.Count * rowHeight);
            rows.Children.Add(button);
        }
        int previous = 0;
        rows.SizeChanged += (_,e) =>
        {
            int capacity = Math.Clamp((int)(e.NewSize.Height / rowHeight),1,4);
            if (capacity == previous) return;
            previous = capacity;
            rows.Children.Clear();
            int visible = entries.Length <= capacity ? entries.Length : capacity - 1;
            foreach (var item in entries.Take(visible)) AddRow(MonthChip(item,() => ShowDay(item)));
            if (visible == entries.Length) return;
            int count = entries.Length - visible;
            string text = visible == 0 ? T($"{count} events",$"{count} 项事件") : T($"+{count} more",$"另有 {count} 项");
            var more = FlatButton(text,() => ShowDay());
            more.Content = text;
            more.Padding = new Thickness(4,0,0,0);
            more.FontSize = 12;
            more.FontWeight = FontWeights.SemiBold;
            more.Foreground = (Brush)FindResource("Accent");
            AddRow(more);
        };
        return cell;
    }

    private Button MonthChip(MonthEntry item, Action show)
    {
        var entry = item.Slot.Event;
        var summary = EventSummary(entry);
        var button = FlatButton(summary,show);
        button.ToolTip = summary;
        var rgb = item.Color.Color;
        button.Background = new SolidColorBrush(Color.FromArgb(30,rgb.R,rgb.G,rgb.B));
        button.Foreground = new SolidColorBrush(Color.FromRgb((byte)(rgb.R * .74),(byte)(rgb.G * .74),(byte)(rgb.B * .74)));
        button.BorderThickness = new Thickness(3,0,0,0);
        button.BorderBrush = item.Color;
        button.Padding = new Thickness(5,0,4,0);
        button.ClipToBounds = true;
        var content = new DockPanel();
        var time = new TextBlock { Text = item.Slot.StartLabel, FontSize = 12, Margin = new Thickness(0,0,5,0),
            VerticalAlignment = VerticalAlignment.Center };
        content.Children.Add(time);
        var mark = EventMark(entry);
        if (mark != null)
        {
            DockPanel.SetDock(mark,Dock.Right);
            content.Children.Add(mark);
        }
        content.Children.Add(new TextBlock { Text = item.Title, TextTrimming = TextTrimming.CharacterEllipsis,
            FontWeight = FontWeights.SemiBold, FontSize = 13, VerticalAlignment = VerticalAlignment.Center });
        button.Content = content;
        button.SizeChanged += (_,e) =>
        {
            time.Visibility = e.NewSize.Width >= 108 ? Visibility.Visible : Visibility.Collapsed;
            if (mark != null) mark.Visibility = e.NewSize.Width >= 140 ? Visibility.Visible : Visibility.Collapsed;
        };
        return button;
    }

    private void ShowMonthDay(Popup popup, FrameworkElement anchor, DateTime date, MonthEntry[] entries, MonthEntry? selected)
    {
        popup.IsOpen = false;
        var panel = new DockPanel { Width = 320, MaxHeight = Math.Min(520,SystemParameters.WorkArea.Height - 60) };
        var heading = new DockPanel { Margin = new Thickness(0,0,0,8) };
        var close = FlatButton(T("Close","关闭"),() => popup.IsOpen = false);
        close.Content = Symbol("\uE711",14);
        close.Padding = new Thickness(6);
        DockPanel.SetDock(close,Dock.Right);
        heading.Children.Add(close);
        heading.Children.Add(new TextBlock { Text = Day(date), FontSize = 17, FontWeight = FontWeights.SemiBold,
            VerticalAlignment = VerticalAlignment.Center });
        DockPanel.SetDock(heading,Dock.Top);
        panel.Children.Add(heading);
        var add = Btn(T("+  New event","＋  新建事件"),() =>
        {
            popup.IsOpen = false;
            EditEvent(suggestedStart:SuggestedStart(date));
        },true);
        add.Margin = new Thickness(0,10,0,0);
        DockPanel.SetDock(add,Dock.Bottom);
        panel.Children.Add(add);
        var list = new StackPanel();
        if (entries.Length == 0) list.Children.Add(Hint(T("No events on this date.","当天暂无事件。")));
        foreach (var item in entries)
            list.Children.Add(MonthDetail(item,item == selected,popup));
        panel.Children.Add(Scroll(list));
        panel.PreviewKeyDown += (_,e) =>
        {
            if (e.Key == Key.Escape) { popup.IsOpen = false; e.Handled = true; }
        };
        popup.PlacementTarget = anchor;
        popup.Child = ReportCard(panel,14);
        popup.IsOpen = true;
        close.Focus();
    }

    private FrameworkElement MonthDetail(MonthEntry item, bool selected, Popup popup)
    {
        var entry = item.Slot.Event;
        var body = new StackPanel();
        var details = new StackPanel();
        var summary = EventSummary(entry);
        var row = FlatButton(summary,() =>
            details.Visibility = details.IsVisible ? Visibility.Collapsed : Visibility.Visible);
        row.ToolTip = summary;
        row.Padding = new Thickness(9,6,6,6);
        row.BorderBrush = item.Color;
        row.BorderThickness = new Thickness(4,0,0,0);
        row.Margin = new Thickness(0,3,0,3);
        var title = new DockPanel();
        var range = new TextBlock { Text = item.Slot.TimeLabel, VerticalAlignment = VerticalAlignment.Center,
            FontSize = 12, Margin = new Thickness(5,0,0,0) };
        DockPanel.SetDock(range,Dock.Right);
        title.Children.Add(range);
        var labels = new StackPanel();
        labels.Children.Add(new TextBlock { Text = item.Title, FontWeight = FontWeights.SemiBold, TextWrapping = TextWrapping.Wrap });
        labels.Children.Add(new TextBlock { Text = item.Project + " · " + Status(entry), FontSize = 12,
            Foreground = (Brush)FindResource("Muted"), TextWrapping = TextWrapping.Wrap });
        title.Children.Add(labels);
        row.Content = title;
        body.Children.Add(row);
        details.Children.Add(Hint(summary));
        var actions = Bar();
        foreach (var (label,action) in EventActions(entry))
            actions.Children.Add(Btn(label,() => { popup.IsOpen = false; action(); }));
        details.Children.Add(actions);
        details.Visibility = selected ? Visibility.Visible : Visibility.Collapsed;
        body.Children.Add(details);
        if (selected)
        {
            row.Background = ColorBrush("#EFF6FF");
            row.Loaded += (_,_) => row.BringIntoView();
        }
        return body;
    }
}
