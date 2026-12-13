import SwiftUI
import Darwin

@MainActor
final class QuotaStore: ObservableObject {
    @Published private(set) var sample: QuotaSample?
    @Published private(set) var now = Date()
    @Published private(set) var status: String?

    private let cacheKey = "lastCodexQuota"
    private var receivedThisRun = false
    private var retryAfter: TimeInterval = 0
    private var heartbeat: Timer?
    private var process: Process?
    private var input: FileHandle?
    private var output: FileHandle?
    private var buffer = Data()
    private var nextID = 0
    private var pending: (id: Int, initialize: Bool, startedAt: TimeInterval)?
    private var initialized = false
    private var discardPendingRead = false

    init() {
        if let data = UserDefaults.standard.data(forKey: cacheKey) {
            sample = try? JSONDecoder().decode(QuotaSample.self, from: data)
        }
        status = "正在读取 Codex 额度…"
    }

    func start() {
        let timer = Timer(timeInterval: 3, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        RunLoop.main.add(timer, forMode: .common)
        heartbeat = timer
        refresh()
    }

    func stop() {
        heartbeat?.invalidate()
        heartbeat = nil
        disconnect()
    }

    func meter(_ period: QuotaPeriod) -> QuotaMeter {
        let window = sample?[period]
        let expired = window?.resetDate.map { $0 <= now } ?? false
        let old = sample.map { now.timeIntervalSince($0.receivedAt) > 15 } ?? true
        return QuotaMeter(period: period, window: window, now: now,
                          isStale: !receivedThisRun || status != nil || expired || old)
    }

    private func refresh() {
        now = Date()
        let uptime = ProcessInfo.processInfo.systemUptime
        if let pending {
            if uptime - pending.startedAt >= 12 {
                connectionFailed("Codex 响应超时，正在重试。")
            }
            return
        }
        guard uptime >= retryAfter else { return }
        if process == nil {
            connect()
        } else if initialized {
            request("account/rateLimits/read")
        }
    }

    private func connect() {
        guard let executable = findCodex() else {
            status = "找不到 Codex CLI。请安装 Codex CLI，或把 ChatGPT 放到「应用程序」。"
            return
        }
        let process = Process()
        let stdin = Pipe()
        let stdout = Pipe()
        let reader = stdout.fileHandleForReading
        let writer = stdin.fileHandleForWriting
        _ = fcntl(writer.fileDescriptor, F_SETNOSIGPIPE, 1)
        process.executableURL = executable
        process.arguments = ["app-server", "--listen", "stdio://"]
        process.currentDirectoryURL = FileManager.default.homeDirectoryForCurrentUser
        process.standardInput = stdin
        process.standardOutput = stdout
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            status = "无法启动 Codex CLI。"
            return
        }
        self.process = process
        input = writer
        output = reader
        reader.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            if data.isEmpty { handle.readabilityHandler = nil }
            DispatchQueue.main.async {
                guard let self, self.output === handle else { return }
                self.receive(data)
            }
        }
        request("initialize", params: [
            "clientInfo": ["name": "gpt_quota_bar", "title": "GPT Quota Bar", "version": "1.0"]
        ], initialize: true)
    }

    private func findCodex() -> URL? {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let path = ProcessInfo.processInfo.environment["PATH"] ?? ""
        let candidates = path.split(separator: ":").map(String.init)
            + ["/opt/homebrew/bin", "/usr/local/bin", home.appendingPathComponent(".local/bin").path]
        let cliPaths = candidates.filter { $0.hasPrefix("/") }
            .map { URL(fileURLWithPath: $0).appendingPathComponent("codex") }
        let bundledPath = "ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex"
        let applications = [URL(fileURLWithPath: "/Applications"), home.appendingPathComponent("Applications")]
        let bundled = applications.map { $0.appendingPathComponent(bundledPath) }
        return (cliPaths + bundled).first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }

    private func request(_ method: String, params: [String: Any]? = nil, initialize: Bool = false) {
        nextID += 1
        pending = (nextID, initialize, ProcessInfo.processInfo.systemUptime)
        var message: [String: Any] = ["id": nextID, "method": method]
        if let params { message["params"] = params }
        send(message)
    }

    private func send(_ message: [String: Any]) {
        do {
            var line = try JSONSerialization.data(withJSONObject: message)
            line.append(0x0A)
            try input?.write(contentsOf: line)
        } catch {
            connectionFailed("与 Codex 的连接中断，正在重试。")
        }
    }

    private func receive(_ data: Data) {
        guard !data.isEmpty else {
            connectionFailed("Codex 服务已退出。请确认 Codex CLI 可以运行。")
            return
        }
        buffer.append(data)
        while let newline = buffer.firstIndex(of: 0x0A) {
            let line = Data(buffer[..<newline])
            buffer.removeSubrange(...newline)
            handle(line)
        }
        if buffer.count > 1_048_576 {
            connectionFailed("Codex 返回的数据无法读取。")
        }
    }

    private func handle(_ line: Data) {
        guard let message = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else { return }
        if message["method"] as? String == "account/updated" {
            clearSample()
            discardPendingRead = pending?.initialize == false
            status = "正在读取当前账号的额度…"
            return
        }
        if let method = message["method"] as? String, let id = message["id"] {
            send(["id": id, "error": ["code": -32601, "message": "Unsupported request: " + method]])
            return
        }
        guard let pending, message["id"] as? Int == pending.id else { return }
        self.pending = nil
        if let error = message["error"] as? [String: Any] {
            handleError(error["message"] as? String ?? "", duringInitialization: pending.initialize)
            discardPendingRead = false
            return
        }
        if pending.initialize {
            guard message["result"] is [String: Any] else {
                connectionFailed("Codex 初始化失败。")
                return
            }
            send(["method": "initialized"])
            guard process != nil else { return }
            initialized = true
            request("account/rateLimits/read")
            return
        }
        if discardPendingRead {
            discardPendingRead = false
            return
        }
        guard let result = message["result"] as? [String: Any],
              let data = try? JSONSerialization.data(withJSONObject: result),
              let response = try? JSONDecoder().decode(RateLimitResponse.self, from: data) else {
            status = "无法读取 Codex 返回的额度数据。"
            return
        }
        let received = Date()
        let newSample = response.sample(at: received)
        now = received
        receivedThisRun = true
        sample = newSample
        status = nil
        if let encoded = try? JSONEncoder().encode(newSample) {
            UserDefaults.standard.set(encoded, forKey: cacheKey)
        }
    }

    private func handleError(_ message: String, duringInitialization: Bool) {
        let message = message.lowercased()
        if duringInitialization || message.contains("method not found") {
            connectionFailed("Codex CLI 不支持额度查询或初始化失败。请更新 Codex。")
            retryAfter = ProcessInfo.processInfo.systemUptime + 30
        } else if message.contains("429") || message.contains("too many requests") {
            status = "额度查询过于频繁，60 秒后重试。"
            retryAfter = ProcessInfo.processInfo.systemUptime + 60
        } else if message.contains("authentication required") || message.contains("not logged in")
                    || message.contains("401") {
            clearSample()
            status = "请在终端运行 codex login，使用 ChatGPT 账号登录。"
            // Restart after login so the helper reads the updated credentials.
            disconnect()
            retryAfter = ProcessInfo.processInfo.systemUptime + 15
        } else {
            status = "Codex 额度暂时无法读取，正在重试。"
        }
    }

    private func clearSample() {
        receivedThisRun = false
        sample = nil
        UserDefaults.standard.removeObject(forKey: cacheKey)
    }

    private func connectionFailed(_ message: String) {
        status = message
        disconnect()
    }

    private func disconnect() {
        output?.readabilityHandler = nil
        try? input?.close()
        if process?.isRunning == true { process?.terminate() }
        process = nil
        input = nil
        output = nil
        initialized = false
        pending = nil
        discardPendingRead = false
        buffer = Data()
    }
}
