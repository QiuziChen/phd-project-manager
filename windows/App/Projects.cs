using System;
using System.Collections.Generic;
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
    private sealed record Node(string Kind, long Id);
    private Node? selectedNode;
    private readonly HashSet<long> collapsedMilestones = [];
    private readonly HashSet<long> expandedTasks = [];

    private long? SelectedProjectId()
    {
        var node = selectedNode;
        if (node?.Kind == "task" && data.Tasks.FirstOrDefault(t => t.Id == node.Id) is { } task)
            node = new Node("milestone", task.MilestoneId);
        if (node?.Kind == "milestone" && data.Milestones.FirstOrDefault(m => m.Id == node.Id) is { } milestone)
            return milestone.ProjectId;
        if (node?.Kind == "project" && data.Projects.Any(p => p.Id == node.Id)) return node.Id;
        return data.Projects.FirstOrDefault()?.Id;
    }

    private FrameworkElement ProjectsPage()
    {
        var page = new StackPanel();
        if (SelectedProjectId() is not long projectId)
        {
            page.Children.Add(Hint(T("Create a project to organise milestones and tasks.", "创建项目后，即可添加里程碑和任务。")));
            page.Children.Add(Bar(Btn(T("New project","新建项目"),() => EditProject(),true)));
            return page;
        }
        var project = data.Projects.First(p => p.Id == projectId);
        var milestones = data.Milestones.Where(m => m.ProjectId == projectId).ToArray();
        var tasks = data.Tasks.ToLookup(t => t.MilestoneId);
        var events = data.Events.Where(e => e.TaskId.HasValue && e.Status != EventStatus.Cancelled)
            .OrderBy(e => e.Start).ToLookup(e => e.TaskId);
        var total = milestones.Sum(m => tasks[m.Id].Count());
        var done = milestones.Sum(m => tasks[m.Id].Count(t => t.CompletedAt.HasValue));
        var summary = new DockPanel { Margin = new Thickness(0,0,0,12) };
        var menu = ProjectMenu(project.Title, T("Edit project","编辑项目"), () => EditProject(project),
            T("Delete project","删除项目"), new Node("project",projectId));
        DockPanel.SetDock(menu,Dock.Right);
        summary.Children.Add(menu);
        var add = Btn(T("New milestone","新建里程碑"),() => EditMilestone(projectId),true);
        add.Margin = new Thickness(8,0,8,0);
        DockPanel.SetDock(add,Dock.Right);
        summary.Children.Add(add);
        if (project.Abbreviation.Length > 0)
        {
            var badge = ProjectBadge(project.Abbreviation,ProjectBrush(projectId),Brushes.White);
            badge.Margin = new Thickness(0,0,12,0);
            summary.Children.Add(badge);
        }
        var milestoneLabel = milestones.Length == 1 ? "1 milestone" : $"{milestones.Length} milestones";
        summary.Children.Add(new TextBlock {
            Text = T($"{milestoneLabel}  ·  Tasks completed {done}/{total}",
                     $"{milestones.Length} 个里程碑  ·  已完成 {done}/{total} 项任务"),
            TextWrapping = TextWrapping.Wrap, VerticalAlignment = VerticalAlignment.Center,
            Foreground = (Brush)FindResource("Muted")
        });
        page.Children.Add(summary);
        if (milestones.Length == 0)
            page.Children.Add(Hint(T("Add a milestone to start planning tasks.", "新建里程碑后，即可添加任务。")));
        foreach (var milestone in milestones)
            page.Children.Add(MilestoneCard(milestone,tasks[milestone.Id].ToArray(),events));
        return Scroll(page);
    }

    private Button ProjectMenu(string name, string edit, Action onEdit, string delete, Node node)
    {
        var menu = new ContextMenu { Placement = PlacementMode.Bottom };
        var editItem = new MenuItem { Header = edit };
        editItem.Click += (_,_) => Run(onEdit);
        var deleteItem = new MenuItem { Header = delete, Foreground = ColorBrush("#B42318") };
        deleteItem.Click += (_,_) => Run(() => DeleteNode(node));
        menu.Items.Add(editItem);
        menu.Items.Add(deleteItem);
        var button = Btn("⋯", () => menu.IsOpen = true);
        button.Margin = new Thickness(0);
        button.Padding = new Thickness(9,3,9,3);
        button.FontSize = 18;
        button.ToolTip = T("More options","更多选项");
        AutomationProperties.SetName(button, name + " · " + button.ToolTip);
        menu.PlacementTarget = button;
        button.ContextMenu = menu;
        return button;
    }

    private static Border ProjectBadge(string text, Brush foreground, Brush background) => new()
    {
        Background = background, Padding = new Thickness(9,3,9,3), CornerRadius = new CornerRadius(5),
        VerticalAlignment = VerticalAlignment.Center, MaxWidth = 128,
        Child = new TextBlock { Text = text, ToolTip = text, FontSize = 12, FontWeight = FontWeights.SemiBold,
            Foreground = foreground, TextTrimming = TextTrimming.CharacterEllipsis }
    };

    private Button RevealButton(string label, FrameworkElement header, FrameworkElement body, bool open,
        Action<bool> setOpen)
    {
        var arrow = new TextBlock { FontFamily = new FontFamily("Segoe Fluent Icons, Segoe MDL2 Assets"),
            FontSize = 11, VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(4,0,12,0) };
        var content = new DockPanel();
        content.Children.Add(arrow);
        content.Children.Add(header);
        void Reveal(bool visible)
        {
            body.Visibility = visible ? Visibility.Visible : Visibility.Collapsed;
            arrow.Text = visible ? "\uE70D" : "\uE76C";
        }
        Reveal(open);
        var button = Btn("", () =>
        {
            var visible = body.Visibility != Visibility.Visible;
            setOpen(visible);
            Reveal(visible);
        });
        button.Content = content;
        button.HorizontalContentAlignment = HorizontalAlignment.Stretch;
        button.Background = button.BorderBrush = Brushes.Transparent;
        button.Padding = new Thickness(0,6,6,6);
        button.Margin = new Thickness(0);
        AutomationProperties.SetName(button,label);
        return button;
    }

    private FrameworkElement MilestoneCard(Milestone milestone, PlannerTask[] tasks,
        ILookup<long?, PlannerEvent> events)
    {
        var header = new DockPanel { Margin = new Thickness(12,10,14,10) };
        var node = new Node("milestone",milestone.Id);
        var menu = ProjectMenu(milestone.Title,T("Edit milestone","编辑里程碑"),
            () => EditMilestone(milestone.ProjectId,milestone),T("Delete milestone","删除里程碑"),node);
        DockPanel.SetDock(menu,Dock.Right);
        header.Children.Add(menu);
        var add = Btn(T("New task","新建任务"),() => EditTask(milestone.Id));
        add.Margin = new Thickness(4,0,8,0);
        DockPanel.SetDock(add,Dock.Right);
        header.Children.Add(add);
        var done = tasks.Count(t => t.CompletedAt.HasValue);
        var progress = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
        progress.Children.Add(new ProgressBar { Width = 78, Height = 5, Maximum = Math.Max(1,tasks.Length), Value = done,
            Foreground = ProjectBrush(milestone.ProjectId), Background = (Brush)FindResource("Line") });
        progress.Children.Add(new TextBlock { Text = $"{done}/{tasks.Length}", FontSize = 13,
            Foreground = (Brush)FindResource("Muted"), Margin = new Thickness(10,0,10,0) });
        DockPanel.SetDock(progress,Dock.Right);
        header.Children.Add(progress);
        var rows = new StackPanel();
        foreach (var task in tasks)
            rows.Children.Add(TaskRow(task,events[task.Id].ToArray()));
        if (tasks.Length == 0)
            rows.Children.Add(new TextBlock { Text = T("No tasks yet","暂无任务"), Margin = new Thickness(42,0,0,16),
                Foreground = (Brush)FindResource("Muted") });
        if (selectedNode is { Kind: "task", Id: var taskId } && tasks.Any(t => t.Id == taskId))
            collapsedMilestones.Remove(milestone.Id);
        var title = new TextBlock { Text = milestone.Title, ToolTip = milestone.Title, FontSize = 16,
            FontWeight = FontWeights.SemiBold, TextTrimming = TextTrimming.CharacterEllipsis };
        header.Children.Add(RevealButton(milestone.Title,title,rows,!collapsedMilestones.Contains(milestone.Id),open =>
        {
            selectedNode = node;
            if (open) collapsedMilestones.Remove(milestone.Id);
            else collapsedMilestones.Add(milestone.Id);
        }));
        if (selectedNode == node) header.Loaded += (_,_) => header.BringIntoView();
        var card = new StackPanel();
        card.Children.Add(header);
        card.Children.Add(rows);
        return new Border { Background = Brushes.White, CornerRadius = new CornerRadius(8), BorderThickness = new Thickness(1),
            BorderBrush = (Brush)FindResource("Line"), Margin = new Thickness(0,0,4,14), Child = card };
    }

    private FrameworkElement TaskRow(PlannerTask task, PlannerEvent[] entries)
    {
        var node = new Node("task",task.Id);
        var done = task.CompletedAt.HasValue;
        var row = new DockPanel();
        var check = new CheckBox { IsChecked = done, VerticalAlignment = VerticalAlignment.Center,
            ToolTip = done ? T("Reopen task","重新打开任务") : T("Complete task","完成任务") };
        AutomationProperties.SetName(check,task.Title);
        check.Click += (_,_) => Run(() =>
        {
            check.IsChecked = done;
            store.SetTaskCompleted(task.Id,!done);
            selectedNode = node;
            Refresh();
        });
        row.Children.Add(check);
        var now = DateTimeOffset.Now;
        var planned = entries.Where(e => e.Status == EventStatus.Planned);
        var awaiting = planned.FirstOrDefault(e => e.End <= now);
        var next = planned.FirstOrDefault(e => e.End > now);
        var status = done ? ProjectBadge(T("Completed","已完成"),ColorBrush("#0F6B38"),ColorBrush("#E0F5E9"))
            : awaiting != null ? ProjectBadge(Status(awaiting),ColorBrush("#8A4600"),ColorBrush("#FFF0DB"))
            : next == null ? ProjectBadge(T("Unscheduled","未排期"),(Brush)FindResource("Muted"),ColorBrush("#F0F0F0"))
            : ProjectBadge(T("Scheduled","已排期"),(Brush)FindResource("Accent"),ColorBrush("#E4F1FF"));
        DockPanel.SetDock(status,Dock.Right);
        row.Children.Add(status);
        var text = new StackPanel();
        text.Children.Add(new TextBlock { Text = task.Title, ToolTip = task.Title, FontWeight = FontWeights.SemiBold,
            TextTrimming = TextTrimming.CharacterEllipsis, TextDecorations = done ? TextDecorations.Strikethrough : null,
            Foreground = (Brush)FindResource(done ? "Muted" : "Ink") });
        var info = T($"Estimate {task.EstimatedMinutes} min",$"预计 {task.EstimatedMinutes} 分钟");
        if (task.Due is { } due) info += T("  ·  Due ","  ·  截止 ") + Stamp(due);
        if (!done && next != null)
            info += (next.Start <= now ? T("  ·  In progress since ","  ·  进行中，开始于 ") : T("  ·  Scheduled ","  ·  排期 ")) + Stamp(next.Start);
        text.Children.Add(new TextBlock { Text = info, FontSize = 12, Foreground = (Brush)FindResource("Muted"),
            Margin = new Thickness(0,3,0,0), TextWrapping = TextWrapping.Wrap });
        var details = new StackPanel { Margin = new Thickness(48,0,0,4) };
        void ExpandTask(bool open)
        {
            if (!open) { expandedTasks.Remove(task.Id); return; }
            expandedTasks.Add(task.Id);
            if (details.Children.Count > 0) return;
            if (task.CompletedAt is { } completed) details.Children.Add(Hint(T("Completed: ","完成时间：") + Stamp(completed)));
            if (task.Notes.Length > 0) details.Children.Add(Hint(task.Notes));
            var actions = Bar();
            if (!done) actions.Children.Add(Btn(T("Schedule event","安排事件"),() => EditEvent(taskId: task.Id),true));
            actions.Children.Add(Btn(T("Edit task","编辑任务"),() => EditTask(task.MilestoneId,task)));
            actions.Children.Add(Btn(T("Delete","删除"),() => DeleteNode(node)));
            details.Children.Add(actions);
            foreach (var entry in entries.Reverse())
                details.Children.Add(Hint(Stamp(entry.Start) + " – " + Stamp(entry.End) + "  ·  " + Status(entry)));
        }
        var expanded = expandedTasks.Contains(task.Id);
        if (expanded) ExpandTask(true);
        row.Children.Add(RevealButton(task.Title,text,details,expanded,open => { selectedNode = node; ExpandTask(open); }));
        if (selectedNode == node) row.Loaded += (_,_) => row.BringIntoView();
        var content = new StackPanel();
        content.Children.Add(row);
        content.Children.Add(details);
        return new Border { BorderBrush = (Brush)FindResource("Line"), BorderThickness = new Thickness(0,1,0,0),
            Padding = new Thickness(0,4,0,4), Margin = new Thickness(16,0,16,0), Child = content };
    }

    private void DeleteNode(Node node)
    {
        if (!Confirm(T("Delete the selected item, its contents and their work records?", "删除所选条目、下属条目及相关工时记录？"))) return;
        DeleteConfirmedNode(node);
    }

    private void DeleteConfirmedNode(Node node)
    {
        switch (node.Kind)
        {
            case "project":
                store.DeleteProject(node.Id);
                var next = data.Projects.FirstOrDefault(p => p.Id != node.Id);
                selectedNode = next == null ? null : new Node("project",next.Id);
                break;
            case "milestone":
                store.DeleteMilestone(node.Id);
                selectedNode = new Node("project",data.Milestones.First(m => m.Id == node.Id).ProjectId);
                break;
            case "task":
                store.DeleteTask(node.Id);
                selectedNode = new Node("milestone",data.Tasks.First(t => t.Id == node.Id).MilestoneId);
                break;
        }
        Refresh();
    }
}
