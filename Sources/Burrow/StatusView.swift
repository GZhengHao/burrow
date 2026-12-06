import SwiftUI

@MainActor
final class StatusModel: ObservableObject {
    @Published var status: SystemStatus?
    @Published var error: String?
    @Published var cpuHistory: [Double] = []
    private var timer: Task<Void, Never>?

    func start() {
        guard timer == nil else { return }
        timer = Task { [weak self] in
            while !Task.isCancelled {
                await self?.refresh()
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    func stop() { timer?.cancel(); timer = nil }

    func refresh() async {
        do {
            let s = try await MoleCLI.runJSON(SystemStatus.self, ["status", "--json"])
            status = s
            error = nil
            if let u = s.cpu?.usage {
                cpuHistory.append(u)
                if cpuHistory.count > 60 { cpuHistory.removeFirst(cpuHistory.count - 60) }
            }
        } catch {
            self.error = error.localizedDescription
        }
    }
}

struct StatusView: View {
    var isActive = true
    @StateObject private var model = StatusModel()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                PageHeader(title: "系统状态", subtitle: subtitle, systemImage: "gauge.with.dots.needle.67percent") {
                    if model.status == nil && model.error == nil { ProgressView().controlSize(.small) }
                }
                if let e = model.error, model.status == nil {
                    Text(e).foregroundStyle(.red)
                }
                if let s = model.status {
                    content(s)
                }
            }
            .padding(24)
        }
        .onAppear { if isActive { model.start() } }
        .onDisappear { model.stop() }
        .onChange(of: isActive) { _, active in active ? model.start() : model.stop() }
    }

    private var subtitle: String {
        guard let h = model.status?.hardware else { return "实时监控，每 2 秒刷新" }
        return [h.model, h.cpu_model, h.total_ram, h.os_version].compactMap { $0 }.joined(separator: " · ")
    }

    @ViewBuilder
    private func content(_ s: SystemStatus) -> some View {
        let cols = [GridItem(.adaptive(minimum: 300), spacing: 14, alignment: .top)]
        HealthBanner(status: s)
        LazyVGrid(columns: cols, spacing: 14) {
            cpuCard(s)
            memoryCard(s)
            diskCard(s)
            networkCard(s)
            if let b = s.batteries?.first { batteryCard(b, s.thermal) }
            processCard(s)
        }
    }

    private func cpuCard(_ s: SystemStatus) -> some View {
        Card(title: "CPU", systemImage: "cpu") {
            HStack(alignment: .firstTextBaseline) {
                Text(Fmt.percent(s.cpu?.usage)).font(.system(size: 30, weight: .semibold, design: .rounded))
                Spacer()
                if let c = s.cpu {
                    Text(String(format: "负载 %.2f / %.2f / %.2f", c.load1 ?? 0, c.load5 ?? 0, c.load15 ?? 0))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Sparkline(values: model.cpuHistory, maxValue: 100).frame(height: 40)
            if let cores = s.cpu?.per_core, !cores.isEmpty {
                HStack(alignment: .bottom, spacing: 3) {
                    ForEach(Array(cores.enumerated()), id: \.offset) { _, v in
                        VStack {
                            Spacer(minLength: 0)
                            RoundedRectangle(cornerRadius: 2)
                                .fill(v > 85 ? Color.red : v > 60 ? .orange : .accentColor)
                                .frame(height: max(2, 36 * v / 100))
                        }
                    }
                }
                .frame(height: 36)
                if let c = s.cpu {
                    Text("\(c.core_count ?? cores.count) 核（性能核 \(c.p_core_count ?? 0) · 能效核 \(c.e_core_count ?? 0)）")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
        }
    }

    private func memoryCard(_ s: SystemStatus) -> some View {
        Card(title: "内存", systemImage: "memorychip") {
            let m = s.memory
            HStack(alignment: .firstTextBaseline) {
                Text(Fmt.percent(m?.used_percent)).font(.system(size: 30, weight: .semibold, design: .rounded))
                Spacer()
                Text(pressureText(m?.pressure))
                    .font(.caption.bold())
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(pressureColor(m?.pressure).opacity(0.18), in: Capsule())
                    .foregroundStyle(pressureColor(m?.pressure))
            }
            UsageBar(value: (m?.used_percent ?? 0) / 100)
            Grid(alignment: .leading, verticalSpacing: 4) {
                kv("已用", "\(Fmt.bytes(m?.used)) / \(Fmt.bytes(m?.total))")
                kv("可用", Fmt.bytes(m?.available))
                kv("缓存", Fmt.bytes(m?.cached))
                kv("交换", "\(Fmt.bytes(m?.swap_used)) / \(Fmt.bytes(m?.swap_total))")
            }
        }
    }

    private func diskCard(_ s: SystemStatus) -> some View {
        Card(title: "磁盘", systemImage: "internaldrive") {
            ForEach(s.disks ?? []) { d in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(d.mount ?? "?").bold()
                        if d.external == true { Text("外置").font(.caption).foregroundStyle(.secondary) }
                        Spacer()
                        Text("\(Fmt.bytes(d.used)) / \(Fmt.bytes(d.total))").font(.callout).foregroundStyle(.secondary)
                    }
                    UsageBar(value: (d.used_percent ?? 0) / 100)
                    HStack {
                        Text("剩余 \(Fmt.bytes((d.total ?? 0) - (d.used ?? 0)))")
                        if let p = d.purgeable, p > 0 { Text("· 可清除 \(Fmt.bytes(p))") }
                    }
                    .font(.caption).foregroundStyle(.secondary)
                }
            }
            Divider()
            HStack {
                Label("读 \(rateBytes(s.disk_io?.read_rate))", systemImage: "arrow.down.doc")
                Spacer()
                Label("写 \(rateBytes(s.disk_io?.write_rate))", systemImage: "arrow.up.doc")
            }
            .font(.caption).foregroundStyle(.secondary)
            if let t = s.trash_size {
                Text("废纸篓：\(Fmt.bytes(t))\(s.trash_approx == true ? "（估算）" : "")")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func networkCard(_ s: SystemStatus) -> some View {
        Card(title: "网络", systemImage: "network") {
            let nets = (s.network ?? []).filter { ($0.rx_rate_mbs ?? 0) > 0 || ($0.tx_rate_mbs ?? 0) > 0 || !($0.ip ?? "").isEmpty }
            if nets.isEmpty {
                Text("当前没有活动网络流量").foregroundStyle(.secondary).font(.callout)
            }
            ForEach(nets) { n in
                HStack {
                    VStack(alignment: .leading) {
                        Text(n.name ?? "?").bold()
                        if let ip = n.ip, !ip.isEmpty { Text(ip).font(.caption).foregroundStyle(.secondary) }
                    }
                    Spacer()
                    VStack(alignment: .trailing) {
                        Label(Fmt.rate(n.rx_rate_mbs), systemImage: "arrow.down").foregroundStyle(.blue)
                        Label(Fmt.rate(n.tx_rate_mbs), systemImage: "arrow.up").foregroundStyle(.green)
                    }
                    .font(.system(.callout, design: .monospaced))
                }
            }
            if let p = s.proxy, p.enabled == true {
                Text("代理：\(p.type ?? "") \(p.host ?? "")").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private func batteryCard(_ b: SystemStatus.Battery, _ t: SystemStatus.Thermal?) -> some View {
        Card(title: "电池", systemImage: "battery.75percent") {
            HStack(alignment: .firstTextBaseline) {
                Text(Fmt.percent(b.percent)).font(.system(size: 30, weight: .semibold, design: .rounded))
                Spacer()
                Text(batteryStatus(b.status)).foregroundStyle(.secondary)
            }
            UsageBar(value: (b.percent ?? 0) / 100, tint: (b.percent ?? 0) < 20 ? .red : .green)
            Grid(alignment: .leading, verticalSpacing: 4) {
                if let tl = b.time_left, !tl.isEmpty { kv("剩余时间", tl) }
                kv("健康度", b.health ?? "—")
                kv("循环次数", b.cycle_count.map(String.init) ?? "—")
                if let c = b.capacity { kv("最大容量", Fmt.percent(c)) }
                if let bt = t?.battery_temp, bt > 0 { kv("电池温度", String(format: "%.1f ℃", bt)) }
            }
        }
    }

    private func processCard(_ s: SystemStatus) -> some View {
        Card(title: "占用最高的进程", systemImage: "list.number") {
            ForEach(s.top_processes ?? []) { p in
                HStack {
                    Text(p.name ?? "?").lineLimit(1)
                    Spacer()
                    Text(String(format: "%.1f%%", p.cpu ?? 0))
                        .frame(width: 60, alignment: .trailing)
                        .foregroundStyle((p.cpu ?? 0) > 80 ? .red : .primary)
                    Text(Fmt.bytes(p.memory_bytes))
                        .frame(width: 80, alignment: .trailing)
                        .foregroundStyle(.secondary)
                }
                .font(.system(.callout, design: .monospaced))
            }
            if (s.top_processes ?? []).isEmpty {
                Text("无法读取进程信息").foregroundStyle(.secondary).font(.callout)
            }
        }
    }

    private func kv(_ k: String, _ v: String) -> some View {
        GridRow {
            Text(k).foregroundStyle(.secondary)
            Text(v).monospacedDigit()
        }
        .font(.callout)
    }

    private func rateBytes(_ mbs: Double?) -> String { Fmt.rate(mbs) }

    private func pressureText(_ p: String?) -> String {
        switch p {
        case "normal": return "压力正常"
        case "warn", "warning": return "压力偏高"
        case "critical": return "压力严重"
        default: return p ?? "—"
        }
    }

    private func pressureColor(_ p: String?) -> Color {
        switch p {
        case "normal": return .green
        case "critical": return .red
        default: return .orange
        }
    }

    private func batteryStatus(_ s: String?) -> String {
        switch s {
        case "charging": return "充电中"
        case "discharging": return "使用电池"
        case "charged", "full": return "已充满"
        case "AC attached": return "已接电源"
        default: return s ?? ""
        }
    }
}

private struct HealthBanner: View {
    let status: SystemStatus

    var body: some View {
        let score = status.health_score ?? 0
        let color: Color = score >= 80 ? .green : score >= 60 ? .orange : .red
        HStack(spacing: 18) {
            ZStack {
                Circle().stroke(.quaternary, lineWidth: 8)
                Circle().trim(from: 0, to: CGFloat(score) / 100)
                    .stroke(color, style: StrokeStyle(lineWidth: 8, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text("\(score)").font(.system(size: 24, weight: .bold, design: .rounded))
            }
            .frame(width: 72, height: 72)
            VStack(alignment: .leading, spacing: 4) {
                Text("健康评分").font(.headline)
                Text(status.health_score_msg ?? "").foregroundStyle(.secondary)
                HStack(spacing: 14) {
                    if let u = status.uptime { Label("已运行 \(u)", systemImage: "clock") }
                    if let p = status.procs { Label("\(p) 个进程", systemImage: "square.stack.3d.up") }
                    if let h = status.host { Label(h, systemImage: "desktopcomputer") }
                }
                .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(16)
        .background(.background.secondary, in: RoundedRectangle(cornerRadius: 12))
    }
}

struct Sparkline: View {
    let values: [Double]
    let maxValue: Double

    var body: some View {
        GeometryReader { g in
            let pts = points(in: g.size)
            ZStack {
                if pts.count > 1 {
                    Path { p in
                        p.move(to: CGPoint(x: pts[0].x, y: g.size.height))
                        pts.forEach { p.addLine(to: $0) }
                        p.addLine(to: CGPoint(x: pts.last!.x, y: g.size.height))
                        p.closeSubpath()
                    }
                    .fill(LinearGradient(colors: [.accentColor.opacity(0.35), .accentColor.opacity(0.02)],
                                         startPoint: .top, endPoint: .bottom))
                    Path { p in
                        p.move(to: pts[0])
                        pts.dropFirst().forEach { p.addLine(to: $0) }
                    }
                    .stroke(Color.accentColor, lineWidth: 1.5)
                }
            }
        }
    }

    private func points(in size: CGSize) -> [CGPoint] {
        guard values.count > 1 else { return [] }
        let n = 60
        let step = size.width / CGFloat(n - 1)
        let offset = n - values.count
        return values.enumerated().map { i, v in
            CGPoint(x: CGFloat(i + offset) * step, y: size.height * (1 - CGFloat(min(v, maxValue) / maxValue)))
        }
    }
}
