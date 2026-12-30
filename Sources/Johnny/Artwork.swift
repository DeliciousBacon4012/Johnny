import ImageIO
import SwiftUI

extension Color {
    init(rgb: Int) {
        self.init(
            red: Double((rgb >> 16) & 255) / 255, green: Double((rgb >> 8) & 255) / 255,
            blue: Double(rgb & 255) / 255)
    }
}

// A scalable landscape for the included game. Keep the left edge quiet for text.
struct Dusk: View {
    var body: some View {
        Canvas { ctx, size in
            let w = size.width
            let h = size.height
            let sun = CGPoint(x: w * 0.735, y: h * 0.57)
            let rect = CGRect(origin: .zero, size: size)
            ctx.fill(
                Path(rect),
                with: .linearGradient(
                    Gradient(
                        colors: [0x18153e, 0x4a3b99, 0xb369cc, 0xff9997, 0xffcb89].map(Color.init(rgb:))),
                    startPoint: .zero, endPoint: CGPoint(x: 0, y: h * 0.84)))
            ctx.fill(
                Path(rect),
                with: .radialGradient(
                    Gradient(colors: [Color(rgb: 0xffc079), Color(rgb: 0xff8265).opacity(0.45), .clear]),
                    center: sun, startRadius: 5, endRadius: h * 0.92))
            for i in 1...135 {
                let x = (sin(Double(i) * 139.774) + 1) * w * 0.5
                let y = (cos(Double(i) * 334.016) + 1) * h * 0.29
                let r = CGFloat(i % 4) * 0.28 + 0.3
                ctx.fill(
                    Path(ellipseIn: CGRect(x: x, y: y, width: r * 2, height: r * 2)),
                    with: .color(.white.opacity(i % 3 == 1 ? 0.94 : 0.48)))
                if i % 13 == 0 {
                    var star = Path()
                    for j in 0..<8 {
                        let t = Double(j) * Double.pi / 4
                        let len: Double = j % 2 == 0 ? 5 : 1.2
                        let point = CGPoint(x: x + len * cos(t), y: y + len * sin(t))
                        if j == 0 { star.move(to: point) } else { star.addLine(to: point) }
                    }
                    ctx.fill(star, with: .color(.white))
                }
            }
            for i in 1...3 {
                let r = h * (0.215 + CGFloat(i) * 0.075)
                ctx.stroke(
                    Path(ellipseIn: CGRect(x: sun.x - r, y: sun.y - r, width: r * 2, height: r * 2)),
                    with: .color(.white.opacity(0.17)), lineWidth: 0.8)
            }
            let radius = h * 0.22
            ctx.fill(
                Path(
                    ellipseIn: CGRect(
                        x: sun.x - radius, y: sun.y - radius, width: 2 * radius, height: 2 * radius)),
                with: .linearGradient(
                    Gradient(colors: [.white, Color(rgb: 0xffde94), Color(rgb: 0xff8c65)]),
                    startPoint: CGPoint(x: sun.x, y: sun.y - radius),
                    endPoint: CGPoint(x: sun.x, y: sun.y + radius)))
            for (x, y, len) in [(0.55, 0.27, 0.15), (0.86, 0.21, 0.09), (0.43, 0.47, 0.07)] {
                let a = CGPoint(x: x * w, y: y * h)
                let b = CGPoint(x: x * w + len * w, y: y * h - len * w * 0.46)
                var p = Path()
                p.move(to: a)
                p.addLine(to: b)
                p.addLine(to: CGPoint(x: a.x + 3, y: a.y + 1))
                p.closeSubpath()
                ctx.fill(
                    p, with: .linearGradient(Gradient(colors: [.white, .clear]), startPoint: a, endPoint: b))
            }
            for layer in 0..<5 {
                let colors = [0xbd689a, 0x864d9f, 0x573582, 0x32245f, 0x181637]
                var ridge = Path()
                ridge.move(to: CGPoint(x: 0, y: h))
                for i in 0...290 {
                    let x = CGFloat(i) / 290
                    let a = x * 23 + Double(layer) * 7
                    let wave = sin(a) * 0.067 + sin(2.53 * a) * 0.024 + cos(7.46 * a) * 0.009
                    let dip = max(0, 1 - abs(x - 0.736) * 4.8)
                    let y = 0.53 + Double(layer) * 0.082 + wave * (1 - dip * 0.8) + dip * 0.18
                    let point = CGPoint(x: x * w, y: y * h)
                    if layer >= 3 && i % 3 == 1 {
                        let tree = h * (0.02 + abs(sin(a * 51)) * 0.07) * Double(layer - 2)
                        var branches = Path()
                        for tier in 0..<3 {
                            let radius = tree * (0.11 + Double(tier) * 0.035)
                            let tip = point.y - tree + Double(tier) * tree * 0.235
                            let base = tip + tree * 0.59
                            branches.move(to: CGPoint(x: point.x, y: tip))
                            branches.addLine(to: CGPoint(x: point.x + radius, y: base))
                            branches.addLine(to: CGPoint(x: point.x - radius, y: base))
                            branches.closeSubpath()
                        }
                        ctx.fill(branches, with: .color(Color(rgb: colors[layer])))
                    }
                    ridge.addLine(to: point)
                }
                ridge.addLine(to: CGPoint(x: w, y: h))
                ridge.closeSubpath()
                ctx.fill(ridge, with: .color(Color(rgb: colors[layer])))
            }
            ctx.fill(
                Path(rect),
                with: .linearGradient(
                    Gradient(colors: [
                        Color(rgb: 0x100d30).opacity(0.96), Color(rgb: 0x201747).opacity(0.82), .clear,
                    ]), startPoint: .zero, endPoint: CGPoint(x: w * 0.64, y: 0)))
        }.accessibilityHidden(true)
    }
}

struct Cover: View {
    let program: Program
    @State private var image: NSImage?
    var body: some View {
        ZStack {
            if let image {
                GeometryReader { geo in
                    Image(nsImage: image).resizable().scaledToFill().frame(
                        width: geo.size.width, height: geo.size.height
                    ).clipped()
                }
                LinearGradient(
                    colors: [.black.opacity(0.78), .black.opacity(0.12)], startPoint: .leading,
                    endPoint: .trailing)
            } else if program.sample {
                Dusk()
            } else {
                let hue = Double(program.id.uuid.0) / 255
                LinearGradient(
                    colors: [
                        Color(hue: hue, saturation: 0.66, brightness: 0.25),
                        Color(hue: hue, saturation: 0.55, brightness: 0.93),
                    ], startPoint: .bottomLeading, endPoint: .topTrailing)
                Image(systemName: "gamecontroller.fill").resizable().scaledToFit().foregroundStyle(
                    .white.opacity(0.16)
                ).rotationEffect(.degrees(-18)).padding(12).frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .task(id: program.artwork) {
            image = nil
            let path = program.artwork
            guard !path.isEmpty else { return }
            let cg = await Task.detached { () -> CGImage? in
                guard let src = CGImageSourceCreateWithURL(URL(filePath: path) as CFURL, nil) else {
                    return nil
                }
                return CGImageSourceCreateThumbnailAtIndex(
                    src, 0,
                    [
                        kCGImageSourceCreateThumbnailFromImageAlways: true,
                        kCGImageSourceThumbnailMaxPixelSize: 1800,
                        kCGImageSourceCreateThumbnailWithTransform: true,
                    ] as CFDictionary)
            }.value
            if let cg, !Task.isCancelled { image = NSImage(cgImage: cg, size: .zero) }
        }
    }
}
