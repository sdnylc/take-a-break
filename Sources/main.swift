import AppKit
import SwiftUI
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

final class Controller: NSObject, NSApplicationDelegate {
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    let panel = PanelState()
    let popover = NSPopover()
    let host = UserDefaults.standard.string(forKey: "SSHHost") ?? ""
    var remote: RemoteMonitor?
    let queue = DispatchQueue(label:"local.rest.history",qos:.userInitiated)
    var timer: DispatchSourceTimer?
    var extraTimers: [DispatchSourceTimer] = []
    var active = false
    var generation = 0
    var action = 0

    func icon(_ name: String) {
        item.button?.image = NSImage(systemSymbolName:name, accessibilityDescription:"歇一会")
        item.button?.toolTip = active ? "Codex · " + panel.local.label + "  /  Antigravity · " + panel.antigravity.label + "  /  Claude Code · " + panel.claude.label : "歇一会 · 监听已暂停"
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        popover.behavior = .transient
        popover.contentViewController = NSHostingController(rootView: PanelView(
            state: panel, listen: switchMode, changeLogin: changeLogin,
            launch: openDouyin, quit: quit))
        item.button?.target = self
        item.button?.action = #selector(showPanel)
        switchMode()
    }

    @objc func showPanel() {
        guard let button = item.button else { return }
        if popover.isShown { popover.performClose(nil); return }
        panel.login = SMAppService.mainApp.status == .enabled
        NSApp.activate(ignoringOtherApps: true)
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    func changeLogin() {
        defer { panel.login = SMAppService.mainApp.status == .enabled }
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
            panel.record("未找到抖音桌面版", warning: true)
            return
        }
        popover.performClose(nil)
        NSWorkspace.shared.openApplication(at:url, configuration:.init()) { _, error in
            if error != nil { DispatchQueue.main.async { self.panel.record("抖音打开失败", warning: true) } }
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
        applyMode(panel.mode, at: end) { result in
            guard self.action == id else { return }
            let time = Date().formatted(date:.omitted, time:.shortened)
            self.panel.record("\(time) · \(source) · \(result.rawValue)", warning: result.warning)
            if self.active { self.refreshIcon() }
        }
    }

    func refreshIcon() {
        let states = [panel.local, panel.ssh, panel.antigravity, panel.antigravitySSH, panel.claude, panel.claudeSSH].compactMap { $0 }
        if !active { icon("pause.circle") }
        else if states.contains(where: { if case .issue = $0 { return true }; return false }) {
            icon("exclamationmark.triangle")
        } else { icon(states.contains(.online) ? "cup.and.saucer.fill" : "cup.and.saucer") }
    }

    func follow(_ name: String, token: Int, delay: Int, missing: Connection,
                key: ReferenceWritableKeyPath<PanelState,Connection>, poll: @escaping () throws -> [Int64]?) {
        let clock = DispatchSource.makeTimerSource(queue:DispatchQueue(label:"local.rest." + name,qos:.utility))
        clock.schedule(deadline:.now(), repeating:.milliseconds(delay), leeway:.milliseconds(30))
        var previous: Connection?
        clock.setEventHandler {
            let status: Connection
            var latest: Int64?
            do {
                let hits = try poll()
                status = hits == nil ? missing : .online
                latest = hits?.max()
            } catch {
                status = .issue("无法读取 " + name + " 会话，正在重试")
            }
            guard status != previous || latest != nil else { return }
            previous = status
            DispatchQueue.main.async { [latest] in
                guard self.generation == token else { return }
                self.panel[keyPath:key] = status
                self.refreshIcon()
                if let end = latest { self.completed(end, source: name + " 本机") }
            }
        }
        extraTimers.append(clock)
        clock.resume()
    }

    func switchMode() {
        active.toggle()
        generation += 1
        timer?.cancel()
        timer = nil
        extraTimers.forEach { $0.cancel() }
        extraTimers.removeAll()
        remote?.stop()
        remote = nil
        panel.active = active
        panel.local = active ? .waiting : .stopped
        panel.ssh = host.isEmpty ? nil : panel.local
        panel.antigravity = panel.local
        panel.antigravitySSH = panel.ssh
        panel.claude = panel.local
        panel.claudeSSH = panel.ssh
        refreshIcon()
        guard active else { return }
        let token = generation
        let home = FileManager.default.homeDirectoryForCurrentUser
        let ag = AntigravityHistory(directory:home.appendingPathComponent(".gemini/antigravity"))
        let cc = ClaudeHistory()
        follow("Antigravity",token:token,delay:350,missing:.missing,key:\.antigravity) { try ag.poll() }
        follow("Claude Code",token:token,delay:700,missing:.standby,key:\.claude) { try cc.poll() }
        if !host.isEmpty {
            remote = RemoteMonitor(host: host) { [weak self] update in
                guard let self, self.generation == token else { return }
                if self.panel.ssh != update.codex || self.panel.antigravitySSH != update.antigravity || self.panel.claudeSSH != update.claude {
                    self.panel.ssh = update.codex
                    self.panel.antigravitySSH = update.antigravity
                    self.panel.claudeSSH = update.claude
                    self.refreshIcon()
                }
                if let end = update.end { self.completed(end, source: update.source) }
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
                    self.panel.local = .online
                    self.refreshIcon()
                    if let end = events.max() { self.completed(end, source: "Codex 本机") }
                }
            } catch {
                guard wasOK != false else { return }
                wasOK = false
                let message = String(describing:error)
                DispatchQueue.main.async {
                    guard self.generation == token else { return }
                    self.panel.local = message.contains("找不到") ? .missing : .issue("\(message) · 正在重试")
                    self.refreshIcon()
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
