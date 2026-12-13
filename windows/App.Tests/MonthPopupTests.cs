using System;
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
    private void CheckMonthPopup()
    {
        var day = new DateTime(2030,12,16);
        var events = Enumerable.Range(8,7).Select(hour => new PlannerEvent(hour,null,"Meeting",
            At(day.AddHours(hour)),At(day.AddHours(hour + 1)),EventStatus.Planned,null,null,""));
        var entries = CalendarLayout.Arrange(events,day,1)
            .Select(slot => new MonthEntry(slot,"Meeting","",Brushes.Blue)).ToArray();
        var popup = new Popup();
        var previousLanguage = zh;
        var previousPeriod = period;
        var previousList = listView;
        Button CheckCount(int height, int count, string label)
        {
            var cell = MonthCell(day,day,entries,popup);
            var size = new Size(140,height);
            cell.Measure(size);
            cell.Arrange(new Rect(size));
            cell.UpdateLayout();
            var rows = Descendants(cell).OfType<Canvas>().Single().Children.OfType<Button>().ToArray();
            if (rows.Length != count || !Equals(rows[^1].Content,label) || AutomationProperties.GetName(rows[^1]) != label)
                throw new Exception($"Expected a visible month overflow button labelled '{label}'.");
            return rows[^1];
        }
        try
        {
            zh = false;
            CheckCount(64,1,"7 events");
            CheckCount(120,3,"+5 more");
            zh = true;
            CheckCount(64,1,"7 项事件");
            var more = CheckCount(120,3,"另有 5 项");

            period = CalendarPeriod.Month;
            listView = false;
            Navigate(Section.Calendar);
            var page = PageHost.Content;
            // A detached test cell doesn't get a native Popup.Opened notification.
            monthDayPopup = popup;
            more.RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
            var panel = popup.Child;
            var size = new Size(350,520);
            panel.Measure(size);
            panel.Arrange(new Rect(size));
            panel.UpdateLayout();
            if (Descendants(panel).OfType<Button>().Count(b => b.ToolTip != null) != entries.Length)
                throw new Exception("The month overflow button did not open all events.");
            nextEventStart = DateTimeOffset.Now.AddSeconds(-1);
            Tick();
            if (page != PageHost.Content || !popup.IsOpen)
                throw new Exception("A timer refresh replaced an open month detail.");
            popup.IsOpen = false;
            Tick();
            if (page == PageHost.Content)
                throw new Exception("A deferred calendar refresh was lost after closing the detail.");
        }
        finally
        {
            popup.IsOpen = false;
            monthDayPopup = null;
            zh = previousLanguage;
            period = previousPeriod;
            listView = previousList;
            Refresh();
        }
        Console.WriteLine("Windows month overflow and popup refresh checks passed.");
    }
}
