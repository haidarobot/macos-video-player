import AppKit

func render(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                               samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                               colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = CGFloat(px)
    let inset = s * 0.09
    let rect = NSRect(x: inset, y: inset, width: s - 2 * inset, height: s - 2 * inset)
    let path = NSBezierPath(roundedRect: rect, xRadius: rect.width * 0.225, yRadius: rect.width * 0.225)
    NSGraphicsContext.current?.saveGraphicsState()
    let sh = NSShadow(); sh.shadowColor = NSColor.black.withAlphaComponent(0.35)
    sh.shadowBlurRadius = s * 0.025; sh.shadowOffset = NSSize(width: 0, height: -s * 0.012); sh.set()
    NSColor.black.setFill(); path.fill()
    NSGraphicsContext.current?.restoreGraphicsState()
    NSGradient(colors: [NSColor(red: 0.38, green: 0.30, blue: 0.95, alpha: 1),
                        NSColor(red: 0.10, green: 0.55, blue: 0.98, alpha: 1)])!.draw(in: path, angle: -60)
    // glass highlight
    path.addClip()
    NSGradient(colors: [NSColor.white.withAlphaComponent(0.28), NSColor.white.withAlphaComponent(0)])!
        .draw(in: NSRect(x: rect.minX, y: rect.midY, width: rect.width, height: rect.height / 2), angle: -90)
    // play triangle
    let c = NSPoint(x: s * 0.5, y: s * 0.5), r = s * 0.2
    let tri = NSBezierPath()
    tri.move(to: NSPoint(x: c.x - r * 0.6, y: c.y + r))
    tri.line(to: NSPoint(x: c.x - r * 0.6, y: c.y - r))
    tri.line(to: NSPoint(x: c.x + r * 1.1, y: c.y))
    tri.close()
    tri.lineJoinStyle = .round; tri.lineWidth = s * 0.03
    NSColor.white.setFill(); NSColor.white.setStroke(); tri.fill(); tri.stroke()
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

let dir = CommandLine.arguments[1]
let sizes: [(String, Int)] = [("16",16),("16@2x",32),("32",32),("32@2x",64),("128",128),("128@2x",256),
                              ("256",256),("256@2x",512),("512",512),("512@2x",1024)]
for (n, px) in sizes { try! render(px).write(to: URL(fileURLWithPath: "\(dir)/icon_\(n.replacingOccurrences(of: "@2x", with: ""))x\(n.replacingOccurrences(of: "@2x", with: ""))\(n.contains("@2x") ? "@2x" : "").png")) }
