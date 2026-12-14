# 歇一会 · Take a Break

等 Codex 写代码时，想刷会儿抖音？从 Mac 菜单栏点开咖啡杯，就能打开抖音桌面版。任一用户对话完成回复，「歇一会」就会按你的选择退出抖音或暂停当前视频。

<p align="center">
  <a href="https://github.com/sdnylc/take-a-break/raw/refs/heads/main/docs/media/take-a-break.mp4">
    <img src="docs/media/take-a-break.webp" width="315" height="560" alt="歇一会竖屏演示：发送 Codex 任务，从菜单栏打开抖音，回复完成后抖音自动退出">
  </a>
</p>

<p align="center">
  25 秒模拟录屏 · 静音循环预览<br>
  <a href="https://github.com/sdnylc/take-a-break/raw/refs/heads/main/docs/media/take-a-break.mp4">下载有声宣传片（MP4，1080 × 1920，约 8 MB）</a>
</p>

## 使用方法

1. 打开「歇一会」，点击菜单栏的咖啡杯。确认右上角开关显示「监听中」，本机或需要监听的 SSH 主机显示「已连接」。
2. 在「任一对话完成后」选择一种模式。选择立即保存，重启应用后仍然有效。本机和 SSH 共用此设置。
3. 给 Codex 发送任务，等待时用面板上的「打开抖音」或照常打开桌面版。只要一个用户对话完成一轮回复，就会执行所选动作，其他对话继续运行。面板会显示最近一次执行的时间、来源和结果。
4. 右上角的开关能同时暂停本机和 SSH 监听。底部的「登录时启动」默认关闭。

| 模式 | 对话完成时的动作 |
| --- | --- |
| 退出抖音（默认） | 请求正常退出整个抖音桌面应用，不强制结束进程。 |
| 暂停播放 | 对正在播放的抖音发送暂停指令，保留应用窗口。已暂停的视频不会恢复播放。 |

直播、编辑内容或有未保存的操作时，请先关闭右上角的监听开关。两种模式都不会操作网页版抖音。上方视频展示退出模式的早期界面。

### 暂停播放的适用范围

暂停模式通过系统自带的 `osascript` 执行 [Pause.js](Resources/Pause.js)，使用 macOS 的非公开 MediaRemote 接口。只有系统当前播放器的应用标识和进程 ID 都与抖音桌面版匹配，且状态为正在播放时，才向这个播放器发送暂停命令。不会模拟空格键、发送全局播放切换键或在失败时改为退出应用。

如果其他软件占用了系统播放会话，或者抖音没有注册当前视频，面板会提示「未检测到抖音播放会话」。系统或抖音升级也可能导致此功能不可用。已在 macOS 15.7.4 和抖音 8.8.1 上验证普通视频。

| 发生的情况 | 工具的行为 |
| --- | --- |
| Codex 输出进度、调用工具或等待输入 | 继续监听 |
| 用户对话状态变成 `completed` | 按所选模式退出抖音或暂停播放 |
| 对话失败、中断，或标记为自动任务、子代理的对话结束 | 忽略 |
| 启动或恢复监听时发现已有的完成记录 | 仅记录当前状态 |
| 抖音没有运行 | 不启动抖音 |
| 抖音拒绝退出或要求确认 | 保留应用，菜单中显示提示，不强制结束进程 |

## 从源码安装

需要 Apple 芯片 Mac、macOS 14 或更高版本、Xcode Command Line Tools，以及已在本机创建会话记录的 Codex 和抖音桌面版。应用使用系统提供的 AppKit、SQLite 和 ServiceManagement，无需第三方包。

如果没有 Swift 编译器，先执行 `xcode-select --install`，完成安装后运行以下命令。

```bash
git clone https://github.com/sdnylc/take-a-break.git
cd take-a-break
./test.sh
./build.sh
open build
```

在 Finder 中把生成的 **歇一会.app** 拖到「应用程序」，然后从「应用程序」启动。应用只在菜单栏显示，没有常驻 Dock 图标。请在移动到最终安装位置后再启用登录项。

构建脚本会生成图标、编译 arm64 可执行文件、执行本地临时签名并验证应用包。此版本没有 Developer ID 签名或 Apple 公证，建议直接在目标 Mac 上从源码构建。

## SSH 远程监听（1.1 起支持）

默认只监听本机。可再指定一台已有的 SSH 主机，使用当前 macOS 账户的 OpenSSH 配置。要启用或更换主机，先退出「歇一会」，将下方的 my-server 换成实际的 SSH 主机别名，然后执行命令。

```bash
defaults write io.github.sdnylc.take-a-break SSHHost -string my-server
open /Applications/歇一会.app
```

面板中的 SSH 显示「已连接」时，远端已连接。监听范围包括该 SSH 账户的 Codex 目录内所有符合条件的用户对话，即使没有在 Mac 上打开相应窗口。最近一次事件会标明「本机」或「SSH」。暂停监听会同时停掉两边。要恢复为仅本机模式，退出应用，执行 `defaults delete io.github.sdnylc.take-a-break SSHHost` 后重新打开。

远端需要支持非交互式登录、已验证的主机密钥、Python 3 和 SQLite。应用建立独立 SSH 连接，禁用端口转发和代理转发，在内存中运行随连接退出的脚本。脚本以只读方式每 350 毫秒检查一次远端的 Codex 数据库，优先使用远端环境变量 CODEX_HOME，否则使用 ~/.codex。只回传时钟和完成时间。SSH 中断不会影响本机监听，重试间隔从 5 秒递增至最多 60 秒。新连接只记录当前状态，离线期间的完成事件不补触发。

## 工作原理与隐私

应用每 200 毫秒检查一次本机 SQLite 数据库的变更版本。首次连接时建立基线，之后比较会话和轮次标识，避免把历史记录当成新回复，也能识别同一秒完成的多轮对话。

| 文件 | 用途 |
| --- | --- |
| `~/.codex/thread_history_1.sqlite` | 查询轮次标识、完成状态和完成时间 |
| `~/.codex/state_5.sqlite` | 识别用户对话，过滤子代理等来源 |

两个数据库均以只读模式打开。工具不查询聊天正文，也不修改 Codex 配置。若轮次记录找不到对应的对话 ID，查询还会比对 rollout_path 文件名末尾的 UUID，并继续过滤自动任务和子代理。退出模式收到符合条件的事件后，通过 `NSRunningApplication.terminate()` 向标识为 `com.bytedance.douyin.desktop` 的应用发送正常退出请求。

**兼容性限制** · 这些数据库属于 Codex 的内部实现。若文件名、表结构、时间单位或状态值发生变化，监听可能失效。只有写入本机或已连接的 SSH 主机数据库的完成事件才能触发所选动作。为降低休眠和断线后误触发的概率，工具忽略完成时间与当前时间相差 6 秒及以上的事件。本机检查间隔为 200 毫秒，远端为 350 毫秒。实际退出时间还取决于 Codex 写入状态的速度、SSH 网络延迟和抖音响应时间。

## 测试与排查

在仓库根目录运行以下命令。

```bash
./test.sh                 # 只使用临时数据库，不打开抖音
./test.sh --live          # 额外检查真实 Codex 数据库的只读连接
python3 Tests/remote.py   # 临时数据库模拟远端脚本，不连接网络
./test.sh --ssh-test my-server  # 验证 SSH 首次连接和基线，不操作抖音
./test.sh --pause-test    # 对正在播放的真实抖音连续触发两次暂停，保留窗口
./test.sh --douyin-test   # 用模拟完成事件测试真实抖音的启动与退出
```

倒数第二项需要先在抖音桌面版播放视频。最后一项测试会短暂启动抖音，可能播放声音。若抖音已在运行或未安装，测试会跳过这一步。日常测试覆盖历史记录、重复检测、并发完成、失败、中断、子代理及自动任务。

- **找不到咖啡杯**　从「应用程序」重新打开「歇一会」，确认菜单栏有足够的显示空间。
- **菜单栏出现三角形**　点开菜单查看原因。数据库不可用时工具会自动重试。可用 `./test.sh --live` 检查本机数据结构是否兼容。
- **回复完成后抖音还在**　如果希望关闭窗口，请先确认已选择「退出抖音」、监听已开启，使用的是桌面版抖音，且已结束整轮回复。如果菜单显示「抖音未退出」，请检查抖音是否正在等待确认。
- **登录后没有启动**　检查咖啡杯菜单的「登录时启动」以及「系统设置 → 通用 → 登录项与扩展」。也可以运行 `/Applications/歇一会.app/Contents/MacOS/RestBreak --login-status` 查看状态。

## 更新与卸载

更新前先取消勾选「登录时启动」，然后选择「退出歇一会」。在仓库目录执行 `git pull --ff-only` 和 `./build.sh`，用新应用替换「应用程序」中的旧版本，重新打开并按需恢复登录项。

卸载时关闭登录项，退出工具，再将「歇一会.app」移到废纸篓。请保留 Codex 自己的数据库。

## 代码导航

- [Sources/Remote.swift](Sources/Remote.swift) 管理 SSH 连接、时钟偏差和自动重试。
- [Resources/watch.py](Resources/watch.py) 在远端只读查询完成事件。
- [Resources/completed.sql](Resources/completed.sql) 是本机和远端共用的事件查询。
- [Sources/Panel.swift](Sources/Panel.swift) 提供浅色和深色菜单栏面板。
- [Sources/main.swift](Sources/main.swift) 管理菜单栏、登录项和监听定时器。
- [Sources/Monitor.swift](Sources/Monitor.swift) 负责只读查询与完成事件判断。
- [Sources/Closer.swift](Sources/Closer.swift) 负责模式存储、识别抖音进程、发送退出或暂停请求并检查结果。
- [Tests/Tests.swift](Tests/Tests.swift) 包含临时数据库测试和可选的本机集成测试。
- [Tools/Icon.swift](Tools/Icon.swift) 在构建时生成应用图标。
