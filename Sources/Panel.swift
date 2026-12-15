import SwiftUI

enum Connection: Equatable {
    case waiting, standby, online, stopped, missing, issue(String)
    var label: String {
        switch self {
        case .online: return "已连接"
        case .standby: return "待会话"
        case .waiting: return "连接中"
        case .stopped: return "已暂停"
        case .issue: return "重试中"
        case .missing: return "未检测到"
        }
    }
    var explanation: String {
        if case .issue(let message) = self { return message }
        if self == .standby { return "等待 Claude Code 创建本机或 SSH 会话目录" }
        return label
    }
    var color: Color {
        switch self {
        case .online: return Color(red: 0.06, green: 0.73, blue: 0.52)
        case .issue: return .orange
        default: return .secondary
        }
    }
}

final class PanelState: ObservableObject {
    @Published var mode = CompletionMode.load()
    @Published var active = false
    @Published var login = false
    @Published var local = Connection.waiting
    @Published var ssh: Connection?
    @Published var antigravity = Connection.waiting
    @Published var antigravitySSH: Connection?
    @Published var claude = Connection.waiting
    @Published var claudeSSH: Connection?
    @Published var last = "等待对话完成"
    @Published var warning = false
    func select(_ value: CompletionMode) {
        mode = value
        value.save()
    }
    func record(_ text: String, warning: Bool = false) {
        self.warning = warning
        last = text
    }
}

private struct ListeningSwitch: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button {
            withAnimation(.easeInOut(duration: 0.15)) { configuration.isOn.toggle() }
        } label: {
            Capsule()
                .fill(configuration.isOn ? Color(red:0.06,green:0.74,blue:0.54) : .white.opacity(0.25))
                .frame(width:38,height:22)
                .overlay(alignment: configuration.isOn ? .trailing : .leading) {
                    Circle().fill(.white).padding(2).shadow(color:.black.opacity(0.18),radius:1,y:1)
                }
        }.buttonStyle(.plain)
        .accessibilityLabel("监听对话")
        .accessibilityValue(configuration.isOn ? "开启" : "关闭")
    }
}

struct PanelView: View {
    @ObservedObject var state: PanelState
    let listen: () -> Void
    let changeLogin: () -> Void
    let launch: () -> Void
    let quit: () -> Void
    @Environment(\.colorScheme) var scheme
    private var dark: Bool { scheme == .dark }
    private var accent: Color { dark ? Color(red:0.39,green:0.94,blue:0.78) : Color(red:0.01,green:0.41,blue:0.36) }
    private var surface: Color { dark ? .white.opacity(0.055) : .white }
    private var muted: Color { dark ? .white.opacity(0.7) : .black.opacity(0.60) }
    private var header: some View {
        HStack(spacing: 10) {
            Image(nsImage: NSApp.applicationIconImage).resizable()
                .frame(width: 50, height: 50).padding(-5)
            VStack(alignment: .leading, spacing: 2) {
                Text("歇一会").font(.system(size: 18, weight: .bold))
                Text("TAKE A BREAK").font(.system(size: 9, weight: .semibold)).tracking(1.05)
                    .foregroundStyle(Color(red:0.57,green:0.87,blue:0.81))
            }
            Spacer()
            Text(state.active ? "监听中" : "已暂停").font(.system(size: 12, weight: .medium))
            Toggle("监听对话", isOn: Binding(get: { state.active }, set: { _ in listen() }))
                .labelsHidden().toggleStyle(ListeningSwitch())
                .help(state.active ? "暂停本机和 SSH 监听" : "恢复监听")
        }
        .padding(.horizontal, 19).padding(.vertical, 16).foregroundStyle(.white)
        .background(LinearGradient(colors: [Color(red:0.035,green:0.17,blue:0.2),
                                           Color(red:0.045,green:0.31,blue:0.30)], startPoint:.leading,endPoint:.trailing))
    }

    private func option(_ value: CompletionMode) -> some View {
        let on = value == state.mode
        return Button {
            withAnimation(.easeOut(duration: 0.14)) { state.select(value) }
        } label: {
            VStack(alignment: .leading, spacing: 7) {
                HStack {
                    Image(systemName: value.symbol).font(.system(size: 16, weight: .semibold))
                        .frame(width:20,height:20)
                    Spacer()
                    Image(systemName: on ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(on ? accent : muted.opacity(0.45)).font(.system(size: 15))
                }
                Text(value.title).font(.system(size:14,weight:.semibold))
                Text(value == .quit ? "关闭整个应用" : "保留当前视频").font(.system(size:11.5))
                    .foregroundStyle(muted).padding(.top,-4)
            }
            .foregroundStyle(on ? accent : Color.primary)
            .padding(12).frame(maxWidth:.infinity,alignment:.leading)
            .background(on ? accent.opacity(dark ? 0.12 : 0.08) : surface, in: RoundedRectangle(cornerRadius:12))
            .overlay(RoundedRectangle(cornerRadius:12).strokeBorder(on ? accent : Color.primary.opacity(0.09),lineWidth:on ? 1.5 : 1))
            .contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : [])
    }

    private func status(_ connection: Connection) -> some View {
        HStack(spacing:5) {
            Circle().fill(connection.color).frame(width:7,height:7)
            Text(connection.label).foregroundStyle(muted)
        }.help(connection.explanation)
    }

    private var connections: some View {
        Grid(alignment:.leading, horizontalSpacing:12, verticalSpacing:9) {
            GridRow {
                Text("对话来源").frame(maxWidth:.infinity,alignment:.leading)
                Label("本机",systemImage:"laptopcomputer")
                if state.ssh != nil { Label("SSH",systemImage:"server.rack") }
            }.foregroundStyle(muted).font(.system(size:11,weight:.medium))
            GridRow {
                Text("Codex").fontWeight(.medium)
                status(state.local)
                if let ssh = state.ssh { status(ssh) }
            }
            GridRow {
                Text("Antigravity").fontWeight(.medium)
                status(state.antigravity)
                if let ssh = state.antigravitySSH { status(ssh) }
            }
            GridRow {
                Text("Claude Code").fontWeight(.medium)
                status(state.claude)
                if let ssh = state.claudeSSH { status(ssh) }
            }
        }.font(.system(size:12))
    }

    var body: some View {
        VStack(spacing:0) {
            header
            VStack(alignment:.leading,spacing:14) {
                VStack(alignment:.leading, spacing:9) {
                    Text("任一对话完成后").font(.system(size:12, weight:.medium)).foregroundStyle(muted)
                    HStack(spacing: 10) {
                        ForEach(CompletionMode.allCases, id: \.self) { option($0) }
                    }
                }
                VStack(alignment:.leading,spacing:11) {
                    connections
                    Divider()
                    HStack(spacing:7) {
                        Image(systemName: !state.active ? "pause.circle" : state.warning ? "exclamationmark.triangle" : "clock")
                            .foregroundStyle(state.warning && state.active ? Color.orange : muted).frame(width:16)
                        Text(state.active ? state.last : "监听已暂停，不会操作抖音").font(.system(size:12)).lineLimit(2).fixedSize(horizontal:false, vertical:true)
                            .foregroundStyle(muted)
                    }
                }.padding(.horizontal,12).padding(.vertical,12)
                    .background(surface, in:RoundedRectangle(cornerRadius:12))
                    .overlay(RoundedRectangle(cornerRadius:12).strokeBorder(Color.primary.opacity(0.07)))
                Button(action:launch) {
                    HStack(spacing:7) {
                        Image(systemName:"play.fill").font(.system(size:11))
                        Text("打开抖音").font(.system(size:14,weight:.semibold))
                    }.frame(maxWidth:.infinity).frame(height:39)
                        .foregroundStyle(.white)
                        .background(Color(red:0.025,green:0.39,blue:0.35),in:RoundedRectangle(cornerRadius:10))
                        .contentShape(Rectangle())
                }.buttonStyle(.plain)
                HStack {
                    Toggle("登录时启动", isOn:Binding(get:{ state.login },set:{ _ in changeLogin() }))
                        .toggleStyle(.switch).controlSize(.small).tint(accent)
                    Spacer()
                    Button(action:quit) {
                        HStack(spacing:4) { Image(systemName:"power"); Text("退出歇一会") }
                    }.buttonStyle(.plain).help("关闭歇一会并停止监听")
                }.font(.system(size:12)).foregroundStyle(muted)
            }.padding(17)
        }.frame(width:336).background(dark ? Color(red:0.10,green:0.125,blue:0.13) : Color(red:0.955,green:0.97,blue:0.968))
    }
}
