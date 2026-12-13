using System.Text;

namespace PhDProjectManager.Core;

/// Owns the active database. The per-user location stays on this computer.
public sealed class PlannerStorage : IDisposable
{
    private PlannerStore? current;
    private readonly string locationFile;
    public PlannerStore Store => current ?? throw new InvalidOperationException("No planner is open.");
    public string DefaultDirectory { get; }
    public string CurrentDirectory { get; private set; } = "";
    public string DatabasePath => Path.Combine(CurrentDirectory, "data.db");

    public PlannerStorage(string defaultDirectory)
    {
        DefaultDirectory = Normalize(defaultDirectory);
        locationFile = Path.Combine(DefaultDirectory, "storage.txt");
    }

    private static string Normalize(string directory)
    {
        if (!Path.IsPathFullyQualified(directory))
            throw new InvalidDataException("The saved data location is not an absolute folder path.");
        return Path.TrimEndingDirectorySeparator(Path.GetFullPath(directory));
    }

    public bool IsCurrent(string directory) =>
        string.Equals(CurrentDirectory, Normalize(directory), StringComparison.OrdinalIgnoreCase);

    public void Open()
    {
        Directory.CreateDirectory(DefaultDirectory);
        string configured;
        try { configured = File.ReadAllText(locationFile); }
        catch (FileNotFoundException)
        {
            // Only the first launch can initialize a database. Remember the default too,
            // so a missing database on any later launch always goes through recovery.
            var path = Path.Combine(DefaultDirectory, "data.db");
            if (!File.Exists(path)) PublishNew(path, source: null);
            OpenExisting(DefaultDirectory);
            return;
        }
        Activate(Normalize(configured), remember: false);
    }

    // Keep these operations separate. A file appearing or disappearing while the
    // confirmation dialog is open must never change the user's chosen operation.
    public void OpenExisting(string directory) => Activate(Normalize(directory), remember: true);

    public void CopyTo(string directory)
    {
        directory = Normalize(directory);
        PublishNew(Path.Combine(directory, "data.db"), Store);
        Activate(directory, remember: true);
    }

    private void Activate(string directory, bool remember)
    {
        var path = Path.Combine(directory, "data.db");
        if (!File.Exists(path)) throw new FileNotFoundException($"Cannot find or access {path}", path);
        var next = new PlannerStore(path, requireExisting: true);
        try
        {
            if (remember) Remember(directory);
        }
        catch
        {
            next.Dispose();
            throw;
        }
        var previous = current;
        current = next;
        CurrentDirectory = directory;
        previous?.Dispose();
    }

    private static void PublishNew(string path, PlannerStore? source)
    {
        void CheckVacant()
        {
            foreach (var suffix in new[] { "", "-wal", "-shm", "-journal" })
                if (File.Exists(path + suffix) || Directory.Exists(path + suffix))
                    throw new IOException($"The database or an associated file already exists at {path + suffix}.");
        }
        CheckVacant();
        var temp = path + "." + Guid.NewGuid().ToString("N");
        using (File.Open(temp, FileMode.CreateNew, FileAccess.Write)) { }
        try
        {
            if (source == null) new PlannerStore(temp).Dispose();
            else source.CopyTo(temp);
            using (new PlannerStore(temp, requireExisting: true)) { }
            CheckVacant();
            File.Move(temp, path, overwrite: false);
        }
        catch
        {
            File.Delete(temp);
            throw;
        }
    }

    private void Remember(string directory)
    {
        Directory.CreateDirectory(DefaultDirectory);
        var temp = locationFile + "." + Guid.NewGuid().ToString("N");
        var pending = File.Open(temp, FileMode.CreateNew, FileAccess.Write);
        try
        {
            using (pending)
            {
                pending.Write(Encoding.UTF8.GetBytes(directory));
                pending.Flush(flushToDisk: true);
            }
            File.Move(temp, locationFile, overwrite: true);
        }
        catch
        {
            File.Delete(temp);
            throw;
        }
    }

    public void Dispose() => current?.Dispose();
}
