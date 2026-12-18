// Compiled with Paste.swift by test-files.sh, without launching a GUI session.
private func runFileTests() async throws {
    let fm = FileManager.default
    let root = fm.temporaryDirectory.appendingPathComponent("paste-files-" + UUID().uuidString)
    let storage = BoardStore(folder: root)
    try storage.prepare()
    defer { try? fm.removeItem(at: root) }
    precondition(ImportFile(root) == nil)
    try verifySQLiteMigration(in: root.appendingPathComponent("migration"))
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
    let originals = reloaded.images.map { storage.originalURL($0.id, ext: $0.originalExtension!) }
    precondition(originals.allSatisfy { fm.fileExists(atPath: $0.path) })
    try storage.save(Board())
    precondition(originals.allSatisfy { fm.fileExists(atPath: $0.path) })
    print("Verified original export, board reload and soft deletion.")
}

private func verifySQLiteMigration(in folder: URL) throws {
    let fm = FileManager.default
    let store = BoardStore(folder: folder)
    let manifest = folder.appendingPathComponent("board.json")
    let database = folder.appendingPathComponent("paste.sqlite")
    let backups = folder.appendingPathComponent("Backups")
    let first = Tile(id: UUID().uuidString, x: -40.5, y: 1.5, width: 30, height: 50,
                     name: "Clipboard 🌱", pastedAt: nil)
    let second = Tile(id: UUID().uuidString, x: 8, y: 9, width: 120, height: 70,
                      name: "Extensionless", pastedAt: 123, originalExtension: "", noPreview: true)
    var legacy = Board(camera: Camera(x: 11, y: -13, zoom: 0.75), images: [first, second], snapping: false)
    let preview = store.imageURL(first.id)
    let original = store.originalURL(second.id, ext: "")
    let bytes = Data("disposable fixture".utf8)
    for file in [preview, original] {
        try fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try bytes.write(to: file)
    }
    func expectFailure(_ action: () throws -> Void) {
        do { try action(); fatalError("Expected storage failure") } catch { }
    }
    func require(_ condition: @autoclosure () throws -> Bool) throws {
        let ok = try condition()
        precondition(ok)
    }
    func intact() throws {
        for file in [preview, original] { try require(Data(contentsOf: file) == bytes) }
    }
    // Previously the first case pruned both of these files.
    expectFailure { try store.prepare() }
    try intact()
    try bytes.write(to: manifest)
    expectFailure { try store.prepare() }
    try intact()
    precondition(!fm.fileExists(atPath: database.path))
    let json = try JSONEncoder().encode(legacy)
    try json.write(to: manifest)
    try fm.removeItem(at: original)
    expectFailure { try store.prepare() }
    precondition(!fm.fileExists(atPath: database.path))
    try bytes.write(to: original)
    try store.prepare()
    legacy.images[0].pastedAt = store.originalPasteDate(for: first.id)
    try require(store.load() == legacy)
    try require(Data(contentsOf: manifest) == json)
    let copies = try fm.contentsOfDirectory(at: backups, includingPropertiesForKeys: nil)
    precondition(copies.contains { (try? Data(contentsOf: $0)) == json })

    var changed = legacy
    changed.images.reverse()
    changed.camera.zoom = 2
    changed.edits = #"{"undo":[],"redo":[]}"#
    let other = BoardStore(folder: folder)
    try other.prepare()
    try store.save(changed)
    expectFailure { try other.save(legacy) }
    let reopened = BoardStore(folder: folder)
    try reopened.prepare()
    try require(reopened.load() == changed)
    let db = try SQLite(database)
    try db.execute("""
        CREATE TRIGGER fail_save BEFORE UPDATE ON items
        BEGIN SELECT RAISE(ABORT, 'simulated failure'); END;
        """)
    expectFailure { try reopened.save(legacy) }
    try require(reopened.load() == changed)
    try db.execute("DROP TRIGGER fail_save")
    try reopened.save(Board())
    try intact()
    try require(reopened.load() == Board())
    try require(reopened.removedItems() == changed.images)
    try reopened.save(changed)
    try require(reopened.load() == changed)
    try require(reopened.removedItems().isEmpty)
    let saved = backups.appendingPathComponent("previous.sqlite")
    let snapshot = try Data(contentsOf: saved)
    try fm.removeItem(at: database)
    expectFailure { try BoardStore(folder: folder).prepare() }
    expectFailure { try reopened.save(Board()) }
    precondition(!fm.fileExists(atPath: database.path))
    try bytes.write(to: database)
    expectFailure { try BoardStore(folder: folder).prepare() }
    try require(Data(contentsOf: saved) == snapshot)
    try intact()
    try snapshot.write(to: database, options: .atomic)
    let recovered = BoardStore(folder: folder)
    try recovered.prepare()
    try require(recovered.load() == changed)
    print("Verified legacy migration, missing files, corruption, stale writers, rollback and backup restore.")
}
