// Compiled with Paste.swift by test-files.sh, without launching a GUI session.
private func runFileTests() async throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent("paste-files-" + UUID().uuidString)
    let storage = BoardStore(folder: root)
    try storage.prepare()
    defer { try? fm.removeItem(at: root) }
    precondition(ImportFile(root) == nil)
    var board = Board()

    func verify(_ url: URL, dimensions: (Int, Int)?, large: Bool = false) async throws {
        guard let file = ImportFile(url) else { fatalError("File metadata unavailable for " + url.path) }
        precondition(file.needsSqueeze == large, String(describing: file))
        let item = try await storage.importFile(file)
        if let (w,h) = dimensions {
            precondition(item.width == w && item.height == h && item.noPreview == false, "Dimensions: \(item)")
            let preview = CGImageSourceCreateWithURL(storage.imageURL(item.id) as CFURL, nil)!
            precondition(CGImageSourceCreateImageAtIndex(preview, 0, nil)?.width == w)
        } else {
            precondition(item.noPreview == true && !fm.fileExists(atPath: storage.imageURL(item.id).path))
        }
        let copy = root.appendingPathComponent("export-" + url.lastPathComponent)
        let original = storage.originalURL(item.id, ext: item.originalExtension!)
        try storage.exportCopy(of: original, to: copy)
        precondition(fm.contentsEqual(atPath: url.path, andPath: copy.path))
        try Data([1]).write(to: copy)
        try storage.exportCopy(of: original, to: copy)
        precondition(fm.contentsEqual(atPath: url.path, andPath: copy.path))
        try fm.removeItem(at: url)
        precondition(fm.fileExists(atPath: original.path))
        let encoded = try JSONEncoder().encode(item)
        var dict = try JSONSerialization.jsonObject(with: encoded) as! [String:Any]
        dict["x"] = 20
        dict["y"] = 10
        board.images.append(try JSONDecoder().decode(Tile.self, from: JSONSerialization.data(withJSONObject: dict)))
        print("Verified", file.url.lastPathComponent, item.width, "×", item.height, "squeeze:", large)
    }

    let context = CGContext(data: nil, width: 3000, height: 1500, bitsPerComponent: 8, bytesPerRow: 0,
                            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.setFillColor(red: 0.9, green: 0.15, blue: 0.02, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: 3000, height: 1500))
    let fixture = context.makeImage()!
    for type in [UTType.jpeg, .png, .tiff, .bmp] {
        let url = root.appendingPathComponent("sample." + type.preferredFilenameExtension!)
        let writer = CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(writer, fixture, nil)
        precondition(CGImageDestinationFinalize(writer))
        if type == .tiff {
            let handle = try FileHandle(forWritingTo: url)
            try handle.truncate(atOffset: 20_000_000)
            precondition(ImportFile(url)?.needsSqueeze == false)
            try handle.truncate(atOffset: 20_000_001)
            try handle.close()
            try await verify(url, dimensions: (2560,1280), large: true)
        } else {
            try await verify(url, dimensions: (3000,1500))
        }
    }
    let pdf = root.appendingPathComponent("drawing.pdf")
    var box = CGRect(x: 0, y: 0, width: 600, height: 300)
    let doc = CGContext(pdf as CFURL, mediaBox: &box, nil)!
    doc.beginPDFPage(nil)
    doc.draw(fixture, in: box)
    doc.endPDFPage()
    doc.closePDF()
    try await verify(pdf, dimensions: (2560,1280))
    let opaque = root.appendingPathComponent("unknown.pastetest")
    try Data([0,2,4,0]).write(to: opaque)
    try await verify(opaque, dimensions: nil)
    try storage.save(board)
    let reloaded = try storage.load()
    precondition(reloaded.images.map(\.originalExtension) == board.images.map(\.originalExtension))
    storage.pruneUnusedImages(keeping: reloaded)
    let originals = reloaded.images.map { storage.originalURL($0.id, ext: $0.originalExtension!) }
    precondition(originals.allSatisfy { fm.fileExists(atPath: $0.path) })
    storage.pruneUnusedImages(keeping: Board())
    precondition(originals.allSatisfy { !fm.fileExists(atPath: $0.path) })
    print("Verified original export, board reload and cleanup.")
}
