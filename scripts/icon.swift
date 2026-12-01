// Draws the app icon (a little lava lamp party) into an .iconset folder: swift scripts/icon.swift <folder>
import AppKit

let folder = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

func color(_ hex: Int) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16 & 255) / 255, green: CGFloat(hex >> 8 & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: 1)
}

func draw(_ pixels: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels, pixelsHigh: pixels, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                               bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let scale = CGFloat(pixels) / 1024
    NSAffineTransform(transform: AffineTransform(scale: scale)).concat()

    let tile = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 185, yRadius: 185)
    color(0x131316).setFill()
    tile.fill()
    tile.addClip()
    for (x, y, radius, hex) in [(380, 620, 230, 0x9B8AFB), (660, 400, 250, 0xFD853A),
                                (330, 300, 150, 0x36BFFA), (690, 720, 120, 0x47CD89)] {
        let circle = NSBezierPath(ovalIn: NSRect(x: x - radius, y: y - radius, width: radius * 2, height: radius * 2))
        NSGradient(starting: color(hex), ending: color(hex).blended(withFraction: 0.35, of: .black)!)!
            .draw(in: circle, angle: -70)
    }
    // A face, because it is a cute app.
    color(0x131316).setFill()
    for x in [440, 584] { NSBezierPath(ovalIn: NSRect(x: x - 30, y: 500, width: 60, height: 76)).fill() }
    let smile = NSBezierPath()
    smile.move(to: NSPoint(x: 438, y: 440))
    smile.curve(to: NSPoint(x: 586, y: 440), controlPoint1: NSPoint(x: 466, y: 366), controlPoint2: NSPoint(x: 558, y: 366))
    smile.lineWidth = 30
    smile.lineCapStyle = .round
    color(0x131316).setStroke()
    smile.stroke()
    return rep.representation(using: .png, properties: [:])!
}

for size in [16, 32, 128, 256, 512] {
    try draw(size).write(to: folder.appendingPathComponent("icon_\(size)x\(size).png"))
    try draw(size * 2).write(to: folder.appendingPathComponent("icon_\(size)x\(size)@2x.png"))
}
