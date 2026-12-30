// 使い方: SmokeTest <sane.d のパス> <出力フォルダ> [--hardware]
import AppKit
import PDFKit
@testable import ScanKit
import SwiftUI

var failures = 0
func check(_ ok: Bool, _ what: String) {
    print(ok ? "ok   " : "FAIL ", what)
    if !ok { failures += 1 }
}

/// 中央付近の画素のうち、白でないものの割合
func inkRatio(_ image: CGImage) -> Double {
    let n = 64
    let c = CGContext(data: nil, width: n, height: n, bitsPerComponent: 8, bytesPerRow: n * 4,
                      space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    c.setFillColor(.white); c.fill(CGRect(x: 0, y: 0, width: n, height: n))
    c.draw(image, in: CGRect(x: 0, y: 0, width: n, height: n))
    let p = c.data!.assumingMemoryBound(to: UInt8.self)
    return Double((0..<n * n).filter { p[$0 * 4 + 1] < 230 }.count) / Double(n * n)
}

@MainActor func snapshot(_ model: ScannerModel, _ url: URL) async {
    let view = NSHostingView(rootView: ContentView(model: model))
    let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 960, height: 820),
                          styleMask: [.titled], backing: .buffered, defer: false)
    window.contentView = view
    window.appearance = NSAppearance(named: .aqua)
    try? await Task.sleep(for: .milliseconds(900))
    view.layoutSubtreeIfNeeded()
    let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds)!
    view.cacheDisplay(in: view.bounds, to: rep)
    try? rep.representation(using: .png, properties: [:])!.write(to: url)
}

@MainActor func offline(_ out: URL) throws {
    var parser = ProgressParser()
    check(parser.feed(Data("scanimage: rounded value of br-y\nProgress: 12.".utf8)) == nil, "進捗: 途中で切れた行は保留")
    check(parser.feed(Data("5%\rProgress: 40.0%\r".utf8)) == 0.4, "進捗: 最新の値")
    _ = parser.feed(Data("scanimage: open failed".utf8))
    check(parser.finish() == "scanimage: open failed", "エラー文だけを残す")

    let drawn = ScanArea.spanning(CGPoint(x: 200, y: 300), CGPoint(x: -20, y: 100))
    check(drawn == ScanArea(x: 0, y: 100, width: 200, height: 200), "逆向きのドラッグと、はみ出し")
    check(ScanArea(x: 280, y: 0, width: 210, height: 297).clamped().x == Bed.width - 210, "移動は原稿台の中まで")
    check(PaperSize.allCases.compactMap(\.area).allSatisfy { $0.clamped() == $0 }, "用紙はすべて原稿台に収まる")

    // 210x297mm 相当の合成画像を各形式へ書き出す
    let w = 827, h = 1169
    let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    ctx.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1)); ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
    let src = out.appendingPathComponent("synthetic.tif")
    let d = CGImageDestinationCreateWithURL(src as CFURL, "public.tiff" as CFString, 1, nil)!
    CGImageDestinationAddImage(d, ctx.makeImage()!, nil); CGImageDestinationFinalize(d)
    for f in OutputFormat.allCases {
        let url = ImageExporter.availableURL(in: out, name: "a/b", format: f)
        try ImageExporter.export(src, to: url, format: f, dpi: 100)
        verify(url, f, width: w, height: h, dpi: 100)
        check(ImageExporter.availableURL(in: out, name: "a/b", format: f) != url, "\(f.rawValue): 同名を上書きしない")
    }
    let kept = try ImageExporter.loadDetached(src)
    try FileManager.default.removeItem(at: src)
    check(inkRatio(kept) > 0.99, "プレビュー画像は元ファイルを消しても残る")
}

func verify(_ url: URL, _ f: OutputFormat, width: Int, height: Int, dpi: Int) {
    if f == .pdf {
        let box = PDFDocument(url: url)?.page(at: 0)?.bounds(for: .mediaBox) ?? .zero
        check(abs(box.width - Double(width) / Double(dpi) * 72) < 0.5
            && abs(box.height - Double(height) / Double(dpi) * 72) < 0.5, "PDF: 実寸 \(box.size)")
        return
    }
    let s = CGImageSourceCreateWithURL(url as CFURL, nil)!
    let p = CGImageSourceCopyPropertiesAtIndex(s, 0, nil) as! [CFString: Any]
    let d = (p[kCGImagePropertyDPIWidth] as? Double) ?? 0
    check(p[kCGImagePropertyPixelWidth] as? Int == width && p[kCGImagePropertyPixelHeight] as? Int == height
        && abs(d - Double(dpi)) < 0.5, "\(f.rawValue): \(width)x\(height) \(d)dpi")
}

@MainActor func hardware(_ model: ScannerModel, _ out: URL) async {
    await model.checkConnection()
    check(model.connection == .ready, "スキャナを検出: \(model.connection)")

    model.startPreview(); await model.waitUntilIdle()
    check(model.preview?.width ?? 0 > 860 && model.preview?.height ?? 0 > 1260, "プレビュー \(model.errorMessage ?? "")")
    check(model.preview.map(inkRatio) ?? 0 > 0.2, "プレビューに原稿が写っている（原稿を載せて実行）")
    model.paper = .a4
    await snapshot(model, out.appendingPathComponent("ui-preview.png"))

    // 中止: 読み取りが始まってから止め、直後に次のスキャンが通ること
    model.dpi = 300; model.format = .png
    model.startScan()
    for _ in 0..<150 where model.progress == 0 && model.isBusy { try? await Task.sleep(for: .milliseconds(100)) }
    let began = model.progress > 0
    await snapshot(model, out.appendingPathComponent("ui-scanning.png"))
    model.cancel(); await model.waitUntilIdle()
    check(began && model.lastSaved == nil && model.errorMessage == nil, "読み取り中に中止")

    for (mode, format) in [(ColorMode.color, OutputFormat.pdf), (.gray, .jpeg), (.lineart, .pdf)] {
        model.mode = mode; model.format = format; model.dpi = 200
        model.select(ScanArea(x: 10, y: 172, width: 100, height: 40))
        model.startScan(); await model.waitUntilIdle()
        guard let url = model.lastSaved else { check(false, "\(mode.label): \(model.errorMessage ?? "?")"); continue }
        check(true, "\(mode.label) → \(url.lastPathComponent)")
        if format == .pdf {
            let b = PDFDocument(url: url)!.page(at: 0)!.bounds(for: .mediaBox)
            check(abs(b.width / 72 * 25.4 - 100) < 1.5 && abs(b.height / 72 * 25.4 - 40) < 1.5, "PDFの実寸が約100x40mm")
        }
    }
    await snapshot(model, out.appendingPathComponent("ui-saved.png"))
}

let args = CommandLine.arguments
let out = URL(fileURLWithPath: args[2])
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
_ = NSApplication.shared
let suite = "es7000h-smoke-\(UUID().uuidString)"
let defaults = UserDefaults(suiteName: suite)!
let model = MainActor.assumeIsolated {
    let m = ScannerModel(configDirectory: URL(fileURLWithPath: args[1]), defaults: defaults)
    m.folder = out
    return m
}
Task { @MainActor in
    do { try offline(out) } catch { check(false, "\(error)") }
    if args.contains("--hardware") { await hardware(model, out) }
    defaults.removePersistentDomain(forName: suite)
    print(failures == 0 ? "ALL OK" : "\(failures) FAILED")
    exit(failures == 0 ? 0 : 1)
}
NSApplication.shared.run()
