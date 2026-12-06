import AppKit
import Foundation

/// Thin wrapper around the open-source `mo` command line tool.
/// Everything the GUI does goes through the documented, non-interactive CLI surfaces
/// (`--json`, `--dry-run`, `--list`, `--yes`). Interactive steps are handed to Terminal.
enum MoleCLI {
    static let searchPaths: [String] = [
        NSHomeDirectory() + "/.local/bin",
        "/opt/homebrew/bin",
        "/usr/local/bin",
        "/run/current-system/sw/bin",
        NSHomeDirectory() + "/.nix-profile/bin",
    ]

    static var executableURL: URL? {
        for dir in searchPaths {
            let path = dir + "/mo"
            if FileManager.default.isExecutableFile(atPath: path) { return URL(fileURLWithPath: path) }
        }
        return nil
    }

    static var isInstalled: Bool { executableURL != nil }

    static var environment: [String: String] {
        var env = ProcessInfo.processInfo.environment
        let extra = searchPaths + ["/usr/bin", "/bin", "/usr/sbin", "/sbin"]
        env["PATH"] = (extra + [env["PATH"] ?? ""]).joined(separator: ":")
        env["TERM"] = "dumb"
        env["NO_COLOR"] = "1"
        return env
    }

    static func makeProcess(_ args: [String]) throws -> Process {
        guard let exe = executableURL else { throw MoleError.notInstalled }
        let p = Process()
        p.executableURL = exe
        p.arguments = args
        p.environment = environment
        p.currentDirectoryURL = URL(fileURLWithPath: NSHomeDirectory())
        p.standardInput = FileHandle.nullDevice
        return p
    }

    /// Runs `mo` to completion and returns stdout.
    static func run(_ args: [String]) async throws -> Data {
        let p = try makeProcess(args)
        let out = Pipe(), err = Pipe()
        p.standardOutput = out
        p.standardError = err
        return try await withCheckedThrowingContinuation { cont in
            let box = DataBox()
            out.fileHandleForReading.readabilityHandler = { h in
                box.append(h.availableData)
            }
            p.terminationHandler = { proc in
                out.fileHandleForReading.readabilityHandler = nil
                box.append(out.fileHandleForReading.readDataToEndOfFile())
                let result = box.value
                if result.isEmpty && proc.terminationStatus != 0 {
                    let e = String(data: err.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
                    cont.resume(throwing: MoleError.failed(stripANSI(e).trimmingCharacters(in: .whitespacesAndNewlines)))
                } else {
                    cont.resume(returning: result)
                }
            }
            do { try p.run() } catch { cont.resume(throwing: error) }
        }
    }

    static func runJSON<T: Decodable>(_ type: T.Type, _ args: [String]) async throws -> T {
        let data = try await run(args)
        // Some commands print a banner before JSON; decode from the first '{' or '['.
        var slice = data
        if let idx = data.firstIndex(where: { $0 == UInt8(ascii: "{") || $0 == UInt8(ascii: "[") }) {
            slice = data[idx...]
        }
        do {
            return try JSONDecoder().decode(T.self, from: slice)
        } catch {
            throw MoleError.failed("无法解析 mo 输出：\(error.localizedDescription)")
        }
    }

    // MARK: Terminal hand-off

    /// Opens Terminal.app and runs `mo <args>` there, for steps that need a real terminal
    /// (interactive selection, confirmation prompts, administrator password).
    static func openInTerminal(_ args: [String]) {
        let exe = executableURL?.path ?? "mo"
        let quoted = ([exe] + args).map(shellQuote).joined(separator: " ")
        let script = """
        #!/bin/zsh
        export PATH="\(searchPaths.joined(separator: ":")):$PATH"
        clear
        echo "▶ mo \(args.joined(separator: " "))"
        echo
        \(quoted)
        echo
        echo "完成。可以关闭此窗口。"
        """
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("burrow-\(UUID().uuidString.prefix(8)).command")
        do {
            try script.write(to: url, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: url.path)
            NSWorkspace.shared.open(url)
        } catch {
            NSSound.beep()
        }
    }

    static func shellQuote(_ s: String) -> String {
        if s.range(of: "^[A-Za-z0-9_./=:-]+$", options: .regularExpression) != nil { return s }
        return "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    static func stripANSI(_ s: String) -> String {
        s.replacingOccurrences(of: "\u{1B}\\[[0-9;?]*[ -/]*[@-~]", with: "", options: .regularExpression)
            .replacingOccurrences(of: "\u{1B}\\][^\u{07}]*\u{07}", with: "", options: .regularExpression)
            .replacingOccurrences(of: "\u{1B}[()][A-Za-z0-9]", with: "", options: .regularExpression)
    }
}

private final class DataBox: @unchecked Sendable {
    private var data = Data()
    private let lock = NSLock()
    func append(_ d: Data) { lock.lock(); data.append(d); lock.unlock() }
    var value: Data { lock.lock(); defer { lock.unlock() }; return data }
}

enum MoleError: LocalizedError {
    case notInstalled
    case failed(String)
    var errorDescription: String? {
        switch self {
        case .notInstalled: return "没有找到 mo 命令。请先安装 Mole 命令行工具。"
        case .failed(let m): return m.isEmpty ? "mo 命令执行失败" : m
        }
    }
}

/// Streams the text output of a long-running `mo` command line by line.
@MainActor
final class CommandRunner: ObservableObject {
    @Published private(set) var lines: [String] = []
    @Published private(set) var isRunning = false
    @Published private(set) var exitCode: Int32?
    @Published private(set) var lastArgs: [String] = []
    private var process: Process?
    private var buffer = ""

    var output: String { lines.joined(separator: "\n") }
    var succeeded: Bool { exitCode == 0 }

    func start(_ args: [String], onFinish: ((CommandRunner) -> Void)? = nil) {
        guard !isRunning else { return }
        lines = []
        buffer = ""
        exitCode = nil
        lastArgs = args
        let p: Process
        do { p = try MoleCLI.makeProcess(args) } catch {
            lines = [error.localizedDescription]
            exitCode = -1
            return
        }
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        pipe.fileHandleForReading.readabilityHandler = { [weak self] h in
            let data = h.availableData
            guard !data.isEmpty, let s = String(data: data, encoding: .utf8) else { return }
            Task { @MainActor in self?.append(s) }
        }
        p.terminationHandler = { [weak self] proc in
            pipe.fileHandleForReading.readabilityHandler = nil
            let rest = pipe.fileHandleForReading.readDataToEndOfFile()
            let tail = String(data: rest, encoding: .utf8) ?? ""
            Task { @MainActor in
                guard let self else { return }
                self.append(tail)
                self.flush()
                self.isRunning = false
                self.exitCode = proc.terminationStatus
                self.process = nil
                onFinish?(self)
            }
        }
        do {
            try p.run()
            process = p
            isRunning = true
        } catch {
            lines = [error.localizedDescription]
            exitCode = -1
        }
    }

    func cancel() {
        process?.interrupt()
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            if let p = self?.process, p.isRunning { p.terminate() }
        }
    }

    func reset() {
        guard !isRunning else { return }
        lines = []
        exitCode = nil
    }

    private func append(_ s: String) {
        buffer += MoleCLI.stripANSI(s)
        while let nl = buffer.firstIndex(of: "\n") {
            var line = String(buffer[..<nl])
            buffer = String(buffer[buffer.index(after: nl)...])
            if let cr = line.lastIndex(of: "\r") { line = String(line[line.index(after: cr)...]) }
            lines.append(line)
        }
    }

    private func flush() {
        if !buffer.isEmpty { lines.append(buffer); buffer = "" }
    }
}
