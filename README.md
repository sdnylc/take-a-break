# 歇一会 · Take a Break

等 Codex、Google Antigravity 或 Claude Code 写代码时，想刷会儿抖音？从 Mac 菜单栏点开咖啡杯，就能打开抖音桌面版。任一用户对话完成回复，「歇一会」就会按你的选择退出抖音或暂停当前视频。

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
3. 给 Codex、Antigravity 或 Claude Code 发送任务，等待时用面板上的「打开抖音」或照常打开桌面版。只要一个用户对话完成一轮回复，就会执行所选动作，其他对话继续运行。面板会显示最近一次执行的时间、来源和结果。
4. 右上角的开关能同时暂停本机和 SSH 监听。底部的「登录时启动」默认关闭。

| 模式 | 对话完成时的动作 |
| --- | --- |
| 退出抖音（默认） | 请求正常退出整个抖音桌面应用，不强制结束进程。 |
| 暂停播放 | 对正在播放的抖音发送暂停指令，保留应用窗口。已暂停的视频不会恢复播放。 |

直播、编辑内容或有未保存的操作时，请先关闭右上角的监听开关。两种模式都不会操作网页版抖音。上方视频展示退出模式的早期界面。

### Claude Code（1.4 起支持）

本机和已配置的 SSH 主机都支持 Claude Code。面板中的「待会话」表示还没有找到 `projects` 目录，首次创建会话后会自动检测，无需重启。「已连接」表示目录可访问，不代表当前有任务在运行。

应用每约 700 毫秒检查 [Claude Code 本地会话文件](https://code.claude.com/docs/en/how-claude-code-works)，默认路径为 `~/.claude/projects/<项目>/<会话 UUID>.jsonl`。如果「歇一会」或 SSH 登录环境中设置了 `CLAUDE_CONFIG_DIR`，则使用该目录下的 `projects`。只有主会话新增的助手记录标记为 `end_turn` 时才会触发。工具调用、报错、子代理、重复消息和启动前的历史记录不会触发。无需配置钩子。

已用 Claude Code 2.1.308 内置客户端和本地模拟接口验证。普通 Claude 聊天、云端独有会话、关闭会话保存或没有写入上述文件的会话不在监听范围内。客户端更新可能改变记录格式。一次最多检查新增记录末尾的 4 MiB，单条记录过长或瞬间大量写入可能导致漏报。

### Antigravity（1.3 起支持）

使用 Antigravity 桌面版创建对话后，应用会自动检测会话数据库。面板按 Codex、Antigravity 和 Claude Code 分行，分别显示本机和已配置的 SSH 主机。每个来源独立连接。「未检测到」表示对应的会话数据库尚不存在，「重试中」表示暂时无法访问。右上角开关控制全部来源。

本机和远端使用同一套判断条件。主对话进入完全空闲状态，且最后一步为成功结束的助手回复，才会触发动作。应用以会话 ID 和最后一次用户输入时间去重，过滤已终止、子代理、尚有后台任务和仅更新元数据的旧对话。不会在启动、恢复监听或重连时补触发旧记录。

已按 Antigravity 桌面版 2.40.1 的数据库结构验证。只检测默认目录，独立 CLI 目录、其他 SSH 主机和只在云端保存的会话不在范围内。若最后一步是工具调用、特殊结束步骤，或新版更改了步骤编码，可能无法识别此次完成。

### 暂停播放的适用范围

暂停模式通过系统自带的 `osascript` 执行 [Pause.js](Resources/Pause.js)，使用 macOS 的非公开 MediaRemote 接口。只有系统当前播放器的应用标识和进程 ID 都与抖音桌面版匹配，且状态为正在播放时，才向这个播放器发送暂停命令。不会模拟空格键、发送全局播放切换键或在失败时改为退出应用。

如果其他软件占用了系统播放会话，或者抖音没有注册当前视频，面板会提示「未检测到抖音播放会话」。系统或抖音升级也可能导致此功能不可用。已在 macOS 15.7.4 和抖音 8.8.1 上验证普通视频。

| 发生的情况 | 工具的行为 |
| --- | --- |
| Codex 输出进度、调用工具或等待输入 | 继续监听 |
| Codex 用户对话状态变成 `completed` | 按所选模式退出抖音或暂停播放 |
| Antigravity 主对话完全空闲且末步确认为成功回复 | 按所选模式退出抖音或暂停播放 |
| Claude Code 主会话新增正常结束的助手回复 | 按所选模式退出抖音或暂停播放 |
| 对话失败、中断，或标记为自动任务、子代理的对话结束 | 忽略 |
| 启动或恢复监听时发现已有的完成记录 | 仅记录当前状态 |
| 抖音没有运行 | 不启动抖音 |
| 抖音拒绝退出或要求确认 | 保留应用，菜单中显示提示，不强制结束进程 |

## 从源码安装

需要 Apple 芯片 Mac、macOS 14 或更高版本、Xcode Command Line Tools，以及抖音桌面版。请先在本机或已配置的 SSH 主机上使用 Codex、Antigravity 或 Claude Code 创建会话。应用使用系统提供的 AppKit、SQLite 和 ServiceManagement，无需第三方包。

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

面板中的 SSH 显示「已连接」时，远端已连接。监听范围包括该 SSH 账户的 Codex、Antigravity 和 Claude Code 目录内所有符合条件的用户对话，即使没有在 Mac 上打开相应窗口。最近一次事件会标明「本机」或「SSH」。暂停监听会同时停掉两边。要恢复为仅本机模式，退出应用，执行 `defaults delete io.github.sdnylc.take-a-break SSHHost` 后重新打开。

远端需要支持非交互式登录、已验证的主机密钥、Python 3 和 SQLite。应用建立独立 SSH 连接，禁用端口转发和代理转发，在内存中运行随连接退出的脚本。脚本以只读方式每 350 毫秒检查远端的 Codex 和 Antigravity 数据库。Codex 优先使用远端环境变量 CODEX_HOME，否则使用 ~/.codex。Antigravity 使用 ~/.gemini/antigravity。Claude Code 的会话目录和过滤规则见上文。仅回传各来源的可用状态、时钟和完成时间。SSH 中断不会影响本机监听，重试间隔从 5 秒递增至最多 60 秒。新连接只记录当前状态，离线期间的完成事件不补触发。

## 工作原理与隐私

应用每 200 毫秒检查一次本机 Codex 数据库的变更版本，每 350 毫秒检查本机 Antigravity 索引和写入日志的修改时间。首次连接时建立基线，之后比较会话和轮次标识，避免把历史记录当成新回复，也能识别同一秒完成的多轮对话。

| 文件 | 用途 |
| --- | --- |
| `~/.codex/thread_history_1.sqlite` | 查询轮次标识、完成状态和完成时间 |
| `~/.codex/state_5.sqlite` | 识别用户对话，过滤子代理等来源 |
| `~/.gemini/antigravity/conversation_summaries.db` | 查询主对话标识、空闲状态、输入和更新时间、步骤数 |
| `~/.gemini/antigravity/conversations/<UUID>.db` | 检查最后一步的序号、类型、状态和是否有错误 |

Codex 和 Antigravity 的数据库均以只读模式打开，不查询聊天正文。Claude Code 的 JSONL 记录包含聊天内容，监听器只读处理追加的数据，使用事件类型、结束原因、标识和时间等元数据做判断，不保存或传输消息内容。三个来源都不需要修改其客户端配置。

若 Codex 轮次记录找不到对应的对话 ID，查询还会比对 rollout_path 文件名末尾的 UUID，并继续过滤自动任务和子代理。退出模式收到符合条件的事件后，通过 `NSRunningApplication.terminate()` 向标识为 `com.bytedance.douyin.desktop` 的应用发送正常退出请求。

**兼容性限制** · 这些数据库和会话文件属于对应应用的内部实现。若文件名、表结构、时间单位或状态值发生变化，监听可能失效。只有写入本机或已连接的 SSH 主机会话记录的完成事件才能触发所选动作。为降低休眠和断线后误触发的概率，工具忽略完成时间与当前时间相差 6 秒及以上的事件。实际响应时间还取决于对话应用写入状态的速度、SSH 网络延迟和抖音响应时间。

## 测试与排查

在仓库根目录运行以下命令。

```bash
./test.sh                 # 只使用临时数据，不打开抖音
./test.sh --live          # 额外检查真实 Codex 数据库的只读连接
./test.sh --antigravity-live  # 检查本机 Antigravity 的只读连接
python3 Tests/remote.py   # 用临时数据库和 Claude Code 会话文件测试远端脚本，不连接网络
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

- [Sources/Claude.swift](Sources/Claude.swift) 增量读取 Claude Code 主会话，过滤非结束事件并去重。
- [Sources/Antigravity.swift](Sources/Antigravity.swift) 只读检查本机 Antigravity 的对话和最终步骤，判定条件见 [会话查询](Resources/antigravity.sql) 和 [步骤查询](Resources/final-step.sql)。
- [Sources/Remote.swift](Sources/Remote.swift) 管理 SSH 连接、时钟偏差和自动重试。
- [Resources/watch.py](Resources/watch.py) 在远端只读查询完成事件。
- [Resources/completed.sql](Resources/completed.sql) 是本机和远端共用的事件查询。
- [Sources/Panel.swift](Sources/Panel.swift) 提供浅色和深色菜单栏面板。
- [Sources/main.swift](Sources/main.swift) 管理菜单栏、登录项和监听定时器。
- [Sources/Monitor.swift](Sources/Monitor.swift) 负责只读查询与完成事件判断。
- [Sources/Closer.swift](Sources/Closer.swift) 负责模式存储、识别抖音进程、发送退出或暂停请求并检查结果。
- [Tests/Tests.swift](Tests/Tests.swift) 包含临时数据库测试和可选的本机集成测试。
- [Tools/Icon.swift](Tools/Icon.swift) 在构建时生成应用图标。
