using System;
using System.Globalization;
using System.IO;
using System.Threading;
using System.Windows;
using Microsoft.Win32;
using PhDProjectManager.Core;

namespace PhDProjectManager.Windows;

public partial class App : Application
{
    private PlannerStorage? storage;
    private Mutex? instance;
    private EventWaitHandle? activation;
    private RegisteredWaitHandle? listener;

    protected override void OnStartup(StartupEventArgs e)
    {
        base.OnStartup(e);
        instance = new Mutex(true, @"Local\PhDProjectManager.Desktop", out bool first);
        activation = new EventWaitHandle(false, EventResetMode.AutoReset, @"Local\PhDProjectManager.Activate");
        if (!first)
        {
            activation.Set();
            Shutdown();
            return;
        }

        try
        {
            var directory = Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData);
            storage = new PlannerStorage(Path.Combine(directory, "PhDProjectManager"));
            // Recovery dialogs can be the only open window during startup.
            ShutdownMode = ShutdownMode.OnExplicitShutdown;
            if (!OpenWithRecovery(storage))
            {
                Shutdown(1);
                return;
            }
            var window = new MainWindow(storage);
            MainWindow = window;
            ShutdownMode = ShutdownMode.OnLastWindowClose;
            listener = ThreadPool.RegisterWaitForSingleObject(activation,
                (_, _) => Dispatcher.InvokeAsync(window.BringForward), null, Timeout.Infinite, false);
            window.Show();
        }
        catch (Exception error)
        {
            var text = CultureInfo.CurrentUICulture.TwoLetterISOLanguageName == "zh"
                ? "无法打开本地项目数据库。" : "The local planner could not be opened.";
            MessageBox.Show(text + "\n\n" + error.Message, "PhD Project Manager", MessageBoxButton.OK, MessageBoxImage.Error);
            Shutdown(1);
        }
    }

    private static bool OpenWithRecovery(PlannerStorage storage)
    {
        var zh = CultureInfo.CurrentUICulture.TwoLetterISOLanguageName == "zh";
        string T(string en, string cn) => zh ? cn : en;
        string? selected = null;
        while (true)
        {
            try
            {
                if (selected == null) storage.Open();
                else storage.OpenExisting(selected);
                return true;
            }
            catch (Exception error)
            {
                var title = T("Cannot open the planner database", "无法打开项目数据库");
                var message = T("Reconnect the storage device and retry, or choose a folder containing an existing planner data.db.",
                    "请重新连接存储设备后重试，或选择包含已有项目数据库 data.db 的文件夹。");
                var choice = StorageDialog.Ask(null, title, message + "\n\n" + error.Message,
                    T("Retry", "重试"), T("Exit", "退出"), T("Choose another folder…", "选择其他文件夹…"));
                if (choice == MessageBoxResult.Cancel) return false;
                if (choice == MessageBoxResult.Yes) continue;
                var picker = new OpenFolderDialog { Title = T("Choose a folder containing data.db", "选择包含 data.db 的文件夹") };
                if (picker.ShowDialog() != true) continue;
                if (!File.Exists(Path.Combine(picker.FolderName, "data.db")))
                {
                    MessageBox.Show(T("No readable data.db was found in the selected folder.",
                        "所选文件夹中没有可读取的 data.db。"), title, MessageBoxButton.OK, MessageBoxImage.Warning);
                    continue;
                }
                if (StorageDialog.Confirm(null, picker.FolderName, true, zh)) selected = picker.FolderName;
            }
        }
    }

    protected override void OnExit(ExitEventArgs e)
    {
        listener?.Unregister(null);
        activation?.Dispose();
        storage?.Dispose();
        instance?.Dispose();
        base.OnExit(e);
    }
}
