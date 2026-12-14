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
    var active = false
    var generation = 0
    var action = 0

    func icon(_ name: String) {
        item.button?.image = NSImage(systemSymbolName:name, accessibilityDescription:"歇一会")
        item.button?.toolTip = active ? "歇一会 · 本机" + panel.local.label : "歇一会 · 监听已暂停"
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
        if !active { icon("pause.circle") }
        else if case .issue = panel.local { icon("exclamationmark.triangle") }
        else if case .issue = panel.ssh { icon("exclamationmark.triangle") }
        else { icon(panel.local == .online ? "cup.and.saucer.fill" : "cup.and.saucer") }
    }

    func switchMode() {
        active.toggle()
        generation += 1
        timer?.cancel()
        timer = nil
        remote?.stop()
        remote = nil
        panel.active = active
        panel.local = active ? .waiting : .stopped
        panel.ssh = host.isEmpty ? nil : panel.local
        refreshIcon()
        guard active else { return }
        let token = generation
        if !host.isEmpty {
            remote = RemoteMonitor(host: host) { [weak self] status, end in
                guard let self, self.generation == token else { return }
                self.panel.ssh = status
                self.refreshIcon()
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
                    self.panel.local = .online
                    self.refreshIcon()
                    if let end = events.max() { self.completed(end, source: "本机") }
                }
            } catch {
                guard wasOK != false else { return }
                wasOK = false
                let message = String(describing:error)
                DispatchQueue.main.async {
                    guard self.generation == token else { return }
                    self.panel.local = .issue("\(message) · 正在重试")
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
