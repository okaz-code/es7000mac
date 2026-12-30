import SwiftUI

/// 原稿台のプレビュー。ドラッグで範囲を選び、枠の中で移動、角で大きさを変える。
struct PreviewCanvas: View {
    @ObservedObject var model: ScannerModel
    @State private var drag: DragKind?

    private enum DragKind {
        case new
        case move(ScanArea)
        case resize(anchor: CGPoint)
    }

    var body: some View {
        GeometryReader { geometry in
            let scale = min(geometry.size.width / Bed.width, geometry.size.height / Bed.height)
            let size = CGSize(width: Bed.width * scale, height: Bed.height * scale)
            ZStack(alignment: .topLeading) {
                Rectangle().fill(.white)
                if let image = model.preview {
                    Image(decorative: image, scale: 1).resizable().interpolation(.high)
                } else {
                    Text("「プレビュー」を押すと、ここに原稿が表示されます")
                        .foregroundStyle(.gray)
                        .multilineTextAlignment(.center)
                        .padding()
                        .frame(width: size.width, height: size.height)
                }
                selection(scale: scale, size: size)
            }
            .frame(width: size.width, height: size.height)
            .clipped()
            .overlay(Rectangle().stroke(.secondary.opacity(0.5)))
            .contentShape(Rectangle())
            .gesture(gesture(scale: scale))
            .allowsHitTesting(!model.isBusy)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .accessibilityLabel("原稿台のプレビューと読み取り範囲")
    }

    private func selection(scale: Double, size: CGSize) -> some View {
        let a = model.area
        let rect = CGRect(x: a.x * scale, y: a.y * scale, width: a.width * scale, height: a.height * scale)
        return ZStack(alignment: .topLeading) {
            Path { p in p.addRect(CGRect(origin: .zero, size: size)); p.addRect(rect) }
                .fill(.black.opacity(0.28), style: FillStyle(eoFill: true))
            Path(rect).stroke(Color.accentColor, lineWidth: 2)
            ForEach(Array(corners(of: rect).enumerated()), id: \.offset) { _, corner in
                Circle().fill(.white).overlay(Circle().stroke(Color.accentColor, lineWidth: 2))
                    .frame(width: 10, height: 10).position(corner)
            }
        }
    }

    private func corners(of r: CGRect) -> [CGPoint] {
        [CGPoint(x: r.minX, y: r.minY), CGPoint(x: r.maxX, y: r.minY),
         CGPoint(x: r.minX, y: r.maxY), CGPoint(x: r.maxX, y: r.maxY)]
    }

    private func gesture(scale: Double) -> some Gesture {
        DragGesture(minimumDistance: 3)
            .onChanged { value in
                let start = CGPoint(x: value.startLocation.x / scale, y: value.startLocation.y / scale)
                let now = CGPoint(x: value.location.x / scale, y: value.location.y / scale)
                let kind = drag ?? kind(at: start, tolerance: 10 / scale)
                drag = kind
                switch kind {
                case .new:
                    model.select(.spanning(start, now))
                case .move(let original):
                    var moved = original
                    moved.x += now.x - start.x
                    moved.y += now.y - start.y
                    model.select(moved)
                case .resize(let anchor):
                    model.select(.spanning(anchor, now))
                }
            }
            .onEnded { _ in drag = nil }
    }

    private func kind(at p: CGPoint, tolerance: Double) -> DragKind {
        let a = model.area
        let r = CGRect(x: a.x, y: a.y, width: a.width, height: a.height)
        let c = corners(of: r)
        // 角をつかんだら、対角の角を固定する。
        if let i = c.firstIndex(where: { hypot($0.x - p.x, $0.y - p.y) <= tolerance }) {
            return .resize(anchor: c[3 - i])
        }
        // 全面を選んでいるときは動かす余地がないので、新しい範囲を描く。
        let fillsBed = a.width > Bed.width - 1 && a.height > Bed.height - 1
        return r.contains(p) && !fillsBed ? .move(a) : .new
    }
}
