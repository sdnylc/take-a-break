import Foundation
import SQLite3

struct MonitorError: Error, CustomStringConvertible {
    let description: String
    init(_ message: String) { description = message }
}

struct Turn: Hashable {
    let thread: String
    let turn: String
}

final class History {
    private var db: OpaquePointer?
    private var versions: [Int64] = []
    private let files: [URL]
    private var identities: [UInt64] = []
    private var previous: Set<Turn>?
    private var lastPoll = Date.distantPast
    private let since: Int64

    init(directory: URL) {
        files = ["thread_history_1.sqlite", "state_5.sqlite"].map { directory.appendingPathComponent($0) }
        since = Int64(Date().timeIntervalSince1970) - 2
    }

    deinit { sqlite3_close(db) }

    private func query(_ sql: String, row: (OpaquePointer) -> Void = { _ in }) throws {
        var raw: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &raw, nil) == SQLITE_OK, let statement = raw else {
            throw MonitorError("无法读取 Codex 数据结构")
        }
        defer { sqlite3_finalize(statement) }
        var rc = sqlite3_step(statement)
        while rc == SQLITE_ROW {
            row(statement)
            rc = sqlite3_step(statement)
        }
        if rc != SQLITE_DONE { throw MonitorError("Codex 数据暂时不可用") }
    }

    private func connect() throws {
        let ids = try files.map { url -> UInt64 in
            guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
                  let number = attrs[.systemFileNumber] as? NSNumber else {
                throw MonitorError("找不到本机 Codex 数据库")
            }
            return number.uint64Value
        }
        if db != nil && identities == ids { return }
        sqlite3_close(db)
        db = nil
        identities = []
        versions = []
        guard sqlite3_open_v2(files[0].path, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, nil) == SQLITE_OK
        else { throw MonitorError("无法打开 Codex 历史") }
        sqlite3_busy_timeout(db, 120)
        let uri = files[1].absoluteString.replacingOccurrences(of: "'", with: "''")
        try query("ATTACH DATABASE '\(uri)?mode=ro' AS meta")
        try query("PRAGMA query_only = ON")
        guard sqlite3_db_readonly(db,"main") == 1 && sqlite3_db_readonly(db,"meta") == 1
        else { throw MonitorError("无法启用只读模式") }
        identities = ids
    }

    // Compare identities, not counts. Two turns may finish in the same second.
    func poll() throws -> [Int64] {
        do {
            try connect()
            let now = Date()
            var next: [Int64] = []
            for schema in ["main","meta"] {
                try query("PRAGMA \(schema).data_version") { next.append(sqlite3_column_int64($0,0)) }
            }
            let gap = now.timeIntervalSince(lastPoll)
            lastPoll = now
            guard next != versions || gap > 5 || gap < 0 else { return [] }
            var current = Set<Turn>()
            var hits: [Int64] = []
            try query("""
                SELECT h.thread_id, h.turn_id, h.completed_at
                FROM main.thread_turns h JOIN meta.threads t ON t.id=h.thread_id
                WHERE h.status='completed' AND h.completed_at >= \(since)
                  AND (t.thread_source = 'user' OR
                       (t.thread_source IS NULL AND t.source IN ('cli','vscode','appServer')))
                  AND t.agent_path IS NULL
                """) { stmt in
                let id = Turn(thread: String(cString: sqlite3_column_text(stmt,0)),
                              turn: String(cString: sqlite3_column_text(stmt,1)))
                current.insert(id)
                let end = sqlite3_column_int64(stmt,2)
                if let old = previous, !old.contains(id),
                   abs(now.timeIntervalSince1970 - Double(end)) < 6 {
                    hits.append(end)
                }
            }
            previous = current
            versions = next
            return hits
        } catch {
            sqlite3_close(db)
            db = nil
            throw error
        }
    }
}
