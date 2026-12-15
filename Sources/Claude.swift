import Foundation

/// Claude Code appends a newline-delimited record to the project transcript.
/// Decode only the envelope. Never retain prompts, responses or tool arguments.
final class ClaudeHistory {
    private struct Entry: Decodable {
        struct Message: Decodable {
            let id, role, stop_reason, model: String?
        }
        let type, timestamp: String
        let uuid, sessionId, agentId: String?
        let isSidechain, isApiErrorMessage, isMeta, isSynthetic: Bool?
        let message: Message
    }
    private struct Cursor {
        let inode: UInt64
        let offset: UInt64
    }

    private let projects: URL
    private var cursors = [URL: Cursor]()
    private var seen = [String: TimeInterval]()
    private var lastPoll = Date.distantPast
    private var since = Date.distantPast
    private let decoder = JSONDecoder()
    private let timestamp: ISO8601DateFormatter = {
        let parser = ISO8601DateFormatter()
        parser.formatOptions = [.withInternetDateTime,.withFractionalSeconds]
        return parser
    }()
    private let wholeSeconds = ISO8601DateFormatter()

    static var config: URL {
        if let path = ProcessInfo.processInfo.environment["CLAUDE_CONFIG_DIR"], !path.isEmpty {
            return URL(fileURLWithPath:(path as NSString).expandingTildeInPath, isDirectory:true)
        }
        return FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude")
    }

    init(config: URL = ClaudeHistory.config) {
        projects = config.appendingPathComponent("projects", isDirectory:true)
    }

    private func completion(_ line: Data, session: String, now: Date) -> Int64? {
        guard line.range(of: Data("end_turn".utf8)) != nil,
              let entry = try? decoder.decode(Entry.self,from:line),
              entry.type == "assistant", entry.message.role == "assistant",
              entry.message.stop_reason == "end_turn", entry.message.model != "<synthetic>",
              entry.isSidechain != true, entry.agentId == nil, entry.isApiErrorMessage != true,
              entry.isMeta != true, entry.isSynthetic != true,
              entry.sessionId == nil || entry.sessionId == session,
              let id = entry.message.id ?? entry.uuid, !id.isEmpty,
              let date = timestamp.date(from:entry.timestamp) ?? wholeSeconds.date(from:entry.timestamp),
              date >= since, abs(date.timeIntervalSince(now)) < 6 else { return nil }
        let key = session + "/" + id
        guard seen[key] == nil else { return nil }
        seen[key] = date.timeIntervalSince1970
        return Int64(date.timeIntervalSince1970)
    }

    // Only top-level UUID transcripts, never nested subagents. A missing projects
    // folder is normal before the first session; keep waiting for it to appear.
    func poll(now: Date = Date()) throws -> [Int64]? {
        let fm = FileManager.default
        let baseline = abs(now.timeIntervalSince(lastPoll)) > 6
        if baseline { since = now; seen.removeAll(); cursors.removeAll() }
        lastPoll = now
        seen = seen.filter { now.timeIntervalSince1970 - $0.value < 8 }
        guard fm.fileExists(atPath:projects.path) else {
            cursors.removeAll()
            return nil
        }
        var fresh = [URL: Cursor]()
        var hits = [Int64]()
        for dir in try fm.contentsOfDirectory(at:projects,includingPropertiesForKeys:[.isDirectoryKey,.isSymbolicLinkKey]) {
            guard let info = try? dir.resourceValues(forKeys:[.isDirectoryKey,.isSymbolicLinkKey]),
                  info.isDirectory == true, info.isSymbolicLink != true else { continue }
            let files = try fm.contentsOfDirectory(at:dir,includingPropertiesForKeys:nil)
            for url in files where url.pathExtension == "jsonl" {
                let session = url.deletingPathExtension().lastPathComponent
                guard UUID(uuidString:session) != nil,
                      let attrs = try? fm.attributesOfItem(atPath:url.path),
                      attrs[.type] as? FileAttributeType == .typeRegular,
                      let inode = (attrs[.systemFileNumber] as? NSNumber)?.uint64Value,
                      let size = (attrs[.size] as? NSNumber)?.uint64Value else { continue }
                let old = cursors[url]
                let offset = old.flatMap { $0.inode == inode && $0.offset <= size ? $0.offset : nil } ?? 0
                fresh[url] = Cursor(inode:inode,offset:size)
                guard !baseline, size > offset else { continue }
                // Bound catch-up even when a session is copied, compacted or restored.
                let start = size - min(size - offset, 4 * 1024 * 1024)
                let handle = try FileHandle(forReadingFrom:url)
                defer { try? handle.close() }
                try handle.seek(toOffset:start)
                let bytes = try handle.read(upToCount:Int(size - start)) ?? Data()
                guard let lastLF = bytes.lastIndex(of:10) else {
                    fresh[url] = Cursor(inode:inode,offset:start)
                    continue
                }
                fresh[url] = Cursor(inode:inode,offset:start + UInt64(lastLF + 1))
                for line in bytes[..<lastLF].split(separator:10) {
                    if let end = completion(line,session:session,now:now) { hits.append(end) }
                }
            }
        }
        cursors = fresh
        return hits
    }
}
