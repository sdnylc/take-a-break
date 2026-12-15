import Foundation

func testClaude(folder: URL) throws {
    let fm = FileManager.default
    let config = folder.appendingPathComponent("cc")
    let project = config.appendingPathComponent("projects/demo")
    let id = UUID().uuidString.lowercased()
    let file = project.appendingPathComponent(id + ".jsonl")
    let monitor = ClaudeHistory(config:config)
    let now = Date(timeIntervalSince1970:1_800_000_000)
    let waiting = try monitor.poll(now:now)
    precondition(waiting == nil)
    try fm.createDirectory(at:project,withIntermediateDirectories:true)
    let formatter = ISO8601DateFormatter()
    formatter.formatOptions = [.withInternetDateTime,.withFractionalSeconds]
    func record(_ key:String, _ reason:String = "end_turn", age:Double = 0,
                extra:[String:Any] = [:]) throws -> Data {
        var row:[String:Any] = ["type":"assistant", "timestamp":formatter.string(from:now.addingTimeInterval(-age)),
                                 "sessionId":id, "message":["role":"assistant","id":key,"stop_reason":reason]]
        row.merge(extra) { _, rhs in rhs }
        return try JSONSerialization.data(withJSONObject:row) + Data([10])
    }
    func expect(_ count:Int) throws {
        let hits = try monitor.poll(now:now)
        precondition(hits?.count == count,"Claude expected \(count), got \(String(describing:hits))")
    }
    try record("a").write(to:file)
    try expect(1) // First-ever session appears after monitoring began.
    let restart = ClaudeHistory(config:config)
    let baseline = try restart.poll(now:now)
    precondition(baseline == [])
    let handle = try FileHandle(forWritingTo:file)
    defer { try? handle.close() }
    try handle.seekToEnd()
    try handle.write(contentsOf:Data("not json\n".utf8))
    for reason in ["tool_use","max_tokens","pause_turn","refusal"] {
        try handle.write(contentsOf:record(reason,reason))
    }
    for flag in ["isSidechain","isMeta","isSynthetic","isApiErrorMessage"] {
        try handle.write(contentsOf:record(flag,extra:[flag:true]))
    }
    try handle.write(contentsOf:record("agent",extra:["agentId":"sub"]))
    try handle.write(contentsOf:record("a"))
    try handle.write(contentsOf:record("stale",age:10))
    let nested = project.appendingPathComponent(id + "/subagents")
    try fm.createDirectory(at:nested,withIntermediateDirectories:true)
    try record("nested").write(to:nested.appendingPathComponent(file.lastPathComponent))
    let split = try record("b")
    try handle.write(contentsOf:split.dropLast(4))
    try expect(0)
    try handle.write(contentsOf:split.suffix(4))
    try handle.write(contentsOf:record("c"))
    try expect(2)
    try expect(0)
    try record("d").write(to:file,options:.atomic)
    try expect(1)
    let resumed = try monitor.poll(now:now.addingTimeInterval(30))
    precondition(resumed == [])
    print("Claude Code initial session, rotation, partial lines, same-second completions, tools, errors, dedup and resume passed")
}
