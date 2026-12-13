using System;
using System.Linq;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;

namespace PhDProjectManager.Windows;

public partial class MainWindow
{
    private static readonly FontFamily SymbolFont = new("Segoe Fluent Icons, Segoe MDL2 Assets");
    private static readonly SolidColorBrush[] ProjectColors =
    [
        ColorBrush("#256BCC"), ColorBrush("#008264"), ColorBrush("#AE5A00"),
        ColorBrush("#BD3979"), ColorBrush("#7050C3"), ColorBrush("#137B98")
    ];
    private static readonly SolidColorBrush IndependentColor = ColorBrush("#64748B");

    private static SolidColorBrush ColorBrush(string hex)
    {
        var brush = new SolidColorBrush((Color)ColorConverter.ConvertFromString(hex)!);
        brush.Freeze();
        return brush;
    }

    // A stable project ID keeps the same color across views without changing the database.
    private static SolidColorBrush ProjectBrush(long? projectId) => projectId.HasValue
        ? ProjectColors[(projectId.Value - 1) % ProjectColors.Length] : IndependentColor;

    private static TextBlock Symbol(string glyph, double size = 16) => new()
    {
        FontFamily = SymbolFont, Text = glyph, FontSize = size,
        VerticalAlignment = VerticalAlignment.Center, HorizontalAlignment = HorizontalAlignment.Center
    };

    private Button IconButton(string glyph, string label, Action action)
    {
        var button = Btn("",action);
        button.Content = Symbol(glyph,14);
        button.Width = 34;
        button.Height = 34;
        button.Padding = new Thickness(0);
        button.ToolTip = label;
        AutomationProperties.SetName(button,label);
        return button;
    }

    private Button FlatButton(string label, Action action)
    {
        var button = Btn("",action);
        button.HorizontalContentAlignment = HorizontalAlignment.Stretch;
        button.Background = Brushes.Transparent;
        button.BorderThickness = button.Margin = button.Padding = new Thickness(0);
        AutomationProperties.SetName(button,label);
        return button;
    }

    private Button NavItem(string label, string automationId, FrameworkElement icon, Action action,
        bool selected = false, int count = 0)
    {
        var button = FlatButton(label,action);
        button.Height = 40;
        button.Margin = new Thickness(0,1,0,1);
        AutomationProperties.SetAutomationId(button,automationId);
        var row = new DockPanel();
        if (selected)
        {
            button.Background = ColorBrush("#DFE5EC");
            button.FontWeight = FontWeights.SemiBold;
        }
        row.Children.Add(new Border { Width = 3, Height = 18, CornerRadius = new CornerRadius(2),
            Background = selected ? (Brush)FindResource("Accent") : Brushes.Transparent });
        row.Children.Add(new Border { Width = 38, Child = icon });
        if (count > 0)
        {
            var badge = ProjectBadge(count.ToString(),Brushes.White,ColorBrush("#A74605"));
            badge.Margin = new Thickness(0,0,8,0);
            DockPanel.SetDock(badge,Dock.Right);
            row.Children.Add(badge);
        }
        row.Children.Add(new TextBlock { Text = label, TextTrimming = TextTrimming.CharacterEllipsis,
            VerticalAlignment = VerticalAlignment.Center, Margin = new Thickness(0,0,6,0) });
        button.Content = row;
        button.ToolTip = label;
        return button;
    }

    private long? draggedProject;
    private const string ProjectDragFormat = "PhDProjectManager.Project";

    private void MoveProject(long source, long target, bool after)
    {
        store.MoveProject(source, target, after);
        Refresh();
        FocusProjectRow(source);
    }

    // Refresh replaces the buttons. Restore focus only after a sidebar action.
    private void FocusProjectRow(long id)
    {
        var button = Navigation.Children.OfType<Grid>().SelectMany(row => row.Children.OfType<Button>())
            .FirstOrDefault(b => AutomationProperties.GetAutomationId(b) == "NavProject" + id);
        if (button == null) return;
        button.BringIntoView();
        if (!button.Focus()) FocusManager.SetFocusedElement(this,button);
    }

    private Grid ProjectRow(Button button, long id, int index)
    {
        var row = new Grid { AllowDrop = true, Background = Brushes.Transparent };
        var marker = new Border { Height = 2, Background = (Brush)FindResource("Accent"),
            IsHitTestVisible = false, Visibility = Visibility.Hidden };
        var grip = Symbol("\uE700", 12);
        grip.HorizontalAlignment = HorizontalAlignment.Right;
        grip.Foreground = (Brush)FindResource("Muted");
        grip.Margin = new Thickness(0,0,10,0);
        grip.IsHitTestVisible = false;
        grip.Visibility = Visibility.Hidden;
        row.Children.Add(button);
        row.Children.Add(grip);
        row.Children.Add(marker);
        button.Padding = new Thickness(0,0,22,0);
        button.ToolTip += "\n" + T("Drag to reorder or use Alt+↑ / Alt+↓", "拖动排序或使用 Alt+↑ / Alt+↓");
        button.MouseEnter += (_,_) => grip.Visibility = Visibility.Visible;
        button.MouseLeave += (_,_) => grip.Visibility = Visibility.Hidden;
        button.PreviewKeyDown += (_,e) =>
        {
            var key = e.Key == Key.System ? e.SystemKey : e.Key;
            if (Keyboard.Modifiers != ModifierKeys.Alt || key is not (Key.Up or Key.Down)) return;
            e.Handled = true;
            int next = index + (key == Key.Up ? -1 : 1);
            if (next >= 0 && next < data.Projects.Count)
                Run(() => MoveProject(id, data.Projects[next].Id, key == Key.Down));
        };

        // Allow the normal button click unless the pointer crosses the system drag threshold.
        Point start = default;
        button.PreviewMouseLeftButtonDown += (_,e) => start = e.GetPosition(button);
        button.PreviewMouseMove += (_,e) =>
        {
            if (!button.IsMouseCaptured || e.LeftButton != MouseButtonState.Pressed) return;
            var delta = e.GetPosition(button) - start;
            if (Math.Abs(delta.X) < SystemParameters.MinimumHorizontalDragDistance &&
                Math.Abs(delta.Y) < SystemParameters.MinimumVerticalDragDistance) return;
            e.Handled = true;
            button.ReleaseMouseCapture();
            draggedProject = id;
            try
            {
                Run(() => DragDrop.DoDragDrop(button, new DataObject(ProjectDragFormat, id.ToString()), DragDropEffects.Move));
            }
            finally { draggedProject = null; }
        };
        bool CanMove(DragEventArgs e) => draggedProject.HasValue && draggedProject != id &&
            e.Data.GetDataPresent(ProjectDragFormat, false);
        bool After(DragEventArgs e) => e.GetPosition(row).Y >= row.ActualHeight / 2;
        row.DragOver += (_,e) =>
        {
            e.Handled = true;
            e.Effects = CanMove(e) ? DragDropEffects.Move : DragDropEffects.None;
            marker.Visibility = e.Effects == DragDropEffects.Move ? Visibility.Visible : Visibility.Hidden;
            marker.VerticalAlignment = After(e) ? VerticalAlignment.Bottom : VerticalAlignment.Top;
            if (draggedProject == null) return;
            double y = e.GetPosition(NavigationScroll).Y;
            if (y < 18) NavigationScroll.LineUp();
            else if (y > NavigationScroll.ActualHeight - 18) NavigationScroll.LineDown();
        };
        row.DragLeave += (_,_) => marker.Visibility = Visibility.Hidden;
        row.Drop += (_,e) =>
        {
            marker.Visibility = Visibility.Hidden;
            e.Handled = true;
            e.Effects = CanMove(e) ? DragDropEffects.Move : DragDropEffects.None;
            if (e.Effects == DragDropEffects.Move && draggedProject is long source)
                Run(() => MoveProject(source, id, After(e)));
        };
        return row;
    }

    private void RefreshNavigation()
    {
        Navigation.Children.Clear();
        PreferencesNav.Children.Clear();
        Button Link(Section item, string glyph) => NavItem(SectionName(item),"Nav" + item,Symbol(glyph),
            () => Navigate(item), section == item, item == Section.Today ? renderedPending.Length : 0);

        Navigation.Children.Add(Link(Section.Today,"\uE706"));
        Navigation.Children.Add(Link(Section.Calendar,"\uE787"));
        Navigation.Children.Add(Link(Section.Timeline,"\uE81C"));
        Navigation.Children.Add(Link(Section.Statistics,"\uE9D2"));
        Navigation.Children.Add(new Border { Height = 1, Margin = new Thickness(10,12,10,14),
            Background = ColorBrush("#DADDE2") });
        Navigation.Children.Add(new TextBlock { Text = SectionName(Section.Projects), FontSize = 13,
            Foreground = (Brush)FindResource("Muted"), FontWeight = FontWeights.SemiBold,
            Margin = new Thickness(13,0,0,6) });

        var current = section == Section.Projects ? SelectedProjectId() : null;
        for (var index = 0; index < data.Projects.Count; index++)
        {
            var project = data.Projects[index];
            var dot = new Border { Background = ProjectBrush(project.Id), Width = 10, Height = 10,
                CornerRadius = new CornerRadius(5) };
            var button = NavItem(project.Title,"NavProject" + project.Id,dot,() =>
            {
                selectedNode = new Node("project",project.Id);
                Navigate(Section.Projects);
                FocusProjectRow(project.Id);
            },project.Id == current);
            Navigation.Children.Add(ProjectRow(button, project.Id, index));
        }
        if (data.Projects.Count == 0)
            Navigation.Children.Add(new TextBlock { Text = T("No projects yet","暂无项目"), FontSize = 13,
                Margin = new Thickness(13,6,0,0), Foreground = (Brush)FindResource("Muted") });

        PreferencesNav.Children.Add(NavItem(T("New project","新建项目"),"NewProject",Symbol("\uE710"),() => EditProject()));
        PreferencesNav.Children.Add(Link(Section.Settings,"\uE713"));
    }
}
