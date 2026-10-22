# 本机验证记录

验证日期：2026-10-13（Asia/Shanghai）

- 主机：Intel x86_64，macOS 13.7.8（22H730）。
- 编译器：Apple Swift 5.8.1，SDK 13.3。
- 生成文件：Mach-O x86_64；LC_BUILD_VERSION minos 13.0。
- 本地应用签名：ad-hoc，`codesign --verify --strict` 通过。
- MCP 配置：`intel_mac_desktop`，stdio，已启用。
- 安装路径：`~/.codex/tools/intel-mac-desktop/`。
- Codex app-server 实际初始化成功；`mcpServerStatus/list` 返回该服务器信息与全部 10 个工具，`toolsError=null`。

安装目录端到端测试通过 3/3：

1. MCP 初始化、工具发现、ping、错误参数拒绝。
2. 屏幕录制/辅助功能授权检查、PNG 截图、图像缩放与点坐标映射。
3. 测试窗口按钮计数增加、文本框聚焦、Command+A 替换既有内容、Unicode 中文/符号/emoji 输入、STOP 文件拒绝输入且文本不变。

所有输入验证仅操作自建 `Intel Desktop Verification` 窗口。
测试完成后关闭测试程序，切回 ChatGPT；截图验证数据未作为用户文件保留。

限制：仅验证本机前台主显示器路径。没有验证所有第三方应用、跨屏拖拽或后台桌面操作；不支持锁屏后操作。
官方 Computer Use 内部服务未接入；本工具通过自定义 MCP 接入 Codex。

公开发行副本于 2026-10-22 重新构建：x86_64、最低 macOS 13.0；本地签名检查和 MCP 协议测试通过。发行副本使用项目专属 bundle ID，桌面端到端验证记录来自上述原始本机测试。
