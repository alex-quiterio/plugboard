// Renders Support/AppIcon.icns: an amber squircle with a white wall socket (two pins, a glowing ring).
// Run: swift scripts/make-icon.swift && iconutil -c icns build/AppIcon.iconset -o Support/AppIcon.icns
import AppKit

func render(_ px: Int) -> Data {
    let s = CGFloat(px)
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

    // macOS icon grid: 824/1024 body with rounded corners.
    let inset = s * 100 / 1024
    let body = NSRect(x: inset, y: inset, width: s - 2 * inset, height: s - 2 * inset)
    let squircle = NSBezierPath(roundedRect: body, xRadius: body.width * 0.225, yRadius: body.width * 0.225)
    NSGradient(colors: [NSColor(red: 1.0, green: 0.74, blue: 0.32, alpha: 1),
                        NSColor(red: 1.0, green: 0.40, blue: 0.30, alpha: 1)])!
        .draw(in: squircle, angle: -45)

    // The socket: a soft ring, a white face, two round pin holes.
    let face = body.insetBy(dx: body.width * 0.2, dy: body.height * 0.2)
    NSColor.white.withAlphaComponent(0.28).setFill()
    NSBezierPath(ovalIn: face.insetBy(dx: -body.width * 0.05, dy: -body.width * 0.05)).fill()
    NSGraphicsContext.saveGraphicsState()
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.18)
    shadow.shadowBlurRadius = s * 0.03
    shadow.shadowOffset = NSSize(width: 0, height: -s * 0.012)
    shadow.set()
    NSColor.white.setFill()
    NSBezierPath(ovalIn: face).fill()
    NSGraphicsContext.restoreGraphicsState()

    let hole = face.width * 0.15
    let hole1 = NSRect(x: face.midX - face.width * 0.2 - hole / 2, y: face.midY - hole / 2, width: hole, height: hole)
    let hole2 = hole1.offsetBy(dx: face.width * 0.4, dy: 0)
    NSColor(red: 0.86, green: 0.36, blue: 0.22, alpha: 1).setFill()
    NSBezierPath(ovalIn: hole1).fill()
    NSBezierPath(ovalIn: hole2).fill()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let iconset = URL(fileURLWithPath: "build/AppIcon.iconset")
try? FileManager.default.removeItem(at: iconset)
try! FileManager.default.createDirectory(at: iconset, withIntermediateDirectories: true)
for size in [16, 32, 128, 256, 512] {
    try! render(size).write(to: iconset.appendingPathComponent("icon_\(size)x\(size).png"))
    try! render(size * 2).write(to: iconset.appendingPathComponent("icon_\(size)x\(size)@2x.png"))
}
