import Foundation

// The first heartbeat is a baseline, never a completion. Subsequent timestamps
// use the measured offset so the existing local launch-date check still applies.
struct RemoteClock {
    private var offset: Double?
    var connected: Bool { offset != nil }

    mutating func receive(_ line: String, now: Double) -> Int64? {
        let fields = line.split(separator: " ")
        guard fields.count == 3, fields[0] == "RB1",
              let remote = Double(fields[1]), remote.isFinite,
              let end = Int64(fields[2]), abs(remote - now) < 86400 else { return nil }
        guard let offset else {
            self.offset = now - remote
            return nil
        }
        let adjusted = Double(end) + offset
        guard end > 0, abs(remote - Double(end)) < 6,
              abs(now - adjusted) < 6 else { return nil }
        return Int64(adjusted.rounded())
    }
}

// Lifecycle, menu updates and event delivery all run on the main queue.
final class RemoteMonitor {
    let host: String
    private let report: (Connection, Int64?) -> Void
    private var process: Process?
    private var input: Pipe?
    private var timer: Timer?
    private var clock = RemoteClock()
    private var lastPacket = Date.distantPast
    private var retry = Date.distantPast
    private var backoff: Double = 5

    init(host: String, report: @escaping (Connection, Int64?) -> Void) {
        self.host = host
        self.report = report
    }

    func start() {
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            self?.tick()
        }
        tick()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        disconnect()
    }

    private func disconnect() {
        let old = process
        process = nil
        try? input?.fileHandleForWriting.close()
        input = nil
        if let old, old.isRunning { old.terminate() }
    }

    private func failed() {
        disconnect()
        retry = Date().addingTimeInterval(backoff)
        backoff = min(backoff * 2, 60)
        report(.issue("SSH 已断开，正在重试"), nil)
    }

    private func tick() {
        if let process {
            if !process.isRunning || abs(lastPacket.timeIntervalSinceNow) > 12 { failed() }
            return
        }
        guard Date() >= retry else { return }
        guard host.range(of: #"^[a-zA-Z0-9_][a-zA-Z0-9_.@:-]*$"#, options: .regularExpression) != nil
        else { stop(); report(.issue("请检查 SSH 主机别名"), nil); return }
        report(.waiting, nil)
        do {
            let code = try MonitorFiles.read("watch.py")
                .replacingOccurrences(of: "__COMPLETED_SQL__", with: MonitorFiles.query.get())
            let command = "exec python3 -u -c '" + code.replacingOccurrences(of: "'", with: "'\\''") + "'"
            let child = Process()
            let output = Pipe()
            let pipe = Pipe()
            child.executableURL = URL(fileURLWithPath: "/usr/bin/ssh")
            child.arguments = ["-T", "-oBatchMode=yes", "-oStrictHostKeyChecking=yes",
                               "-oClearAllForwardings=yes", "-oForwardAgent=no", "-oForwardX11=no",
                               "-oConnectTimeout=6", "-oServerAliveInterval=5", "-oServerAliveCountMax=2",
                               host, command]
            child.standardInput = pipe
            child.standardOutput = output
            child.standardError = FileHandle.nullDevice
            try child.run()
            process = child
            input = pipe
            clock = RemoteClock()
            lastPacket = Date()
            DispatchQueue.global(qos: .utility).async { [weak self] in
                let handle = output.fileHandleForReading
                var pending = Data()
                while true {
                    let bytes = handle.availableData
                    if bytes.isEmpty { break }
                    pending.append(bytes)
                    while let i = pending.firstIndex(of: 10) {
                        let line = String(decoding: pending[..<i], as: UTF8.self)
                        pending.removeSubrange(...i)
                        DispatchQueue.main.async {
                            self?.receive(line, from: child)
                        }
                    }
                    if pending.count > 4096 { break }
                }
                DispatchQueue.main.async {
                    if self?.process === child { self?.failed() }
                }
            }
        } catch { failed() }
    }

    private func receive(_ line: String, from child: Process) {
        guard process === child, line.hasPrefix("RB1 ") else { return }
        let now = Date()
        if abs(now.timeIntervalSince(lastPacket)) > 10 { failed(); return }
        let first = !clock.connected
        let event = clock.receive(line, now: now.timeIntervalSince1970)
        guard clock.connected else { return }
        lastPacket = now
        backoff = 5
        if first || event != nil { report(.online, event) }
    }
}
