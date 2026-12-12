using System;
using System.Collections.Generic;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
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

    private FrameworkElement EventList(IEnumerable<PlannerEvent> events)
    {
        var entries = events.ToArray();
        if (entries.Length == 0) return Hint(T("No events in this period.", "此时段没有事件。"));
        var rows = entries.Select(e => new EventRow(e,Stamp(e.Start) + " – " +
            (e.Start.LocalDateTime.Date == e.End.LocalDateTime.Date ? e.End.LocalDateTime.ToString("HH:mm") : Stamp(e.End)),e.Title,Status(e))).ToArray();
        var table = Table(rows,(T("Time","时间"),"Time",220),(T("Event","事件"),"Name",0),(T("Status","状态"),"State",120));
        var host = new DockPanel();
        var detail = Hint("");
        var controls = new StackPanel();
        var edit = Btn(T("Edit event","编辑事件"),() => EditEvent(((EventRow)table.SelectedItem).Event));
        var record = Btn(T("Record work","记录投入"),() => RecordEvent(((EventRow)table.SelectedItem).Event),true);
        var skip = Btn(T("Skip","本次未做"),() =>
        {
            store.Skip(((EventRow)table.SelectedItem).Event.Id);
            Refresh();
        });
        var delete = Btn(T("Delete","删除"),() =>
        {
            if (!Confirm(T("Delete this calendar event?","删除此日历事件？"))) return;
            store.DeleteEvent(((EventRow)table.SelectedItem).Event.Id);
            Refresh();
        });
        controls.Children.Add(Bar(record,skip,edit,delete));
        controls.Children.Add(detail);
        DockPanel.SetDock(controls,Dock.Bottom);
        host.Children.Add(controls);
        host.Children.Add(table);
        void Select()
        {
            var e = (table.SelectedItem as EventRow)?.Event;
            var planned = e?.Status == EventStatus.Planned;
            var editable = planned && !data.Tasks.Any(t => t.Id == e!.TaskId && t.CompletedAt != null);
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
        table.SelectedIndex = 0;
        Select();
        return host;
    }

    private FrameworkElement TodayPage()
    {
        var day = DateTime.Today;
        var nowStats = data.Stats(At(day),At(day.AddDays(1)));
        var area = new DockPanel();
        var top = new StackPanel();
        top.Children.Add(Bar(Btn(T("New event","新建事件"),() => EditEvent(),true),Btn(T("Open calendar","打开日历"),() =>
        { calendarDate = day; Navigate(Section.Calendar); })));
        top.Children.Add(Hint(Day(day) + "  ·  " + T("Recorded today: ","今日已记录：") + Hours(nowStats.Actual)));
        DockPanel.SetDock(top,Dock.Top);
        area.Children.Add(top);
        var pending = Pending();
        var events = data.Events.Where(e => e.Status != EventStatus.Cancelled && e.Start < At(day.AddDays(1)) && e.End > At(day)).OrderBy(e => e.Start);
        var list = new TabControl();
        list.Items.Add(new TabItem { Header = T("Today's events","今日事件"), Content = EventList(events), Padding = new Thickness(8) });
        list.Items.Add(new TabItem { Header = T($"Awaiting review ({pending.Length})",$"待确认（{pending.Length}）"), Content = EventList(pending), Padding = new Thickness(8) });
        list.SelectedIndex = pending.Length > 0 ? 1 : 0;
        area.Children.Add(list);
        return area;
    }

    private FrameworkElement CalendarPage()
    {
        var start = weekCalendar ? Monday(calendarDate) : calendarDate.Date;
        var finish = start.AddDays(weekCalendar ? 7 : 1);
        var top = new StackPanel();
        void Move(int direction) { calendarDate = calendarDate.AddDays(direction * (weekCalendar ? 7 : 1)); Refresh(); }
        var day = new DatePicker { Width = 143, SelectedDate = calendarDate, Margin = new Thickness(0,0,7,6) };
        day.SelectedDateChanged += (_,_) => { if (day.SelectedDate is DateTime d && d != calendarDate) { calendarDate = d; Run(Refresh); } };
        top.Children.Add(Bar(Btn(T("Previous","上一期"),() => Move(-1)),day,Btn(T("Next","下一期"),() => Move(1)),
            Btn(T("Today","今天"),() => { calendarDate = DateTime.Today; Refresh(); }),
            Btn(T("New event","新建事件"),() => EditEvent(),true)));
        top.Children.Add(Bar(Btn(T("Week","周"),() => { weekCalendar = true; Refresh(); },weekCalendar),
            Btn(T("Day","日"),() => { weekCalendar = false; Refresh(); },!weekCalendar)));
        top.Children.Add(Sub(weekCalendar ? Day(start) + " – " + Day(finish.AddDays(-1)) : Day(start)));
        var area = new DockPanel();
        DockPanel.SetDock(top,Dock.Top);
        area.Children.Add(top);
        area.Children.Add(EventList(data.Events.Where(e => e.Status != EventStatus.Cancelled && e.Start < At(finish) && e.End > At(start)).OrderBy(e => e.Start)));
        return area;
    }
}
