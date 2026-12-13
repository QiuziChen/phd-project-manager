using System;
using System.Linq;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;

namespace PhDProjectManager.Windows;

public partial class MainWindow
{
    private void CheckMonthCalendar()
    {
        var day = new DateTime(DateTime.Today.Year + 2,12,16);
        long Add(DateTime date) => store.SaveEvent(null,null,"Calendar event",At(date),At(date.AddHours(1)));
        for (int hour = 8; hour < 14; hour++) Add(day.AddHours(hour));
        Add(day.AddMonths(1));
        void Click(string name) =>
            Find<Button>(b => Equals(b.Content,name) || AutomationProperties.GetName(b) == name, PageHost)
                .RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
        void CheckDay(DateTime date)
        {
            string id = "Date" + date.ToString("yyyyMMdd");
            Find<Border>(b => AutomationProperties.GetAutomationId(b) == id);
        }

        SetCalendarDate(day);
        listView = false;
        showTasks = true;
        Navigate(Section.Calendar);
        Click("Month");
        if (period != CalendarPeriod.Month || listView || showMonthTasks)
            throw new Exception("The month grid should open on the current calendar date with the task pane hidden.");
        CheckDay(day);
        Click("Toggle task pane");
        if (!showMonthTasks) throw new Exception("The month task pane could not be expanded.");
        Click("Next period");
        if (calendarDate != day.AddMonths(1))
            throw new Exception("The month grid did not advance into January.");
        CheckDay(calendarDate);
        Click("Previous period");
        if (calendarDate != day || !showMonthTasks) throw new Exception("Month navigation lost its anchor or task pane.");
        Click("List");
        if (Find<DataGrid>().Items.Count != 6)
            throw new Exception("The monthly list omitted an event or included an adjacent month.");
        Click("Month");
        Click("Day");
        if (listView || period != CalendarPeriod.Day || showTasks != true)
            throw new Exception("The day grid lost its separate task-pane preference.");
        foreach (int year in new[] { 2027,2028 })
        {
            var end = new DateTime(year,1,31);
            SetCalendarDate(end);
            Click("Month");
            Click("Next period");
            if (calendarDate != end.AddMonths(1)) throw new Exception("February must use its last available date.");
            Click("Previous period");
            Click("Day");
            if (calendarDate != end) throw new Exception("Returning from February lost January 31.");
            Click("Month");
            Click("Next period");
            Click("Next period");
            if (calendarDate != new DateTime(year,3,31)) throw new Exception("March lost the preferred day.");
            Click("Previous period");
            Click("Day");
            Click("Previous period");
            var chosen = end.AddMonths(1).AddDays(-1);
            Click("Month");
            Click("Next period");
            if (calendarDate != chosen.AddMonths(1)) throw new Exception("Day navigation did not reset the preferred day.");
        }
        Click("Month");
        Click("Today");
        if (calendarDate != DateTime.Today)
            throw new Exception("Today should select the current month.");
        CheckDay(calendarDate);
        Click("Week");
        if (period != CalendarPeriod.Week || listView)
            throw new Exception("The week grid did not return.");
        Console.WriteLine("Windows calendar month navigation checks passed.");
    }
}
