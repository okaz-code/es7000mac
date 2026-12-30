// アイコンを描いて Resources/AppIcon.icns を作る: swift tools/make-icon.swift
import AppKit

func rgb(_ hex: Int, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: a)
}
func rounded(_ r: CGRect, _ radius: CGFloat) -> CGPath {
    CGPath(roundedRect: r, cornerWidth: radius, cornerHeight: radius, transform: nil)
}

func draw(_ px: Int) -> CGImage {
    let c = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0,
                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let s = CGFloat(px) / 1024
    c.scaleBy(x: s, y: s)
    func gradient(_ path: CGPath, _ top: CGColor, _ bottom: CGColor) {
        c.saveGState(); c.addPath(path); c.clip()
        let b = path.boundingBox
        let g = CGGradient(colorsSpace: nil, colors: [top, bottom] as CFArray, locations: [0, 1])!
        c.drawLinearGradient(g, start: CGPoint(x: 0, y: b.maxY), end: CGPoint(x: 0, y: b.minY), options: [])
        c.restoreGState()
    }
    func shadow(_ dy: CGFloat, _ blur: CGFloat, _ alpha: CGFloat) {
        c.setShadow(offset: CGSize(width: 0, height: dy * s), blur: blur * s, color: rgb(0x000000, alpha))
    }

    // 台紙
    let tile = rounded(CGRect(x: 100, y: 100, width: 824, height: 824), 185)
    c.saveGState(); shadow(-12, 24, 0.35); c.addPath(tile); c.setFillColor(rgb(0x1F5FBF)); c.fillPath(); c.restoreGState()
    gradient(tile, rgb(0x5AB0FF), rgb(0x1C55B8))

    // スキャナ本体とガラス
    let body = rounded(CGRect(x: 262, y: 196, width: 500, height: 632), 52)
    c.saveGState(); shadow(-14, 34, 0.38); c.addPath(body); c.setFillColor(rgb(0xE9EDF2)); c.fillPath(); c.restoreGState()
    gradient(body, rgb(0xFBFCFD), rgb(0xCFD6DF))
    c.addPath(rounded(CGRect(x: 304, y: 282, width: 416, height: 504), 18)); c.setFillColor(rgb(0x24303F)); c.fillPath()

    // 原稿
    let paper = CGRect(x: 338, y: 314, width: 348, height: 440)
    c.addPath(rounded(paper, 8)); c.setFillColor(rgb(0xFFFFFF)); c.fillPath()
    gradient(rounded(CGRect(x: 370, y: 584, width: 284, height: 138), 8), rgb(0x8CCBFF), rgb(0x4E93DE))
    c.saveGState(); c.addPath(rounded(CGRect(x: 370, y: 584, width: 284, height: 138), 8)); c.clip()
    c.setFillColor(rgb(0x3FA66B)); c.beginPath()
    c.move(to: CGPoint(x: 370, y: 584)); c.addLine(to: CGPoint(x: 370, y: 620)); c.addLine(to: CGPoint(x: 455, y: 678))
    c.addLine(to: CGPoint(x: 530, y: 624)); c.addLine(to: CGPoint(x: 590, y: 660)); c.addLine(to: CGPoint(x: 654, y: 612))
    c.addLine(to: CGPoint(x: 654, y: 584)); c.closePath(); c.fillPath(); c.restoreGState()
    c.setFillColor(rgb(0xAEB8C4))
    for (y, w) in [(438.0, 284.0), (394, 284), (350, 190)] {
        c.addPath(rounded(CGRect(x: 370, y: y, width: w, height: 18), 9)); c.fillPath()
    }

    // 読み取りの光
    let glow = CGGradient(colorsSpace: nil, colors: [rgb(0x35F0C0, 0), rgb(0x35F0C0, 0.6), rgb(0x35F0C0, 0)] as CFArray,
                          locations: [0, 0.5, 1])!
    c.saveGState(); c.clip(to: CGRect(x: 304, y: 460, width: 416, height: 120))
    c.drawLinearGradient(glow, start: CGPoint(x: 0, y: 460), end: CGPoint(x: 0, y: 580), options: []); c.restoreGState()
    c.addPath(rounded(CGRect(x: 286, y: 509, width: 452, height: 22), 11)); c.setFillColor(rgb(0x12D6A3)); c.fillPath()

    // 操作ボタン
    c.setFillColor(rgb(0x12B98D)); c.fillEllipse(in: CGRect(x: 676, y: 222, width: 38, height: 38))
    c.addPath(rounded(CGRect(x: 310, y: 233, width: 130, height: 16), 8)); c.setFillColor(rgb(0x9AA5B3)); c.fillPath()
    return c.makeImage()!
}

let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
let set = FileManager.default.temporaryDirectory.appendingPathComponent("es7000h-\(UUID().uuidString).iconset")
try FileManager.default.createDirectory(at: set, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let name = "icon_\(size)x\(size)\(scale == 2 ? "@2x" : "").png"
        let rep = NSBitmapImageRep(cgImage: draw(size * scale))
        try rep.representation(using: .png, properties: [:])!.write(to: set.appendingPathComponent(name))
    }
}
let p = Process()
p.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
p.arguments = ["-c", "icns", set.path, "-o", root.appendingPathComponent("Resources/AppIcon.icns").path]
try p.run(); p.waitUntilExit()
try FileManager.default.removeItem(at: set)
exit(p.terminationStatus)
