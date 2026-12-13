using Microsoft.Data.Sqlite;
using PhDProjectManager.Core;

internal static class StorageTests
{
    internal static void Run()
    {
        var root = Directory.CreateTempSubdirectory("phd-storage-");
        try
        {
            var home = Path.Combine(root.FullName, "default");
            var other = root.CreateSubdirectory("新数据 folder").FullName;
            var original = Path.Combine(home, "data.db");
            var copy = Path.Combine(other, "data.db");
            var config = Path.Combine(home, "storage.txt");
            var review = new DateOnly(2026, 12, 7);
            // The previous release wrote data.db without a separate location preference.
            using (var legacy = new PlannerStore(original)) legacy.SaveProject(null, "First", "F");
            using (var files = new PlannerStorage(home))
            {
                files.Open();
                if (files.DatabasePath != original || files.Store.Read().Projects.Single().Title != "First")
                    throw new Exception("Existing default data not found.");
                using var writer = Connection(original);
                Execute(writer, "PRAGMA journal_mode = WAL; PRAGMA wal_autocheckpoint = 0;");
                var db = files.Store;
                var project = db.SaveProject(null, "Second", "S");
                db.MoveProject(project, db.Read().Projects.First().Id, after: false);
                var milestone = db.SaveMilestone(null, project, "Paper");
                var task = db.SaveTask(null, milestone, "Draft", 60, null, "Notes");
                var start = DateTimeOffset.UtcNow.AddHours(-2);
                var entry = db.SaveEvent(null, task, "", start, start.AddHours(1));
                db.RecordWork(entry, start, start.AddMinutes(30), "Work", true);
                db.SetReview("week", review, "回顾");
                db.SetSetting("firstDayOfWeek", "Saturday");
                var before = db.Read();
                files.CopyTo(other);
                var after = files.Store.Read();
                if (files.DatabasePath != copy || !before.Projects.SequenceEqual(after.Projects) ||
                    !before.Milestones.SequenceEqual(after.Milestones) || !before.Tasks.SequenceEqual(after.Tasks) ||
                    !before.Events.SequenceEqual(after.Events) || files.Store.GetReview("week", review) != "回顾" ||
                    files.Store.GetSetting("firstDayOfWeek") != "Saturday")
                    throw new Exception("Copy did not retain the complete planner database.");
                files.Store.SaveProject(null, "Only in the new database", "");
                Reject(() => files.CopyTo(home));
                if (files.DatabasePath != copy) throw new Exception("An existing database was overwritten.");
            }

            using (var files = new PlannerStorage(home))
            {
                files.Open();
                if (files.DatabasePath != copy || files.Store.Read().Projects.Count != 3)
                    throw new Exception("The selected location did not survive restart.");
                var invalid = root.CreateSubdirectory("invalid").FullName;
                var file = Path.Combine(invalid, "data.db");
                File.WriteAllText(file, "");
                Reject(() => files.OpenExisting(invalid));
                if (new FileInfo(file).Length != 0) throw new Exception("An empty existing file was initialized.");
                using (var db = Connection(file)) Execute(db, "CREATE TABLE other(id INTEGER); PRAGMA user_version=1;");
                Reject(() => files.OpenExisting(invalid));
                using (var db = Connection(file))
                {
                    using var command = db.CreateCommand();
                    command.CommandText = "SELECT COUNT(*) FROM sqlite_master WHERE name='project_order'";
                    if ((long)command.ExecuteScalar()! != 0) throw new Exception("Unrelated database modified.");
                }
                File.WriteAllText(file, "unrelated");
                Reject(() => files.CopyTo(invalid));
                Reject(() => files.OpenExisting(invalid));
                if (File.ReadAllText(file) != "unrelated") throw new Exception("The invalid file was overwritten.");
                File.Delete(file);
                File.WriteAllText(file + "-wal", "orphaned");
                Reject(() => files.CopyTo(invalid));
                Reject(() => files.OpenExisting(invalid));
                if (File.Exists(file) || File.ReadAllText(config) != other || files.Store.Read().Projects.Count != 3)
                    throw new Exception("Failed switch changed the database or location.");

                // Force a failure after the new store was opened but before its path was saved.
                File.Move(config, config + ".saved");
                Directory.CreateDirectory(config);
                Reject(() => files.OpenExisting(home));
                if (files.DatabasePath != copy || files.Store.Read().Projects.Count != 3)
                    throw new Exception("Could not continue using the original database after save failure.");
                Directory.Delete(config);
                File.Move(config + ".saved", config);
            }

            File.Move(copy, copy + ".removed");
            using (var files = new PlannerStorage(home))
            {
                Reject(files.Open);
                if (File.Exists(copy)) throw new Exception("Missing selected file re-created without consent.");
                File.Move(copy + ".removed", copy);
                files.Open();
                if (files.Store.Read().Projects.Count != 3) throw new Exception("Retry failed.");
                files.OpenExisting(home);
                if (files.Store.Read().Projects.Count != 2) throw new Exception("The original was overwritten.");
            }
            File.WriteAllText(config, "relative-path");
            using (var recovery = new PlannerStorage(home))
            {
                Reject(recovery.Open);
                recovery.OpenExisting(home);
            }
            File.Move(original, original + ".removed");
            using var missingDefault = new PlannerStorage(home);
            Reject(missingDefault.Open);
            if (File.Exists(original)) throw new Exception("Missing default database silently re-created.");
            Console.WriteLine("Storage migration and recovery checks passed.");
        }
        finally { root.Delete(recursive: true); }
    }

    private static SqliteConnection Connection(string path)
    {
        var db = new SqliteConnection(new SqliteConnectionStringBuilder { DataSource = path, Pooling = false }.ToString());
        db.Open();
        return db;
    }

    private static void Execute(SqliteConnection db, string sql)
    {
        using var command = db.CreateCommand();
        command.CommandText = sql;
        command.ExecuteNonQuery();
    }

    private static void Reject(Action operation)
    {
        try { operation(); }
        catch (Exception error) when (error is IOException or InvalidDataException or SqliteException or UnauthorizedAccessException) { return; }
        throw new Exception("Expected an unsafe storage change to be rejected.");
    }
}
