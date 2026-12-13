using System;
using System.Linq;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;

namespace PhDProjectManager.Windows;

public partial class MainWindow
{
    private void CheckProjectOrder()
    {
        long first = store.SaveProject(null, "First", "A");
        long second = store.SaveProject(null, "Second", "B");
        Button Link(long id) => Find<Button>(button => AutomationProperties.GetAutomationId(button) == "NavProject" + id);
        var previousSection = section;
        var previousSelection = selectedNode;
        try
        {
            Refresh();
            Link(first).RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
            var color = ProjectBrush(first);
            MoveProject(second, first, after: false);
            if (section != Section.Projects || SelectedProjectId() != first || Heading.Text != "First" ||
                ProjectBrush(first) != color)
                throw new Exception("Moving another project changed the selected project or its color.");
            var rows = Descendants(Navigation).OfType<Button>().ToList();
            if (rows.IndexOf(Link(second)) >= rows.IndexOf(Link(first)))
                throw new Exception("The sidebar did not reflect the new project order.");
            Link(second).RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
            if (SelectedProjectId() != second || Heading.Text != "Second")
                throw new Exception("Project navigation failed after reordering.");
            Console.WriteLine("Windows sidebar project order checks passed.");
        }
        finally
        {
            store.DeleteProject(first);
            store.DeleteProject(second);
            selectedNode = previousSelection;
            Navigate(previousSection);
        }
    }
}
