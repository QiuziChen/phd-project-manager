using System;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using PhDProjectManager.Core;

namespace PhDProjectManager.Windows;

public partial class MainWindow
{
    private sealed record Node(string Kind, long Id);
    private Node? selectedNode;
    private TreeViewItem Branch(string name, Node node) => new()
    {
        Header = name, Tag = node, IsExpanded = true, IsSelected = node == selectedNode,
        Padding = new Thickness(4,5,4,5), FontSize = 14
    };

    private FrameworkElement ProjectsPage()
    {
        var body = new DockPanel();
        var tools = Bar(Btn(T("New project","新建项目"),() => EditProject(),true));
        DockPanel.SetDock(tools,Dock.Top);
        body.Children.Add(tools);
        if (data.Projects.Count == 0)
        {
            body.Children.Add(Hint(T("Create a project to organise milestones and tasks.", "创建项目后，即可添加里程碑和任务。")));
            return body;
        }
        var area = new Grid();
        area.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(2,GridUnitType.Star) });
        area.ColumnDefinitions.Add(new ColumnDefinition { Width = new GridLength(3,GridUnitType.Star) });
        var tree = new TreeView { Padding = new Thickness(6), BorderBrush = (Brush)FindResource("Line") };
        var details = new ContentControl { Margin = new Thickness(18,0,0,0), HorizontalContentAlignment = HorizontalAlignment.Stretch };
        Grid.SetColumn(details,1);
        area.Children.Add(tree);
        area.Children.Add(details);
        selectedNode ??= new Node("project",data.Projects.First().Id);
        foreach (var project in data.Projects)
        {
            var p = Branch(project.Title,new Node("project",project.Id));
            foreach (var milestone in data.Milestones.Where(m => m.ProjectId == project.Id))
            {
                var m = Branch(milestone.Title,new Node("milestone",milestone.Id));
                foreach (var task in data.Tasks.Where(t => t.MilestoneId == milestone.Id))
                    m.Items.Add(Branch((task.CompletedAt.HasValue ? "✓ " : "") + task.Title,new Node("task",task.Id)));
                p.Items.Add(m);
            }
            tree.Items.Add(p);
        }
        tree.SelectedItemChanged += (_,_) =>
        {
            if ((tree.SelectedItem as TreeViewItem)?.Tag is not Node selected) return;
            selectedNode = selected;
            details.Content = Scroll(ProjectDetails(selected));
        };
        details.Content = Scroll(ProjectDetails(selectedNode));
        body.Children.Add(area);
        return body;
    }

    private FrameworkElement ProjectDetails(Node node)
    {
        var panel = new StackPanel();
        if (node.Kind == "project" && data.Projects.FirstOrDefault(p => p.Id == node.Id) is Project project)
        {
            panel.Children.Add(Sub(project.Title));
            if (project.Abbreviation.Length > 0) panel.Children.Add(Hint(project.Abbreviation));
            panel.Children.Add(Bar(Btn(T("New milestone","新建里程碑"),() => EditMilestone(project.Id),true),
                Btn(T("Edit project","编辑项目"),() => EditProject(project)), Btn(T("Delete","删除"),() => DeleteNode(node))));
            panel.Children.Add(Hint(T("Select a milestone to add tasks.", "选中里程碑后即可添加任务。")));
        }
        else if (node.Kind == "milestone" && data.Milestones.FirstOrDefault(m => m.Id == node.Id) is Milestone milestone)
        {
            panel.Children.Add(Sub(milestone.Title));
            panel.Children.Add(Hint(data.Projects.First(p => p.Id == milestone.ProjectId).Title));
            panel.Children.Add(Bar(Btn(T("New task","新建任务"),() => EditTask(milestone.Id),true),
                Btn(T("Edit milestone","编辑里程碑"),() => EditMilestone(milestone.ProjectId,milestone)),
                Btn(T("Delete","删除"),() => DeleteNode(node))));
        }
        else if (node.Kind == "task" && data.Tasks.FirstOrDefault(t => t.Id == node.Id) is PlannerTask task)
        {
            panel.Children.Add(Sub(task.Title));
            panel.Children.Add(Hint(TaskPath(task)));
            var done = task.CompletedAt.HasValue;
            var schedule = Btn(T("Schedule event","安排事件"),() => EditEvent(taskId: task.Id),true);
            schedule.IsEnabled = !done;
            panel.Children.Add(Bar(schedule,Btn(done ? T("Reopen task","重新打开任务") : T("Complete task","完成任务"),() =>
            {
                store.SetTaskCompleted(task.Id,!done);
                Refresh();
            }),Btn(T("Edit task","编辑任务"),() => EditTask(task.MilestoneId,task)),Btn(T("Delete","删除"),() => DeleteNode(node))));
            panel.Children.Add(Hint(T($"Estimate: {task.EstimatedMinutes} min",$"预计用时：{task.EstimatedMinutes} 分钟")));
            if (task.Due.HasValue) panel.Children.Add(Hint(T("Deadline: ","截止时间：") + Stamp(task.Due.Value)));
            if (task.CompletedAt.HasValue) panel.Children.Add(Hint(T("Completed: ","完成时间：") + Stamp(task.CompletedAt.Value)));
            if (task.Notes.Length > 0) panel.Children.Add(Hint(task.Notes));
            var entries = data.Events.Where(e => e.TaskId == task.Id && e.Status != EventStatus.Cancelled).OrderByDescending(e => e.Start).ToArray();
            if (entries.Length > 0)
            {
                panel.Children.Add(Sub(T("Calendar events","日历事件")));
                foreach (var e in entries) panel.Children.Add(Hint(Stamp(e.Start) + " – " + Stamp(e.End) + "  ·  " + Status(e)));
            }
        }
        return panel;
    }

    private void DeleteNode(Node node)
    {
        if (!Confirm(T("Delete the selected item, its contents and their work records?", "删除所选条目、下属条目及相关工时记录？"))) return;
        selectedNode = node.Kind switch
        {
            "task" => new Node("milestone",data.Tasks.First(t => t.Id == node.Id).MilestoneId),
            "milestone" => new Node("project",data.Milestones.First(m => m.Id == node.Id).ProjectId),
            _ => null
        };
        switch (node.Kind)
        {
            case "project": store.DeleteProject(node.Id); break;
            case "milestone": store.DeleteMilestone(node.Id); break;
            case "task": store.DeleteTask(node.Id); break;
        }
        Refresh();
    }
}
