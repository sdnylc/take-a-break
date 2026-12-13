# 歇一会 · Take a Break

等 Codex 写代码时，想刷会儿抖音？从 Mac 菜单栏点开咖啡杯，就能打开抖音桌面版。任意一个对话完成回复，「歇一会」就会自动请求退出抖音。

<p align="center">
  <a href="https://github.com/sdnylc/take-a-break/raw/refs/heads/main/docs/media/take-a-break.mp4">
    <img src="docs/media/take-a-break.webp" width="315" height="560" alt="歇一会竖屏演示：发送 Codex 任务，从菜单栏打开抖音，回复完成后抖音自动退出">
  </a>
</p>

<p align="center">
  25 秒模拟录屏 · 静音循环预览<br>
  <a href="https://github.com/sdnylc/take-a-break/raw/refs/heads/main/docs/media/take-a-break.mp4">下载有声宣传片（MP4，1080 × 1920，约 8 MB）</a>
</p>

> **退出范围是整个抖音桌面应用。** 如果你正在直播、编辑内容或有未保存的操作，请先在咖啡杯菜单里选择「暂停监听」。浏览器里的抖音网页不受影响。

## 使用方法

1. 打开「歇一会」，点击菜单栏的咖啡杯，确认显示「正在监听 Codex」。
2. 给 Codex 发送任务。等待时照常打开抖音，也可以从咖啡杯菜单点「打开抖音」。
3. 任意一个本机用户对话完成一轮回复，工具就会请求退出抖音。其他对话继续运行。
4. 想在下次登录 Mac 时自动启动，勾选「登录时启动」。首次安装默认关闭。

举个例子，两个对话分别在跑测试和写文档。文档先写完，抖音就会退出，无需等测试结束。此时如果重新打开抖音，等测试那轮对话也完成后，还会再触发一次。

| 发生的情况 | 工具的行为 |
| --- | --- |
| Codex 输出进度、调用工具或等待输入 | 继续监听 |
| 用户对话状态变成 `completed` | 请求正常退出抖音 |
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

## 工作原理与隐私

应用每 200 毫秒检查一次本机 SQLite 数据库的变更版本。首次连接时建立基线，之后比较会话和轮次标识，避免把历史记录当成新回复，也能识别同一秒完成的多轮对话。

| 文件 | 用途 |
| --- | --- |
| `~/.codex/thread_history_1.sqlite` | 查询轮次标识、完成状态和完成时间 |
| `~/.codex/state_5.sqlite` | 识别用户对话，过滤子代理等来源 |

两个数据库均以只读模式打开。工具不查询聊天正文，不上传数据，也不修改 Codex 配置。收到符合条件的事件后，它通过 `NSRunningApplication.terminate()` 向标识为 `com.bytedance.douyin.desktop` 的应用发送正常退出请求。

**兼容性限制** · 这些数据库属于 Codex 的内部实现。若文件名、表结构、时间单位或状态值发生变化，监听可能失效。只有写入本机数据库的完成事件才能触发退出。为降低休眠和断线后误触发的概率，工具忽略完成时间与当前时间相差 6 秒及以上的事件。200 毫秒是检查间隔，实际退出时间还取决于 Codex 写入状态和抖音响应的速度。

## 测试与排查

在仓库根目录运行以下命令。

```bash
./test.sh                 # 只使用临时数据库，不打开抖音
./test.sh --live          # 额外检查真实 Codex 数据库的只读连接
./test.sh --douyin-test   # 用模拟完成事件测试真实抖音的启动与退出
```

最后一项测试会短暂启动抖音，可能播放声音。若抖音已在运行或未安装，测试会跳过这一步。日常测试覆盖历史记录、重复检测、并发完成、失败、中断、子代理及自动任务。

- **找不到咖啡杯**　从「应用程序」重新打开「歇一会」，确认菜单栏有足够的显示空间。
- **菜单栏出现三角形**　点开菜单查看原因。数据库不可用时工具会自动重试。可用 `./test.sh --live` 检查本机数据结构是否兼容。
- **回复完成后抖音还在**　确认监听没有暂停，使用的是桌面版抖音，且已结束整轮回复。如果菜单显示「抖音未退出」，请检查抖音是否正在等待确认。
- **登录后没有启动**　检查咖啡杯菜单的「登录时启动」以及「系统设置 → 通用 → 登录项与扩展」。也可以运行 `/Applications/歇一会.app/Contents/MacOS/RestBreak --login-status` 查看状态。

## 更新与卸载

更新前先取消勾选「登录时启动」，然后选择「退出歇一会」。在仓库目录执行 `git pull --ff-only` 和 `./build.sh`，用新应用替换「应用程序」中的旧版本，重新打开并按需恢复登录项。

卸载时关闭登录项，退出工具，再将「歇一会.app」移到废纸篓。请保留 Codex 自己的数据库。

## 代码导航

- [Sources/main.swift](Sources/main.swift) 管理菜单栏、登录项和监听定时器。
- [Sources/Monitor.swift](Sources/Monitor.swift) 负责只读查询与完成事件判断。
- [Sources/Closer.swift](Sources/Closer.swift) 负责识别抖音进程、请求退出和检查结果。
- [Tests/Tests.swift](Tests/Tests.swift) 包含临时数据库测试和可选的本机集成测试。
- [Tools/Icon.swift](Tools/Icon.swift) 在构建时生成应用图标。
