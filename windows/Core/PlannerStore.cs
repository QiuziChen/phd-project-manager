using System.Globalization;
using Microsoft.Data.Sqlite;

namespace PhDProjectManager.Core;

public sealed class PlannerStore : IDisposable
{
    private readonly SqliteConnection db;
    private readonly TimeProvider clock;

    public PlannerStore(string dbPath, TimeProvider? clock = null) : this(dbPath, false, clock) { }

    internal PlannerStore(string dbPath, bool requireExisting, TimeProvider? clock = null)
    {
        this.clock = clock ?? TimeProvider.System;
        if (dbPath != ":memory:")
        {
            dbPath = Path.GetFullPath(dbPath);
            if (!requireExisting) Directory.CreateDirectory(Path.GetDirectoryName(dbPath)!);
        }

        db = new SqliteConnection(new SqliteConnectionStringBuilder {
            DataSource = dbPath, ForeignKeys = true, Pooling = false,
            Mode = requireExisting ? SqliteOpenMode.ReadWrite : SqliteOpenMode.ReadWriteCreate
        }.ToString());
        try
        {
            db.Open();
            using var tx = db.BeginTransaction();
            using var version = Command(tx, "PRAGMA user_version");
            var current = (long)version.ExecuteScalar()!;
            if (current == 0 && !requireExisting)
                Execute(tx, Schema);
            else if (current != 1)
                throw new InvalidDataException("The database was created by an unsupported application version.");
            // Optional presentation metadata. Older v1 clients still read and write the same projects.
            Execute(tx, """
                CREATE TABLE IF NOT EXISTS project_order (
                    project_id INTEGER PRIMARY KEY REFERENCES projects(id) ON DELETE CASCADE,
                    position INTEGER NOT NULL
                )
                """);
            if (requireExisting)
            {
                // Validate before committing even the optional order table to a selected file.
                using var integrity = Command(tx, "PRAGMA integrity_check");
                using var references = Command(tx, "PRAGMA foreign_key_check");
                if (integrity.ExecuteScalar() as string != "ok" || references.ExecuteScalar() != null)
                    throw new InvalidDataException("The planner database failed its integrity check.");
                // SQLite may fall back to a read-only handle. Require write access
                // without changing any rows, and verify the two non-snapshot tables.
                Execute(tx, """
                    UPDATE settings SET value=value WHERE 0;
                    SELECT key,value FROM settings LIMIT 0;
                    SELECT period,start,text FROM reviews LIMIT 0;
                    """);
                Read(tx);
            }
            tx.Commit();
        }
        catch
        {
            db.Dispose();
            throw;
        }
    }

    internal void CopyTo(string reservedFile)
    {
        using var copy = new SqliteConnection(new SqliteConnectionStringBuilder {
            DataSource = reservedFile, Mode = SqliteOpenMode.ReadWrite, Pooling = false
        }.ToString());
        copy.Open();
        db.BackupDatabase(copy);
        // Publish a self-contained file even if the source was in WAL mode.
        using var journal = copy.CreateCommand();
        journal.CommandText = "PRAGMA journal_mode = DELETE";
        if (!string.Equals(journal.ExecuteScalar() as string, "delete", StringComparison.OrdinalIgnoreCase))
            throw new IOException("Could not finish copying the database.");
    }

    private const string Schema = """
        CREATE TABLE projects (
            id INTEGER PRIMARY KEY AUTOINCREMENT, title TEXT NOT NULL, abbreviation TEXT NOT NULL
        );
        CREATE TABLE milestones (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            project_id INTEGER NOT NULL REFERENCES projects(id) ON DELETE CASCADE, title TEXT NOT NULL
        );
        CREATE TABLE tasks (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            milestone_id INTEGER NOT NULL REFERENCES milestones(id) ON DELETE CASCADE,
            title TEXT NOT NULL, estimated_minutes INTEGER NOT NULL CHECK(estimated_minutes > 0),
            due INTEGER, completed_at INTEGER, notes TEXT NOT NULL
        );
        CREATE TABLE events (
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            task_id INTEGER REFERENCES tasks(id) ON DELETE CASCADE,
            title TEXT NOT NULL, start INTEGER NOT NULL, end INTEGER NOT NULL CHECK(end > start),
            status TEXT NOT NULL DEFAULT 'Planned' CHECK(status IN ('Planned','Completed','Skipped','Cancelled')),
            actual_start INTEGER, actual_end INTEGER, note TEXT NOT NULL DEFAULT '',
            CHECK(task_id IS NOT NULL OR length(trim(title)) > 0),
            CHECK((status = 'Completed' AND actual_start IS NOT NULL AND actual_end IS NOT NULL AND actual_end > actual_start)
               OR (status <> 'Completed' AND actual_start IS NULL AND actual_end IS NULL))
        );
        CREATE INDEX idx_milestones_project ON milestones(project_id);
        CREATE INDEX idx_tasks_milestone ON tasks(milestone_id);
        CREATE INDEX idx_events_task ON events(task_id, start);
        CREATE TABLE settings (key TEXT PRIMARY KEY NOT NULL, value TEXT NOT NULL);
        CREATE TABLE reviews (
            period TEXT NOT NULL CHECK(period IN ('week','month')), start TEXT NOT NULL, text TEXT NOT NULL,
            PRIMARY KEY(period, start)
        );
        PRAGMA user_version = 1;
        """;

    // Existing unsorted projects and new projects appear last in creation order.
    private const string ProjectOrder = """
        FROM projects LEFT JOIN project_order ON project_order.project_id = projects.id
        ORDER BY position NULLS LAST, id
        """;

    public Snapshot Read()
    {
        using var tx = db.BeginTransaction(deferred: true);
        var result = Read(tx);
        tx.Commit();
        return result;
    }

    private Snapshot Read(SqliteTransaction tx)
    {
        var projects = Query(tx, $"SELECT id,title,abbreviation {ProjectOrder}",
            r => new Project(r.GetInt64(0), r.GetString(1), r.GetString(2)));
        var milestones = Query(tx, "SELECT id,project_id,title FROM milestones ORDER BY id",
            r => new Milestone(r.GetInt64(0), r.GetInt64(1), r.GetString(2)));
        var tasks = Query(tx, "SELECT id,milestone_id,title,estimated_minutes,due,completed_at,notes FROM tasks ORDER BY id",
            r => new PlannerTask(r.GetInt64(0), r.GetInt64(1), r.GetString(2), r.GetInt32(3),
                ReadDate(r, 4), ReadDate(r, 5), r.GetString(6)));
        var events = Query(tx, """
            SELECT e.id, e.task_id, CASE WHEN t.id IS NULL THEN e.title ELSE
                coalesce(nullif(p.abbreviation,''), p.title) || ' · ' || t.title END,
                e.start, e.end, e.status, e.actual_start, e.actual_end, e.note
            FROM events e LEFT JOIN tasks t ON e.task_id = t.id
            LEFT JOIN milestones m ON t.milestone_id = m.id LEFT JOIN projects p ON m.project_id = p.id
            ORDER BY e.start, e.id
            """,
            r => new PlannerEvent(r.GetInt64(0), r.IsDBNull(1) ? null : r.GetInt64(1), r.GetString(2),
                FromUtcTicks(r.GetInt64(3)), FromUtcTicks(r.GetInt64(4)), Enum.Parse<EventStatus>(r.GetString(5)),
                ReadDate(r, 6), ReadDate(r, 7), r.GetString(8)));
        return new(projects, milestones, tasks, events);
    }

    public long SaveProject(long? id, string title, string abbreviation) =>
        SaveRow(id, "INSERT INTO projects(title,abbreviation) VALUES ($title,$abbr)",
            "UPDATE projects SET title=$title,abbreviation=$abbr WHERE id=$id",
            ("$title", Title(title)), ("$abbr", abbreviation.Trim()));

    public void MoveProject(long id, long targetId, bool after)
    {
        if (id == targetId) return;
        using var tx = db.BeginTransaction();
        var ids = Query(tx, $"SELECT id {ProjectOrder}", r => r.GetInt64(0));
        int source = ids.IndexOf(id);
        int target = ids.IndexOf(targetId);
        if (source < 0 || target < 0) throw new InvalidOperationException("The project no longer exists.");
        int destination = target + (after ? 1 : 0) - (source < target ? 1 : 0);
        if (source == destination) return;
        ids.RemoveAt(source);
        ids.Insert(destination, id);
        // Write only positions. Project IDs also determine colors and parent relationships.
        using var update = Command(tx, """
            INSERT INTO project_order(project_id,position) VALUES($id,$pos)
            ON CONFLICT(project_id) DO UPDATE SET position=excluded.position WHERE position<>excluded.position
            """, ("$pos", 0), ("$id", id));
        for (int i = 0; i < ids.Count; i++)
        {
            update.Parameters["$pos"].Value = i;
            update.Parameters["$id"].Value = ids[i];
            update.ExecuteNonQuery();
        }
        tx.Commit();
    }

    public long SaveMilestone(long? id, long projectId, string title) =>
        SaveRow(id, "INSERT INTO milestones(project_id,title) VALUES ($parent,$title)",
            "UPDATE milestones SET project_id=$parent,title=$title WHERE id=$id",
            ("$parent", projectId), ("$title", Title(title)));

    public long SaveTask(long? id, long milestoneId, string title, int estimatedMinutes, DateTimeOffset? due, string notes)
    {
        if (estimatedMinutes <= 0) throw new ArgumentOutOfRangeException(nameof(estimatedMinutes));
        return SaveRow(id, """
            INSERT INTO tasks(milestone_id,title,estimated_minutes,due,notes) VALUES ($parent,$title,$minutes,$due,$notes)
            """, """
            UPDATE tasks SET milestone_id=$parent,title=$title,estimated_minutes=$minutes,due=$due,notes=$notes WHERE id=$id
            """, ("$parent", milestoneId), ("$title", Title(title)), ("$minutes", estimatedMinutes),
            ("$due", due?.UtcTicks), ("$notes", notes));
    }

    public long SaveEvent(long? id, long? taskId, string title, DateTimeOffset start, DateTimeOffset end)
    {
        if (end <= start) throw new ArgumentException("The event must have positive length.");
        var name = taskId.HasValue ? "" : Title(title);
        using var tx = db.BeginTransaction();
        if (taskId.HasValue && !Exists(tx, "SELECT 1 FROM tasks WHERE id=$id AND completed_at IS NULL", taskId.Value))
            throw new InvalidOperationException("Select an open task.");
        long result;
        if (id.HasValue)
        {
            RequireRow(Execute(tx, """
                UPDATE events SET task_id=$task,title=$title,start=$start,end=$end
                WHERE id=$id AND status='Planned' AND NOT EXISTS (
                    SELECT 1 FROM tasks t WHERE t.id=events.task_id AND t.completed_at IS NOT NULL
                )
                """, ("$id", id), ("$task", taskId), ("$title", name), ("$start", start.UtcTicks), ("$end", end.UtcTicks)));
            result = id.Value;
        }
        else
        {
            result = Insert(tx, "INSERT INTO events(task_id,title,start,end) VALUES ($task,$title,$start,$end)",
                ("$task", taskId), ("$title", name), ("$start", start.UtcTicks), ("$end", end.UtcTicks));
        }
        tx.Commit();
        return result;
    }

    public void DeleteProject(long id) => Delete("DELETE FROM projects WHERE id=$id", id);
    public void DeleteMilestone(long id) => Delete("DELETE FROM milestones WHERE id=$id", id);
    public void DeleteTask(long id) => Delete("DELETE FROM tasks WHERE id=$id", id);
    public void DeleteEvent(long id) => Delete("""
        DELETE FROM events WHERE id=$id AND status='Planned' AND NOT EXISTS (
            SELECT 1 FROM tasks t WHERE t.id=events.task_id AND t.completed_at IS NOT NULL
        )
        """, id);

    public void SetTaskCompleted(long id, bool complete)
    {
        using var tx = db.BeginTransaction();
        var now = clock.GetUtcNow().UtcTicks;
        if (!Exists(tx, "SELECT 1 FROM tasks WHERE id=$id", id))
            throw new InvalidOperationException("The task no longer exists.");
        if (complete)
            CompleteTask(tx, id, now, now);
        else if (Execute(tx, "UPDATE tasks SET completed_at=NULL WHERE id=$id AND completed_at IS NOT NULL", ("$id", id)) == 1)
            Execute(tx, "UPDATE events SET status='Planned' WHERE task_id=$id AND start >= $now AND status='Cancelled'",
                ("$id", id), ("$now", now));
        tx.Commit();
    }

    private void CompleteTask(SqliteTransaction tx, long id, long completedAt, long now)
    {
        if (Execute(tx, "UPDATE tasks SET completed_at=$at WHERE id=$id AND completed_at IS NULL",
            ("$id", id), ("$at", completedAt)) == 1)
            Execute(tx, "UPDATE events SET status='Cancelled' WHERE task_id=$id AND start >= $now AND status='Planned'",
                ("$id", id), ("$now", now));
    }

    public void RecordWork(long eventId, DateTimeOffset start, DateTimeOffset end, string note, bool completeTask)
    {
        var now = clock.GetUtcNow();
        if (end <= start || end > now) throw new ArgumentException("The work interval must be positive and end in the past.");
        using var tx = db.BeginTransaction();
        RequireRow(Execute(tx, """
            UPDATE events SET actual_start=$start,actual_end=$end,note=$note,status='Completed'
            WHERE id=$id AND status='Planned' AND start < $now AND ($complete=0 OR task_id IS NOT NULL)
            """, ("$id", eventId), ("$complete", completeTask), ("$start", start.UtcTicks),
            ("$end", end.UtcTicks), ("$note", note.Trim()), ("$now", now.UtcTicks)));
        if (completeTask)
        {
            using var cmd = Command(tx, "SELECT task_id FROM events WHERE id=$id", ("$id", eventId));
            CompleteTask(tx, (long)cmd.ExecuteScalar()!, end.UtcTicks, now.UtcTicks);
        }
        tx.Commit();
    }

    public void Skip(long eventId)
    {
        RequireRow(Execute(null, "UPDATE events SET status='Skipped' WHERE id=$id AND status='Planned' AND start < $now",
            ("$id", eventId), ("$now", clock.GetUtcNow().UtcTicks)));
    }

    public string? GetSetting(string key)
    {
        using var cmd = Command(null, "SELECT value FROM settings WHERE key=$key", ("$key", key));
        return cmd.ExecuteScalar() as string;
    }

    public void SetSetting(string key, string value) => Execute(null, """
        INSERT INTO settings(key,value) VALUES($key,$value) ON CONFLICT(key) DO UPDATE SET value=excluded.value
        """, ("$key", key), ("$value", value));

    public string GetReview(string period, DateOnly start)
    {
        using var cmd = Command(null, "SELECT text FROM reviews WHERE period=$period AND start=$start",
            ("$period", period), ("$start", IsoDate(start)));
        return cmd.ExecuteScalar() as string ?? "";
    }

    public void SetReview(string period, DateOnly start, string text)
    {
        if (string.IsNullOrWhiteSpace(text))
            Execute(null, "DELETE FROM reviews WHERE period=$period AND start=$start", ("$period", period), ("$start", IsoDate(start)));
        else
            Execute(null, """
                INSERT INTO reviews(period,start,text) VALUES ($period,$start,$text)
                ON CONFLICT(period,start) DO UPDATE SET text=excluded.text
                """, ("$period", period), ("$start", IsoDate(start)), ("$text", text));
    }

    private static DateTimeOffset FromUtcTicks(long ticks) => new DateTimeOffset(ticks, TimeSpan.Zero).ToLocalTime();
    private static DateTimeOffset? ReadDate(SqliteDataReader r, int col) => r.IsDBNull(col) ? null : FromUtcTicks(r.GetInt64(col));
    private static string IsoDate(DateOnly value) => value.ToString("yyyy-MM-dd", CultureInfo.InvariantCulture);

    private static string Title(string value) =>
        string.IsNullOrWhiteSpace(value) ? throw new ArgumentException("Enter a title.") : value.Trim();

    private static void RequireRow(int changes)
    {
        if (changes != 1) throw new InvalidOperationException("The item no longer exists or cannot be changed in its current state.");
    }

    private void Delete(string sql, long id) => RequireRow(Execute(null, sql, ("$id", id)));

    private long SaveRow(long? id, string insertSql, string updateSql, params (string, object?)[] fields)
    {
        using var tx = db.BeginTransaction();
        long result;
        if (id is {} existing)
        {
            RequireRow(Execute(tx, updateSql, [.. fields, ("$id", existing)]));
            result = existing;
        }
        else
            result = Insert(tx, insertSql, fields);
        tx.Commit();
        return result;
    }

    private long Insert(SqliteTransaction tx, string sql, params (string, object?)[] fields)
    {
        using var cmd = Command(tx, sql + " RETURNING id", fields);
        return (long)cmd.ExecuteScalar()!;
    }

    private bool Exists(SqliteTransaction tx, string sql, long id)
    {
        using var cmd = Command(tx, sql, ("$id", id));
        return cmd.ExecuteScalar() != null;
    }

    private List<T> Query<T>(SqliteTransaction tx, string sql, Func<SqliteDataReader, T> map)
    {
        using var command = Command(tx, sql);
        using var reader = command.ExecuteReader();
        var result = new List<T>();
        while (reader.Read()) result.Add(map(reader));
        return result;
    }

    private int Execute(SqliteTransaction? tx, string sql, params (string, object?)[] fields)
    {
        using var cmd = Command(tx, sql, fields);
        return cmd.ExecuteNonQuery();
    }

    private SqliteCommand Command(SqliteTransaction? tx, string sql, params (string, object?)[] fields)
    {
        var cmd = db.CreateCommand();
        cmd.Transaction = tx;
        cmd.CommandText = sql;
        foreach (var (name, value) in fields)
            cmd.Parameters.AddWithValue(name, value ?? DBNull.Value);
        return cmd;
    }

    public void Dispose() => db.Dispose();
}
