import AppKit
import SQLite3

@main
struct Tests {
    static func main() throws {
        let suite = "RestBreakTests-" + UUID().uuidString
        let preferences = UserDefaults(suiteName:suite)!
        defer { preferences.removePersistentDomain(forName:suite) }
        precondition(CompletionMode.load(from:preferences) == .quit)
        for choice in [CompletionMode.pause, .quit] {
            choice.save(to:preferences)
            precondition(CompletionMode.load(from:UserDefaults(suiteName:suite)!) == choice)
        }
        precondition(ActionResult.pauseResponse("done\n") == .paused)
        precondition(ActionResult.pauseResponse("paused") == .alreadyPaused)
        precondition(ActionResult.pauseResponse("unavailable") == .unavailable)
        precondition(ActionResult.pauseResponse("unexpected") == .unsupported)
        print("mode defaults, persistence and pause status passed")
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
        try testAntigravity(folder: folder)
        try testClaude(folder: folder)
        if CommandLine.arguments.contains("--antigravity-live") {
            let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".gemini/antigravity")
            let hits = try AntigravityHistory(directory:dir).poll()
            precondition(hits == [])
            print("Antigravity live read-only baseline passed")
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
        CREATE TABLE meta.threads(id TEXT, thread_source TEXT, source TEXT, agent_path TEXT, rollout_path TEXT);
        INSERT INTO meta.threads(id,thread_source,source,agent_path) VALUES ('a','user','vscode',NULL),('b','user','vscode',NULL),('s','user','vscode','agent'),('x','automation','vscode',NULL);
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
        let alias = "11111111-2222-3333-4444-555555555555"
        sql("""
        UPDATE meta.threads SET rollout_path='/tmp/rollout-2026-01-01-\(alias).jsonl' WHERE id='a';
        INSERT INTO thread_turns VALUES ('\(alias)','new','completed',\(now));
        """)
        try expect(1)
        try expect(0)
        sql("""
        INSERT INTO meta.threads VALUES ('\(alias)','automation','vscode',NULL,NULL);
        INSERT INTO thread_turns VALUES ('\(alias)','auto','completed',\(now));
        """)
        try expect(0)
        var clock = RemoteClock()
        precondition(clock.receive("RB3 3500 3500 3500 -3",now:3000)?.end == nil)
        precondition(clock.receive("RB3 3501 3501 -1 -3",now:3001)?.end == 3001)
        precondition(clock.receive("RB3 3502 3502 0 -3",now:3010)?.end == nil)
        precondition(clock.receive("RB3 3510 3501 0 -3",now:3010)?.end == nil)
        let ag = clock.receive("RB3 3510 -1 3510 -3",now:3010)
        precondition(ag?.source == "Antigravity SSH" && ag?.end == 3010 && ag?.codex == .missing)
        precondition(clock.receive("RB3 3510 0 0 -3",now:3010)?.end == nil)
        let cc = clock.receive("RB3 3511 -1 -1 3511",now:3011)
        precondition(cc?.source == "Claude Code SSH" && cc?.end == 3011 && cc?.claude == .online)
        precondition(clock.receive("RB3 3512 0 0 -3",now:3012)?.claude == .standby)
        print("rollout alias, direct source precedence, clock offset and stale delivery passed")
        if let i = CommandLine.arguments.firstIndex(of: "--ssh-test") {
            let host = CommandLine.arguments[i+1]
            var ready = false
            let watcher = RemoteMonitor(host: host) { update in
                print("SSH Codex", update.codex, "Antigravity",update.antigravity, "Claude Code",update.claude)
                ready = update.codex == .online || update.antigravity == .online || update.claude == .online
            }
            watcher.start()
            for _ in 0..<100 where !ready {
                RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.1))
            }
            watcher.stop()
            if !ready { exit(1) }
        }
        if CommandLine.arguments.contains("--pause-test") {
            guard let target = NSRunningApplication.runningApplications(withBundleIdentifier:douyinID).first
            else { print("start playback in Douyin first"); exit(1) }
            var responses = [ActionResult]()
            for n in 0...1 {
                let timestamp = Int64(Date().timeIntervalSince1970)
                sql("INSERT INTO thread_turns VALUES ('b','pause\(n)','completed',\(timestamp))")
                let hits = try monitor.poll()
                precondition(hits.count == 1)
                applyMode(.pause, at: hits[0]) { status in
                    responses.append(status)
                    print(status.rawValue)
                }
                let deadline = Date().addingTimeInterval(5)
                while responses.count == n && Date() < deadline {
                    RunLoop.main.run(until: Date(timeIntervalSinceNow:0.1))
                }
                guard !target.isTerminated, responses.count == n+1,
                      responses[n] == (n == 0 ? .paused : .alreadyPaused) else { exit(1) }
            }
        }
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
                        applyMode(.quit, at:hits[0]) { status in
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
