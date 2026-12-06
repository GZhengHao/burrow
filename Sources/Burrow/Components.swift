import AppKit
import SwiftUI

/// Renders Mole's plain-text output with its own status symbols mapped to colours.
struct LogView: View {
    let lines: [String]
    var autoScroll = true

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 2) {
                    ForEach(Array(lines.enumerated()), id: \.offset) { i, line in
                        LogLine(text: line).id(i)
                    }
                }
                .padding(12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .textSelection(.enabled)
            }
            .background(Color(nsColor: .textBackgroundColor).opacity(0.6))
            .clipShape(RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.quaternary))
            .onChange(of: lines.count) { _, n in
                if autoScroll, n > 0 { proxy.scrollTo(n - 1, anchor: .bottom) }
            }
        }
    }
}

private struct LogLine: View {
    let text: String

    var body: some View {
        let t = text.trimmingCharacters(in: .whitespaces)
        if t.hasPrefix("====") {
            Divider().padding(.vertical, 4)
        } else if t.hasPrefix("➤") {
            Text(t.dropFirst().trimmingCharacters(in: .whitespaces))
                .font(.system(.callout, weight: .semibold))
                .padding(.top, 8)
        } else {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                if let (sym, color) = symbol(for: t) {
                    Image(systemName: sym).foregroundStyle(color).font(.caption)
                    Text(t.dropFirst().trimmingCharacters(in: .whitespaces))
                } else {
                    Text(text)
                }
            }
            .font(.system(.callout, design: .monospaced))
            .padding(.leading, text.hasPrefix("  ") ? 12 : 0)
        }
    }

    private func symbol(for t: String) -> (String, Color)? {
        guard let f = t.first else { return nil }
        switch f {
        case "✓": return ("checkmark.circle.fill", .green)
        case "✗", "✘": return ("xmark.circle.fill", .red)
        case "◎": return ("exclamationmark.circle.fill", .orange)
        case "○": return ("circle", .secondary)
        case "⊙", "⊘": return ("info.circle.fill", .blue)
        case "⚙": return ("gearshape.fill", .secondary)
        case "⚠": return ("exclamationmark.triangle.fill", .yellow)
        default: return nil
        }
    }
}

/// A heading used at the top of each page.
struct PageHeader<Trailing: View>: View {
    let title: String
    let subtitle: String
    let systemImage: String
    @ViewBuilder var trailing: () -> Trailing

    var body: some View {
        HStack(alignment: .center, spacing: 14) {
            Image(systemName: systemImage)
                .font(.system(size: 26, weight: .medium))
                .foregroundStyle(.tint)
                .frame(width: 44, height: 44)
                .background(.tint.opacity(0.12), in: RoundedRectangle(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.title2.bold())
                Text(subtitle).font(.callout).foregroundStyle(.secondary)
            }
            Spacer()
            trailing()
        }
    }
}

extension PageHeader where Trailing == EmptyView {
    init(title: String, subtitle: String, systemImage: String) {
        self.init(title: title, subtitle: subtitle, systemImage: systemImage) { EmptyView() }
    }
}

/// Card container.
struct Card<Content: View>: View {
    var title: String?
    var systemImage: String?
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let title {
                Label(title, systemImage: systemImage ?? "square")
                    .font(.headline)
                    .foregroundStyle(.secondary)
            }
            content()
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
    }
}

/// Horizontal usage bar.
struct UsageBar: View {
    let value: Double // 0...1
    var tint: Color? = nil
    var height: CGFloat = 8

    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(.quaternary)
                Capsule().fill(color)
                    .frame(width: max(0, min(1, value)) * g.size.width)
            }
        }
        .frame(height: height)
    }

    private var color: Color {
        if let tint { return tint }
        switch value {
        case ..<0.6: return .green
        case ..<0.85: return .orange
        default: return .red
        }
    }
}

/// Button that hands a command to Terminal.app.
struct TerminalButton: View {
    let title: String
    let args: [String]
    var help: String? = nil

    var body: some View {
        Button {
            MoleCLI.openInTerminal(args)
        } label: {
            Label(title, systemImage: "terminal")
        }
        .help(help ?? "在终端中运行 mo \(args.joined(separator: " "))")
    }
}

/// Run status line under a command.
struct RunStatus: View {
    @ObservedObject var runner: CommandRunner

    var body: some View {
        HStack(spacing: 8) {
            if runner.isRunning {
                ProgressView().controlSize(.small)
                Text("正在运行 mo \(runner.lastArgs.joined(separator: " "))…").foregroundStyle(.secondary)
                Spacer()
                Button("停止") { runner.cancel() }
            } else if let code = runner.exitCode {
                Image(systemName: code == 0 ? "checkmark.circle.fill" : "xmark.octagon.fill")
                    .foregroundStyle(code == 0 ? .green : .red)
                Text(code == 0 ? "已完成" : "已结束（退出码 \(code)）").foregroundStyle(.secondary)
                Spacer()
            }
        }
        .font(.callout)
    }
}

struct EmptyHint: View {
    let systemImage: String
    let title: String
    let message: String

    var body: some View {
        ContentUnavailableView {
            Label(title, systemImage: systemImage)
        } description: {
            Text(message)
        }
    }
}

/// Shown when `mo` cannot be found.
struct NotInstalledView: View {
    var recheck: () -> Void

    var body: some View {
        VStack(spacing: 18) {
            Image(systemName: "shippingbox").font(.system(size: 48)).foregroundStyle(.secondary)
            Text("没有找到 Mole 命令行工具").font(.title2.bold())
            Text("这个图形界面通过开源的 `mo` 命令工作。请用下面任意一种方式安装，然后点「重新检测」。")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 460)
            VStack(alignment: .leading, spacing: 8) {
                Text("Homebrew：").bold()
                Text("brew install mole").font(.system(.body, design: .monospaced)).textSelection(.enabled)
                Text("或安装脚本（装到 ~/.local/bin，无需管理员密码）：").bold().padding(.top, 6)
                Text("mkdir -p ~/.local/bin && curl -fsSL https://raw.githubusercontent.com/tw93/mole/main/install.sh | bash -s -- --prefix ~/.local/bin")
                    .font(.system(.callout, design: .monospaced)).textSelection(.enabled)
            }
            .padding()
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: 10))
            .frame(maxWidth: 560)
            HStack {
                Button("打开 GitHub 项目页") {
                    NSWorkspace.shared.open(URL(string: "https://github.com/tw93/Mole")!)
                }
                Button("重新检测", action: recheck).keyboardShortcut(.defaultAction)
            }
        }
        .padding(40)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

extension View {
    func revealInFinder(_ path: String) {
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }
}

func copyToPasteboard(_ s: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(s, forType: .string)
}
