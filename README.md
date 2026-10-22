# 电脑控制Intel版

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

### 从源码安装

```bash
git clone https://github.com/Dean202305/intel-mac-desktop.git
cd intel-mac-desktop
bash build.sh
bash install.sh
```

### 使用编译包

从 [Releases](https://github.com/Dean202305/intel-mac-desktop/releases) 下载 `macos-intel.zip`，解压后在该目录运行 `bash install.sh`。
编译包已经包含 x86_64 辅助程序；仍然需要 Python 和 Codex。
程序采用本地临时签名，未做 Apple Developer ID 公证，系统可能要求确认来源。也可选择从源码编译。

安装脚本自动查找 CLI；路径特殊时使用：

```bash
CODEX_BIN=/absolute/path/to/codex bash install.sh
```

安装目录：`~/.codex/tools/intel-mac-desktop/`。
MCP 名称：`intel_mac_desktop`。安装脚本先备份 `~/.codex/config.toml`，再通过 `codex mcp add` 添加配置。
完成后重开 Codex 聊天或重新启动 ChatGPT，加载新工具。

向 Codex 发出：

> 使用 intel_mac_desktop：先检查权限和应用列表，再读取指定应用界面；操作后验证结果。

## 权限

调用 `desktop_permissions` 检查授权；设置 `request=true` 可发起辅助功能/屏幕录制申请。
权限可能归属于启动它的 ChatGPT，也可能归属于 `电脑控制Intel版.app`。
若返回 false，在系统设置 → 隐私与安全性中为实际显示的应用开启辅助功能和屏幕录制。
辅助应用位置：`~/.codex/tools/intel-mac-desktop/电脑控制Intel版.app`。
无需完全磁盘访问、自动化或监听全局键盘；输入监控状态仅作为诊断信息。

## 工具与使用顺序

1. `desktop_permissions`：权限和锁屏状态。
2. `desktop_apps`：取得运行中的应用 bundleId。
3. `desktop_tree`：最多 300 个节点、深度 1–10，读取控件内容和全局坐标；密码字段隐藏内容。
4. `desktop_screenshot`：主显示器 PNG，返回缩放映射。
5. `desktop_activate`、`desktop_click`、`desktop_type`、`desktop_key`、`desktop_scroll`：执行具体操作。
6. 再读取界面确认实际结果。

点击使用全局显示器**点坐标**，截图是像素；换算：
`x = displayBounds.x + imageX * pointsPerImagePixelX`，y 同理。
输入工具要求明确的目标 bundleId，并在发送输入前确认目标成为前台。
`desktop_type` 使用 Unicode 键盘事件，不修改剪贴板；输入中切换前台应用会停止。
`desktop_key` 支持 command/shift/option/control，以及常见编辑和导航按键。
滚动发送到当前鼠标位置，需先确认指针位于目标区域；不改变滚动焦点。

## 停止

调用 `desktop_stop(stopped=true)` 暂停输入；`stopped=false` 恢复。
也可以终端执行：

```bash
mkdir -p ~/.codex/intel-mac-desktop
touch ~/.codex/intel-mac-desktop/STOP
```

删除 STOP 文件恢复。暂停不会禁用只读工具。
系统锁屏会拒绝输入和截图；不支持 Locked Use、唤醒睡眠或绕过登录。

## 本机验证

```bash
open -n '电脑控制Intel版.app' --args --fixture
/usr/bin/python3 test_desktop.py
```

测试使用专用窗口，验证 MCP 握手、工具发现、参数错误、PNG 图像与坐标映射、
按钮点击、快捷键、中文/emoji 输入以及 STOP 后拒绝输入。不会编辑用户文件或向第三方发送消息。
已在 Intel macOS 13.7.8、Swift 5.8.1 上实机验证。

## 使用限制

这是前台自动化，会使用实际桌面与鼠标；执行时避免同时操作。
主显示器截图/点击已实现，多显示器跨屏输入、拖拽和后台独立鼠标尚未实现。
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
