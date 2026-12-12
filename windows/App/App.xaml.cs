using System;
using System.Globalization;
using System.IO;
using System.Threading;
using System.Windows;
using PhDProjectManager.Core;

namespace PhDProjectManager.Windows;

public partial class App : Application
{
    private PlannerStore? store;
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
            store = new PlannerStore(Path.Combine(directory, "PhDProjectManager", "data.db"));
            var window = new MainWindow(store);
            MainWindow = window;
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

    protected override void OnExit(ExitEventArgs e)
    {
        listener?.Unregister(null);
        activation?.Dispose();
        store?.Dispose();
        instance?.Dispose();
        base.OnExit(e);
    }
}
