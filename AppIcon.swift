import AppKit

enum IconError: Error {
    case missingInput
    case imageCouldNotBeRendered(Int)
}

func png(from image: NSImage, size: Int) throws -> Data {
    guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
                                        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
                                        isPlanar: false, colorSpaceName: .deviceRGB,
                                        bytesPerRow: 0, bitsPerPixel: 0),
          let context = NSGraphicsContext(bitmapImageRep: bitmap) else {
        throw IconError.imageCouldNotBeRendered(size)
    }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    image.draw(in: NSRect(x: 0, y: 0, width: size, height: size), from: .zero,
               operation: .copy, fraction: 1)
    NSGraphicsContext.restoreGraphicsState()

    guard let data = bitmap.representation(using: .png, properties: [:]) else {
        throw IconError.imageCouldNotBeRendered(size)
    }
    return data
}

func bytes(_ number: Int) -> [UInt8] {
    var value = UInt32(number).bigEndian
    return withUnsafeBytes(of: &value) { Array($0) }
}

guard CommandLine.arguments.count == 3,
      let source = NSImage(contentsOfFile: CommandLine.arguments[1]) else {
    throw IconError.missingInput
}

var entries = Data()
for (type, size) in [("icp4", 16), ("icp5", 32), ("icp6", 64),
                     ("ic07", 128), ("ic08", 256), ("ic09", 512), ("ic10", 1024)] {
    let icon = try png(from: source, size: size)
    entries.append(contentsOf: type.utf8)
    entries.append(contentsOf: bytes(icon.count + 8))
    entries.append(icon)
}

var icns = Data("icns".utf8)
icns.append(contentsOf: bytes(entries.count + 8))
icns.append(entries)
try icns.write(to: URL(fileURLWithPath: CommandLine.arguments[2]))
