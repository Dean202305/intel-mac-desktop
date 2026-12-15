# 电脑控制 Intel 版 · v0.2.0

[下载 Intel Mac 安装包](https://github.com/Dean202305/intel-mac-desktop/releases/download/v0.2.0/intel-mac-desktop-v0.2.0-macos-intel.zip) · [SHA-256 校验文件](https://github.com/Dean202305/intel-mac-desktop/releases/download/v0.2.0/SHA256SUMS.txt) · [验证记录](https://github.com/Dean202305/intel-mac-desktop/blob/v0.2.0/VALIDATION.md)

**Intel Mac Desktop** — local desktop automation for Codex via MCP, built for Intel Macs running macOS 13+. Screenshots, accessibility trees, clicks, Unicode typing and shortcuts. No API key or third-party Python packages required.

独立本地桌面自动化 MCP 工具，原生辅助程序为 x86_64，最低 macOS 13.0。
不使用 OpenAI API，不需要 API Key，不占用网络端口；经标准输入/输出向本地 Codex 提供工具。

这不是官方 Computer Use 服务的替代二进制，不会修改或伪装官方插件。
它通过 Codex 支持的自定义 MCP 机制接入：https://learn.chatgpt.com/docs/extend/mcp?surface=cli

## 安装

### 环境要求

- Intel Mac（x86_64），macOS 13 或以上；已实测 macOS 13.7.8。
- 已安装 Codex CLI，或包含 CLI 的 ChatGPT/Codex 桌面客户端。
- `/usr/bin/python3`（Python 3.9+）。本机测试使用 Xcode Command Line Tools 提供的 Python。
- 从源码构建时需要 Xcode Command Line Tools：终端运行 `xcode-select --install`，完成系统安装后继续。

### 安装或从 v0.1.0 升级

在 [v0.2.0 发布页](https://github.com/Dean202305/intel-mac-desktop/releases/tag/v0.2.0) 下载发布附件中的 ZIP 和 `SHA256SUMS.txt`，将两者放在同一目录。选择保留原始 ZIP 文件。升级前请停止正在运行的桌面任务并退出旧版菜单栏程序。安装会覆盖同名工具目录，如有本地修改请先备份。

在下载目录打开终端，先校验文件。

```bash
shasum -a 256 -c SHA256SUMS.txt
```

确认输出为 `OK` 后解压并安装。

```bash
ditto -x -k intel-mac-desktop-v0.2.0-macos-intel.zip .
cd intel-mac-desktop-v0.2.0-macos-intel
bash install.sh
```

压缩包内含编译好的 x86_64 辅助程序、Python 服务、安装脚本、说明和许可证。辅助程序使用本地临时签名，未经 Apple 公证。如果 macOS 阻止启动，可按以下步骤从源码构建。

### 从源码安装

```bash
git clone --branch v0.2.0 --depth 1 https://github.com/Dean202305/intel-mac-desktop.git
cd intel-mac-desktop
bash build.sh
bash install.sh
```

安装脚本自动查找 CLI；路径特殊时使用：

```bash
CODEX_BIN=/absolute/path/to/codex bash install.sh
```

安装目录：`~/.codex/tools/intel-mac-desktop/`。
MCP 名称：`intel_mac_desktop`。安装脚本先备份 `~/.codex/config.toml`，再通过 `codex mcp add` 添加配置。
完成后重开 Codex 聊天或重新启动 ChatGPT，加载新工具。

### 验证安装

在新对话中发送以下指令。若工具列表仍显示旧版的 10 项，完全退出并重新打开 ChatGPT，再检查是否能看到新增的 `desktop_windows`、`desktop_move` 和 `desktop_drag`。

> 使用 intel_mac_desktop 检查权限，列出运行中的应用和显示器。只读检查，不点击或输入。

## 权限

调用 `desktop_permissions` 检查授权；设置 `request=true` 可发起辅助功能/屏幕录制申请。
权限可能归属于启动它的 ChatGPT，也可能归属于 `电脑控制Intel版.app`。
若返回 false，在系统设置 → 隐私与安全性中为实际显示的应用开启辅助功能和屏幕录制。
辅助应用位置：`~/.codex/tools/intel-mac-desktop/电脑控制Intel版.app`。
无需完全磁盘访问、自动化或监听全局键盘；输入监控状态仅作为诊断信息。

## v0.2.0 使用要点

每个活跃会话按需启动一个辅助进程，连续调用复用，空闲 60 秒退出。多个会话共用前台输入锁，冲突时拒绝操作。超时不会重放点击或按键。更新后请重开聊天以加载新工具。

- 调用 desktop_windows 获取有序窗口、windowId、displayId 和全局点坐标。窗口截图须同时传 bundleId 和 windowId，显示器截图只传 displayId。省略参数时截主屏。displayBounds 是本次图像的全局映射区域，允许负坐标。
- desktop_move 在目标上悬停。desktop_drag 从 x、y 拖至 toX、toY，durationMs 可选 80–3000。desktop_scroll 接受成对的 x、y。建议附带 windowId，遮挡、焦点改变或控件归属无法确认时请重新观察。拖拽仅用于同应用，指定窗口时起终点须在同一窗口。
- desktop_key 支持字母、数字、常用标点、美式键位、导航和 F1–F20。键盘布局和系统快捷键仍会影响实际结果。
- desktop_type 上限 10000 个 UTF-16 码元，按完整字符分批，每批至多 20 个码元。中断时如收到 nextOffset，核对实际内容后可用原文和 startAt 续传。偏移按已投递事件计算。中断、超时或响应丢失时禁止盲目重发。
- 操作返回 targetFrontmost、可用的焦点变化和文本长度核验 lengthVerified。长度一致仍需核对关键内容及目标应用的实际结果。
- 双击安装目录内的 app 或运行下述命令开启可选菜单栏。可查看该进程的权限、申请权限、立即暂停或恢复所有会话输入。菜单通过文件事件更新，无需定时轮询。MCP 同一连接串行执行，操作进行中应使用菜单或独立 STOP 文件紧急暂停。

```bash
open "$HOME/.codex/tools/intel-mac-desktop/电脑控制Intel版.app" --args --menu
```

## 工具与使用顺序

1. `desktop_permissions`：权限和锁屏状态。
2. `desktop_apps`：取得运行中的应用 bundleId。
3. `desktop_tree`：最多 300 个节点、深度 1–10，读取控件内容和全局坐标；密码字段隐藏内容。
4. `desktop_screenshot`：显示器或指定窗口 PNG，返回缩放映射。
5. `desktop_activate`、`desktop_click`、`desktop_type`、`desktop_key`、`desktop_scroll`：执行具体操作。
6. 再读取界面确认实际结果。

点击使用全局显示器**点坐标**，截图是像素；换算：
`x = displayBounds.x + imageX * pointsPerImagePixelX`，y 同理。
输入工具要求明确的目标 bundleId，并在发送输入前确认目标成为前台。
`desktop_type` 使用 Unicode 键盘事件，不修改剪贴板；输入中切换前台应用会停止。
`desktop_key` 支持 command/shift/option/control，以及常见编辑和导航按键。
省略滚动坐标时使用当前指针位置。

## 停止

调用 `desktop_stop(stopped=true)` 暂停输入；`stopped=false` 恢复。
也可以终端执行：

```bash
mkdir -p ~/.codex/intel-mac-desktop
touch ~/.codex/intel-mac-desktop/STOP
```

删除 STOP 文件恢复。暂停不会禁用只读工具。
系统锁屏会拒绝输入和截图；不支持 Locked Use、唤醒睡眠或绕过登录。

## 从源码运行测试

在已执行 `bash build.sh` 的源码目录内运行。测试会短暂使用前台窗口与鼠标，完成后可关闭 Intel Desktop Verification 窗口。

```bash
open -n '电脑控制Intel版.app' --args --fixture
/usr/bin/python3 test_desktop.py
```

测试使用专用窗口，验证 MCP 握手、工具发现、参数错误、PNG 图像与坐标映射、
按钮点击、快捷键、中文/emoji 输入以及 STOP 后拒绝输入。不会编辑用户文件或向第三方发送消息。
已在 Intel macOS 13.7.8、Swift 5.8.1 上实机验证。

## 使用限制

这是前台自动化，会使用实际桌面与鼠标；执行时避免同时操作。
支持按显示器截图和全局点坐标，实机仅验证单显示器；无后台独立鼠标。
不是所有应用都暴露完整辅助功能树，需结合截图判断。
本地临时签名适用于本机，不是 OpenAI 官方签名或面向其他用户的公证发行包。

## 卸载

```bash
codex mcp remove intel_mac_desktop
```

移除 `~/.codex/tools/intel-mac-desktop` 即可删除程序；保留配置备份直到确认不再需要。

若 `codex` 不在 PATH，使用安装时的 CLI 完整路径替换命令中的 `codex`。

## 许可

采用 [MIT License](LICENSE)。这是独立社区项目，与 OpenAI 没有关联。
