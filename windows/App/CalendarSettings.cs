using System;
using System.Globalization;
using System.Linq;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;

namespace PhDProjectManager.Windows;

public partial class MainWindow
{
    private int calendarStartHour, calendarEndHour, calendarZoom;

    private void ReadCalendarDisplaySettings()
    {
        int Read(string key, int fallback, int min, int max) =>
            int.TryParse(store.GetSetting(key), CultureInfo.InvariantCulture, out var n) && n >= min && n <= max ? n : fallback;
        calendarStartHour = Read("calendarStartHour",10,0,23);
        calendarEndHour = Read("calendarEndHour",Math.Max(20,calendarStartHour+1),calendarStartHour+1,24);
        calendarZoom = Read("calendarZoomPercent",100,60,200);
    }

    private void CalendarDisplaySettings(StackPanel panel)
    {
        var row = Bar();
        ComboBox Picker(string id, string label, string[] choices, int index)
        {
            var caption = Hint(label);
            var box = new ComboBox { ItemsSource = choices, SelectedIndex = index, MinWidth = 112,
                Margin = new Thickness(0,0,22,0) };
            AutomationProperties.SetAutomationId(box,id);
            AutomationProperties.SetLabeledBy(box,caption);
            var column = new StackPanel();
            column.Children.Add(caption);
            column.Children.Add(box);
            row.Children.Add(column);
            return box;
        }

        string[] HoursFrom(int first) => Enumerable.Range(first,25-first).Select(h => $"{h:D2}:00").ToArray();
        var start = Picker("CalendarStartHour", T("Opens at","起始时间"),HoursFrom(0)[..24],calendarStartHour);
        var end = Picker("CalendarEndHour", T("Shows until","结束时间"),HoursFrom(calendarStartHour+1),
            calendarEndHour-calendarStartHour-1);
        var scales = Enumerable.Range(6,15).Select(n => n*10).Append(calendarZoom).Distinct().Order().ToArray();
        var scale = Picker("CalendarZoom", T("Zoom","缩放"),scales.Select(n => $"{n}%").ToArray(),
            Array.IndexOf(scales,calendarZoom));
        void Save(string key, int value)
        {
            store.SetSetting(key, value.ToString(CultureInfo.InvariantCulture));
            calendarOffset = null;
        }
        start.SelectionChanged += (_,_) => Run(() =>
        {
            if (start.SelectedIndex < 0) return;
            Save("calendarStartHour",start.SelectedIndex);
            calendarStartHour = start.SelectedIndex;
            calendarEndHour = Math.Max(calendarEndHour,calendarStartHour+1);
            end.ItemsSource = HoursFrom(calendarStartHour+1);
            end.SelectedIndex = calendarEndHour-calendarStartHour-1;
        });
        end.SelectionChanged += (_,_) => Run(() =>
        {
            if (end.SelectedIndex < 0) return;
            int value = calendarStartHour+1+end.SelectedIndex;
            Save("calendarEndHour",value);
            calendarEndHour = value;
        });
        scale.SelectionChanged += (_,_) => Run(() =>
        {
            if (scale.SelectedIndex < 0) return;
            Save("calendarZoomPercent",scales[scale.SelectedIndex]);
            calendarZoom = scales[scale.SelectedIndex];
        });
        panel.Children.Add(row);
        panel.Children.Add(Hint(T("The day and week grids open at this time. Scroll to see the rest of the day.",
            "日视图和周视图打开时从所选时段开始显示。可滚动查看全天。")));
    }

    private DateTimeOffset SuggestedStart(DateTime day)
    {
        var now = DateTimeOffset.Now;
        if (day.Date != now.LocalDateTime.Date) return At(day.Date.AddHours(calendarStartHour));
        // Round up to a local quarter-hour without moving a late-night event into tomorrow.
        long quarter = TimeSpan.TicksPerMinute * 15;
        var rounded = now.AddTicks((quarter - now.Ticks % quarter) % quarter);
        return rounded.LocalDateTime.Date == day.Date ? rounded : At(day.Date.AddMinutes(1425));
    }
}
