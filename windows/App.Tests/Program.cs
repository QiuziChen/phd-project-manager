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
    [STAThread]
    public static void Main()
    {
        var app = new App();
        app.InitializeComponent();
        using var db = new PlannerStore(":memory:");
        db.SetSetting("language","en");
        db.SetSetting("reminders","off");
        var day = DateTime.Today.AddDays(-1);
        long Add(int hour) => db.SaveEvent(null,null,"Same title",At(day.AddHours(hour)),At(day.AddHours(hour+1)));
        long first = Add(10), second = Add(12);
        var window = new MainWindow(db);
        try
        {
            window.calendarDate = day;
            window.listView = true;
            window.Navigate(Section.Calendar);
            window.Find<DataGrid>().SelectedIndex = 1;
            Add(8); // Selection must survive a change in row order.
            window.nextEventStart = DateTimeOffset.Now.AddSeconds(-1);
            window.Tick();
            window.CheckSelected(second);
            window.Find<Button>(button => Equals(button.Content,"Skip")).RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
            if (db.Read().Events.Single(e => e.Status == EventStatus.Skipped).Id != second)
                throw new Exception("Skip targeted the wrong event after a refresh.");

            window.Navigate(Section.Today);
            var tabs = window.Find<TabControl>();
            tabs.SelectedIndex = 0;
            window.Refresh();
            if (window.Find<TabControl>().SelectedIndex != 0) throw new Exception("Today tab changed on refresh.");
            window.Find<TabControl>().SelectedIndex = 1;
            window.Find<DataGrid>().SelectedIndex = 1;
            window.Refresh();
            window.CheckSelected(first);
            db.Skip(first);
            window.Refresh();
            if (window.Find<DataGrid>().SelectedItem != null || window.Find<Button>(b => Equals(b.Content,"Skip")).IsEnabled)
                throw new Exception("An unrelated pending event became actionable.");
            Console.WriteLine("Windows agenda refresh checks passed.");
            window.CheckProjectOrder();
            window.CheckMonthCalendar();
            window.CheckMonthPopup();
            window.CheckWeekStart();
        }
        finally
        {
            window.closing = true;
            window.Close();
            app.Shutdown();
        }
    }

    private void CheckSelected(long expected)
    {
        if ((Find<DataGrid>().SelectedItem as EventRow)?.Event.Id != expected)
            throw new Exception("Event selection did not survive a refresh.");
    }

    private T Find<T>(Func<T,bool>? filter = null, DependencyObject? scope = null) where T : DependencyObject
    {
        var root = (Grid)Content;
        var size = new Size(1100,720);
        root.Measure(size);
        root.Arrange(new Rect(size));
        root.UpdateLayout();
        return Descendants(scope ?? root).OfType<T>().Single(item => filter == null || filter(item));
    }

    private static IEnumerable<DependencyObject> Descendants(DependencyObject parent)
    {
        for (var i = 0; i < VisualTreeHelper.GetChildrenCount(parent); i++)
        {
            var child = VisualTreeHelper.GetChild(parent,i);
            yield return child;
            foreach (var descendant in Descendants(child)) yield return descendant;
        }
    }
}
