import Foundation

// MARK: - mo status --json

struct SystemStatus: Decodable {
    var host: String?
    var uptime: String?
    var procs: Int?
    var hardware: Hardware?
    var health_score: Int?
    var health_score_msg: String?
    var cpu: CPU?
    var gpu: [GPU]?
    var memory: Memory?
    var disks: [Disk]?
    var disk_io: DiskIO?
    var network: [Net]?
    var batteries: [Battery]?
    var thermal: Thermal?
    var top_processes: [Proc]?
    var trash_size: Int64?
    var trash_approx: Bool?
    var proxy: Proxy?

    struct Hardware: Decodable {
        var model: String?
        var cpu_model: String?
        var total_ram: String?
        var disk_size: String?
        var os_version: String?
    }
    struct CPU: Decodable {
        var usage: Double?
        var per_core: [Double]?
        var load1: Double?
        var load5: Double?
        var load15: Double?
        var core_count: Int?
        var p_core_count: Int?
        var e_core_count: Int?
    }
    struct GPU: Decodable {
        var name: String?
        var usage: Double?
        var core_count: Int?
    }
    struct Memory: Decodable {
        var used: Int64?
        var total: Int64?
        var available: Int64?
        var used_percent: Double?
        var swap_used: Int64?
        var swap_total: Int64?
        var cached: Int64?
        var pressure: String?
    }
    struct Disk: Decodable, Identifiable {
        var mount: String?
        var device: String?
        var used: Int64?
        var total: Int64?
        var used_percent: Double?
        var fstype: String?
        var external: Bool?
        var purgeable: Int64?
        var id: String { (mount ?? "") + (device ?? "") }
    }
    struct DiskIO: Decodable {
        var read_rate: Double?
        var write_rate: Double?
    }
    struct Net: Decodable, Identifiable {
        var name: String?
        var rx_rate_mbs: Double?
        var tx_rate_mbs: Double?
        var ip: String?
        var id: String { name ?? UUID().uuidString }
    }
    struct Battery: Decodable {
        var percent: Double?
        var status: String?
        var time_left: String?
        var health: String?
        var cycle_count: Int?
        var capacity: Double?
    }
    struct Thermal: Decodable {
        var cpu_temp: Double?
        var battery_temp: Double?
        var fan_speed: Double?
        var system_power: Double?
    }
    struct Proc: Decodable, Identifiable {
        var pid: Int?
        var name: String?
        var command: String?
        var cpu: Double?
        var memory: Double?
        var memory_bytes: Int64?
        var id: Int { pid ?? 0 }
    }
    struct Proxy: Decodable {
        var enabled: Bool?
        var type: String?
        var host: String?
    }
}

// MARK: - mo analyze --json

struct AnalyzeResult: Decodable {
    var scan_status: String?
    var path: String?
    var overview: Bool?
    var total_size: Int64?
    var total_files: Int64?
    var entries: [AnalyzeEntry]?
    var large_files: [LargeFile]?
}

struct AnalyzeEntry: Decodable, Identifiable, Hashable {
    var scan_status: String?
    var name: String
    var path: String
    var size: Int64?
    var is_dir: Bool?
    var insight: Bool?
    var cleanable: Bool?
    var last_access: String?
    var id: String { path }
}

struct LargeFile: Decodable, Identifiable, Hashable {
    var name: String
    var path: String
    var size: Int64?
    var id: String { path }
}

// MARK: - mo uninstall --list

struct InstalledApp: Decodable, Identifiable, Hashable {
    var name: String
    var bundle_id: String?
    var source: String?
    var uninstall_name: String
    var path: String?
    var size: String?
    var id: String { (path ?? "") + uninstall_name }

    /// Parses Mole's human size ("1.09GB", "641.7MB") into bytes for sorting.
    var sizeBytes: Double {
        guard let s = size?.uppercased() else { return 0 }
        let units: [(String, Double)] = [("TB", 1e12), ("GB", 1e9), ("MB", 1e6), ("KB", 1e3), ("B", 1)]
        for (u, m) in units where s.hasSuffix(u) {
            return (Double(s.dropLast(u.count).trimmingCharacters(in: .whitespaces)) ?? 0) * m
        }
        return 0
    }
}

// MARK: - mo history --json

struct HistoryResult: Decodable {
    var logs: [String: String]?
    var sessions: [Session]?
    var deletions: [Deletion]?

    struct Session: Decodable, Identifiable {
        var command: String?
        var run_id: String?
        var started_at: String?
        var ended_at: String?
        var items: Int?
        var size: String?
        var operation_count: Int?
        var failed_tasks: Int?
        var actions: [String: Int]?
        var id: String { (started_at ?? "") + (command ?? "") + (run_id ?? "") }
    }
    struct Deletion: Decodable, Identifiable {
        var timestamp: String?
        var mode: String?
        var status: String?
        var size_kb: Double?
        var path: String?
        var id: String { (timestamp ?? "") + (path ?? "") + (status ?? "") }

        enum CodingKeys: String, CodingKey { case timestamp, mode, status, size_kb, path }
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            timestamp = try? c.decode(String.self, forKey: .timestamp)
            mode = try? c.decode(String.self, forKey: .mode)
            status = try? c.decode(String.self, forKey: .status)
            path = try? c.decode(String.self, forKey: .path)
            if let d = try? c.decode(Double.self, forKey: .size_kb) { size_kb = d }
            else if let s = try? c.decode(String.self, forKey: .size_kb) { size_kb = Double(s) }
        }
    }
}

// MARK: - ~/.config/mole/clean-list.txt

struct CleanSection: Identifiable {
    var name: String
    var items: [CleanItem]
    var id: String { name }

    static let zhNames: [String: String] = [
        "App caches": "应用缓存", "App leftovers": "已删除应用的残留", "Apple Silicon updates": "Apple 芯片更新文件",
        "Application Support": "应用支持数据", "Apps & utilities": "应用与工具", "Browsers": "浏览器",
        "Cloud & Office": "云盘与办公软件", "Developer tools": "开发工具", "Device backups & firmware": "设备备份与固件",
        "External volume": "外置磁盘", "Large files": "大文件", "Project artifacts": "项目构建产物",
        "System": "系统", "Time Machine": "时间机器", "User essentials": "用户基础项", "Virtualization": "虚拟化",
    ]
    var displayName: String { Self.zhNames[name] ?? name }
    var totalBytes: Int64 { items.reduce(0) { $0 + $1.bytes } }
}

struct CleanItem: Identifiable {
    var path: String
    var sizeText: String
    var bytes: Int64
    var id: String { path }
}

enum CleanListParser {
    static var fileURL: URL {
        URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent(".config/mole/clean-list.txt")
    }

    static func load() -> [CleanSection] {
        guard let text = try? String(contentsOf: fileURL, encoding: .utf8) else { return [] }
        var sections: [CleanSection] = []
        for raw in text.components(separatedBy: .newlines) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { continue }
            if line.hasPrefix("===") {
                let name = line.trimmingCharacters(in: CharacterSet(charactersIn: "= "))
                sections.append(CleanSection(name: name, items: []))
                continue
            }
            if sections.isEmpty { sections.append(CleanSection(name: "其他", items: [])) }
            var path = line, sizeText = ""
            if let r = line.range(of: "  # ", options: .backwards) {
                path = String(line[..<r.lowerBound])
                sizeText = String(line[r.upperBound...])
            }
            sections[sections.count - 1].items.append(
                CleanItem(path: path, sizeText: sizeText, bytes: Fmt.parseSize(sizeText)))
        }
        return sections.filter { !$0.items.isEmpty }
    }
}

// MARK: - Formatting helpers

enum Fmt {
    static func bytes(_ v: Int64?) -> String {
        guard let v else { return "—" }
        return ByteCountFormatter.string(fromByteCount: v, countStyle: .file)
    }

    static func percent(_ v: Double?) -> String {
        guard let v else { return "—" }
        return String(format: "%.0f%%", v)
    }

    static func rate(_ mbs: Double?) -> String {
        guard let mbs else { return "—" }
        if mbs < 1 { return String(format: "%.0f KB/s", mbs * 1024) }
        return String(format: "%.1f MB/s", mbs)
    }

    /// "52.8MB" -> bytes
    static func parseSize(_ s: String) -> Int64 {
        let t = s.uppercased().replacingOccurrences(of: "+", with: "").trimmingCharacters(in: .whitespaces)
        let units: [(String, Double)] = [("TB", 1e12), ("GB", 1e9), ("MB", 1e6), ("KB", 1e3), ("B", 1)]
        for (u, m) in units where t.hasSuffix(u) {
            return Int64((Double(t.dropLast(u.count).trimmingCharacters(in: .whitespaces)) ?? 0) * m)
        }
        return 0
    }

    static func shortPath(_ p: String) -> String {
        let home = NSHomeDirectory()
        return p.hasPrefix(home) ? "~" + p.dropFirst(home.count) : p
    }
}
