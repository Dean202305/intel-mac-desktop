import AppKit

let stopURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".codex/intel-mac-desktop/STOP")

final class DesktopMenu: NSObject, NSMenuDelegate {
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let toggle = NSMenuItem(title: "", action: #selector(toggleStop), keyEquivalent: "")
    private let permissions = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private var source: DispatchSourceFileSystemObject?

    func run() throws {
        NSApplication.shared.setActivationPolicy(.accessory)
        let directory = stopURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let menu = NSMenu()
        menu.delegate = self
        toggle.target = self
        menu.addItem(toggle)
        menu.addItem(permissions)
        let request = NSMenuItem(title: "检查并申请权限…", action: #selector(ask), keyEquivalent: "")
        request.target = self
        menu.addItem(request)
        menu.addItem(.separator())
        menu.addItem(withTitle: "退出菜单栏（保留暂停状态）", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "")
        item.menu = menu
        let fd = open(directory.path, O_EVTONLY)
        if fd >= 0 {
            let watcher = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: .write, queue: .main)
            watcher.setEventHandler { [weak self] in self?.refresh() }
            watcher.setCancelHandler { close(fd) }
            watcher.resume()
            source = watcher
        }
        refresh()
        NSApplication.shared.run()
    }

    func menuWillOpen(_ menu: NSMenu) { refresh() }

    private func refresh() {
        let stopped = FileManager.default.fileExists(atPath: stopURL.path)
        item.button?.title = stopped ? "Intel 暂停" : "Intel 控制"
        toggle.title = stopped ? "恢复输入" : "立即暂停输入"
        let accessibility = AXIsProcessTrusted() ? "已授权" : "未授权"
        let recording = CGPreflightScreenCaptureAccess() ? "已授权" : "未授权"
        permissions.title = "本程序：辅助功能\(accessibility) · 录屏\(recording)"
    }

    @objc private func toggleStop() {
        do {
            if FileManager.default.fileExists(atPath: stopURL.path) {
                try FileManager.default.removeItem(at: stopURL)
            } else {
                try Data().write(to: stopURL, options: .withoutOverwriting)
            }
        } catch { NSAlert(error: error).runModal() }
        refresh()
    }

    @objc private func ask() {
        _ = try? performCommand("permissions", ["request": true])
        refresh()
    }
}
