import AppKit
let path = URL(fileURLWithPath: CommandLine.arguments[1])
try FileManager.default.createDirectory(at: path, withIntermediateDirectories: true)
for base in [16,32,128,256,512] {
    for scale in [1,2] {
        let px = base * scale
        let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8,
                                      samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                                      bytesPerRow: 0, bitsPerPixel: 0)!
        let context = NSGraphicsContext(bitmapImageRep: bitmap)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        let factor = CGFloat(px) / 1024
        context.cgContext.scaleBy(x: factor, y: factor)
        let shape = NSBezierPath(roundedRect: NSRect(x: 99,y: 99,width: 826,height: 826), xRadius: 186, yRadius: 186)
        NSGradient(starting: NSColor(red: 0.076, green: 0.092, blue: 0.119, alpha: 1),
                   ending: NSColor(red: 0.139, green: 0.285, blue: 0.247, alpha: 1))!.draw(in: shape, angle: 78)
        NSColor.white.withAlphaComponent(0.17).setStroke()
        shape.lineWidth = 7
        shape.stroke()
        let thread = NSBezierPath()
        thread.move(to: NSPoint(x: 285, y: 294))
        thread.curve(to: NSPoint(x: 504, y: 516), controlPoint1: NSPoint(x: 285, y: 420), controlPoint2: NSPoint(x: 361,y: 516))
        thread.line(to: NSPoint(x: 555, y: 516))
        thread.curve(to: NSPoint(x: 743, y: 719), controlPoint1: NSPoint(x: 683,y: 516), controlPoint2: NSPoint(x: 743,y: 617))
        thread.line(to: NSPoint(x: 514,y: 719))
        thread.curve(to: NSPoint(x: 285,y: 485), controlPoint1: NSPoint(x: 370,y: 719), controlPoint2: NSPoint(x: 285,y: 617))
        thread.lineCapStyle = .round
        thread.lineJoinStyle = .round
        thread.lineWidth = 74
        NSColor(red: 0.396, green: 0.918, blue: 0.681, alpha: 1).set()
        thread.stroke()
        NSBezierPath(ovalIn: NSRect(x: 548,y: 249,width: 157,height: 157)).fill()
        NSGraphicsContext.restoreGraphicsState()
        let file = "icon_\(base)x\(base)\(scale == 2 ? "@2x" : "").png"
        try bitmap.representation(using: .png, properties: [:])!.write(to: path.appendingPathComponent(file))
    }
}
