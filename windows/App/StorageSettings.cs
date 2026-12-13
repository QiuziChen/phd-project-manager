using System;
using System.Diagnostics;
using System.IO;
using System.Windows;
using System.Windows.Automation;
using System.Windows.Controls;
using Microsoft.Win32;

namespace PhDProjectManager.Windows;

public partial class MainWindow
{
    private void StorageSettings(StackPanel panel)
    {
        panel.Children.Add(Sub(T("Data location", "数据存储位置")));
        var path = new TextBlock { Text = storage.DatabasePath, TextWrapping = TextWrapping.Wrap,
            Margin = new Thickness(0,0,0,10) };
        AutomationProperties.SetAutomationId(path, "DatabasePath");
        panel.Children.Add(path);
        var open = Btn(T("Open folder", "打开文件夹"), () =>
        {
            if (!Directory.Exists(storage.CurrentDirectory)) throw new DirectoryNotFoundException(storage.CurrentDirectory);
            Process.Start(new ProcessStartInfo(storage.CurrentDirectory) { UseShellExecute = true })?.Dispose();
        });
        var change = Btn(T("Change location…", "更改位置…"), () =>
        {
            var dialog = new OpenFolderDialog { Title = T("Choose a data folder", "选择数据文件夹"),
                InitialDirectory = storage.CurrentDirectory };
            if (dialog.ShowDialog(this) == true) ChangeStorage(dialog.FolderName);
        });
        var restore = Btn(T("Restore default location", "恢复默认位置"), () => ChangeStorage(storage.DefaultDirectory));
        restore.IsEnabled = !storage.IsCurrent(storage.DefaultDirectory);
        AutomationProperties.SetAutomationId(open, "OpenDataFolder");
        AutomationProperties.SetAutomationId(change, "ChangeDataFolder");
        AutomationProperties.SetAutomationId(restore, "RestoreDataFolder");
        panel.Children.Add(Bar(open, change, restore));
        panel.Children.Add(Hint(T("Choose a folder without data.db to copy your data there. If data.db already exists, you can switch to that database. The original database stays in its folder.",
            "选择没有 data.db 的文件夹可复制当前数据。如果目标已有 data.db，可切换到该数据库。原数据库会保留在原位置。")));
    }

    private void ChangeStorage(string directory)
    {
        if (storage.IsCurrent(directory)) return;
        bool existing = File.Exists(Path.Combine(directory, "data.db"));
        if (!StorageDialog.Confirm(this, directory, existing, zh)) return;
        SwitchStorage(directory, existing);
    }

    private void SwitchStorage(string directory, bool existing)
    {
        if (existing)
        {
            storage.OpenExisting(directory);
            // IDs can refer to completely different rows in another database.
            selectedNode = null;
            collapsedMilestones.Clear();
            expandedTasks.Clear();
            selectedEvents.Clear();
            reminded.Clear();
            todayTab = null;
            calendarOffset = null;
            ReadSettings();
            data = store.Read();
            ApplyLanguage();
            Tick();
        }
        else
        {
            storage.CopyTo(directory);
            Refresh();
        }
    }
}

internal static class StorageDialog
{
    internal static bool Confirm(Window? owner, string directory, bool existing, bool zh)
    {
        string T(string en, string cn) => zh ? cn : en;
        var action = existing ? T("Open existing database", "打开已有数据库") : T("Copy and switch", "复制并切换");
        var message = existing
            ? T("Open the existing data.db in this folder? No data will be merged or replaced. The original database will stay in its folder.",
                "要打开此文件夹中已有的 data.db 吗？两个数据库不会合并或相互覆盖。原数据库将保留在原位置。")
            : T("Copy all current data here and use the new copy? The original database will stay in its folder. Later changes will only be saved to the new copy.",
                "要将全部当前数据复制到这里并切换到新副本吗？原数据库将保留在原位置。之后的更改只会写入新副本。");
        return Ask(owner, action, message + "\n\n" + directory, action, T("Cancel", "取消")) == MessageBoxResult.Yes;
    }

    internal static MessageBoxResult Ask(Window? owner, string title, string message,
        string primary, string cancel, string? secondary = null)
    {
        var dialog = new Window { Title = title, Width = 500, SizeToContent = SizeToContent.Height,
            MaxHeight = SystemParameters.WorkArea.Height - 30, ResizeMode = ResizeMode.NoResize,
            WindowStartupLocation = owner == null ? WindowStartupLocation.CenterScreen : WindowStartupLocation.CenterOwner };
        if (owner != null) dialog.Owner = owner;
        var body = new DockPanel { Margin = new Thickness(20) };
        var actions = new WrapPanel { Margin = new Thickness(0,16,0,0) };
        var result = MessageBoxResult.Cancel;
        void AddAction(string label, MessageBoxResult choice)
        {
            var button = new Button { Content = label };
            button.Click += (_,_) => { result = choice; dialog.Close(); };
            actions.Children.Add(button);
        }
        AddAction(primary, MessageBoxResult.Yes);
        if (secondary != null) AddAction(secondary, MessageBoxResult.No);
        actions.Children.Add(new Button { Content = cancel, IsCancel = true });
        DockPanel.SetDock(actions, Dock.Bottom);
        body.Children.Add(actions);
        body.Children.Add(new ScrollViewer { VerticalScrollBarVisibility = ScrollBarVisibility.Auto,
            Content = new TextBlock { Text = message, TextWrapping = TextWrapping.Wrap } });
        dialog.Content = body;
        dialog.ShowDialog();
        return result;
    }
}
