import AppKit

let folder = URL(filePath: CommandLine.arguments[1])
func color(_ hex: Int) -> NSColor {
    NSColor(
        srgbRed: CGFloat(hex >> 16) / 255, green: CGFloat((hex >> 8) & 255) / 255,
        blue: CGFloat(hex & 255) / 255, alpha: 1)
}
for n in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let size = n * scale
        let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        let c = NSGraphicsContext.current!.cgContext
        c.scaleBy(x: CGFloat(size) / 1024, y: CGFloat(size) / 1024)
        let tile = NSBezierPath(
            roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 192, yRadius: 192)
        c.setShadow(
            offset: CGSize(width: 0, height: -14), blur: 24,
            color: NSColor.black.withAlphaComponent(0.3).cgColor)
        color(0x362067).setFill()
        tile.fill()
        c.setShadow(offset: .zero, blur: 0, color: nil)
        NSGradient(colors: [color(0x201238), color(0x623fd0), color(0x96bdff)])!.draw(in: tile, angle: 67)
        NSColor.white.withAlphaComponent(0.35).setStroke()
        tile.lineWidth = 5
        tile.stroke()
        let j = NSBezierPath()
        j.move(to: NSPoint(x: 606, y: 640))
        j.line(to: NSPoint(x: 606, y: 470))
        j.curve(
            to: NSPoint(x: 300, y: 415), controlPoint1: NSPoint(x: 606, y: 260),
            controlPoint2: NSPoint(x: 353, y: 255))
        j.lineCapStyle = .round
        j.lineWidth = 137
        c.setShadow(offset: CGSize(width: 0, height: -18), blur: 22, color: color(0x2b1666).cgColor)
        NSColor.white.setStroke()
        j.stroke()
        let ball = NSBezierPath(ovalIn: NSRect(x: 504, y: 599, width: 204, height: 204))
        NSGradient(colors: [color(0xff624d), color(0xffaa74), color(0xffecd1)])!.draw(in: ball, angle: 70)
        c.setShadow(offset: .zero, blur: 0, color: nil)
        NSColor.white.setFill()
        NSBezierPath(roundedRect: NSRect(x: 258, y: 586, width: 155, height: 50), xRadius: 14, yRadius: 14)
            .fill()
        NSBezierPath(
            roundedRect: NSRect(x: 310.5, y: 533.5, width: 50, height: 155), xRadius: 14, yRadius: 14
        ).fill()
        NSGraphicsContext.restoreGraphicsState()
        let file = "icon_\(n)x\(n)" + (scale == 2 ? "@2x" : "") + ".png"
        try rep.representation(using: .png, properties: [:])!.write(to: folder.appending(path: file))
    }
}
