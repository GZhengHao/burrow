import SwiftUI

// MARK: - 更多工具

struct ToolsView: View {
    enum Tool: String, CaseIterable, Identifiable {
        case installer, slim, external, touchid, update
        var id: String { rawValue }
        var title: String {
            switch self {
            case .installer: return "安装包清理"
            case .slim: return "应用瘦身"
            case .external: return "外置磁盘清理"
            case .touchid: return "Touch ID sudo"
            case .update: return "更新 Mole"
            }
        }
        var icon: String {
            switch self {
            case .installer: return "shippingbox"
            case .slim: return "scissors"
            case .external: return "externaldrive"
            case .touchid: return "touchid"
            case .update: return "arrow.down.circle"
            }
        }
        var detail: String {
            switch self {
            case .installer: return "找出下载、桌面、Homebrew 缓存等位置里的 .dmg / .pkg / .zip 等安装包。删除需要在终端里逐个勾选。"
            case .slim: return "列出同时包含 Intel 与 Apple 芯片代码的应用，可移除用不到的 Intel 代码。原应用会先移到废纸篓，应用更新后会恢复。"
            case .external: return "清理外置磁盘上的 .DS_Store、._* 等 macOS 隐藏垃圾文件（不会碰它的废纸篓）。"
            case .touchid: return "让终端里的 sudo 可以用 Touch ID 验证。会修改系统 PAM 配置，需要管理员密码。"
            case .update: return "把 Mole 命令行工具更新到最新稳定版。"
            }
        }
    }

    @State private var tool: Tool = .installer
    @StateObject private var runner = CommandRunner()
    @State private var volume = ""
    @State private var confirmExternal = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            PageHeader(title: "更多工具", subtitle: "Mole 命令行的其他功能", systemImage: "wrench.and.screwdriver")
            Picker("", selection: $tool) {
                ForEach(Tool.allCases) { t in Label(t.title, systemImage: t.icon).tag(t) }
            }
            .pickerStyle(.segmented)
            .onChange(of: tool) { _, _ in runner.reset() }

            Text(tool.detail).foregroundStyle(.secondary)

            HStack {
                actions
                Spacer()
            }
            if runner.isRunning || !runner.lines.isEmpty {
                RunStatus(runner: runner)
                LogView(lines: runner.lines)
            } else {
                Spacer()
            }
        }
        .padding(24)
        .alert("清理外置磁盘？", isPresented: $confirmExternal) {
            Button("清理", role: .destructive) { runner.start(["clean", "--external", volume]) }
            Button("取消", role: .cancel) {}
        } message: { Text("将永久删除 \(volume) 上的 .DS_Store、._* 等文件。") }
    }

    @ViewBuilder
    private var actions: some View {
        switch tool {
        case .installer:
            Button { runner.start(["installer", "--dry-run"]) } label: { Label("扫描", systemImage: "magnifyingglass") }
                .disabled(runner.isRunning)
            TerminalButton(title: "选择并删除…", args: ["installer"])
        case .slim:
            Button { runner.start(["slim", "--dry-run"]) } label: { Label("扫描", systemImage: "magnifyingglass") }
                .disabled(runner.isRunning)
            TerminalButton(title: "选择并瘦身…", args: ["slim"])
        case .external:
            Picker("磁盘", selection: $volume) {
                Text("选择外置磁盘").tag("")
                ForEach(externalVolumes(), id: \.self) { Text($0).tag($0) }
            }
            .frame(width: 280)
            Button { runner.start(["clean", "--external", volume, "--dry-run"]) } label: { Label("预览", systemImage: "eye") }
                .disabled(volume.isEmpty || runner.isRunning)
            Button { confirmExternal = true } label: { Label("清理", systemImage: "trash") }
                .disabled(volume.isEmpty || runner.isRunning)
        case .touchid:
            Button { runner.start(["touchid", "status"]) } label: { Label("查看状态", systemImage: "info.circle") }
                .disabled(runner.isRunning)
            TerminalButton(title: "开启 / 关闭…", args: ["touchid"])
        case .update:
            Button { runner.start(["--version"]) } label: { Label("当前版本", systemImage: "info.circle") }
                .disabled(runner.isRunning)
            TerminalButton(title: "更新…", args: ["update"])
        }
    }

    private func externalVolumes() -> [String] {
        let keys: [URLResourceKey] = [.volumeIsInternalKey, .volumeIsRootFileSystemKey]
        let urls = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: keys, options: [.skipHiddenVolumes]) ?? []
        return urls.compactMap { u in
            let v = try? u.resourceValues(forKeys: Set(keys))
            if v?.volumeIsRootFileSystem == true || v?.volumeIsInternal == true { return nil }
            return u.path.hasPrefix("/Volumes/") ? u.path : nil
        }
    }
}

// MARK: - 清理记录 (mo history)

struct HistoryView: View {
    var isActive = true
    @State private var history: HistoryResult?
    @State private var error: String?
    @State private var loading = false
    @State private var tab = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            PageHeader(title: "清理记录", subtitle: "Mole 做过的每一次清理和删除，最近 200 条",
                       systemImage: "clock.arrow.circlepath") {
                HStack {
                    if let ops = history?.logs?["operations"] {
                        Button { revealInFinder(ops) } label: { Label("日志文件", systemImage: "doc.text") }
                    }
                    Button { Task { await load() } } label: { Label("刷新", systemImage: "arrow.clockwise") }
                        .disabled(loading)
                }
            }
            Picker("", selection: $tab) {
                Text("运行记录（\(history?.sessions?.count ?? 0)）").tag(0)
                Text("删除的文件（\(history?.deletions?.count ?? 0)）").tag(1)
            }
            .pickerStyle(.segmented)
            .frame(width: 360)

            if let error { Text(error).foregroundStyle(.red) }
            if loading && history == nil {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if tab == 0 {
                let sessions = history?.sessions ?? []
                if sessions.isEmpty {
                    EmptyHint(systemImage: "clock", title: "还没有记录", message: "运行过清理之后会显示在这里。")
                } else {
                    Table(sessions) {
                        TableColumn("时间") { s in Text(s.started_at ?? "—").monospacedDigit() }.width(150)
                        TableColumn("命令") { s in Text(commandName(s.command)) }.width(120)
                        TableColumn("项目") { s in Text("\(s.items ?? 0)").monospacedDigit() }.width(60)
                        TableColumn("大小") { s in Text(s.size ?? "—").monospacedDigit() }.width(80)
                        TableColumn("结果") { s in Text(actionsText(s)).foregroundStyle(.secondary) }
                    }
                }
            } else {
                let dels = history?.deletions ?? []
                if dels.isEmpty {
                    EmptyHint(systemImage: "trash", title: "没有删除记录", message: "最近没有删除过文件。")
                } else {
                    Table(dels) {
                        TableColumn("时间") { d in Text(d.timestamp ?? "—").monospacedDigit() }.width(150)
                        TableColumn("方式") { d in Text(d.mode == "trash" ? "废纸篓" : d.mode == "permanent" ? "永久" : (d.mode ?? "—")) }.width(60)
                        TableColumn("状态") { d in
                            Text(d.status == "ok" ? "成功" : d.status == "dry-run" ? "预览" : (d.status ?? "—"))
                                .foregroundStyle(d.status == "ok" || d.status == "dry-run" ? Color.secondary : .orange)
                        }
                        .width(80)
                        TableColumn("大小") { d in Text(Fmt.bytes(Int64((d.size_kb ?? 0) * 1024))).monospacedDigit() }.width(80)
                        TableColumn("路径") { d in
                            Text(Fmt.shortPath(d.path ?? "")).font(.system(.callout, design: .monospaced))
                                .lineLimit(1).truncationMode(.middle)
                        }
                    }
                }
            }
        }
        .padding(24)
        .task { await load() }
        .onChange(of: isActive) { _, active in if active { Task { await load() } } }
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do {
            history = try await MoleCLI.runJSON(HistoryResult.self, ["history", "--json", "--limit", "200"])
            error = nil
        } catch { self.error = error.localizedDescription }
    }

    private func commandName(_ c: String?) -> String {
        guard let c else { return "—" }
        let dry = c.hasSuffix("-dry-run")
        let base = dry ? String(c.dropLast(8)) : c
        let names = ["clean": "深度清理", "uninstall": "卸载应用", "optimize": "系统优化", "purge": "项目清理",
                     "installer": "安装包清理", "slim": "应用瘦身", "analyze": "磁盘分析"]
        return (names[base] ?? base) + (dry ? "（预览）" : "")
    }

    private func actionsText(_ s: HistoryResult.Session) -> String {
        let labels = [("removed", "删除"), ("trashed", "移到废纸篓"), ("rebuilt", "重建"), ("skipped", "跳过"), ("failed", "失败")]
        let parts = labels.compactMap { key, label -> String? in
            guard let n = s.actions?[key], n > 0 else { return nil }
            return "\(label) \(n)"
        }
        return parts.isEmpty ? "无改动" : parts.joined(separator: " · ")
    }
}
