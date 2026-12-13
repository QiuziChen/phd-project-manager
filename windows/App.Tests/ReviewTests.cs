using System;
using System.Linq;
using System.Windows.Controls;
using PhDProjectManager.Core;

namespace PhDProjectManager.Windows;

public partial class MainWindow
{
    private void CheckReviewActions()
    {
        var now = DateTimeOffset.Now;
        var task = new PlannerTask(1, 1, "Write", 60, null, null, "");
        PlannerEvent Entry(long id, int hour) => new(id, task.Id, task.Title, now.AddHours(hour),
            now.AddHours(hour + 2), EventStatus.Planned, null, null, "");
        var past = Entry(1, -3);
        var running = Entry(2, -1);
        var future = Entry(3, 1);
        var page = PageHost.Content;
        try
        {
            // Both the time grid and the month popup use this action list.
            if (!EventActions(future).Select(a => a.Label).SequenceEqual(["Edit event", "Delete"]) ||
                !EventActions(running).Select(a => a.Label).SequenceEqual(["Edit event", "Record work", "Skip", "Delete"]))
                throw new Exception("Calendar review actions must become available after the scheduled start.");

            PageHost.Content = EventList(Agenda.Calendar, [running, future]);
            var table = Find<DataGrid>();
            bool Enabled(string label) => Find<Button>(b => Equals(b.Content, label), PageHost).IsEnabled;
            table.SelectedIndex = 1;
            if (Enabled("Record work") || Enabled("Skip") || !Enabled("Edit event") || !Enabled("Delete"))
                throw new Exception("An unstarted event should only allow editing and deletion.");
            table.SelectedIndex = 0;
            if (!Enabled("Record work") || !Enabled("Skip"))
                throw new Exception("A running event should allow recording or skipping.");

            PageHost.Content = TaskRow(task, [past, running, future]);
            Find<TextBlock>(text => text.Text == "Awaiting review", PageHost);
            PageHost.Content = TaskRow(task, [past with { Status = EventStatus.Skipped }, future]);
            Find<TextBlock>(text => text.Text == "Scheduled", PageHost);
            PageHost.Content = TaskRow(task, [running]);
            Find<TextBlock>(text => text.Text == "Scheduled", PageHost);
            Find<TextBlock>(text => text.Text.Contains("In progress since"), PageHost);
            Console.WriteLine("Windows review actions and task status checks passed.");
        }
        finally
        {
            PageHost.Content = page;
        }
    }
}
