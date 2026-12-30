import CoreGraphics
import Foundation

/// 原稿台の寸法（mm）。SANE が ES-7000H について返す最大範囲。
public enum Bed {
    public static let width = 297.18
    public static let height = 431.8
    public static let minimumSide = 5.0
}

/// 読み取り範囲（mm、原稿台の左上が原点）。
public struct ScanArea: Equatable, Sendable {
    public var x, y, width, height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x; self.y = y; self.width = width; self.height = height
    }

    public static let fullBed = ScanArea(x: 0, y: 0, width: Bed.width, height: Bed.height)

    /// 原稿台に収まるように大きさと位置を直す。
    public func clamped() -> ScanArea {
        let w = min(max(width, Bed.minimumSide), Bed.width)
        let h = min(max(height, Bed.minimumSide), Bed.height)
        return ScanArea(x: min(max(x, 0), Bed.width - w), y: min(max(y, 0), Bed.height - h),
                        width: w, height: h)
    }

    /// 2 点を対角とする範囲。原稿台の外の点は端に寄せる。
    public static func spanning(_ a: CGPoint, _ b: CGPoint) -> ScanArea {
        func cx(_ v: CGFloat) -> Double { min(max(Double(v), 0), Bed.width) }
        func cy(_ v: CGFloat) -> Double { min(max(Double(v), 0), Bed.height) }
        return ScanArea(x: min(cx(a.x), cx(b.x)), y: min(cy(a.y), cy(b.y)),
                        width: abs(cx(a.x) - cx(b.x)), height: abs(cy(a.y) - cy(b.y))).clamped()
    }
}

public enum PaperSize: String, CaseIterable, Identifiable, Sendable {
    case fullBed = "原稿台全面"
    case a3 = "A3"
    case b4 = "B4"
    case a4 = "A4 縦"
    case a4Landscape = "A4 横"
    case b5 = "B5"
    case postcard = "はがき"
    case custom = "自由選択"

    public var id: String { rawValue }

    public var area: ScanArea? {
        switch self {
        case .fullBed: return .fullBed
        case .a3: return ScanArea(x: 0, y: 0, width: 297, height: 420)
        case .b4: return ScanArea(x: 0, y: 0, width: 257, height: 364)
        case .a4: return ScanArea(x: 0, y: 0, width: 210, height: 297)
        case .a4Landscape: return ScanArea(x: 0, y: 0, width: 297, height: 210)
        case .b5: return ScanArea(x: 0, y: 0, width: 182, height: 257)
        case .postcard: return ScanArea(x: 0, y: 0, width: 100, height: 148)
        case .custom: return nil
        }
    }
}

public enum ColorMode: String, CaseIterable, Identifiable, Sendable {
    case color = "Color", gray = "Gray", lineart = "Lineart"
    public var id: String { rawValue }
    public var label: String {
        switch self {
        case .color: return "カラー"
        case .gray: return "グレー"
        case .lineart: return "白黒2値"
        }
    }
    public var bitsPerPixel: Double {
        switch self {
        case .color: return 24
        case .gray: return 8
        case .lineart: return 1
        }
    }
}

public struct ScanRequest: Equatable, Sendable {
    public var mode: ColorMode
    public var dpi: Int
    public var area: ScanArea

    public init(mode: ColorMode, dpi: Int, area: ScanArea) {
        self.mode = mode; self.dpi = dpi; self.area = area
    }

    /// 光学解像度の 600dpi まで。それより上は補間になる。
    public static let resolutions = [75, 100, 150, 200, 300, 400, 600]

    public var pixelSize: (width: Int, height: Int) {
        (Int(area.width / 25.4 * Double(dpi)), Int(area.height / 25.4 * Double(dpi)))
    }

    public var rawByteCount: Int64 {
        let p = pixelSize
        return Int64(Double(p.width) * Double(p.height) * mode.bitsPerPixel / 8)
    }

    func arguments(device: String, output: URL) -> [String] {
        func mm(_ v: Double) -> String { String(format: "%.2f", locale: Locale(identifier: "en_US_POSIX"), v) }
        return ["-d", device, "--mode", mode.rawValue, "--resolution", String(dpi),
                "-l", mm(area.x), "-t", mm(area.y), "-x", mm(area.width), "-y", mm(area.height),
                "--format=tiff", "-p", "-o", output.path]
    }
}
