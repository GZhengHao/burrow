import AppKit
import SwiftUI

@main
struct MoleGUIApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate

    var body: some Scene {
        WindowGroup("Burrow") {
            RootView()
                .frame(minWidth: 960, minHeight: 640)
        }
        .windowToolbarStyle(.unified)
        .commands {
            CommandGroup(replacing: .newItem) {}
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Allows running straight from `swift run` as a regular foreground app.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

enum Page: String, CaseIterable, Identifiable, Hashable {
    case status, clean, uninstall, analyze, optimize, purge, tools, history
    var id: String { rawValue }

    var title: String {
        switch self {
        case .status: return "系统状态"
        case .clean: return "深度清理"
        case .uninstall: return "卸载应用"
        case .analyze: return "磁盘分析"
        case .optimize: return "系统优化"
        case .purge: return "项目清理"
        case .tools: return "更多工具"
        case .history: return "清理记录"
        }
    }

    var icon: String {
        switch self {
        case .status: return "gauge.with.dots.needle.67percent"
        case .clean: return "sparkles"
        case .uninstall: return "trash.square"
        case .analyze: return "chart.pie"
        case .optimize: return "bolt.horizontal.circle"
        case .purge: return "hammer"
        case .tools: return "wrench.and.screwdriver"
        case .history: return "clock.arrow.circlepath"
        }
    }
}

struct RootView: View {
    @State private var page: Page? = .status
    @State private var installed = MoleCLI.isInstalled
    @State private var version = ""
    @State private var visited: Set<Page> = [.status]
    private var current: Page { page ?? .status }

    var body: some View {
        NavigationSplitView {
            List(selection: $page) {
                Section("监控") {
                    row(.status)
                    row(.analyze)
                }
                Section("清理") {
                    row(.clean)
                    row(.uninstall)
                    row(.purge)
                }
                Section("维护") {
                    row(.optimize)
                    row(.tools)
                    row(.history)
                }
            }
            .navigationSplitViewColumnWidth(min: 190, ideal: 210)
            .safeAreaInset(edge: .bottom) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Burrow · Mole CLI 图形前端").font(.caption.bold())
                    Text(installed ? (version.isEmpty ? "mo 已就绪" : version) : "未找到 mo")
                        .font(.caption2).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(12)
            }
        } detail: {
            Group {
                if !installed {
                    NotInstalledView { installed = MoleCLI.isInstalled; loadVersion() }
                } else {
                    // Pages stay alive once opened, so results and running commands survive navigation.
                    ZStack {
                        ForEach(Page.allCases.filter { visited.contains($0) }) { p in
                            pageView(p)
                                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                                .opacity(p == current ? 1 : 0)
                                .allowsHitTesting(p == current)
                                .accessibilityHidden(p != current)
                        }
                    }
                    .onAppear { visited.insert(current) }
                    .onChange(of: page) { _, _ in visited.insert(current) }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .task { loadVersion() }
    }

    @ViewBuilder
    private func pageView(_ p: Page) -> some View {
        switch p {
        case .status: StatusView(isActive: current == .status)
        case .clean: CleanView()
        case .uninstall: UninstallView()
        case .analyze: AnalyzeView()
        case .optimize: OptimizeView()
        case .purge: PurgeView()
        case .tools: ToolsView()
        case .history: HistoryView(isActive: current == .history)
        }
    }

    private func row(_ p: Page) -> some View {
        Label(p.title, systemImage: p.icon).tag(p)
    }

    private func loadVersion() {
        guard installed else { return }
        Task {
            if let d = try? await MoleCLI.run(["--version"]),
               let s = String(data: d, encoding: .utf8) {
                version = s.components(separatedBy: .newlines)
                    .first { $0.contains("version") }?
                    .replacingOccurrences(of: "Mole version", with: "Mole CLI")
                    .trimmingCharacters(in: .whitespaces) ?? ""
            }
        }
    }
}
