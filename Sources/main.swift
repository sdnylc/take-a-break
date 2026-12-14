import AppKit
import ServiceManagement

let directory = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex")
if let flag = CommandLine.arguments.dropFirst().first,
   ["--enable-login", "--disable-login", "--login-status"].contains(flag) {
    let service = SMAppService.mainApp
    do {
        if flag == "--enable-login" && service.status != .enabled && service.status != .requiresApproval {
            try service.register()
        } else if flag == "--disable-login" && (service.status == .enabled || service.status == .requiresApproval) {
            try service.unregister()
        }
    } catch {
        print("无法更新登录项", error)
        exit(1)
    }
    let enabled = service.status == .enabled
    print("登录时启动", enabled ? "已启用" : "未启用", "系统状态", service.status.rawValue)
    if flag == "--disable-login" { exit(enabled || service.status == .requiresApproval ? 1 : 0) }
    exit(enabled ? 0 : 1)
}

let app = NSApplication.shared

final class Controller: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    let state = NSMenuItem()
    let sshState = NSMenuItem()
    let host = UserDefaults.standard.string(forKey: "SSHHost") ?? ""
    var remote: RemoteMonitor?
    let last = NSMenuItem()
    let toggle = NSMenuItem()
    let login = NSMenuItem()
    let queue = DispatchQueue(label:"local.rest.history",qos:.userInitiated)
    var timer: DispatchSourceTimer?
    var active = false
    var generation = 0
    var action = 0

    func icon(_ name: String) {
        item.button?.image = NSImage(systemSymbolName:name, accessibilityDescription:"歇一会")
        item.button?.toolTip = "歇一会 · " + state.title
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        let menu = NSMenu()
        menu.delegate = self
        func add(_ title:String, _ fn:Selector? = nil, _ entry:NSMenuItem = NSMenuItem()) {
            entry.title = title
            entry.target = self
            entry.action = fn
            menu.addItem(entry)
        }
        add("歇一会", nil, state)
        if !host.isEmpty {
            add("SSH · 正在连接", nil, sshState)
            sshState.toolTip = host
        }
        add("任一对话完成后，退出整个抖音")
        add("本次启动后还没有对话完成", nil, last)
        menu.addItem(.separator())
        add("打开抖音", #selector(openDouyin))
        add("暂停监听", #selector(switchMode), toggle)
        add("登录时启动", #selector(changeLogin), login)
        menu.addItem(.separator())
        add("退出歇一会", #selector(quit))
        item.menu = menu
        switchMode()
    }

    func menuWillOpen(_ menu: NSMenu) {
        login.state = SMAppService.mainApp.status == .enabled ? .on : .off
    }

    @objc func changeLogin() {
        let service = SMAppService.mainApp
        do {
            if service.status == .enabled { try service.unregister() }
            else {
                if service.status != .requiresApproval { try service.register() }
                if service.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
            }
        } catch {
            let alert = NSAlert()
            alert.messageText = "无法更改登录项"
            alert.informativeText = "请在系统设置的「通用 → 登录项与扩展」中手动管理歇一会。"
            alert.runModal()
        }
    }

    @objc func openDouyin() {
        guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier:douyinID) else {
            last.title = "未找到抖音桌面版"
            return
        }
        NSWorkspace.shared.openApplication(at:url, configuration:.init()) { _, error in
            if error != nil { DispatchQueue.main.async { self.last.title = "抖音打开失败" } }
        }
    }

    @objc func quit() { app.terminate(nil) }

    func applicationWillTerminate(_ notification: Notification) {
        remote?.stop()
    }

    func completed(_ end: Int64, source: String) {
        guard active, abs(Date().timeIntervalSince1970 - Double(end)) < 6 else { return }
        action += 1
        let id = action
        closeDouyin(at:end) { result in
            guard self.action == id else { return }
            let time = Date().formatted(date:.omitted, time:.shortened)
            self.last.title = "\(time) · \(source) · \(result.rawValue)"
            if result == .declined && self.active { self.icon("exclamationmark.triangle") }
        }
    }

    @objc func switchMode() {
        active.toggle()
        generation += 1
        timer?.cancel()
        timer = nil
        remote?.stop()
        remote = nil
        sshState.title = "SSH · 已暂停"
        toggle.title = active ? "暂停监听" : "恢复监听"
        if !active {
            state.title = "已暂停 · 不会退出抖音"
            icon("pause.circle")
            return
        }
        state.title = "正在连接 Codex…"
        icon("cup.and.saucer")
        let token = generation
        if !host.isEmpty {
            remote = RemoteMonitor(host: host) { [weak self] status, end in
                guard let self, self.generation == token else { return }
                self.sshState.title = status
                if let end { self.completed(end, source: "SSH") }
            }
            remote?.start()
        }
        let monitor = History(directory:directory)
        let clock = DispatchSource.makeTimerSource(queue:queue)
        clock.schedule(deadline:.now(), repeating:.milliseconds(200), leeway:.milliseconds(20))
        var wasOK: Bool?
        clock.setEventHandler {
            do {
                let events = try monitor.poll()
                guard wasOK != true || !events.isEmpty else { return }
                wasOK = true
                DispatchQueue.main.async {
                    guard self.generation == token else { return }
                    self.state.title = "本机 · 正在监听 Codex"
                    self.icon("cup.and.saucer.fill")
                    if let end = events.max() { self.completed(end, source: "本机") }
                }
            } catch {
                guard wasOK != false else { return }
                wasOK = false
                let message = String(describing:error)
                DispatchQueue.main.async {
                    guard self.generation == token else { return }
                    self.state.title = "\(message) · 正在重试"
                    self.icon("exclamationmark.triangle")
                }
            }
        }
        timer = clock
        clock.resume()
    }
}

let controller = Controller()
app.delegate = controller
app.setActivationPolicy(.accessory)
app.run()
