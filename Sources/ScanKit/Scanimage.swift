import Foundation

public enum ScanError: LocalizedError, Equatable {
    case toolMissing
    case noScanner
    case cancelled
    case failed(String)

    public var errorDescription: String? {
        switch self {
        case .toolMissing:
            return "SANE（scanimage）が見つかりません。ターミナルで「brew install sane-backends」を実行してください。"
        case .noScanner:
            return "ES-7000Hが見つかりません。電源とUSBケーブルを確認してください。"
        case .cancelled:
            return "読み取りを中止しました。"
        case .failed(let detail):
            let busy = detail.localizedCaseInsensitiveContains("busy") || detail.contains("Access")
            return busy
                ? "スキャナを使用中です。「イメージキャプチャ」などを終了してから、もう一度試してください。\n\(detail)"
                : "読み取りに失敗しました。\n\(detail)"
        }
    }
}

/// Homebrew の scanimage を子プロセスとして動かす。スキャナは 1 台なので同時に 1 つだけ。
public final class Scanimage: @unchecked Sendable {
    private let configDirectory: URL
    private let lock = NSLock()
    private var current: Process?
    private var cancelRequested = false

    public init(configDirectory: URL) { self.configDirectory = configDirectory }

    public static var toolURL: URL? {
        ["/opt/homebrew/bin/scanimage", "/usr/local/bin/scanimage"]
            .first { FileManager.default.isExecutableFile(atPath: $0) }
            .map { URL(fileURLWithPath: $0) }
    }

    /// SANE のデバイス名。つなぎ直すと変わるので、読み取りのたびに調べる。
    public func findDevice() async throws -> String {
        lock.withLock { cancelRequested = false }
        return try await locate()
    }

    private func locate() async throws -> String {
        let out = try await run(["-f", "%d%n"], onProgress: { _ in })
        guard let device = out.split(separator: "\n").first(where: { $0.hasPrefix("epson2:") }) else {
            throw ScanError.noScanner
        }
        return String(device)
    }

    public func scan(_ request: ScanRequest, to output: URL,
                     onProgress: @escaping @Sendable (Double) -> Void) async throws {
        lock.withLock { cancelRequested = false }
        let device = try await locate()
        _ = try await run(request.arguments(device: device, output: output), onProgress: onProgress)
        guard FileManager.default.fileExists(atPath: output.path) else {
            throw ScanError.failed("画像が出力されませんでした。")
        }
    }

    /// SIGINT で止める。scanimage がスキャナに中止を伝えてから終わる。
    /// 2 度送ると後始末なしで落ちるので、1 回だけ送る。
    public func cancel() {
        lock.withLock {
            guard !cancelRequested else { return }
            cancelRequested = true
            current?.interrupt()
        }
    }

    private func run(_ arguments: [String],
                     onProgress: @escaping @Sendable (Double) -> Void) async throws -> String {
        guard let tool = Self.toolURL else { throw ScanError.toolMissing }
        return try await withCheckedThrowingContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                continuation.resume(with: Result { try self.runBlocking(tool, arguments, onProgress) })
            }
        }
    }

    private func runBlocking(_ tool: URL, _ arguments: [String],
                             _ onProgress: @Sendable (Double) -> Void) throws -> String {
        let process = Process()
        process.executableURL = tool
        process.arguments = arguments
        var environment = ProcessInfo.processInfo.environment
        environment["SANE_CONFIG_DIR"] = configDirectory.path
        environment["LC_ALL"] = "C"
        process.environment = environment
        let stdout = Pipe(), stderr = Pipe()
        process.standardOutput = stdout
        process.standardError = stderr

        try lock.withLock {
            if cancelRequested { throw ScanError.cancelled }
            try process.run()
            current = process
        }

        // 標準出力はデバイス名の数十バイトだけなので、標準エラーを読み切ってから読めば詰まらない。
        var parser = ProgressParser()
        while case let data = stderr.fileHandleForReading.availableData, !data.isEmpty {
            if let progress = parser.feed(data) { onProgress(progress) }
        }
        let output = stdout.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        let cancelled = lock.withLock { () -> Bool in
            current = nil
            return cancelRequested
        }
        if cancelled { throw ScanError.cancelled }
        guard process.terminationStatus == 0 else {
            throw ScanError.failed(parser.finish())
        }
        return String(decoding: output, as: UTF8.self)
    }
}

/// scanimage -p の標準エラー（CR 区切りの "Progress: 12.3%" とメッセージ）を読む。
struct ProgressParser {
    private var pending = Data()
    private(set) var messages: [String] = []

    /// 新しい進捗（0...1）があれば返す。
    mutating func feed(_ data: Data) -> Double? {
        pending.append(data)
        var latest: Double?
        while let end = pending.firstIndex(where: { $0 == 0x0D || $0 == 0x0A }) {
            let line = String(decoding: pending[pending.startIndex..<end], as: UTF8.self)
            pending = Data(pending[pending.index(after: end)...])
            latest = consume(line) ?? latest
        }
        return latest
    }

    mutating func finish() -> String {
        _ = consume(String(decoding: pending, as: UTF8.self))
        pending = Data()
        return messages.suffix(3).joined(separator: "\n")
    }

    private mutating func consume(_ raw: String) -> Double? {
        let line = raw.trimmingCharacters(in: .whitespaces)
        if line.hasPrefix("Progress: "), line.hasSuffix("%"),
           let percent = Double(line.dropFirst(10).dropLast()) {
            return min(max(percent / 100, 0), 1)
        }
        // 範囲の丸めの通知は失敗の理由ではない。
        if !line.isEmpty, !line.contains("rounded value") { messages.append(line) }
        return nil
    }
}
