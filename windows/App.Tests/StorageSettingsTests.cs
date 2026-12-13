using System;
using System.IO;
using System.Windows.Automation;
using System.Windows.Controls;
using PhDProjectManager.Core;

namespace PhDProjectManager.Windows;

public partial class MainWindow
{
    private static void CheckStorageSettings()
    {
        var folder = Directory.CreateTempSubdirectory("phd-storage-window-");
        try
        {
            using var locations = new PlannerStorage(folder.FullName);
            locations.Open();
            locations.Store.SetSetting("language", "en");
            locations.Store.SetSetting("reminders", "off");
            locations.Store.SaveProject(null, "Original", "A");
            var window = new MainWindow(locations);
            try
            {
                Button ActionButton(string id) => window.Find<Button>(b => AutomationProperties.GetAutomationId(b) == id);
                string PathLabel() => window.Find<TextBlock>(t => AutomationProperties.GetAutomationId(t) == "DatabasePath").Text;
                window.Navigate(Section.Settings);
                if (PathLabel() != locations.DatabasePath || ActionButton("RestoreDataFolder").IsEnabled ||
                    !ActionButton("ChangeDataFolder").IsEnabled || !ActionButton("OpenDataFolder").IsEnabled)
                    throw new Exception("The default location controls are incorrect.");

                var other = folder.CreateSubdirectory("另一目录");
                window.SwitchStorage(other.FullName, existing: false);
                if (!ActionButton("RestoreDataFolder").IsEnabled || PathLabel() != Path.Combine(other.FullName, "data.db") ||
                    window.data.Projects.Count != 1) throw new Exception("Copied data not active in Settings.");
                locations.Store.SaveProject(null, "Second project", "B");
                locations.Store.SetSetting("language", "zh-Hans");
                locations.Store.SetSetting("firstDayOfWeek", "Sunday");
                window.selectedNode = new Node("project", 2);
                window.selectedEvents[Agenda.Today] = 2;
                window.SwitchStorage(folder.FullName, existing: true);
                if (window.selectedNode != null || window.selectedEvents.Count != 0 || window.data.Projects.Count != 1 ||
                    window.firstDayOfWeek != DayOfWeek.Monday || window.zh || ActionButton("RestoreDataFolder").IsEnabled)
                    throw new Exception("Restoring the default location kept stale selection or data.");
                window.SwitchStorage(other.FullName, existing: true);
                if (window.data.Projects.Count != 2 || !window.zh || window.firstDayOfWeek != DayOfWeek.Sunday)
                    throw new Exception("Switching to an existing database lost its settings or projects.");
                window.SwitchStorage(folder.FullName, existing: true);
                Console.WriteLine("Windows storage settings checks passed.");
            }
            finally
            {
                window.closing = true;
                window.Close();
            }
        }
        finally { folder.Delete(recursive: true); }
    }
}
