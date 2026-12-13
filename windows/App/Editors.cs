using System;
using System.Globalization;
using System.Linq;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using PhDProjectManager.Core;

namespace PhDProjectManager.Windows;

public partial class MainWindow
{
    private sealed class FormDialog : Window
    {
        private readonly StackPanel fields = new();
        private readonly MainWindow parent;
        private readonly TextBlock feedback = new() { Foreground = Brushes.Firebrick, TextWrapping = TextWrapping.Wrap, Margin = new Thickness(0,6,0,6) };

        internal FormDialog(MainWindow owner, string title)
        {
            parent = owner;
            Owner = owner;
            Title = title;
            Language = owner.Language;
            Icon = owner.Icon;
            ShowInTaskbar = false;
            Width = 460;
            MaxHeight = Math.Min(730,SystemParameters.WorkArea.Height - 30);
            SizeToContent = SizeToContent.Height;
            ResizeMode = ResizeMode.NoResize;
            WindowStartupLocation = WindowStartupLocation.CenterOwner;
        }

        internal void Field(string caption, FrameworkElement input)
        {
            var label = new Label { Content = caption, Target = input, Padding = new Thickness(0,10,0,4) };
            fields.Children.Add(label);
            fields.Children.Add(input);
        }

        internal void Extra(FrameworkElement item) => fields.Children.Add(item);

        internal bool Save(Action persist)
        {
            var area = new DockPanel { Margin = new Thickness(20,8,20,14) };
            var save = parent.Btn(parent.T("Save","保存"), () =>
            {
                try { persist(); }
                catch (ArgumentException e) { feedback.Text = e.Message; return; }
                DialogResult = true;
            }, true);
            save.IsDefault = true;
            var cancel = new Button { Content = parent.T("Cancel","取消"), IsCancel = true };
            var actions = new StackPanel();
            actions.Children.Add(feedback);
            actions.Children.Add(Bar(save,cancel));
            DockPanel.SetDock(actions,Dock.Bottom);
            area.Children.Add(actions);
            area.Children.Add(Scroll(fields));
            Content = area;
            return ShowDialog() == true;
        }
    }

    private sealed record TaskChoice(long? Id, string Label)
    {
        public override string ToString() => Label;
    }

    private TextBox Input(FormDialog form, string label, string value = "", bool multiline = false)
    {
        var text = new TextBox { Text = value, AcceptsReturn = multiline, TextWrapping = multiline ? TextWrapping.Wrap : TextWrapping.NoWrap };
        if (multiline)
        {
            text.MinHeight = 78;
            text.VerticalContentAlignment = VerticalAlignment.Top;
            text.VerticalScrollBarVisibility = ScrollBarVisibility.Auto;
        }
        form.Field(label,text);
        return text;
    }

    private string Required(TextBox field)
    {
        if (!string.IsNullOrWhiteSpace(field.Text)) return field.Text.Trim();
        field.Focus();
        throw new ArgumentException(T("Enter a name.", "请输入名称。"));
    }

    private Func<DateTimeOffset?> DateAndTime(FormDialog form, string label, DateTimeOffset? value, bool optional = false)
    {
        var calendar = new DatePicker { SelectedDate = value?.LocalDateTime.Date, FirstDayOfWeek = firstDayOfWeek, Width = 170 };
        var clock = new TextBox { Text = value?.LocalDateTime.ToString("HH:mm") ?? "17:00", Width = 70, Margin = new Thickness(8,0,0,0) };
        var row = new StackPanel { Orientation = Orientation.Horizontal };
        row.Children.Add(calendar);
        row.Children.Add(clock);
        if (optional) row.Children.Add(Btn(T("Clear","清除"), () => { calendar.SelectedDate = null; calendar.Text = ""; }));
        form.Field(label + " (HH:mm)",row);
        return () =>
        {
            if (calendar.SelectedDate == null)
            {
                if (optional && string.IsNullOrWhiteSpace(calendar.Text)) return null;
                throw new ArgumentException(T("Choose a date.","请选择日期。"));
            }
            if (!TimeOnly.TryParseExact(clock.Text.Trim(), new[] { "H:mm", "HH:mm" },
                CultureInfo.InvariantCulture, DateTimeStyles.None, out var hour))
                throw new ArgumentException(T("Enter a time in 24-hour format, such as 09:30.", "请输入 24 小时制时间，例如 09:30。"));
            var local = DateTime.SpecifyKind(calendar.SelectedDate.Value.Date.Add(hour.ToTimeSpan()), DateTimeKind.Unspecified);
            if (TimeZoneInfo.Local.IsInvalidTime(local))
                throw new ArgumentException(T("This local time does not exist on the selected date.","所选日期没有这个本地时间。"));
            return new DateTimeOffset(local,TimeZoneInfo.Local.GetUtcOffset(local));
        };
    }

    private void EditProject(Project? project = null)
    {
        var form = new FormDialog(this,project == null ? T("New project","新建项目") : T("Edit project","编辑项目"));
        var title = Input(form,T("Name","名称"),project?.Title ?? "");
        var abbr = Input(form,T("Calendar abbreviation","日历缩写"),project?.Abbreviation ?? "");
        if (form.Save(() => selectedNode = new Node("project",store.SaveProject(project?.Id,Required(title),abbr.Text)))) Navigate(Section.Projects);
    }

    private void EditMilestone(long projectId, Milestone? milestone = null)
    {
        var form = new FormDialog(this,milestone == null ? T("New milestone","新建里程碑") : T("Edit milestone","编辑里程碑"));
        var title = Input(form,T("Name","名称"),milestone?.Title ?? "");
        if (form.Save(() => selectedNode = new Node("milestone",store.SaveMilestone(milestone?.Id,projectId,Required(title))))) Refresh();
    }

    private void EditTask(long milestoneId, PlannerTask? task = null)
    {
        var form = new FormDialog(this,task == null ? T("New task","新建任务") : T("Edit task","编辑任务"));
        var title = Input(form,T("Name","名称"),task?.Title ?? "");
        var estimate = Input(form,T("Estimated minutes","预计用时（分钟）"),(task?.EstimatedMinutes ?? 60).ToString());
        var due = DateAndTime(form,T("Deadline (optional)","截止时间（可选）"),task?.Due,true);
        var notes = Input(form,T("Notes","备注"),task?.Notes ?? "",true);
        if (form.Save(() =>
        {
            if (!int.TryParse(estimate.Text,out int minutes) || minutes < 1)
                throw new ArgumentException(T("Estimated minutes must be a positive integer.","预计用时必须是正整数。"));
            selectedNode = new Node("task", store.SaveTask(task?.Id,milestoneId,Required(title),minutes,due(),notes.Text));
        })) Refresh();
    }

    private TaskChoice[] EventTaskChoices()
    {
        // Join in sidebar order, preserving the order of milestones and tasks within each project.
        var choices = from project in data.Projects
                      join milestone in data.Milestones on project.Id equals milestone.ProjectId
                      join task in data.Tasks on milestone.Id equals task.MilestoneId
                      where task.CompletedAt == null
                      select new TaskChoice(task.Id, TaskPath(project,milestone,task));
        return choices.Prepend(new TaskChoice(null,T("No task (standalone event)","不关联任务（独立事件）"))).ToArray();
    }

    private void EditEvent(PlannerEvent? entry = null, long? taskId = null, DateTimeOffset? suggestedStart = null)
    {
        var form = new FormDialog(this,entry == null ? T("New event","新建事件") : T("Edit event","编辑事件"));
        var choices = EventTaskChoices();
        var task = new ComboBox { ItemsSource = choices, SelectedItem = choices.FirstOrDefault(t => t.Id == (entry?.TaskId ?? taskId)) ?? choices[0] };
        form.Field(T("Task","任务"),task);
        var title = Input(form,T("Standalone event title","独立事件名称"),entry?.TaskId == null ? entry?.Title ?? "" : "");
        void UpdateTitle() => title.IsEnabled = ((TaskChoice?)task.SelectedItem)?.Id == null;
        task.SelectionChanged += (_,_) => UpdateTitle();
        UpdateTitle();
        var day = section == Section.Calendar ? calendarDate.Date : DateTime.Today;
        var begin = entry?.Start ?? suggestedStart ?? SuggestedStart(day);
        var start = DateAndTime(form,T("Scheduled start","计划开始时间"),begin);
        var end = DateAndTime(form,T("Scheduled end","计划结束时间"),entry?.End ?? begin.AddHours(1));
        if (form.Save(() =>
        {
            var from = start()!.Value;
            var to = end()!.Value;
            if (to <= from) throw new ArgumentException(T("End must be after start.","结束时间必须晚于开始时间。"));
            var id = ((TaskChoice)task.SelectedItem).Id;
            store.SaveEvent(entry?.Id,id,id == null ? Required(title) : "",from,to);
            SetCalendarDate(from.LocalDateTime);
        })) Refresh();
    }

    private void RecordEvent(PlannerEvent entry)
    {
        var limit = DateTimeOffset.Now;
        if (!entry.CanReviewAt(limit)) return;
        var form = new FormDialog(this,T("Record work","记录投入"));
        form.Extra(Sub(entry.Title));
        var plannedEnd = entry.End > limit ? limit : entry.End;
        var start = DateAndTime(form,T("Actual start","实际开始时间"),entry.Start);
        var end = DateAndTime(form,T("Actual end","实际结束时间"),plannedEnd);
        var note = Input(form,T("Progress note","进展备注"),"",true);
        var complete = new CheckBox { Content = T("Also complete this task","同时将此任务标为完成"), Margin = new Thickness(0,9,0,0) };
        if (entry.TaskId is long taskId && data.Tasks.Any(t => t.Id == taskId && t.CompletedAt == null)) form.Extra(complete);
        if (form.Save(() =>
        {
            var from = start()!.Value;
            var to = end()!.Value;
            if (to <= from || to > DateTimeOffset.Now)
                throw new ArgumentException(T("Actual end must be after the start and at or before now.","实际结束时间必须晚于开始时间，且不能晚于当前时间。"));
            store.RecordWork(entry.Id,from,to,note.Text,complete.IsChecked == true);
        })) Refresh();
    }

    private string TaskPath(PlannerTask task)
    {
        var milestone = data.Milestones.First(m => m.Id == task.MilestoneId);
        var project = data.Projects.First(p => p.Id == milestone.ProjectId);
        return TaskPath(project,milestone,task);
    }

    private static string TaskPath(Project project, Milestone milestone, PlannerTask task) =>
        $"{project.Title} › {milestone.Title} › {task.Title}";
}
