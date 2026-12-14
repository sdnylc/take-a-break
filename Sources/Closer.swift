import AppKit

let douyinID = "com.bytedance.douyin.desktop"

enum CompletionMode: String, CaseIterable {
    case quit, pause

    static func load(from defaults: UserDefaults = .standard) -> Self {
        Self(rawValue: defaults.string(forKey: "CompletionMode") ?? "") ?? .quit
    }

    func save(to defaults: UserDefaults = .standard) {
        defaults.set(rawValue, forKey: "CompletionMode")
    }

    var title: String { self == .quit ? "退出抖音" : "暂停播放" }
    var symbol: String { self == .quit ? "rectangle.portrait.and.arrow.right" : "pause.fill" }
}

enum ActionResult: String {
    case sent = "已请求退出抖音"
    case done = "抖音已退出"
    case declined = "抖音未退出，请检查应用提示"
    case absent = "抖音未运行"
    case paused = "已暂停抖音"
    case alreadyPaused = "视频已处于暂停状态"
    case idle = "抖音当前未在播放"
    case unavailable = "未检测到抖音播放会话"
    case unconfirmed = "未能确认抖音已暂停"
    case unsupported = "暂停控制暂时不可用"
    var warning: Bool { [.declined, .unsupported, .unconfirmed, .unavailable].contains(self) }

    static func pauseResponse(_ value: String) -> Self {
        switch value.trimmingCharacters(in: .whitespacesAndNewlines) {
        case "done": return .paused
        case "paused": return .alreadyPaused
        case "idle": return .idle
        case "unavailable": return .unavailable
        case "unconfirmed", "sent": return .unconfirmed
        default: return .unsupported
        }
    }
}

func applyMode(_ mode: CompletionMode, at completion: Int64, report: @escaping (ActionResult) -> Void) {
    let targets = NSRunningApplication.runningApplications(withBundleIdentifier: douyinID)
        .filter { !$0.isTerminated && Int64($0.launchDate?.timeIntervalSince1970 ?? 0) <= completion }
    guard let target = targets.first else { report(.absent); return }
    switch mode {
    case .pause: pauseDouyin(pid: target.processIdentifier, report: report)
    case .quit: closeDouyin(targets, report: report)
    }
}

private func pauseDouyin(pid: pid_t, report: @escaping (ActionResult) -> Void) {
    let task = Process()
    let output = Pipe()
    task.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
    task.arguments = ["-l", "JavaScript", MonitorFiles.url("Pause.js").path, String(pid)]
    task.standardOutput = output
    task.standardError = FileHandle.nullDevice
    task.standardInput = FileHandle.nullDevice
    task.terminationHandler = { process in
        let text = String(decoding: output.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
        let result = process.terminationStatus == 0 ? ActionResult.pauseResponse(text) : .unsupported
        DispatchQueue.main.async { report(result) }
    }
    do {
        try task.run()
        DispatchQueue.main.asyncAfter(deadline: .now()+3) {
            if task.isRunning { task.terminate() }
        }
    } catch { report(.unsupported) }
}

private func closeDouyin(_ targets: [NSRunningApplication], report: @escaping (ActionResult) -> Void) {
    report(.sent)
    for app in targets { _ = app.terminate() }
    // Never force-quit or target a replacement process.
    func verify(_ remaining: Int) {
        if targets.allSatisfy({ $0.isTerminated }) { report(.done) }
        else if remaining == 0 { report(.declined) }
        else { DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { verify(remaining - 1) } }
    }
    verify(25)
}
