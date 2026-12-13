import AppKit
import SQLite3

@main
struct Tests {
    static func main() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at:folder) }
        if CommandLine.arguments.contains("--live") {
            let live = History(directory: FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex"))
            let start = Date()
            let baseline = try live.poll()
            assert(baseline.isEmpty)
            print("live read-only baseline passed in",Date().timeIntervalSince(start))
        }
        let monitor = History(directory: folder)
        do { _ = try monitor.poll(); fatalError("no db") } catch { print("missing db detected") }
        var writer: OpaquePointer?
        sqlite3_open(folder.appendingPathComponent("thread_history_1.sqlite").path, &writer)
        defer { sqlite3_close(writer) }
        func sql(_ statement: String) {
            if sqlite3_exec(writer,statement,nil,nil,nil) != SQLITE_OK { fatalError(String(cString:sqlite3_errmsg(writer))) }
        }
        let now = Int64(Date().timeIntervalSince1970)
        sql("""
        PRAGMA journal_mode=WAL;
        ATTACH DATABASE '\(folder.appendingPathComponent("state_5.sqlite").path)' AS meta;
        PRAGMA meta.journal_mode=WAL;
        CREATE TABLE meta.threads(id TEXT, thread_source TEXT, source TEXT, agent_path TEXT);
        INSERT INTO meta.threads VALUES ('a','user','vscode',NULL),('b','user','vscode',NULL),('s','user','vscode','agent'),('x','automation','vscode',NULL);
        CREATE TABLE thread_turns(thread_id TEXT,turn_id TEXT,status TEXT, completed_at INTEGER);
        INSERT INTO thread_turns VALUES ('a','0','completed',\(now)),('a','1','inProgress',NULL),('b','2','inProgress',NULL);
        """)
        func expect(_ n:Int) throws {
            let events = try monitor.poll()
            precondition(events.count == n, "got \(events), expected \(n)")
        }
        try expect(0)
        sql("INSERT INTO thread_turns VALUES ('s','3','completed',\(now)),('x','4','completed',\(now)),('a','5','failed',\(now)),('b','6','interrupted',\(now)),('a','7','completed',1)")
        try expect(0)
        sql("UPDATE thread_turns SET status='completed',completed_at=\(now) WHERE turn_id='2'")
        try expect(1)
        try expect(0)
        sql("UPDATE thread_turns SET status='completed',completed_at=\(now) WHERE turn_id='1'; INSERT INTO thread_turns VALUES ('b','8','completed',\(now))")
        try expect(2)
        try expect(0)
        print("history, updates, failures, interruptions, concurrent conversations, duplicates, subagents and automations passed")
        if CommandLine.arguments.contains("--douyin-test") {
            let ws = NSWorkspace.shared
            guard NSRunningApplication.runningApplications(withBundleIdentifier:douyinID).isEmpty,
                let path = ws.urlForApplication(withBundleIdentifier:douyinID) else { print("skip, already running or missing"); return }
            let cfg = NSWorkspace.OpenConfiguration()
            cfg.activates = false
            cfg.hides = true
            ws.openApplication(at:path,configuration:cfg) { target, err in
                guard let target = target else {print("launch failed",String(describing:err));exit(1)}
                DispatchQueue.main.asyncAfter(deadline:.now()+2) {
                    guard !target.isTerminated else {print("test app stopped before event"); exit(1)}
                    let t0=Date()
                    sql("INSERT INTO thread_turns VALUES ('b','9','completed',\(Int64(t0.timeIntervalSince1970)))")
                    DispatchQueue.main.asyncAfter(deadline:.now()+0.2) {
                        let hits = try! monitor.poll()
                        if hits.isEmpty { _ = target.terminate(); print("missing test event"); exit(1) }
                        closeDouyin(at:hits[0]) { status in
                            print(status.rawValue, Date().timeIntervalSince(t0))
                            if status == .done { exit(0) }
                            if status == .declined || status == .absent { exit(1) }
                        }
                    }
                }
            }
            RunLoop.main.run(until: Date(timeIntervalSinceNow:15))
            exit(1)
        }
    }
}
