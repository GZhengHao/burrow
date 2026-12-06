import AppKit
import SwiftUI

struct UninstallView: View {
    @State private var apps: [InstalledApp] = []
    @State private var loading = false
    @State private var error: String?
    @State private var search = ""
    @State private var selection = Set<InstalledApp.ID>()
    @State private var sortOrder = [KeyPathComparator(\InstalledApp.sizeBytes, order: .reverse)]
    @StateObject private var runner = CommandRunner()
    @State private var showPreview = false

    private var filtered: [InstalledApp] {
        let base = search.isEmpty ? apps : apps.filter {
            $0.name.localizedCaseInsensitiveContains(search) || ($0.bundle_id ?? "").localizedCaseInsensitiveContains(search)
        }
        return base.sorted(using: sortOrder)
    }

    private var selectedApps: [InstalledApp] { apps.filter { selection.contains($0.id) } }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            PageHeader(title: "卸载应用",
                       subtitle: "连同偏好设置、缓存、启动项等残留一起移除，默认移到废纸篓",
                       systemImage: "trash.square") {
                HStack {
                    Button { Task { await load() } } label: { Label("刷新", systemImage: "arrow.clockwise") }
                        .disabled(loading)
                }
            }
            HStack {
                TextField("搜索应用", text: $search).textFieldStyle(.roundedBorder).frame(maxWidth: 280)
                Text("\(apps.count) 个应用").foregroundStyle(.secondary)
                Spacer()
                if !selection.isEmpty { Text("已选 \(selection.count) 个").foregroundStyle(.secondary) }
                Button { preview() } label: { Label("预览卸载内容", systemImage: "eye") }
                    .disabled(selection.isEmpty)
                Button { uninstallInTerminal() } label: { Label("卸载…", systemImage: "trash") }
                    .buttonStyle(.borderedProminent)
                    .disabled(selection.isEmpty)
                    .help("卸载需要逐项确认，会在终端中打开 mo uninstall")
            }

            if loading && apps.isEmpty {
                ProgressView("正在读取已安装的应用…").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let error, apps.isEmpty {
                Text(error).foregroundStyle(.red)
            } else {
                Table(filtered, selection: $selection, sortOrder: $sortOrder) {
                    TableColumn("应用", value: \.name) { app in
                        HStack(spacing: 8) {
                            AppIcon(path: app.path).frame(width: 22, height: 22)
                            VStack(alignment: .leading, spacing: 0) {
                                Text(app.name)
                                if let b = app.bundle_id { Text(b).font(.caption2).foregroundStyle(.secondary) }
                            }
                        }
                    }
                    TableColumn("来源") { app in
                        Text(app.source == "Homebrew" ? "Homebrew" : "应用").foregroundStyle(.secondary)
                    }
                    .width(80)
                    TableColumn("大小", value: \.sizeBytes) { app in
                        Text(app.size ?? "—").monospacedDigit()
                    }
                    .width(90)
                }
                .contextMenu(forSelectionType: InstalledApp.ID.self) { ids in
                    if let app = apps.first(where: { ids.contains($0.id) }), let p = app.path {
                        Button("在访达中显示") { revealInFinder(p) }
                        Button("预览卸载内容") { selection = ids; preview() }
                    }
                } primaryAction: { ids in
                    selection = ids
                    preview()
                }
            }
        }
        .padding(24)
        .task { if apps.isEmpty { await load() } }
        .sheet(isPresented: $showPreview) {
            UninstallPreviewSheet(runner: runner, apps: selectedApps) {
                showPreview = false
                uninstallInTerminal()
            }
        }
    }

    private func load() async {
        loading = true
        defer { loading = false }
        do {
            apps = try await MoleCLI.runJSON([InstalledApp].self, ["uninstall", "--list"])
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func preview() {
        guard !selectedApps.isEmpty else { return }
        runner.start(["uninstall", "--dry-run"] + selectedApps.map(\.uninstall_name))
        showPreview = true
    }

    private func uninstallInTerminal() {
        guard !selectedApps.isEmpty else { return }
        MoleCLI.openInTerminal(["uninstall"] + selectedApps.map(\.uninstall_name))
    }
}

private struct UninstallPreviewSheet: View {
    @ObservedObject var runner: CommandRunner
    let apps: [InstalledApp]
    var onUninstall: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("卸载预览：\(apps.map(\.name).joined(separator: "、"))").font(.title3.bold())
            Text("这是 mo uninstall --dry-run 的结果，没有删除任何东西。✓ 表示会移除，「Review only」表示只列出供参考。")
                .font(.callout).foregroundStyle(.secondary)
            RunStatus(runner: runner)
            LogView(lines: runner.lines)
            HStack {
                Text("请先退出要卸载的应用。卸载会在终端中进行，你可以在那里按 D 选择是否删除个人数据。")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("关闭") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("在终端中卸载") { onUninstall() }
                    .buttonStyle(.borderedProminent)
                    .disabled(runner.isRunning)
            }
        }
        .padding(20)
        .frame(width: 720, height: 520)
    }
}

struct AppIcon: View {
    let path: String?
    var body: some View {
        if let path {
            Image(nsImage: NSWorkspace.shared.icon(forFile: path)).resizable()
        } else {
            Image(systemName: "app").resizable().foregroundStyle(.secondary)
        }
    }
}
