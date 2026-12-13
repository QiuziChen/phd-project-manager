using Microsoft.Data.Sqlite;
using PhDProjectManager.Core;

internal static class ProjectOrderTests
{
    internal static void Run()
    {
        var folder = Directory.CreateTempSubdirectory("phd-project-order-");
        var path = Path.Combine(folder.FullName, "test.db");
        var connection = new SqliteConnectionStringBuilder { DataSource = path, ForeignKeys = true, Pooling = false }.ToString();
        try
        {
            long a, b, c, task, session, d;
            using (var store = new PlannerStore(path))
            {
                a = store.SaveProject(null, "Paper", "A");
                store.DeleteProject(store.SaveProject(null, "Deleted", ""));
                b = store.SaveProject(null, "Paper", "B");
                c = store.SaveProject(null, "Teaching", "");
                var milestone = store.SaveMilestone(null, b, "Revision");
                task = store.SaveTask(null, milestone, "Review", 60, null, "");
                var now = DateTimeOffset.Now;
                session = store.SaveEvent(null, task, "", now, now.AddHours(1));
                store.SetSetting("language", "zh-Hans");
            }

            // Simulate a v1 database without order metadata, with child rows and noncontiguous IDs.
            using (var legacy = new SqliteConnection(connection))
            {
                legacy.Open();
                using var command = legacy.CreateCommand();
                command.CommandText = "DROP TABLE project_order";
                command.ExecuteNonQuery();
            }

            using (var store = new PlannerStore(path))
            {
                Check(store, a, b, c);
                store.MoveProject(c, a, after: false);
                Check(store, c, a, b);
                store.MoveProject(a, b, after: true);
                Check(store, c, b, a);
                store.MoveProject(b, a, after: false); // Already adjacent.
                store.MoveProject(c, c, after: true);
                store.SaveProject(b, "Revised paper", "B");
                d = store.SaveProject(null, "New", "");
                Check(store, c, b, a, d);
                store.DeleteProject(a);
                try
                {
                    store.MoveProject(b, a, after: true);
                    throw new Exception("Reorder accepted a deleted drop target.");
                }
                catch (InvalidOperationException) { }
                Check(store, c, b, d);
            }

            using (var store = new PlannerStore(path))
            {
                Check(store, c, b, d);
                var data = store.Read();
                var entry = data.Events.Single();
                if (store.GetSetting("language") != "zh-Hans" || data.Milestones.Single().ProjectId != b ||
                    entry.Id != session || entry.TaskId != task || entry.Title != "B · Review")
                    throw new Exception("Migration or reordering changed existing project data.");
            }

            // An older client can still open the file, delete a sorted project and add another.
            using (var legacy = new SqliteConnection(connection))
            {
                legacy.Open();
                using var command = legacy.CreateCommand();
                command.CommandText = "PRAGMA user_version";
                if ((long)command.ExecuteScalar()! != 1) throw new Exception("Unexpected schema version.");
                command.CommandText = "DELETE FROM projects WHERE id=$id";
                command.Parameters.AddWithValue("$id", c);
                command.ExecuteNonQuery();
                command.CommandText = "SELECT count(*) FROM project_order WHERE project_id=$id";
                if ((long)command.ExecuteScalar()! != 0) throw new Exception("Deleted project left stale order data.");
                command.Parameters.Clear();
                command.CommandText = "INSERT INTO projects(title,abbreviation) VALUES('Legacy','') RETURNING id";
                long last = (long)command.ExecuteScalar()!;
                using var store = new PlannerStore(path);
                Check(store, b, d, last);
            }
        }
        finally { folder.Delete(recursive: true); }
    }

    private static void Check(PlannerStore store, params long[] expected)
    {
        if (!store.Read().Projects.Select(p => p.Id).SequenceEqual(expected))
            throw new Exception("Unexpected project order.");
    }
}
