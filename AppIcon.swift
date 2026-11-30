import AppKit

func png(size: Int) -> Data {
    let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
                                 bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                 colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let context = NSGraphicsContext(bitmapImageRep: bitmap)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    let scale = CGFloat(size) / 128
    context.cgContext.scaleBy(x: scale, y: scale)

    func color(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat, _ alpha: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: red, green: green, blue: blue, alpha: alpha)
    }

    let background = NSBezierPath(roundedRect: NSRect(x: 10, y: 10, width: 108, height: 108),
                                  xRadius: 25, yRadius: 25)
    NSGradient(starting: color(0.13, 0.30, 0.25), ending: color(0.04, 0.18, 0.15))!
        .draw(in: background, angle: -55)
    color(0.78, 0.89, 0.81, 0.30).setFill()
    for x in stride(from: 26, through: 102, by: 9) {
        for y in stride(from: 26, through: 102, by: 9) {
            NSBezierPath(ovalIn: NSRect(x: x, y: y, width: 1, height: 1)).fill()
        }
    }

    let back = NSBezierPath(roundedRect: NSRect(x: 43, y: 42, width: 52, height: 37),
                            xRadius: 7, yRadius: 7)
    color(0.36, 0.60, 0.50).setFill()
    back.fill()
    let card = NSBezierPath(roundedRect: NSRect(x: 33, y: 50, width: 52, height: 37),
                            xRadius: 7, yRadius: 7)
    color(0.91, 0.96, 0.91).setFill()
    card.fill()
    let plus = NSBezierPath()
    plus.move(to: NSPoint(x: 51, y: 68.5))
    plus.line(to: NSPoint(x: 67, y: 68.5))
    plus.move(to: NSPoint(x: 59, y: 60.5))
    plus.line(to: NSPoint(x: 59, y: 76.5))
    plus.lineWidth = 3
    plus.lineCapStyle = .round
    color(0.16, 0.41, 0.32).setStroke()
    plus.stroke()

    NSGraphicsContext.restoreGraphicsState()
    return bitmap.representation(using: .png, properties: [:])!
}

func bytes(_ number: Int) -> [UInt8] {
    var value = UInt32(number).bigEndian
    return withUnsafeBytes(of: &value) { Array($0) }
}

var entries = Data()
for (type, size) in [("icp4", 16), ("icp5", 32), ("icp6", 64),
                     ("ic07", 128), ("ic08", 256), ("ic09", 512), ("ic10", 1024)] {
    let icon = png(size: size)
    entries.append(contentsOf: type.utf8)
    entries.append(contentsOf: bytes(icon.count + 8))
    entries.append(icon)
}
var icns = Data("icns".utf8)
icns.append(contentsOf: bytes(entries.count + 8))
icns.append(entries)
try icns.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
