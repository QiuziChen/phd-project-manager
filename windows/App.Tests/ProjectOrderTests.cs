using System;
using System.Linq;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Input;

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
            var firstMilestone = store.SaveMilestone(null, first, "Draft");
            var firstTask = store.SaveTask(null, firstMilestone, "Read", 30, null, "");
            var secondMilestone = store.SaveMilestone(null, second, "Revision");
            var secondTask = store.SaveTask(null, secondMilestone, "Write", 30, null, "");
            var anotherTask = store.SaveTask(null, secondMilestone, "Check", 30, null, "");
            store.SetTaskCompleted(store.SaveTask(null, secondMilestone, "Done", 30, null, ""), true);
            Refresh();
            Link(first).RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
            if (FocusManager.GetFocusedElement(this) != Link(first))
                throw new Exception("Clicking a project lost focus on the replacement sidebar button.");
            var color = ProjectBrush(first);
            MoveProject(second, first, after: false);
            if (FocusManager.GetFocusedElement(this) != Link(second))
                throw new Exception("The moved project lost focus for subsequent keyboard reordering.");
            if (section != Section.Projects || SelectedProjectId() != first || Heading.Text != "First" ||
                ProjectBrush(first) != color)
                throw new Exception("Moving another project changed the selected project or its color.");
            var rows = Descendants(Navigation).OfType<Button>().ToList();
            if (rows.IndexOf(Link(second)) >= rows.IndexOf(Link(first)))
                throw new Exception("The sidebar did not reflect the new project order.");
            if (!EventTaskChoices().Select(c => c.Id).SequenceEqual([null, secondTask, anotherTask, firstTask]))
                throw new Exception("The event editor did not follow the sidebar order or included a completed task.");
            Link(second).RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
            if (SelectedProjectId() != second || Heading.Text != "Second")
                throw new Exception("Project navigation failed after reordering.");
            long third = store.SaveProject(null, "Third", "C");
            Refresh();
            Link(third).RaiseEvent(new RoutedEventArgs(Button.ClickEvent));
            DeleteConfirmedNode(new Node("project",third));
            if (SelectedProjectId() != second || Heading.Text != "Second")
                throw new Exception("Deleting the selected project did not select the first remaining project.");
            MoveProject(first, second, after: false);
            if (SelectedProjectId() != second || Heading.Text != "Second")
                throw new Exception("Reordering changed the project displayed after deletion.");
            if (!EventTaskChoices().Select(c => c.Id).SequenceEqual([null, firstTask, secondTask, anotherTask]))
                throw new Exception("The event editor retained the previous project order.");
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
