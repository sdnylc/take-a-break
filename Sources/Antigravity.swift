import Foundation
import SQLite3

/// Read only the summary index and the last step's type/status. Never load step_payload.
final class AntigravityHistory {
    private let directory: URL
    private struct Stamp: Equatable {
        let inode: UInt64
        let date: Date
        let wal: Date?
        init(_ file: URL) throws {
            let attrs = try FileManager.default.attributesOfItem(atPath: file.path)
            inode = (attrs[.systemFileNumber] as? NSNumber)?.uint64Value ?? 0
            date = attrs[.modificationDate] as? Date ?? .distantPast
            wal = (try? FileManager.default.attributesOfItem(atPath:file.path + "-wal"))?[.modificationDate] as? Date
        }
    }
    private var previous: Stamp?
    private var retryDetails = false
    private var lastScan = Date.distantPast
    private var seen: [String: String] = [:]
    private var lastPoll = Date.distantPast
    private static let summaries = Result { try MonitorFiles.read("antigravity.sql") }
    private static let finalStep = Result { try MonitorFiles.read("final-step.sql") }

    init(directory: URL) { self.directory = directory }


    // A checkpointed WAL database without sidecar files may reject mode=ro.
    // Use a single short-lived snapshot only when no journal exists. Discard
    // the result if a writer changed the file or opened a WAL during the read.
    private func read(_ file: URL, _ stamp: Stamp, _ sql: String,
                      row: (OpaquePointer) -> Void) throws {
        let files = FileManager.default
        let uri = file.absoluteString + (stamp.wal == nil ? "?immutable=1" : "?mode=ro")
        guard !files.fileExists(atPath:file.path + "-journal") else {
            throw MonitorError("Antigravity 正在写入")
        }
        var handle: OpaquePointer?
        guard sqlite3_open_v2(uri, &handle, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, nil) == SQLITE_OK,
              let connection = handle, sqlite3_db_readonly(connection, "main") == 1 else {
            sqlite3_close(handle)
            throw MonitorError("无法只读打开 Antigravity 数据库")
        }
        sqlite3_busy_timeout(connection, 100)
        defer { sqlite3_close(connection) }
        try query(connection, sql, row:row)
        guard stamp.wal != nil || (try? Stamp(file)) == stamp &&
              !files.fileExists(atPath:file.path + "-journal") else {
            throw MonitorError("Antigravity 正在写入")
        }
    }

    private func query(_ connection: OpaquePointer, _ sql: String,
                       row: (OpaquePointer) -> Void) throws {
        var raw: OpaquePointer?
        guard sqlite3_prepare_v2(connection, sql, -1, &raw, nil) == SQLITE_OK, let stmt = raw else {
            throw MonitorError("无法识别 Antigravity 数据结构")
        }
        defer { sqlite3_finalize(stmt) }
        while true {
            switch sqlite3_step(stmt) {
            case SQLITE_ROW: row(stmt)
            case SQLITE_DONE: return
            default: throw MonitorError("Antigravity 数据暂不可用")
            }
        }
    }

    private func finished(id: String, count: Int64) throws -> Bool {
        guard UUID(uuidString: id) != nil else { return false }
        let file = directory.appendingPathComponent("conversations/\(id).db")
        var result = false
        try read(file, Stamp(file), Self.finalStep.get()) { result = sqlite3_column_int64($0, 0) == count - 1 }
        return result
    }

    // nil means Antigravity has not created its index on this computer.
    func poll(now: Date = Date()) throws -> [Int64]? {
        let file = directory.appendingPathComponent("conversation_summaries.db")
        guard FileManager.default.fileExists(atPath: file.path) else {
            previous = nil
            return nil
        }
        let stamp = try Stamp(file)
        let baseline = stamp.inode != previous?.inode || abs(now.timeIntervalSince(lastPoll)) > 6
        lastPoll = now
        guard baseline || previous != stamp || retryDetails || abs(now.timeIntervalSince(lastScan)) >= 3 else { return [] }
        var candidates: [(String,String,Int64,Int64)] = []
        try read(file, stamp, Self.summaries.get()) { stmt in
            guard let id = sqlite3_column_text(stmt, 0), let input = sqlite3_column_text(stmt, 1) else { return }
            candidates.append((String(cString:id), String(cString:input),
                               sqlite3_column_int64(stmt, 2), sqlite3_column_int64(stmt, 3)))
        }
        if baseline { seen.removeAll() }
        var retry = false
        var hits: [Int64] = []
        for (id, input, count, end) in candidates where seen[id] != input {
            if baseline || abs(now.timeIntervalSince1970 - Double(end)) >= 6 {
                seen[id] = input
                continue
            }
            // The summary and the conversation are separate transactions. Retry
            // until the final step is visible, without replaying another turn.
            if (try? finished(id:id, count:count)) == true {
                hits.append(end)
                seen[id] = input
            } else { retry = true }
        }
        retryDetails = retry
        previous = stamp
        lastScan = now
        return hits
    }
}
