import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

public enum OutputFormat: String, CaseIterable, Identifiable, Sendable {
    case pdf = "PDF", png = "PNG", jpeg = "JPEG", tiff = "TIFF"
    public var id: String { rawValue }
    public var fileExtension: String {
        switch self {
        case .pdf: return "pdf"
        case .png: return "png"
        case .jpeg: return "jpg"
        case .tiff: return "tif"
        }
    }
}

public enum ImageExporter {
    static let jpegQuality = 0.9

    /// 一時ファイルを消したあとも表示できるように、画素をメモリに展開して返す。
    public static func loadDetached(_ url: URL) throws -> CGImage {
        let image = try load(url)
        guard let context = CGContext(data: nil, width: image.width, height: image.height,
                                      bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else {
            throw ScanError.failed("画像を読み込めませんでした。")
        }
        let assigned = image.colorSpace?.model == .rgb
            ? image.copy(colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!) ?? image : image
        context.draw(assigned, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        guard let copy = context.makeImage() else { throw ScanError.failed("画像を読み込めませんでした。") }
        return copy
    }

    static func load(_ url: URL) throws -> CGImage {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw ScanError.failed("画像を読み込めませんでした。")
        }
        return image
    }

    /// scanimage の TIFF を、解像度の情報を付けて目的の形式で書き出す。
    public static func export(_ source: URL, to destination: URL, format: OutputFormat, dpi: Int) throws {
        let raw = try load(source)
        // 出力にはカラープロファイルが付かないので sRGB とみなす。
        let image = raw.colorSpace?.model == .rgb
            ? raw.copy(colorSpace: CGColorSpace(name: CGColorSpace.sRGB)!) ?? raw : raw
        // 途中で失敗しても、壊れたファイルを保存先に残さない。
        let partial = destination.deletingLastPathComponent()
            .appendingPathComponent(".\(UUID().uuidString).part")
        defer { try? FileManager.default.removeItem(at: partial) }
        switch format {
        case .pdf: try writePDF(image, to: partial, dpi: dpi)
        case .png: try write(image, to: partial, type: .png, dpi: dpi)
        case .jpeg: try write(image, to: partial, type: .jpeg, dpi: dpi)
        case .tiff: try write(image, to: partial, type: .tiff, dpi: dpi)
        }
        try FileManager.default.moveItem(at: partial, to: destination)
    }

    /// 同じ名前があれば「名前 2」のように番号を付ける。既存のファイルは上書きしない。
    public static func availableURL(in folder: URL, name: String, format: OutputFormat) -> URL {
        let base = name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        var url = folder.appendingPathComponent("\(base).\(format.fileExtension)")
        var n = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = folder.appendingPathComponent("\(base) \(n).\(format.fileExtension)")
            n += 1
        }
        return url
    }

    private static func properties(dpi: Int, type: UTType) -> CFDictionary {
        var p: [CFString: Any] = [kCGImagePropertyDPIWidth: dpi, kCGImagePropertyDPIHeight: dpi]
        if type == .jpeg { p[kCGImageDestinationLossyCompressionQuality] = jpegQuality }
        if type == .tiff { p[kCGImagePropertyTIFFDictionary] = [kCGImagePropertyTIFFCompression: 5] } // LZW
        return p as CFDictionary
    }

    private static func write(_ image: CGImage, to url: URL, type: UTType, dpi: Int) throws {
        guard let out = CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil) else {
            throw ScanError.failed("保存先に書き込めませんでした。")
        }
        CGImageDestinationAddImage(out, image, properties(dpi: dpi, type: type))
        guard CGImageDestinationFinalize(out) else { throw ScanError.failed("画像を保存できませんでした。") }
    }

    private static func writePDF(_ image: CGImage, to url: URL, dpi: Int) throws {
        // カラーとグレーは JPEG にしてから載せる（A3・600dpi が 200MB 超になるのを防ぐ）。
        var page = image
        if image.bitsPerPixel > 1 {
            let data = NSMutableData()
            guard let out = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil) else {
                throw ScanError.failed("PDFを作れませんでした。")
            }
            CGImageDestinationAddImage(out, image, properties(dpi: dpi, type: .jpeg))
            guard CGImageDestinationFinalize(out), let provider = CGDataProvider(data: data),
                  let jpeg = CGImage(jpegDataProviderSource: provider, decode: nil,
                                     shouldInterpolate: true, intent: .defaultIntent) else {
                throw ScanError.failed("PDFを作れませんでした。")
            }
            page = jpeg
        }
        var box = CGRect(x: 0, y: 0, width: Double(image.width) / Double(dpi) * 72,
                         height: Double(image.height) / Double(dpi) * 72)
        guard let context = CGContext(url as CFURL, mediaBox: &box, nil) else {
            throw ScanError.failed("保存先に書き込めませんでした。")
        }
        context.beginPDFPage(nil)
        context.draw(page, in: box)
        context.endPDFPage()
        context.closePDF()
    }
}
