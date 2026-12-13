import AppKit

let douyinID = "com.bytedance.douyin.desktop"

enum CloseResult: String {
    case sent = "已请求退出抖音"
    case done = "抖音已退出"
    case declined = "抖音未退出，请检查应用提示"
    case absent = "对话已完成，抖音未运行"
}

func closeDouyin(at completion: Int64, report: @escaping (CloseResult) -> Void) {
    let targets = NSRunningApplication.runningApplications(withBundleIdentifier: douyinID)
        .filter { !$0.isTerminated && Int64($0.launchDate?.timeIntervalSince1970 ?? 0) <= completion }
    guard !targets.isEmpty else { report(.absent); return }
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
