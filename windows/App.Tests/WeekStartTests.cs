using System;
using System.Linq;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;

namespace PhDProjectManager.Windows;

public partial class MainWindow
{
    private void CheckWeekStart()
    {
        Navigate(Section.Settings);
        var picker = Find<ComboBox>(box => AutomationProperties.GetAutomationId(box) == "FirstDayOfWeek");
        if (!Equals(picker.SelectedItem,"Monday") || picker.Items.Count != 7)
            throw new Exception("The calendar must default to Monday and offer all weekdays.");
        picker.SelectedItem = "Sunday";
        if (firstDayOfWeek != DayOfWeek.Sunday || store.GetSetting("firstDayOfWeek") != "Sunday")
            throw new Exception("Selecting Sunday did not update and save the week start.");

        ComboBox Setting(string id) => Find<ComboBox>(box => AutomationProperties.GetAutomationId(box) == id);
        var startHour = Setting("CalendarStartHour");
        var endHour = Setting("CalendarEndHour");
        var zoom = Setting("CalendarZoom");
        if (!Equals(startHour.SelectedItem,"10:00") || !Equals(endHour.SelectedItem,"20:00") ||
            !Equals(zoom.SelectedItem,"100%")) throw new Exception("Unexpected calendar display defaults.");
        startHour.SelectedItem = "23:00";
        if (endHour.Items.Count != 1 || !Equals(endHour.SelectedItem,"24:00"))
            throw new Exception("The end of the visible range should be later than the start.");
        startHour.SelectedItem = "07:00";
        endHour.SelectedItem = "19:00";
        zoom.SelectedItem = "130%";

        var sunday = new DateTime(2026,12,27);
        // Events ending at the start or starting at the end are outside this cross-year week.
        long Add(int hour) => store.SaveEvent(null,null,"Week boundary",At(sunday.AddHours(hour)),At(sunday.AddHours(hour+1)));
        long[] ids = [Add(-1),Add(0),Add(167),Add(168)];
        var reopened = new MainWindow(storage);
        try
        {
            if (reopened.firstDayOfWeek != DayOfWeek.Sunday)
                throw new Exception("The week preference was lost on reopening.");
            if (reopened.calendarStartHour != 7 || reopened.calendarEndHour != 19 || reopened.calendarZoom != 130 ||
                reopened.SuggestedStart(DateTime.Today.AddDays(1)).LocalDateTime.Hour != 7)
                throw new Exception("Calendar display preferences or the suggested event time were lost.");
            reopened.SetCalendarDate(new DateTime(2027,1,1));
            reopened.Navigate(Section.Calendar);
            Button ButtonNamed(string label) => reopened.Find<Button>(b =>
                Equals(b.Content,label) || AutomationProperties.GetName(b) == label,reopened.PageHost);
            void Click(string label) => ButtonNamed(label).RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
            if (Grid.GetColumn(ButtonNamed(Day(sunday))) != 1 || Grid.GetColumn(ButtonNamed(Day(sunday.AddDays(6)))) != 7)
                throw new Exception("The weekly calendar should run from Sunday through Saturday.");
            Click("List");
            var visible = reopened.Find<DataGrid>().Items.OfType<EventRow>().Select(row => row.Event.Id).Where(ids.Contains);
            if (!visible.SequenceEqual(ids[1..3])) throw new Exception("The weekly list used the wrong week boundaries.");
            Click("Month");
            var dates = reopened.Find<UniformGrid>(grid => grid.Columns == 7 && grid.Rows > 1,reopened.PageHost);
            if (AutomationProperties.GetAutomationId(dates.Children[0]) != "Date20261227")
                throw new Exception("The monthly calendar lost the Sunday first column.");

            store.SetReview("week",new DateOnly(2026,12,28),"Original Monday review");
            reopened.statisticsDate = reopened.calendarDate;
            reopened.Navigate(Section.Statistics);
            reopened.Find<TextBlock>(text => text.Text == "Original Monday review",reopened.PageHost);
            Console.WriteLine("Windows week start and persistence checks passed.");
        }
        finally
        {
            reopened.closing = true;
            reopened.Close();
        }
    }
}
