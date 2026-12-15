import Foundation
import SQLite3

func testAntigravity(folder: URL) throws {
    let dir = folder.appendingPathComponent("antigravity")
    let monitor = AntigravityHistory(directory:dir)
    let missing = try monitor.poll()
    precondition(missing == nil)
    try FileManager.default.createDirectory(at:dir.appendingPathComponent("conversations"),withIntermediateDirectories:true)
    let id = UUID().uuidString.lowercased()
    let file = dir.appendingPathComponent("conversation_summaries.db")
    var writer: OpaquePointer?
    sqlite3_open(file.path,&writer)
    defer { sqlite3_close(writer) }
    func sql(_ statement:String) {
        precondition(sqlite3_exec(writer,statement,nil,nil,nil) == SQLITE_OK)
    }
    let now = Date()
    func expect(_ count:Int) throws {
        let hits = try monitor.poll(now:now)
        precondition(hits?.count == count,"Antigravity expected \(count), got \(String(describing:hits))")
    }
    sql("""
        CREATE TABLE conversation_summaries(conversation_id TEXT, status TEXT, last_user_input_time TEXT,
            last_modified_time TEXT, step_count INTEGER, killed INTEGER, not_fully_idle INTEGER,
            nesting_depth INTEGER, parent_conversation_id TEXT, source TEXT);
        INSERT INTO conversation_summaries VALUES ('\(id)','CASCADE_RUN_STATUS_IDLE','2026-01-01 01:00:00',
            strftime('%Y-%m-%d %H:%M:%f','now')||'+00:00',4,0,0,0,'','');
        ATTACH DATABASE '\(dir.appendingPathComponent("conversations/\(id).db").path)' AS detail;
        CREATE TABLE detail.steps(idx INTEGER PRIMARY KEY, step_type INTEGER, status INTEGER,error_details BLOB);
        INSERT INTO detail.steps VALUES (3,15,3,NULL);
        """)
    try expect(0)
    sql("UPDATE conversation_summaries SET last_modified_time=datetime('now')")
    try expect(0)
    sql("UPDATE conversation_summaries SET last_user_input_time='2026-01-01 01:01:00',status='CASCADE_RUN_STATUS_RUNNING'")
    try expect(0)
    sql("UPDATE conversation_summaries SET status='CASCADE_RUN_STATUS_IDLE',not_fully_idle=1")
    try expect(0)
    sql("UPDATE conversation_summaries SET not_fully_idle=0,killed=1")
    try expect(0)
    sql("UPDATE conversation_summaries SET killed=0,nesting_depth=1,parent_conversation_id='parent'")
    try expect(0)
    sql("UPDATE conversation_summaries SET nesting_depth=0,parent_conversation_id='',source='scheduled'")
    try expect(0)
    sql("UPDATE conversation_summaries SET source='',step_count=5")
    try expect(0)
    sql("INSERT INTO detail.steps VALUES(4,132,3,NULL)")
    try expect(0)
    sql("UPDATE detail.steps SET step_type=15,status=5 WHERE idx=4")
    try expect(0)
    sql("UPDATE detail.steps SET status=3,error_details=x'01' WHERE idx=4")
    try expect(0)
    sql("UPDATE detail.steps SET error_details=NULL WHERE idx=4")
    try expect(1)
    try expect(0)
    sql("UPDATE conversation_summaries SET last_modified_time=datetime('now')")
    try expect(0)
    sql("UPDATE conversation_summaries SET last_user_input_time='2026-01-01 01:02:00'")
    try expect(1)
    sql("UPDATE conversation_summaries SET last_user_input_time='2026-01-01 01:03:00',last_modified_time=datetime('now','-20 seconds')")
    try expect(0)
    let restarted = try AntigravityHistory(directory:dir).poll()
    precondition(restarted == [])
    print("Antigravity baseline, metadata edits, idle, nested tasks, tools, errors, delayed steps, new turns and dedup passed")
}
