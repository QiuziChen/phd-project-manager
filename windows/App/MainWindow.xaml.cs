using System;
using System.Collections.Generic;
using System.ComponentModel;
using System.Globalization;
using System.Linq;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using System.Windows.Data;
using System.Windows.Markup;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using System.Windows.Threading;
using PhDProjectManager.Core;
using Forms = System.Windows.Forms;

namespace PhDProjectManager.Windows;

internal enum Section { Today, Calendar, Projects, Timeline, Statistics, Settings }

public partial class MainWindow : Window
{
    private readonly PlannerStorage storage;
    private PlannerStore store => storage.Store;
    private readonly Forms.NotifyIcon tray;
    private readonly System.Drawing.Icon trayIcon;
    private readonly DispatcherTimer clock = new() { Interval = TimeSpan.FromSeconds(25) };
    private readonly HashSet<(long,DateTimeOffset)> reminded = new();
    private readonly CultureInfo systemCulture = CultureInfo.CurrentUICulture;
    private Section section = Section.Calendar;
    private DateTime calendarDate = DateTime.Today;
    private DayOfWeek firstDayOfWeek;
    private DateTime timelineDate = DateTime.Today;
    private DateTime statisticsDate = DateTime.Today;
    private bool monthStatistics;
    private bool closing;
    private string language = "system";
    private bool zh;
    private bool remindersEnabled;
    private DateTime renderedDay;
    private long[] renderedPending = [];
    private DateTimeOffset? nextEventStart;
    private Snapshot data;
    private string T(string english, string chinese) => zh ? chinese : english;

    internal MainWindow(PlannerStorage storage)
    {
        InitializeComponent();
        Width = Math.Max(MinWidth, Math.Min(Width, SystemParameters.WorkArea.Width - 32));
        Height = Math.Max(MinHeight, Math.Min(Height, SystemParameters.WorkArea.Height - 32));
        ((Grid)Content).SizeChanged += (_, e) =>
        {
            Sidebar.Width = e.NewSize.Width < 1040 ? 162 : 206;
            Brand.FontSize = e.NewSize.Width < 1040 ? 13 : 15;
        };
        this.storage = storage;
        ReadSettings();
        data = store.Read();
        using var icon = Application.GetResourceStream(new Uri("App.ico", UriKind.Relative))!.Stream;
        BrandIcon.Source = new IconBitmapDecoder(icon,BitmapCreateOptions.None,BitmapCacheOption.OnLoad)
            .Frames.OrderByDescending(frame => frame.PixelWidth).First();
        icon.Position = 0;
        using var image = new System.Drawing.Icon(icon);
        trayIcon = (System.Drawing.Icon)image.Clone();
        tray = new Forms.NotifyIcon { Icon = trayIcon, Visible = true };
        tray.DoubleClick += (_, _) => Dispatcher.InvokeAsync(BringForward);
        tray.BalloonTipClicked += (_, _) => Dispatcher.InvokeAsync(() => { Navigate(Section.Today); BringForward(); });
        Closing += OnClosing;
        Application.Current.SessionEnding += (_, _) => closing = true;
        Closed += (_, _) => { clock.Stop(); tray.Visible = false; tray.ContextMenuStrip?.Dispose(); tray.Dispose(); trayIcon.Dispose(); };
        ApplyLanguage();
        clock.Tick += (_, _) => Run(Tick);
        clock.Start();
        Run(Tick);
    }

    private void ReadSettings()
    {
        language = store.GetSetting("language") ?? "system";
        firstDayOfWeek = Enum.TryParse<DayOfWeek>(store.GetSetting("firstDayOfWeek"),out var day) && Enum.IsDefined(day)
            ? day : DayOfWeek.Monday;
        ReadCalendarDisplaySettings();
        remindersEnabled = store.GetSetting("reminders") != "off";
    }

    private void ApplyLanguage()
    {
        zh = language == "zh-Hans" || language == "system" && systemCulture.TwoLetterISOLanguageName == "zh";
        var culture = CultureInfo.GetCultureInfo(zh ? "zh-CN" : "en-US");
        CultureInfo.CurrentCulture = culture;
        CultureInfo.CurrentUICulture = culture;
        Language = XmlLanguage.GetLanguage(culture.IetfLanguageTag);
        Title = T("PhD Project Manager", "博士项目管理");
        Brand.Text = Title;
        RefreshTray(Pending().Length);
        var old = tray.ContextMenuStrip;
        var menu = new Forms.ContextMenuStrip();
        menu.Items.Add(T("Open planner", "打开项目管理"), null, (_, _) => BringForward());
        menu.Items.Add(T("Quit", "退出"), null, (_, _) => { closing = true; Close(); });
        tray.ContextMenuStrip = menu;
        old?.Dispose();
        Navigate(section);
    }

    internal void BringForward()
    {
        Show();
        if (WindowState == WindowState.Minimized) WindowState = WindowState.Normal;
        Activate();
        Run(Refresh);
    }

    private void OnClosing(object? sender, CancelEventArgs e)
    {
        if (closing || Application.Current.Dispatcher.HasShutdownStarted) return;
        e.Cancel = true;
        Hide();
    }

    private PlannerEvent[] Pending() => data.Events.Where(e => e.Status == EventStatus.Planned && e.End <= DateTimeOffset.Now)
        .OrderBy(e => e.End).ToArray();

    private void Tick()
    {
        UpdateTimeIndicator();
        var pending = Pending();
        RefreshTray(pending.Length);
        if (remindersEnabled)
        {
            var fresh = pending.Where(e => !reminded.Contains((e.Id,e.End))).ToArray();
            if (fresh.Length > 0)
            {
                foreach (var e in fresh) reminded.Add((e.Id,e.End));
                var title = T("Work awaiting confirmation", "有工时待确认");
                var body = fresh.Length == 1 ? fresh[0].Title : T($"{fresh.Length} calendar events", $"{fresh.Length} 个日历事件");
                tray.ShowBalloonTip(5000, title, body, Forms.ToolTipIcon.Info);
            }
        }
        // Keep the open day's details and focus intact. Reminders above still run.
        if (!IsEnabled || monthDayPopup?.IsOpen == true) return;
        if (renderedDay != DateTime.Today && calendarDate == renderedDay) SetCalendarDate(DateTime.Today);
        if (renderedDay != DateTime.Today || !renderedPending.SequenceEqual(pending.Select(e => e.Id)) ||
            (section is Section.Calendar or Section.Today or Section.Projects && nextEventStart <= DateTimeOffset.Now))
            Refresh();
    }

    private void RefreshTray(int pending)
    {
        tray.Text = pending == 0 ? Title : T($"{pending} awaiting confirmation", $"{pending} 个事件待确认");
    }

    private string SectionName(Section s) => s switch
    {
        Section.Today => T("Today", "今天"), Section.Calendar => T("Calendar", "日历"),
        Section.Projects => T("Projects", "项目"), Section.Timeline => T("Timeline", "时间轴"),
        Section.Statistics => T("Statistics", "统计"), _ => T("Settings", "设置")
    };

    private void Navigate(Section next)
    {
        if (next == Section.Today) todayTab = null;
        section = next;
        Refresh();
    }

    private void Refresh()
    {
        data = store.Read();
        renderedDay = DateTime.Today;
        var now = DateTimeOffset.Now;
        nextEventStart = data.Events.Where(e => e.Status == EventStatus.Planned && e.Start > now)
            .Select(e => (DateTimeOffset?)e.Start).Min();
        renderedPending = Pending().Select(e => e.Id).ToArray();
        RefreshTray(renderedPending.Length);
        RefreshNavigation();
        timeIndicator = null;
        Heading.Visibility = section == Section.Calendar ? Visibility.Collapsed : Visibility.Visible;
        Heading.Text = section == Section.Projects && SelectedProjectId() is long id
            ? data.Projects.First(p => p.Id == id).Title : SectionName(section);
        Heading.ToolTip = Heading.Text;
        PageHost.Content = section switch
        {
            Section.Today => TodayPage(), Section.Calendar => CalendarPage(), Section.Projects => ProjectsPage(),
            Section.Timeline => TimelinePage(), Section.Statistics => StatisticsPage(), _ => SettingsPage()
        };
    }

    private FrameworkElement SettingsPage()
    {
        var panel = new StackPanel { Margin = new Thickness(20,6,20,14) };
        panel.Children.Add(Sub(T("Display language", "界面语言")));
        var langs = new[] { ("system", T("System language", "跟随系统")), ("en", "English"), ("zh-Hans", "简体中文") };
        var picker = new ComboBox { ItemsSource = langs.Select(l => l.Item2), SelectedIndex = Array.FindIndex(langs,l => l.Item1 == language), MinWidth = 180 };
        AutomationProperties.SetAutomationId(picker, "DisplayLanguage");
        picker.SelectionChanged += (_, _) => Run(() =>
        {
            if (picker.SelectedIndex < 0) return;
            var value = langs[picker.SelectedIndex].Item1;
            store.SetSetting("language", value);
            language = value;
            ApplyLanguage();
        });
        panel.Children.Add(picker);
        var weekLabel = Sub(T("First day of the week", "每周起始日"));
        panel.Children.Add(weekLabel);
        DayOfWeek[] days = [DayOfWeek.Monday, DayOfWeek.Tuesday, DayOfWeek.Wednesday, DayOfWeek.Thursday,
            DayOfWeek.Friday, DayOfWeek.Saturday, DayOfWeek.Sunday];
        var weekStart = new ComboBox
        {
            ItemsSource = days.Select(CultureInfo.CurrentCulture.DateTimeFormat.GetDayName),
            SelectedIndex = Array.IndexOf(days,firstDayOfWeek), MinWidth = 180
        };
        AutomationProperties.SetAutomationId(weekStart, "FirstDayOfWeek");
        AutomationProperties.SetLabeledBy(weekStart,weekLabel);
        weekStart.SelectionChanged += (_,_) => Run(() =>
        {
            if (weekStart.SelectedIndex < 0) return;
            var value = days[weekStart.SelectedIndex];
            store.SetSetting("firstDayOfWeek",value.ToString());
            firstDayOfWeek = value;
        });
        panel.Children.Add(weekStart);
        panel.Children.Add(Hint(T("Applies to the calendar and date pickers. Weekly reviews still start on Monday.",
            "适用于日历和日期选择器。每周回顾仍从周一开始。")));
        CalendarDisplaySettings(panel);
        panel.Children.Add(Sub(T("Reminders", "提醒")));
        var enabled = new CheckBox { Content = T("Notify me when a scheduled event ends", "日历事件结束后提醒我"), IsChecked = remindersEnabled };
        enabled.Click += (_, _) => Run(() => {
            store.SetSetting("reminders", enabled.IsChecked == true ? "on" : "off");
            remindersEnabled = enabled.IsChecked == true;
        });
        panel.Children.Add(enabled);
        panel.Children.Add(Hint(T("Closing the window leaves the planner in the system tray. To exit, choose Quit from the tray menu.",
            "关闭窗口后，应用会在系统托盘中继续运行。要完全退出，请在托盘菜单中选择“退出”。")));
        StorageSettings(panel);
        var version = typeof(App).Assembly.GetName().Version;
        panel.Children.Add(Hint(T("Version ", "版本 ") + version?.ToString(3)));
        return Scroll(new Border { Child = panel, Background = Brushes.White, CornerRadius = new CornerRadius(8),
            MaxWidth = 680, HorizontalAlignment = HorizontalAlignment.Left,
            BorderBrush = (Brush)FindResource("Line"), BorderThickness = new Thickness(1) });
    }

    private Button Btn(string label, Action action, bool accent = false)
    {
        var button = new Button { Content = label };
        if (accent)
        {
            button.Background = (Brush)FindResource("Accent");
            button.Foreground = Brushes.White;
            button.BorderBrush = button.Background;
        }
        button.Click += (_, _) => Run(action);
        return button;
    }

    private void Run(Action action)
    {
        try { action(); }
        catch (Exception error)
        {
            var owner = Application.Current.Windows.OfType<Window>().FirstOrDefault(w => w.IsActive && w.IsVisible);
            var message = T("Could not complete the operation. Check the selected item and values.", "操作未完成，请检查所选条目和输入值。")
                + "\n\n" + error.Message;
            if (owner == null) MessageBox.Show(message, Title, MessageBoxButton.OK, MessageBoxImage.Warning);
            else MessageBox.Show(owner, message, Title, MessageBoxButton.OK, MessageBoxImage.Warning);
        }
    }

    private static TextBlock Sub(string title) => new() { Text = title, FontSize = 17, FontWeight = FontWeights.SemiBold, Margin = new Thickness(0,12,0,8) };
    private TextBlock Hint(string text) => new() { Text = text, Foreground = (Brush)FindResource("Muted"), TextWrapping = TextWrapping.Wrap, Margin = new Thickness(0,9,0,12) };
    private static WrapPanel Bar(params UIElement[] items)
    {
        var panel = new WrapPanel { Margin = new Thickness(0,0,0,5) };
        foreach (var item in items) panel.Children.Add(item);
        return panel;
    }

    private static DataGrid Table(IEnumerable<object> items, params (string header,string path,double width)[] cols)
    {
        var grid = new DataGrid { ItemsSource = items };
        var text = new Style(typeof(TextBlock));
        text.Setters.Add(new Setter(VerticalAlignmentProperty, VerticalAlignment.Center));
        text.Setters.Add(new Setter(MarginProperty, new Thickness(10,0,6,0)));
        text.Setters.Add(new Setter(TextBlock.TextTrimmingProperty, TextTrimming.CharacterEllipsis));
        foreach (var c in cols)
        {
            grid.Columns.Add(new DataGridTextColumn { Header = c.header, Binding = new Binding(c.path), ElementStyle = text,
                MinWidth = c.width == 0 ? 120 : c.width,
                Width = c.width == 0 ? new DataGridLength(1,DataGridLengthUnitType.Star) : new DataGridLength(c.width) });
        }
        return grid;
    }

    private static ScrollViewer Scroll(UIElement child) => new() { Content = child, VerticalScrollBarVisibility = ScrollBarVisibility.Auto };
    private static DateTimeOffset At(DateTime date) => new(DateTime.SpecifyKind(date,DateTimeKind.Local));
    private string Day(DateTime day) => day.ToString(T("ddd, MMM d", "M月d日 ddd"));
    private string Stamp(DateTimeOffset date) => date.LocalDateTime.ToString(T("MMM d HH:mm","M月d日 HH:mm"));
    private string Hours(TimeSpan time) => T($"{time.TotalHours:0.##} h", $"{time.TotalHours:0.##} 小时");
    private bool Confirm(string message) => MessageBox.Show(this,message,Title,MessageBoxButton.YesNo,MessageBoxImage.Question,MessageBoxResult.No) == MessageBoxResult.Yes;
}
