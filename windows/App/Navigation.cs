using System;
using System.Linq;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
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
        foreach (var project in data.Projects)
        {
            var dot = new Border { Background = ProjectBrush(project.Id), Width = 10, Height = 10,
                CornerRadius = new CornerRadius(5) };
            Navigation.Children.Add(NavItem(project.Title,"NavProject" + project.Id,dot,() =>
            {
                selectedNode = new Node("project",project.Id);
                Navigate(Section.Projects);
            },project.Id == current));
        }
        if (data.Projects.Count == 0)
            Navigation.Children.Add(new TextBlock { Text = T("No projects yet","暂无项目"), FontSize = 13,
                Margin = new Thickness(13,6,0,0), Foreground = (Brush)FindResource("Muted") });

        PreferencesNav.Children.Add(NavItem(T("New project","新建项目"),"NewProject",Symbol("\uE710"),() => EditProject()));
        PreferencesNav.Children.Add(Link(Section.Settings,"\uE713"));
    }
}
