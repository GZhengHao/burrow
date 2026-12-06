import SwiftUI

// MARK: - 深度清理 (mo clean)

struct CleanView: View {
    @StateObject private var runner = CommandRunner()
    @State private var sections: [CleanSection] = []
    @State private var summary: String = ""
    @State private var phase: Phase = .idle
    @State private var confirm = false
    @State private var showLog = false

    enum Phase { case idle, previewing, previewed, cleaning, cleaned }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            PageHeader(title: "深度清理",
                       subtitle: "清理缓存、日志、临时文件和已删除应用的残留",
                       systemImage: "sparkles") {
                HStack {
                    TerminalButton(title: "保护名单", args: ["clean", "--whitelist"],
                                   help: "在终端中选择不想被清理的缓存（mo clean --whitelist）")
                    Button {
                        scan()
                    } label: { Label(phase == .idle ? "开始扫描" : "重新扫描", systemImage: "magnifyingglass") }
                    .disabled(runner.isRunning)
                    Button {
                        confirm = true
                    } label: { Label("立即清理", systemImage: "sparkles") }
                    .buttonStyle(.borderedProminent)
                    .disabled(runner.isRunning || phase != .previewed || sections.isEmpty)
                }
            }

            switch phase {
            case .idle:
                EmptyHint(systemImage: "sparkles",
                          title: "先扫描，再决定",
                          message: "扫描只做预览（mo clean --dry-run），不会删除任何文件。")
            case .previewing, .cleaning:
                RunStatus(runner: runner)
                LogView(lines: runner.lines)
            case .previewed:
                summaryBar
                if showLog { LogView(lines: runner.lines) } else { sectionList }
            case .cleaned:
                RunStatus(runner: runner)
                summaryBar
                LogView(lines: runner.lines)
            }
        }
        .padding(24)
        .alert("确认清理？", isPresented: $confirm) {
            Button("清理", role: .destructive) { clean() }
            Button("在终端中完整清理") { MoleCLI.openInTerminal(["clean"]) }
            Button("取消", role: .cancel) {}
        } message: {
            Text("""
            \(summary)

            · 这些文件会被永久删除，不经过废纸篓（它们都是可重新生成的缓存与日志）。
            · 默认会清空废纸篓，可在「保护名单」中排除。
            · 在这里清理只处理用户级项目；需要管理员权限的系统级项目请选「在终端中完整清理」。
            · 实际执行时会重新扫描，结果可能与预览略有不同。
            """)
        }
    }

    private var summaryBar: some View {
        HStack {
            Image(systemName: phase == .cleaned ? "checkmark.seal.fill" : "info.circle.fill")
                .foregroundStyle(phase == .cleaned ? .green : .blue)
            Text(summary.isEmpty ? "扫描完成" : summary).bold()
            Spacer()
            if phase == .previewed {
                Picker("", selection: $showLog) {
                    Text("按分类").tag(false)
                    Text("原始输出").tag(true)
                }
                .pickerStyle(.segmented)
                .frame(width: 180)
            }
        }
        .padding(12)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 10))
    }

    private var sectionList: some View {
        List {
            ForEach(sections) { s in
                DisclosureGroup {
                    ForEach(s.items) { item in
                        HStack {
                            Text(Fmt.shortPath(item.path)).lineLimit(1).truncationMode(.middle)
                                .font(.system(.callout, design: .monospaced))
                            Spacer()
                            Text(item.sizeText).foregroundStyle(.secondary).monospacedDigit()
                        }
                        .contextMenu {
                            Button("在访达中显示") { revealInFinder(item.path) }
                            Button("复制路径") { copyToPasteboard(item.path) }
                        }
                    }
                } label: {
                    HStack {
                        Text(s.displayName).bold()
                        Text("\(s.items.count) 项").foregroundStyle(.secondary)
                        Spacer()
                        Text(Fmt.bytes(s.totalBytes)).monospacedDigit()
                    }
                }
            }
        }
        .listStyle(.inset(alternatesRowBackgrounds: true))
        .clipShape(RoundedRectangle(cornerRadius: 10))
    }

    private func scan() {
        phase = .previewing
        sections = []
        summary = ""
        runner.start(["clean", "--dry-run"]) { r in
            sections = CleanListParser.load()
            summary = parseSummary(r.lines, keys: ["Potential space"]).map {
                "可释放约 " + $0.replacingOccurrences(of: " items", with: " 项")
            } ?? ""
            if let skipped = r.lines.first(where: { $0.contains("Skipped in this preview") }) {
                summary += "（本次跳过：\(skipped.components(separatedBy: "·").last?.trimmingCharacters(in: .whitespaces) ?? "")）"
            }
            phase = r.succeeded ? .previewed : .cleaned
            showLog = sections.isEmpty
        }
    }

    private func clean() {
        phase = .cleaning
        runner.start(["clean"]) { r in
            summary = r.lines.filter { $0.hasPrefix("Removed") || $0.hasPrefix("Free space") || $0.hasPrefix("Space freed") }
                .joined(separator: "  ·  ")
            if summary.isEmpty { summary = r.succeeded ? "清理完成" : "清理未完成，请查看输出" }
            phase = .cleaned
        }
    }
}

/// Finds "Key: value" in Mole's summary block.
func parseSummary(_ lines: [String], keys: [String]) -> String? {
    for l in lines {
        for k in keys where l.hasPrefix(k) {
            return l.dropFirst(k.count).trimmingCharacters(in: CharacterSet(charactersIn: ": "))
        }
    }
    return nil
}

// MARK: - 系统优化 (mo optimize)

struct OptimizeView: View {
    @StateObject private var runner = CommandRunner()
    @State private var previewed = false
    @State private var applied = false
    @State private var confirm = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            PageHeader(title: "系统优化",
                       subtitle: "刷新 DNS、QuickLook、图标缓存，整理系统数据库等维护任务",
                       systemImage: "bolt.horizontal.circle") {
                HStack {
                    TerminalButton(title: "保护名单", args: ["optimize", "--whitelist"])
                    Button { previewed = false; applied = false
                        runner.start(["optimize", "--dry-run"]) { r in previewed = r.succeeded }
                    } label: { Label("检查", systemImage: "stethoscope") }
                    .disabled(runner.isRunning)
                    Button { confirm = true } label: { Label("执行优化", systemImage: "bolt.fill") }
                        .buttonStyle(.borderedProminent)
                        .disabled(runner.isRunning || !previewed)
                }
            }
            if runner.lines.isEmpty && !runner.isRunning {
                EmptyHint(systemImage: "stethoscope", title: "先检查一下",
                          message: "「检查」运行 mo optimize --dry-run，只列出会执行的任务，不做任何改动。")
            } else {
                RunStatus(runner: runner)
                LogView(lines: runner.lines)
            }
        }
        .padding(24)
        .alert("执行优化？", isPresented: $confirm) {
            Button("执行") { previewed = false; runner.start(["optimize"]) { _ in applied = true } }
            Button("在终端中执行（含管理员任务）") { MoleCLI.openInTerminal(["optimize"]) }
            Button("取消", role: .cancel) {}
        } message: {
            Text("将执行上面列出的维护任务。需要管理员权限的任务在这里会被跳过，如需执行请选择在终端中运行。")
        }
    }
}

// MARK: - 项目清理 (mo purge)

struct PurgeItem: Identifiable {
    var path: String
    var size: String
    var id: String { path }
}

struct PurgeView: View {
    @StateObject private var runner = CommandRunner()
    @State private var items: [PurgeItem] = []
    @State private var summary = ""
    @State private var previewed = false
    @State private var confirm = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            PageHeader(title: "项目清理",
                       subtitle: "清理旧项目的构建产物和依赖目录（node_modules、build、target、.venv 等）",
                       systemImage: "hammer") {
                HStack {
                    TerminalButton(title: "扫描目录", args: ["purge", "--paths"], help: "配置要扫描的项目目录")
                    TerminalButton(title: "逐项选择", args: ["purge"], help: "在终端中逐项勾选要清理的目录")
                    Button { scan() } label: { Label("扫描", systemImage: "magnifyingglass") }
                        .disabled(runner.isRunning)
                    Button { confirm = true } label: { Label("全部清理", systemImage: "trash") }
                        .buttonStyle(.borderedProminent)
                        .disabled(runner.isRunning || !previewed || items.isEmpty)
                }
            }
            if !previewed && !runner.isRunning && runner.lines.isEmpty {
                EmptyHint(systemImage: "hammer", title: "找出占空间的构建产物",
                          message: "扫描运行 mo purge --dry-run，不会删除任何文件。最近 7 天有改动的项目会被自动跳过。")
            } else if runner.isRunning || !previewed {
                RunStatus(runner: runner)
                LogView(lines: runner.lines)
            } else {
                HStack {
                    Image(systemName: "info.circle.fill").foregroundStyle(.blue)
                    Text(summary.isEmpty ? "找到 \(items.count) 项" : summary).bold()
                    Spacer()
                }
                .padding(12)
                .background(.background.secondary, in: RoundedRectangle(cornerRadius: 10))
                if items.isEmpty {
                    LogView(lines: runner.lines)
                } else {
                    Table(items) {
                        TableColumn("目录") { i in
                            Text(i.path).font(.system(.callout, design: .monospaced)).lineLimit(1).truncationMode(.middle)
                        }
                        TableColumn("大小") { i in Text(i.size).monospacedDigit() }.width(90)
                    }
                    .contextMenu(forSelectionType: PurgeItem.ID.self) { ids in
                        if let id = ids.first {
                            Button("在访达中显示") { revealInFinder(expand(id)) }
                            Button("复制路径") { copyToPasteboard(expand(id)) }
                        }
                    }
                }
            }
        }
        .padding(24)
        .alert("清理所有项目产物？", isPresented: $confirm) {
            Button("永久删除", role: .destructive) {
                previewed = false
                runner.start(["purge", "--yes"]) { _ in }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("\(summary)\n\n将运行 mo purge --yes，永久删除（不经过废纸篓）。这些目录都可以通过重新构建或重新安装依赖恢复。若只想删除部分，请用「逐项选择」。")
        }
    }

    private func expand(_ p: String) -> String {
        p.hasPrefix("~") ? NSHomeDirectory() + p.dropFirst() : p
    }

    private func scan() {
        previewed = false
        items = []
        runner.start(["purge", "--dry-run"]) { r in
            items = r.lines.compactMap { l in
                guard let range = l.range(of: "[DRY RUN] ") else { return nil }
                let rest = String(l[range.upperBound...])
                guard let comma = rest.range(of: ", ", options: .backwards) else { return PurgeItem(path: rest, size: "") }
                return PurgeItem(path: String(rest[..<comma.lowerBound]), size: String(rest[comma.upperBound...]))
            }
            summary = parseSummary(r.lines, keys: ["Would free approximately"]).map {
                "可释放约 " + ($0.components(separatedBy: "|").first ?? $0).trimmingCharacters(in: .whitespaces) + " · \(items.count) 项"
            } ?? ""
            previewed = r.succeeded
        }
    }
}
