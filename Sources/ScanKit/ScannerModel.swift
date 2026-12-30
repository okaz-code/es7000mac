import AppKit
import SwiftUI

@MainActor
public final class ScannerModel: ObservableObject {
    public enum Connection: Equatable { case checking, ready, unavailable(String) }
    public enum Activity: Equatable { case preview, scan, saving }

    static let previewDPI = 75

    @Published public private(set) var connection: Connection = .checking
    @Published public private(set) var activity: Activity?
    @Published public private(set) var progress = 0.0
    @Published public private(set) var preview: CGImage?
    @Published public private(set) var lastSaved: URL?
    @Published public var errorMessage: String?

    @Published public var area: ScanArea = PaperSize.a4.area!
    @Published public var paper: PaperSize = .a4 {
        didSet { if let preset = paper.area { area = preset } }
    }
    @Published public var fileName = ""
    @Published public var mode: ColorMode { didSet { defaults.set(mode.rawValue, forKey: "mode") } }
    @Published public var dpi: Int { didSet { defaults.set(dpi, forKey: "dpi") } }
    @Published public var format: OutputFormat { didSet { defaults.set(format.rawValue, forKey: "format") } }
    @Published public var folder: URL { didSet { defaults.set(folder.path, forKey: "folder") } }

    private let scanner: Scanimage
    private let defaults: UserDefaults
    private var job: Task<Void, Never>?

    public init(configDirectory: URL, defaults: UserDefaults = .standard) {
        scanner = Scanimage(configDirectory: configDirectory)
        self.defaults = defaults
        mode = defaults.string(forKey: "mode").flatMap(ColorMode.init) ?? .color
        let savedDPI = defaults.integer(forKey: "dpi")
        dpi = ScanRequest.resolutions.contains(savedDPI) ? savedDPI : 300
        format = defaults.string(forKey: "format").flatMap(OutputFormat.init) ?? .pdf
        folder = defaults.string(forKey: "folder").map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.urls(for: .picturesDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("スキャン")
    }

    public var isBusy: Bool { activity != nil }
    public var request: ScanRequest { ScanRequest(mode: mode, dpi: dpi, area: area) }

    /// 画面で範囲を動かしたとき。用紙の選択は「自由選択」になる。
    func select(_ newArea: ScanArea) {
        paper = .custom
        area = newArea.clamped()
    }

    public func checkConnection() async {
        guard !isBusy else { return }
        connection = .checking
        do {
            _ = try await scanner.findDevice()
            connection = .ready
        } catch {
            connection = .unavailable(error.localizedDescription)
        }
    }

    public func startPreview() {
        start(.preview) { [self] file in
            try await scan(ScanRequest(mode: .color, dpi: Self.previewDPI, area: .fullBed), to: file)
            preview = try ImageExporter.loadDetached(file)
        }
    }

    public func startScan() {
        let request = self.request, format = self.format, folder = self.folder
        let trimmed = fileName.trimmingCharacters(in: .whitespaces)
        let name = trimmed.isEmpty ? Self.defaultName() : trimmed
        start(.scan) { [self] file in
            // 保存できない場所なら、1 分以上かかる読み取りの前に分かるようにする。
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            guard FileManager.default.isWritableFile(atPath: folder.path) else {
                throw ScanError.failed("保存先に書き込めません: \(folder.path)")
            }
            try await scan(request, to: file)
            activity = .saving
            lastSaved = try await Task.detached(priority: .userInitiated) {
                let url = ImageExporter.availableURL(in: folder, name: name, format: format)
                try ImageExporter.export(file, to: url, format: format, dpi: request.dpi)
                return url
            }.value
        }
    }

    public func cancel() { scanner.cancel() }

    /// 動いている処理が終わるまで待つ（終了時とテスト用）。
    public func waitUntilIdle() async { await job?.value }

    private func scan(_ request: ScanRequest, to file: URL) async throws {
        try await scanner.scan(request, to: file) { value in
            Task { @MainActor [weak self] in self?.progress = value }
        }
        connection = .ready
    }

    private func start(_ kind: Activity, _ work: @escaping @MainActor (URL) async throws -> Void) {
        guard !isBusy else { return }
        activity = kind
        progress = 0
        errorMessage = nil
        lastSaved = nil
        job = Task {
            let file = FileManager.default.temporaryDirectory
                .appendingPathComponent("es7000h-\(UUID().uuidString).tif")
            defer { try? FileManager.default.removeItem(at: file); activity = nil }
            do {
                try await work(file)
            } catch ScanError.cancelled {
                // 利用者が止めたので、エラーとして出さない。
            } catch {
                errorMessage = error.localizedDescription
                if let scan = error as? ScanError, scan == .noScanner || scan == .toolMissing {
                    connection = .unavailable(scan.localizedDescription)
                }
            }
        }
    }

    static func defaultName(_ date: Date = Date()) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd HHmmss"
        return "スキャン " + f.string(from: date)
    }
}
