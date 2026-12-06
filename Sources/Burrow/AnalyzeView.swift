import AppKit
import SwiftUI

@MainActor
final class AnalyzeModel: ObservableObject {
    struct Level: Identifiable {
        let path: String?   // nil = overview
        var title: String
        var result: AnalyzeResult
        var id: String { path ?? "/overview" }
    }

    @Published var stack: [Level] = []
    @Published var loading: String?
    @Published var error: String?
    private var task: Task<Void, Never>?

    var current: Level? { stack.last }

    func open(_ path: String?, title: String) {
        task?.cancel()
        loading = title
        error = nil
        task = Task {
            do {
                var args = ["analyze", "--json"]
                if let path { args.append(path) }
                let r = try await MoleCLI.runJSON(AnalyzeResult.self, args)
                guard !Task.isCancelled else { return }
                stack.append(Level(path: path, title: title, result: r))
            } catch {
                if !Task.isCancelled { self.error = error.localizedDescription }
            }
            loading = nil
        }
    }

    func pop(to index: Int) {
        guard index < stack.count else { return }
        stack.removeSubrange((index + 1)...)
    }

    func refreshCurrent() {
        guard let cur = stack.popLast() else { open(nil, title: "概览"); return }
        open(cur.path, title: cur.title)
    }

    func removeEntry(_ path: String) {
        guard var top = stack.popLast() else { return }
        top.result.entries?.removeAll { $0.path == path }
        top.result.large_files?.removeAll { $0.path == path }
        stack.append(top)
    }
}

struct AnalyzeView: View {
    @StateObject private var model = AnalyzeModel()
    @State private var pendingTrash: AnalyzeEntry?
    @State private var trashError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            PageHeader(title: "磁盘分析", subtitle: "看看空间都被谁占了。双击文件夹可以继续深入。",
                       systemImage: "chart.pie") {
                HStack {
                    Button { chooseFolder() } label: { Label("选择文件夹…", systemImage: "folder") }
                    Button { model.refreshCurrent() } label: { Label("重新扫描", systemImage: "arrow.clockwise") }
                        .disabled(model.loading != nil)
                }
            }
            breadcrumbs
            if let e = model.error { Text(e).foregroundStyle(.red).font(.callout) }
            if let l = model.loading {
                VStack(spacing: 10) {
                    ProgressView()
                    Text("正在扫描「\(l)」，大目录可能需要一点时间…").foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let cur = model.current {
                levelView(cur)
            }
        }
        .padding(24)
        .task { if model.stack.isEmpty { model.open(nil, title: "概览") } }
        .confirmationDialog("移到废纸篓？", isPresented: Binding(get: { pendingTrash != nil }, set: { if !$0 { pendingTrash = nil } }),
                            presenting: pendingTrash) { e in
            Button("移到废纸篓", role: .destructive) { trash(e) }
        } message: { e in
            Text("\(Fmt.shortPath(e.path))\n\(Fmt.bytes(e.size))\n\n可以在废纸篓中恢复。")
        }
        .alert("无法移到废纸篓", isPresented: Binding(get: { trashError != nil }, set: { if !$0 { trashError = nil } })) {
            Button("好") {}
        } message: { Text(trashError ?? "") }
    }

    private var breadcrumbs: some View {
        HStack(spacing: 4) {
            if model.stack.count > 1 {
                Button { model.pop(to: model.stack.count - 2) } label: { Image(systemName: "chevron.left") }
                    .buttonStyle(.borderless)
            }
            ForEach(Array(model.stack.enumerated()), id: \.element.id) { i, level in
                if i > 0 { Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary) }
                Button(level.title) { model.pop(to: i) }
                    .buttonStyle(.borderless)
                    .fontWeight(i == model.stack.count - 1 ? .semibold : .regular)
            }
            Spacer()
        }
        .font(.callout)
    }

    @ViewBuilder
    private func levelView(_ level: AnalyzeModel.Level) -> some View {
        let r = level.result
        let entries = r.entries ?? []
        let maxSize = Double(entries.compactMap(\.size).max() ?? 1)
        let total = Double(r.total_size ?? entries.compactMap(\.size).reduce(0, +))

        HStack(spacing: 16) {
            Label("合计 \(Fmt.bytes(r.total_size))\(r.scan_status == "partial" ? "+" : "")", systemImage: "sum")
            if let f = r.total_files, f > 0 { Label("\(f) 个文件", systemImage: "doc.on.doc") }
            if r.scan_status == "partial" {
                Label("部分目录无法读取，数值为下限", systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
            }
            Spacer()
        }
        .font(.callout).foregroundStyle(.secondary)

        if entries.isEmpty {
            EmptyHint(systemImage: "folder", title: "这里是空的", message: "没有可显示的条目。")
        } else {
            List {
                Section {
                    ForEach(entries) { e in
                        EntryRow(entry: e, fraction: Double(e.size ?? 0) / maxSize,
                                 share: total > 0 ? Double(e.size ?? 0) / total : 0)
                            .contentShape(Rectangle())
                            .onTapGesture(count: 2) { drill(e) }
                            .contextMenu {
                                if e.is_dir == true { Button("打开") { drill(e) } }
                                Button("在访达中显示") { revealInFinder(e.path) }
                                Button("复制路径") { copyToPasteboard(e.path) }
                                if level.path != nil {
                                    Divider()
                                    Button("移到废纸篓…", role: .destructive) { pendingTrash = e }
                                }
                            }
                    }
                }
                if let large = r.large_files, !large.isEmpty {
                    Section("大文件") {
                        ForEach(large) { f in
                            HStack {
                                Image(nsImage: NSWorkspace.shared.icon(forFile: f.path)).resizable().frame(width: 18, height: 18)
                                Text(f.name).lineLimit(1)
                                Text(Fmt.shortPath(f.path)).font(.caption).foregroundStyle(.secondary)
                                    .lineLimit(1).truncationMode(.middle)
                                Spacer()
                                Text(Fmt.bytes(f.size)).monospacedDigit()
                            }
                            .contextMenu {
                                Button("在访达中显示") { revealInFinder(f.path) }
                                Button("复制路径") { copyToPasteboard(f.path) }
                                Divider()
                                Button("移到废纸篓…", role: .destructive) {
                                    pendingTrash = AnalyzeEntry(name: f.name, path: f.path, size: f.size, is_dir: false)
                                }
                            }
                        }
                    }
                }
            }
            .listStyle(.inset(alternatesRowBackgrounds: true))
            .clipShape(RoundedRectangle(cornerRadius: 10))
            if level.path == nil {
                Text("提示：标有「可清理」的是 Mole 认得的缓存，可到「深度清理」处理；项目构建目录可到「项目清理」处理。")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func drill(_ e: AnalyzeEntry) {
        guard e.is_dir == true else { revealInFinder(e.path); return }
        model.open(e.path, title: e.name)
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "分析"
        if panel.runModal() == .OK, let url = panel.url {
            model.stack.removeAll()
            model.open(url.path, title: url.lastPathComponent.isEmpty ? url.path : url.lastPathComponent)
        }
    }

    private func trash(_ e: AnalyzeEntry) {
        NSWorkspace.shared.recycle([URL(fileURLWithPath: e.path)]) { _, err in
            DispatchQueue.main.async {
                if let err { trashError = err.localizedDescription } else { model.removeEntry(e.path) }
            }
        }
    }
}

private struct EntryRow: View {
    let entry: AnalyzeEntry
    let fraction: Double
    let share: Double

    var body: some View {
        HStack(spacing: 10) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: entry.path)).resizable().frame(width: 22, height: 22)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Text(entry.name).lineLimit(1)
                    if entry.cleanable == true { badge("可清理", .green) }
                    if entry.insight == true { badge("值得关注", .orange) }
                    if entry.scan_status == "partial" { badge("部分", .secondary) }
                    if entry.scan_status == "unavailable" { badge("无法读取", .red) }
                }
                UsageBar(value: fraction, tint: entry.is_dir == true ? .accentColor : .purple, height: 5)
            }
            Text(String(format: "%.1f%%", share * 100))
                .font(.caption).foregroundStyle(.secondary).frame(width: 52, alignment: .trailing)
            Text(entry.scan_status == "unavailable" ? "未知" : Fmt.bytes(entry.size) + (entry.scan_status == "partial" ? "+" : ""))
                .monospacedDigit().frame(width: 90, alignment: .trailing)
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(entry.is_dir == true ? .tertiary : .quaternary)
                .opacity(entry.is_dir == true ? 1 : 0)
        }
        .padding(.vertical, 3)
    }

    private func badge(_ t: String, _ c: Color) -> some View {
        Text(t).font(.caption2.bold())
            .padding(.horizontal, 5).padding(.vertical, 1)
            .background(c.opacity(0.15), in: Capsule())
            .foregroundStyle(c)
    }
}
