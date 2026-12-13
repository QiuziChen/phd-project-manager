using System;
using System.Collections.Generic;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Automation;
using System.Windows.Media;
using PhDProjectManager.Core;

namespace PhDProjectManager.Windows;

public partial class MainWindow
{
    private string Status(PlannerEvent entry) => entry.Status switch
    {
        EventStatus.Completed => T("Recorded","已记录"), EventStatus.Skipped => T("Skipped","本次未做"),
        EventStatus.Cancelled => T("Cancelled","已取消"), _ when entry.End <= DateTimeOffset.Now => T("Awaiting review","待确认"),
        _ when entry.Start <= DateTimeOffset.Now => T("In progress","进行中"), _ => T("Scheduled","已安排")
    };

    private sealed record EventRow(PlannerEvent Event,string Time,string Name,string State);
    private enum Agenda { Calendar, Today, Pending }
    private readonly Dictionary<Agenda,long?> selectedEvents = [];
    private int? todayTab;

    private FrameworkElement EventList(Agenda agenda, IEnumerable<PlannerEvent> events)
    {
        var entries = events.ToArray();
        if (entries.Length == 0) return Hint(T("No events in this period.", "此时段没有事件。"));
        var rows = entries.Select(e => new EventRow(e,Stamp(e.Start) + " – " +
            (e.Start.LocalDateTime.Date == e.End.LocalDateTime.Date ? e.End.LocalDateTime.ToString("HH:mm") : Stamp(e.End)),e.Title,Status(e))).ToArray();
        var table = Table(rows,(T("Time","时间"),"Time",220),(T("Event","事件"),"Name",0),(T("Status","状态"),"State",120));
        var host = new DockPanel();
        var detail = Hint("");
        var controls = new StackPanel { Margin = new Thickness(0,10,0,0) };
        var edit = Btn(T("Edit event","编辑事件"),() => EditEvent(((EventRow)table.SelectedItem).Event));
        var record = Btn(T("Record work","记录投入"),() => RecordEvent(((EventRow)table.SelectedItem).Event),true);
        var skip = Btn(T("Skip","本次未做"),() => SkipEvent(((EventRow)table.SelectedItem).Event));
        var delete = Btn(T("Delete","删除"),() => DeleteEvent(((EventRow)table.SelectedItem).Event));
        controls.Children.Add(Bar(record,skip,edit,delete));
        controls.Children.Add(detail);
        DockPanel.SetDock(controls,Dock.Bottom);
        host.Children.Add(controls);
        host.Children.Add(table);
        void Select()
        {
            var e = (table.SelectedItem as EventRow)?.Event;
            selectedEvents[agenda] = e?.Id;
            var planned = e?.Status == EventStatus.Planned;
            var editable = e != null && CanEdit(e);
            record.IsEnabled = skip.IsEnabled = planned;
            edit.IsEnabled = delete.IsEnabled = editable;
            var texts = new List<string>();
            if (e?.ActualStart is DateTimeOffset from && e.ActualEnd is DateTimeOffset to)
                texts.Add(T("Recorded: ","实际投入：") + Stamp(from) + " – " + Stamp(to) + " (" + Hours(to-from) + ")");
            if (!string.IsNullOrWhiteSpace(e?.Note)) texts.Add(e.Note);
            detail.Text = string.Join("\n",texts);
            detail.Visibility = texts.Count == 0 ? Visibility.Collapsed : Visibility.Visible;
        }
        table.SelectionChanged += (_,_) => Select();
        table.MouseDoubleClick += (_,_) =>
        {
            if (table.SelectedItem is EventRow row && row.Event.Status == EventStatus.Planned)
                Run(() => { if (row.Event.End <= DateTimeOffset.Now) RecordEvent(row.Event); else if (edit.IsEnabled) EditEvent(row.Event); });
        };
        // Only the initial visit defaults to the first event. Never transfer actions
        // to another row if the selected event leaves the list during a refresh.
        table.SelectedItem = selectedEvents.TryGetValue(agenda, out var id)
            ? rows.FirstOrDefault(row => row.Event.Id == id) : rows[0];
        Select();
        if (table.SelectedItem is EventRow selected)
            table.Loaded += (_,_) => table.ScrollIntoView(selected);
        return host;
    }

    private FrameworkElement TodayPage()
    {
        var day = DateTime.Today;
        var nowStats = data.Stats(At(day),At(day.AddDays(1)));
        var area = new DockPanel();
        var top = new StackPanel();
        top.Children.Add(Bar(Btn(T("New event","新建事件"),() => EditEvent(),true),Btn(T("Open calendar","打开日历"),() =>
        { SetCalendarDate(day); Navigate(Section.Calendar); })));
        top.Children.Add(Hint(Day(day) + "  ·  " + T("Recorded today: ","今日已记录：") + Hours(nowStats.Actual)));
        DockPanel.SetDock(top,Dock.Top);
        area.Children.Add(top);
        var pending = Pending();
        var events = data.Events.Where(e => e.Status != EventStatus.Cancelled && e.Start < At(day.AddDays(1)) && e.End > At(day)).OrderBy(e => e.Start);
        var list = new TabControl();
        list.Items.Add(new TabItem { Header = T("Today's events","今日事件"), Content = EventList(Agenda.Today,events), Padding = new Thickness(8) });
        list.Items.Add(new TabItem { Header = T($"Awaiting review ({pending.Length})",$"待确认（{pending.Length}）"), Content = EventList(Agenda.Pending,pending), Padding = new Thickness(8) });
        todayTab ??= pending.Length > 0 ? 1 : 0;
        list.SelectedIndex = todayTab.Value;
        list.SelectionChanged += (_,e) =>
        {
            if (e.OriginalSource == list && list.SelectedIndex >= 0) todayTab = list.SelectedIndex;
        };
        area.Children.Add(ReportCard(list,10));
        return area;
    }

    private bool CanEdit(PlannerEvent entry) => entry.Status == EventStatus.Planned &&
        !data.Tasks.Any(t => t.Id == entry.TaskId && t.CompletedAt != null);

    private void SkipEvent(PlannerEvent entry)
    {
        store.Skip(entry.Id);
        Refresh();
    }

    private void DeleteEvent(PlannerEvent entry)
    {
        if (!Confirm(T("Delete this calendar event?","删除此日历事件？"))) return;
        store.DeleteEvent(entry.Id);
        Refresh();
    }

    private enum CalendarPeriod { Day, Week, Month }
    private CalendarPeriod period = CalendarPeriod.Week;
    private bool listView;
    private bool? showTasks;
    private bool showMonthTasks;
    private bool unscheduledOnly;
    private int? preferredMonthDay;

    private void SetCalendarDate(DateTime date, int? preferredDay = null)
    {
        calendarDate = date.Date;
        preferredMonthDay = preferredDay;
    }

    private FrameworkElement CalendarPage()
    {
        var month = period == CalendarPeriod.Month;
        var monthGrid = month && !listView;
        var first = period switch
        {
            CalendarPeriod.Month => new DateTime(calendarDate.Year,calendarDate.Month,1),
            CalendarPeriod.Week => CalendarLayout.StartOfWeek(calendarDate,firstDayOfWeek),
            _ => calendarDate.Date
        };
        var days = month ? DateTime.DaysInMonth(first.Year,first.Month) : period == CalendarPeriod.Week ? 7 : 1;
        var last = first.AddDays(days - 1);
        var page = new DockPanel();
        var body = new DockPanel();
        var taskPane = CalendarTasks();
        var tasksButton = IconButton("\uE8A1", T("Toggle task pane","显示或隐藏任务栏"), () =>
        {
            var visible = taskPane.Visibility == Visibility.Collapsed;
            if (month) showMonthTasks = visible;
            else showTasks = visible;
            taskPane.Visibility = visible ? Visibility.Visible : Visibility.Collapsed;
        });
        void FitTasks(double width) => taskPane.Visibility = (month ? showMonthTasks : showTasks ?? width >= 890)
            ? Visibility.Visible : Visibility.Collapsed;
        FitTasks(PageHost.ActualWidth);
        body.SizeChanged += (_, e) => FitTasks(e.NewSize.Width);
        body.Children.Add(taskPane);
        if (monthGrid) body.Children.Add(MonthGrid(first));
        else
        {
            var from = At(first);
            var to = At(last.AddDays(1));
            var events = data.Events.Where(e => e.Status != EventStatus.Cancelled && e.Start < to && e.End > from).ToArray();
            body.Children.Add(listView ? ReportCard(EventList(Agenda.Calendar,events)) : TimeGrid(first,days,events));
        }

        void Go(DateTime date, int? preferredDay = null)
        {
            SetCalendarDate(date,preferredDay);
            calendarOffset = null;
            Refresh();
        }
        var picker = new Calendar { SelectedDate = calendarDate, DisplayDate = calendarDate,
            FirstDayOfWeek = firstDayOfWeek, Language = Language };
        var popup = new Popup { Child = picker, Placement = PlacementMode.Bottom, StaysOpen = false };
        var date = first.ToString(T("MMMM yyyy","yyyy年M月"));
        if (first.Year != last.Year)
            date = first.ToString(T("MMM d yyyy","yyyy年M月d日")) + " – " + last.ToString(T("MMM d yyyy","yyyy年M月d日"));
        else if (!month && (listView || first.Month != last.Month))
            date = first.ToString(T("MMM d","M月d日")) + (days > 1 ? " – " + last.ToString(T("MMM d","M月d日")) : "")
                + first.ToString(T(", yyyy"," · yyyy年"));
        var title = FlatButton(date,() => popup.IsOpen = true);
        popup.PlacementTarget = title;
        title.ToolTip = T("Go to date","跳转到日期");
        title.HorizontalAlignment = HorizontalAlignment.Left;
        var caption = new StackPanel { Orientation = Orientation.Horizontal };
        caption.Children.Add(new TextBlock { Text = date, FontSize = date.Length > 20 ? 20 : 24, FontWeight = FontWeights.SemiBold,
            Margin = new Thickness(0,0,10,0) });
        caption.Children.Add(Symbol("\uE70D",12));
        title.Content = caption;
        title.Margin = new Thickness(0,0,12,6);
        picker.SelectedDatesChanged += (_,_) =>
        {
            if (picker.SelectedDate is DateTime selected)
            {
                popup.IsOpen = false;
                Run(() => Go(selected));
            }
        };

        void Shift(int step)
        {
            if (!month) { Go(calendarDate.AddDays(step * days)); return; }
            // Keep the requested day through short months, e.g. Jan 31 → Feb 28 → Mar 31.
            int preferred = preferredMonthDay ?? calendarDate.Day;
            var target = first.AddMonths(step);
            int day = Math.Min(preferred,DateTime.DaysInMonth(target.Year,target.Month));
            Go(target.AddDays(day - 1),preferred);
        }
        void Switch(CalendarPeriod next)
        {
            period = next;
            if (next == CalendarPeriod.Month) listView = false;
            Refresh();
        }
        var controls = Bar(
            IconButton("\uE76B",T("Previous period","上一期"),() => Shift(-1)),
            Btn(T("Today","今天"), () => Go(DateTime.Today)),
            IconButton("\uE76C",T("Next period","下一期"),() => Shift(1)),
            Btn(T("Week","周"),() => Switch(CalendarPeriod.Week),period == CalendarPeriod.Week),
            Btn(T("Day","日"),() => Switch(CalendarPeriod.Day),period == CalendarPeriod.Day),
            Btn(T("Month","月"),() => Switch(CalendarPeriod.Month),month),
            Btn(listView ? T("Grid","网格") : T("List","列表"),() => { listView = !listView; Refresh(); }),
            Btn(T("+  New event","＋  新建事件"),() => EditEvent(),true));
        foreach (FrameworkElement control in controls.Children) control.Height = 34;
        controls.Margin = new Thickness(0,0,-7,0);
        controls.HorizontalAlignment = HorizontalAlignment.Right;
        var top = new DockPanel { Margin = new Thickness(0,0,0,10) };
        var left = new StackPanel { Orientation = Orientation.Horizontal };
        tasksButton.Margin = new Thickness(0,0,12,6);
        left.Children.Add(tasksButton);
        left.Children.Add(title);
        top.SizeChanged += (_, e) => DockPanel.SetDock(left,e.NewSize.Width < 860 ? Dock.Top : Dock.Left);
        top.Children.Add(left);
        top.Children.Add(controls);
        DockPanel.SetDock(top,Dock.Top);
        page.Children.Add(top);
        page.Children.Add(body);
        return page;
    }

    private Border CalendarTasks()
    {
        var content = new DockPanel();
        var heading = new StackPanel { Margin = new Thickness(6,2,0,8) };
        heading.Children.Add(new TextBlock { Text = T("Tasks","任务栏"), FontSize = 17, FontWeight = FontWeights.SemiBold });
        var filter = new CheckBox { Content = T("Unscheduled only","仅显示未排期任务"), FontSize = 13,
            IsChecked = unscheduledOnly, Margin = new Thickness(0,6,0,0) };
        heading.Children.Add(filter);
        DockPanel.SetDock(heading,Dock.Top);
        content.Children.Add(heading);
        var list = new StackPanel();
        void Fill()
        {
            list.Children.Clear();
            var scheduled = data.Events.Where(e => e.Status == EventStatus.Planned && e.TaskId != null)
                .Select(e => e.TaskId!.Value).ToHashSet();
            var tasks = data.Tasks.Where(t => t.CompletedAt == null && (!unscheduledOnly || !scheduled.Contains(t.Id)))
                .ToLookup(t => t.MilestoneId);
            var milestones = data.Milestones.ToLookup(m => m.ProjectId);
            foreach (var p in data.Projects)
            {
                var group = milestones[p.Id].SelectMany(m => tasks[m.Id].Select(t => (m,t))).ToArray();
                if (group.Length == 0) continue;
                list.Children.Add(new TextBlock { Text = p.Title, ToolTip = p.Title, TextTrimming = TextTrimming.CharacterEllipsis,
                    Foreground = (Brush)FindResource("Muted"), FontSize = 12, FontWeight = FontWeights.SemiBold,
                    Margin = new Thickness(6,10,0,4) });
                foreach (var (milestone,task) in group)
                {
                    var label = T("Schedule ","安排事件 · ") + task.Title;
                    var button = FlatButton(label,() => EditEvent(taskId:task.Id));
                    button.ToolTip = label + "\n" + milestone.Title;
                    var text = new StackPanel();
                    text.Children.Add(new TextBlock { Text = task.Title, TextTrimming = TextTrimming.CharacterEllipsis,
                        FontWeight = FontWeights.SemiBold });
                    text.Children.Add(new TextBlock { Text = Hours(TimeSpan.FromMinutes(task.EstimatedMinutes)) + "  ·  " + milestone.Title,
                        TextTrimming = TextTrimming.CharacterEllipsis, Foreground = (Brush)FindResource("Muted"),
                        FontSize = 12, Margin = new Thickness(0,2,0,0) });
                    button.Content = new Border { Child = text, BorderBrush = ProjectBrush(p.Id),
                        BorderThickness = new Thickness(3,0,0,0), Padding = new Thickness(8,0,0,0), Margin = new Thickness(6,6,4,6) };
                    list.Children.Add(button);
                }
            }
            if (list.Children.Count == 0)
            {
                list.Children.Add(Hint(unscheduledOnly ? T("No unscheduled tasks.","暂无未排期任务。")
                    : T("Add tasks in a project to schedule them here.","在项目中添加任务后，即可在此排期。")));
            }
        }
        filter.Click += (_,_) => { unscheduledOnly = filter.IsChecked == true; Fill(); };
        Fill();
        var tip = Hint(period == CalendarPeriod.Month
            ? T("Select a task to schedule it. Double-click a blank area of a date to create an event.",
                "点击任务安排时间，或双击日期空白处新建事件。")
            : T("Select a task to schedule it. Double-click an empty time slot to create an event.",
                "点击任务安排时间，或双击日历空白时段新建事件。"));
        tip.FontSize = 12;
        tip.Margin = new Thickness(6,10,6,4);
        DockPanel.SetDock(tip,Dock.Bottom);
        if (!listView) content.Children.Add(tip);
        content.Children.Add(Scroll(list));
        var pane = ReportCard(content,10);
        pane.Width = 202;
        pane.Margin = new Thickness(0,0,12,0);
        return pane;
    }
}
