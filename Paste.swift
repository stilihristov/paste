import AppKit
import ImageIO
import UniformTypeIdentifiers
import WebKit
import QuickLookThumbnailing

private struct Camera: Codable {
    var x: Double
    var y: Double
    var zoom: Double

    var isValid: Bool {
        x.isFinite && y.isFinite && (0.08...8).contains(zoom)
    }
}

private struct Tile: Codable {
    let id: String
    let x: Double
    let y: Double
    let width: Double
    let height: Double
    let name: String?
    var pastedAt: Int64?
    // nil denotes a clipboard PNG. An empty extension is a real, extensionless file.
    var originalExtension: String?
    var noPreview: Bool?

    var isValid: Bool {
        UUID(uuidString: id)?.uuidString == id && x.isFinite && y.isFinite
            && width.isFinite && height.isFinite && width > 0 && height > 0 && (name?.utf16.count ?? 0) <= 96
    }
}

private struct Board: Codable {
    var camera = Camera(x: 0, y: 0, zoom: 1)
    var images: [Tile] = []
    var snapping: Bool?

    var isValid: Bool {
        camera.isValid && images.allSatisfy(\.isValid)
            && Set(images.map(\.id)).count == images.count
    }
}

private struct IncomingImage: Encodable {
    let id: String
    let width: Int
    let height: Int
    let pastedAt: Int64
    var name: String?
    var originalExtension: String?
    var noPreview: Bool?
}

private struct BoardEvent: Encodable {
    let type: String
    var board: Board?
    var image: IncomingImage?
    var files: [IncomingImage]?
    var message: String?
    var warning: String?
    var drop: [String: Double]?
}

private enum BoardError: Error {
    case invalidBoard
    case imageTooLarge
    case unreadableImage
}

private func pasteTimestamp(_ date: Date) -> Int64 {
    Int64((date.timeIntervalSince1970 * 1_000).rounded(.down))
}

private final class BoardStore {
    let folder: URL
    private var images: URL { folder.appendingPathComponent("Images", isDirectory: true) }
    private var originals: URL { folder.appendingPathComponent("Originals", isDirectory: true) }
    private var manifest: URL { folder.appendingPathComponent("board.json") }

    init(folder: URL) { self.folder = folder }

    func imageURL(_ id: String) -> URL {
        images.appendingPathComponent(id).appendingPathExtension("png")
    }

    func prepare() throws {
        try FileManager.default.createDirectory(at: images, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: originals, withIntermediateDirectories: true)
    }

    func load() throws -> Board {
        guard FileManager.default.fileExists(atPath: manifest.path) else { return Board() }
        var board = try JSONDecoder().decode(Board.self, from: Data(contentsOf: manifest))
        guard board.isValid else { throw BoardError.invalidBoard }
        var migrated = false
        for index in board.images.indices where board.images[index].pastedAt == nil {
            if let date = originalPasteDate(for: board.images[index].id) {
                board.images[index].pastedAt = date
                migrated = true
            }
        }
        if migrated { try? save(board) }
        return board
    }

    func originalPasteDate(for id: String) -> Int64? {
        let dates = try? imageURL(id).resourceValues(forKeys: [.creationDateKey, .contentModificationDateKey])
        return (dates?.creationDate ?? dates?.contentModificationDate).map(pasteTimestamp)
    }

    func recoverManifest() throws {
        guard FileManager.default.fileExists(atPath: manifest.path) else { return }
        let backup = folder.appendingPathComponent("board-recovery-" + UUID().uuidString + ".json")
        try FileManager.default.moveItem(at: manifest, to: backup)
    }

    func pruneUnusedImages(keeping board: Board) {
        let recoveryFiles = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        guard !recoveryFiles.contains(where: { $0.hasPrefix("board-recovery-") }) else { return }
        let keep = Set(board.images.map(\.id))
        for directory in [images, originals] {
            let files = (try? FileManager.default.contentsOfDirectory(
                at: directory, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles]
            )) ?? []
            for url in files {
                let id = url.deletingPathExtension().lastPathComponent
                if (directory == originals || url.pathExtension == "png"),
                   UUID(uuidString: id)?.uuidString == id, !keep.contains(id),
                   (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true {
                    try? FileManager.default.removeItem(at: url)
                }
            }
        }
    }

    func save(_ board: Board) throws {
        guard board.isValid else { throw BoardError.invalidBoard }
        try JSONEncoder().encode(board).write(to: manifest, options: .atomic)
    }

    func importImage(_ source: CGImageSource, pastedAt: Int64) throws -> IncomingImage {
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int, width > 0, height > 0
        else { throw BoardError.unreadableImage }
        guard width <= 30_000, height <= 30_000, Double(width) * Double(height) <= 72_000_000
        else { throw BoardError.imageTooLarge }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(width, height)
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
        else { throw BoardError.unreadableImage }

        let id = UUID().uuidString
        try writePreview(image, id: id)
        return IncomingImage(id: id, width: image.width, height: image.height, pastedAt: pastedAt)
    }

    private func writePreview(_ image: CGImage, id: String) throws {
        let staging = images.appendingPathComponent(".import-" + id)
        defer { try? FileManager.default.removeItem(at: staging) }
        guard let destination = CGImageDestinationCreateWithURL(staging as CFURL, UTType.png.identifier as CFString, 1, nil)
        else { throw BoardError.unreadableImage }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw BoardError.unreadableImage }
        try FileManager.default.moveItem(at: staging, to: imageURL(id))
    }
}

private struct ImportFile {
    let url: URL
    let isPDF: Bool
    let needsSqueeze: Bool

    init?(_ url: URL) {
        var url = url
        url.removeAllCachedResourceValues()
        guard url.isFileURL,
              let info = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
              info.isRegularFile == true, let size = info.fileSize else { return nil }
        self.url = url
        let type = (try? url.resourceValues(forKeys: [.contentTypeKey]).contentType)
            ?? UTType(filenameExtension: url.pathExtension)
        isPDF = type?.conforms(to: .pdf) == true || url.pathExtension.lowercased() == "pdf"
        if size <= 20_000_000 || isPDF {
            needsSqueeze = false
        } else if type?.conforms(to: .image) == true {
            needsSqueeze = true
        } else if let source = CGImageSourceCreateWithURL(url as CFURL, nil),
                  let kind = CGImageSourceGetType(source) {
            // Covers extensionless images and Macs without type metadata.
            needsSqueeze = kind as String != UTType.pdf.identifier
        } else {
            needsSqueeze = false
        }
    }
}

private extension BoardStore {
    func originalURL(_ id: String, ext: String) -> URL {
        let base = originals.appendingPathComponent(id)
        return ext.isEmpty ? base : base.appendingPathExtension(ext)
    }

    func exportCopy(of source: URL, to destination: URL) throws {
        let fm = FileManager.default
        let temp = try fm.url(for: .itemReplacementDirectory, in: .userDomainMask,
                              appropriateFor: destination, create: true)
        defer { try? fm.removeItem(at: temp) }
        let copy = temp.appendingPathComponent("export")
        try fm.copyItem(at: source, to: copy)
        if fm.fileExists(atPath: destination.path) {
            _ = try fm.replaceItemAt(destination, withItemAt: copy, options: .usingNewMetadataOnly)
        } else {
            try fm.moveItem(at: copy, to: destination)
        }
    }

    func importFile(_ file: ImportFile) async throws -> IncomingImage {
        let id = UUID().uuidString
        let ext = file.url.pathExtension
        let local = originalURL(id, ext: ext)
        try FileManager.default.copyItem(at: file.url, to: local)
        do {
            let preview = await makePreview(local, file: file)
            if let preview { try writePreview(preview, id: id) }
            let stem = file.url.deletingPathExtension().lastPathComponent
            var name = String(stem.prefix(96))
            while name.utf16.count > 96 { name.removeLast() }
            return IncomingImage(id: id, width: preview?.width ?? 288, height: preview?.height ?? 176,
                                 pastedAt: pasteTimestamp(Date()), name: name,
                                 originalExtension: ext, noPreview: preview == nil)
        } catch {
            try? FileManager.default.removeItem(at: local)
            throw error
        }
    }

    private func makePreview(_ url: URL, file: ImportFile) async -> CGImage? {
        if file.isPDF { return firstPage(url) }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: file.needsSqueeze ? 2560 : 4096,
            kCGImageSourceShouldCache: false
        ]
        if let source = CGImageSourceCreateWithURL(url as CFURL, nil),
           let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) {
            return image
        }
        // Ask macOS for other document and media previews. Never load the file in WebKit.
        let request = QLThumbnailGenerator.Request(fileAt: url, size: CGSize(width: 1200, height: 1200),
                                                   scale: 1, representationTypes: .thumbnail)
        let timeout = DispatchWorkItem { QLThumbnailGenerator.shared.cancel(request) }
        DispatchQueue.global().asyncAfter(deadline: .now() + 5, execute: timeout)
        defer { timeout.cancel() }
        guard let thumbnail = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request),
              thumbnail.type != .icon else { return nil }
        return thumbnail.cgImage
    }

    private func firstPage(_ url: URL) -> CGImage? {
        guard let pdf = CGPDFDocument(url as CFURL), let page = pdf.page(at: 1) else { return nil }
        let box = page.getBoxRect(.cropBox)
        let rotated = page.rotationAngle % 180 != 0
        let w = rotated ? box.height : box.width, h = rotated ? box.width : box.height
        guard w.isFinite, h.isFinite, w > 0, h > 0 else { return nil }
        let edge: CGFloat = 2560
        let width = max(1, Int((w / max(w, h) * edge).rounded()))
        let height = max(1, Int((h / max(w, h) * edge).rounded()))
        guard let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                  bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        let rect = CGRect(x: 0, y: 0, width: width, height: height)
        ctx.setFillColor(gray: 1, alpha: 1)
        ctx.fill(rect)
        ctx.concatenate(page.getDrawingTransform(.cropBox, rect: rect, rotate: 0, preserveAspectRatio: true))
        ctx.drawPDFPage(page)
        return ctx.makeImage()
    }
}

private final class BoardResources: NSObject, WKURLSchemeHandler {
    let store: BoardStore

    init(store: BoardStore) { self.store = store }

    func webView(_ webView: WKWebView, start task: WKURLSchemeTask) {
        guard let url = task.request.url, url.host == "board", let resources = Bundle.main.resourceURL
        else {
            task.didFailWithError(URLError(.unsupportedURL))
            return
        }
        let file: URL
        let mime: String
        switch url.path {
        case "/": file = resources.appendingPathComponent("index.html"); mime = "text/html"
        case "/app.js": file = resources.appendingPathComponent("app.js"); mime = "text/javascript"
        case "/detector.js": file = resources.appendingPathComponent("detector.js"); mime = "text/javascript"
        case "/app.css": file = resources.appendingPathComponent("app.css"); mime = "text/css"
        case "/cursors/arrow.svg", "/cursors/hand.svg", "/cursors/plus.svg", "/cursors/text.svg",
             "/cursors/horizontal.svg", "/cursors/vertical.svg",
             "/cursors/diagonal-up.svg", "/cursors/diagonal-down.svg":
            file = resources.appendingPathComponent("cursors", isDirectory: true).appendingPathComponent(url.lastPathComponent)
            mime = "image/svg+xml"
        default:
            let id = url.lastPathComponent
            guard url.path == "/image/" + id, UUID(uuidString: id)?.uuidString == id else {
                task.didFailWithError(URLError(.fileDoesNotExist))
                return
            }
            file = store.imageURL(id)
            mime = "image/png"
        }
        do {
            let data = try Data(contentsOf: file, options: .mappedIfSafe)
            task.didReceive(URLResponse(url: url, mimeType: mime, expectedContentLength: data.count,
                                       textEncodingName: mime.hasPrefix("text/") ? "utf-8" : nil))
            task.didReceive(data)
            task.didFinish()
        } catch {
            task.didFailWithError(error)
        }
    }

    func webView(_ webView: WKWebView, stop task: WKURLSchemeTask) {}
}

private final class VisionAssets: NSObject, WKScriptMessageHandlerWithReply {
    private let store: BoardStore
    private let queue = DispatchQueue(label: "local.pastedesk.vision-assets", qos: .utility)

    init(store: BoardStore) { self.store = store }

    func userContentController(_ controller: WKUserContentController,
                               didReceive message: WKScriptMessage,
                               replyHandler: @escaping (Any?, String?) -> Void) {
        guard message.frameInfo.isMainFrame,
              let value = message.body as? [String: String], let type = value["type"] else {
            replyHandler(nil, "Invalid local model request.")
            return
        }
        queue.async {
            do {
                let payload: [String: Any]
                switch type {
                case "model":
                    guard let model = Bundle.main.resourceURL?.appendingPathComponent("model") else {
                        throw CocoaError(.fileNoSuchFile)
                    }
                    payload = [
                        "manifest": try String(contentsOf: model.appendingPathComponent("model.json"), encoding: .utf8),
                        "weights": try Data(contentsOf: model.appendingPathComponent("weights.bin")).base64EncodedString()
                    ]
                case "pixels":
                    guard let id = value["id"], UUID(uuidString: id)?.uuidString == id else {
                        throw BoardError.unreadableImage
                    }
                    payload = try self.pixels(for: id)
                default:
                    throw BoardError.unreadableImage
                }
                DispatchQueue.main.async { replyHandler(payload, nil) }
            } catch {
                DispatchQueue.main.async { replyHandler(nil, "Could not read the local model or image.") }
            }
        }
    }

    private func pixels(for id: String) throws -> [String: Any] {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 480
        ]
        guard let source = CGImageSourceCreateWithURL(store.imageURL(id) as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8,
                                      bytesPerRow: image.width * 4, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue |
                                                  CGBitmapInfo.byteOrder32Big.rawValue),
              let buffer = context.data else { throw BoardError.unreadableImage }
        let bounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        context.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
        context.fill(bounds)
        context.draw(image, in: bounds)
        let pixels = Data(bytes: buffer, count: context.bytesPerRow * image.height)
        return ["width": image.width, "height": image.height, "rgba": pixels.base64EncodedString()]
    }
}

private final class BoardWebView: WKWebView {
    var canImport: () -> Bool = { false }
    var onDrop: (([URL], NSPoint) -> Void)?

    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        guard canImport(), sender.draggingSourceOperationMask.contains(.copy),
              sender.draggingPasteboard.availableType(from: [.fileURL]) != nil else { return [] }
        return .copy
    }

    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation {
        draggingEntered(sender)
    }

    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool {
        draggingEntered(sender) == .copy
    }

    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        guard prepareForDragOperation(sender) else { return false }
        let point = convert(sender.draggingLocation, from: nil)
        return acceptFiles(sender.draggingPasteboard, at: NSPoint(x: point.x, y: isFlipped ? point.y : bounds.height - point.y))
    }

    func acceptFiles(_ pasteboard: NSPasteboard, at point: NSPoint) -> Bool {
        guard canImport(), let onDrop,
              let urls = pasteboard.readObjects(forClasses: [NSURL.self],
                options: [.urlReadingFileURLsOnly: true]) as? [URL], !urls.isEmpty else { return false }
        onDrop(urls, point)
        return true
    }
}

private final class AppDelegate: NSObject, NSApplicationDelegate, WKScriptMessageHandler, WKNavigationDelegate {
    private let store: BoardStore
    private let clipboard: NSPasteboard
    private var window: NSWindow!
    private var browser: BoardWebView!
    private var saveAllowed = true
    private var loaded = false
    private var startupWarning: String?
    private let importQueue = DispatchQueue(label: "local.pastedesk.import")
    private let testMode: Bool
    private var testStarted = false
    private var importing = false
    private var pendingFiles = Set<String>()
    private var testSelection: [URL]?

    init(store: BoardStore, clipboard: NSPasteboard, testMode: Bool) {
        self.store = store
        self.clipboard = clipboard
        self.testMode = testMode
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        do { try store.prepare() }
        catch {
            saveAllowed = false
            startupWarning = "Paste couldn’t open its local storage."
        }

        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.setURLSchemeHandler(BoardResources(store: store), forURLScheme: "pastedesk")
        configuration.userContentController.add(self, name: "board")
        configuration.userContentController.addScriptMessageHandler(VisionAssets(store: store),
                                                                      contentWorld: .page, name: "vision")
        browser = BoardWebView(frame: .zero, configuration: configuration)
        browser.registerForDraggedTypes([.fileURL])
        browser.canImport = { [weak self] in
            guard let self else { return false }
            return self.loaded && self.saveAllowed && !self.importing && self.window.attachedSheet == nil
        }
        browser.onDrop = { [weak self] urls, point in
            self?.importFiles(urls, drop: ["x": point.x, "y": point.y])
        }
        browser.navigationDelegate = self

        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1040, height: 720),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable],
                          backing: .buffered, defer: false)
        window.title = "Paste"
        window.backgroundColor = .windowBackgroundColor
        window.contentMinSize = NSSize(width: 560, height: 380)
        window.contentView = browser
        window.center()
        installMenu()
        browser.load(URLRequest(url: URL(string: "pastedesk://board/")!))
        if !testMode {
            window.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard loaded, !testMode else { return .terminateNow }
        browser.evaluateJavaScript("window.pasteDeskReceive?.({ type: 'snapshot' })") { snapshot, _ in
            self.persist(snapshot)
            sender.reply(toApplicationShouldTerminate: true)
        }
        return .terminateLater
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigation: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        let url = navigation.request.url
        decisionHandler(url?.scheme == "pastedesk" && url?.host == "board" && url?.path == "/"
                        ? .allow : .cancel)
    }

    func userContentController(_ userContentController: WKUserContentController,
                               didReceive message: WKScriptMessage) {
        guard message.frameInfo.isMainFrame,
              let body = message.body as? [String: Any], let type = body["type"] as? String else { return }
        switch type {
        case "ready":
            var board = Board()
            if saveAllowed {
                do {
                    board = try store.load()
                    store.pruneUnusedImages(keeping: board)
                } catch {
                    do {
                        try store.recoverManifest()
                        startupWarning = "The previous board file was moved to a recovery copy."
                    } catch {
                        startupWarning = "Paste couldn’t read the saved board."
                        saveAllowed = false
                    }
                }
            }
            loaded = true
            deliver(BoardEvent(type: "loaded", board: board, warning: startupWarning))
            if testMode && !testStarted {
                testStarted = true
                beginTest()
            }
        case "paste":
            pasteImage()
        case "import":
            chooseFiles()
        case "save-import":
            guard importing, !pendingFiles.isEmpty else { return }
            let saved = persist(body["value"], requiring: pendingFiles)
            pendingFiles.removeAll()
            importing = false
            deliver(BoardEvent(type: saved ? "import-saved" : "import-failed",
                               message: saved ? nil : "Couldn’t save the imported files. Check available disk space."))
        case "save":
            persist(body["value"])
        case "export":
            guard let fields = body["value"] as? [String: String],
                  let id = fields["id"], UUID(uuidString: id)?.uuidString == id else { return }
            exportImage(id, suggestedName: fields["name"] ?? "")
        case "copy-id":
            if let id = body["value"] as? String, UUID(uuidString: id)?.uuidString == id {
                clipboard.clearContents()
                if clipboard.setString(id, forType: .string) { notice("ID copied") }
            }
        default: break
        }
    }

    @discardableResult
    private func persist(_ snapshot: Any?, requiring ids: Set<String> = []) -> Bool {
        guard saveAllowed, let fields = snapshot as? [String: Any] else { return false }
        do {
            let data = try JSONSerialization.data(withJSONObject: fields)
            let board = try JSONDecoder().decode(Board.self, from: data)
            guard ids.isSubset(of: Set(board.images.map(\.id))) else { throw BoardError.invalidBoard }
            try store.save(board)
            return true
        } catch {
            if ids.isEmpty { notice("The board couldn’t be saved.") }
            return false
        }
    }

    private func deliver(_ event: BoardEvent) {
        guard let data = try? JSONEncoder().encode(event),
              let json = String(data: data, encoding: .utf8) else { return }
        browser.evaluateJavaScript("window.pasteDeskReceive?.(" + json + ")")
    }

    private func notice(_ message: String) {
        deliver(BoardEvent(type: "notice", message: message))
    }

    @objc private func chooseFiles() {
        guard loaded, !importing, window.attachedSheet == nil else { return }
        guard saveAllowed else { notice("Local board storage is unavailable."); return }
        if testMode {
            if let urls = testSelection { importFiles(urls) }
            return
        }
        let panel = NSOpenPanel()
        panel.title = "Import Files"
        panel.prompt = "Import"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.beginSheetModal(for: window) { response in
            if response == .OK { self.importFiles(panel.urls) }
        }
    }

    private func importFiles(_ urls: [URL], drop: [String: Double]? = nil) {
        guard !urls.isEmpty, !importing else { return }
        importing = true
        let storage = store
        Task.detached(priority: .userInitiated) { [self] in
            let files = urls.compactMap(ImportFile.init)
            let large = files.contains(where: \.needsSqueeze)
            await MainActor.run {
                self.deliver(BoardEvent(type: large ? "squeezing" : "importing"))
            }
            var items: [IncomingImage] = []
            for file in files {
                if let item = try? await storage.importFile(file) { items.append(item) }
            }
            let skipped = urls.count - items.count
            let warning = skipped == 0 ? nil : "Couldn’t import \(skipped) of \(urls.count) files."
            await MainActor.run { [items] in
                if items.isEmpty {
                    self.importing = false
                    self.deliver(BoardEvent(type: "import-failed", message: "Couldn’t read or copy the selected files."))
                } else {
                    self.pendingFiles = Set(items.map(\.id))
                    self.deliver(BoardEvent(type: "imported", files: items, warning: warning, drop: drop))
                }
            }
        }
    }

    @objc private func pasteImage() {
        guard loaded, saveAllowed else { return }
        let pastedAt = pasteTimestamp(Date())
        let types: [NSPasteboard.PasteboardType] = [.png, .init(UTType.jpeg.identifier), .tiff,
                                                   .init(UTType.heic.identifier), .init(UTType.gif.identifier),
                                                   .init(UTType.webP.identifier)]
        let data = types.lazy.compactMap { self.clipboard.data(forType: $0) }.first
        let files = (clipboard.readObjects(forClasses: [NSURL.self],
                     options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
        importQueue.async { [weak self] in
            guard let self else { return }
            var source = data.flatMap { CGImageSourceCreateWithData($0 as CFData, nil) }
            if source == nil {
                for file in files where file.isFileURL {
                    guard (try? file.resourceValues(forKeys: [.contentTypeKey]).contentType?.conforms(to: .image)) == true
                    else { continue }
                    source = CGImageSourceCreateWithURL(file as CFURL, nil)
                    if source != nil { break }
                }
            }
            guard let source else {
                DispatchQueue.main.async { self.notice("Copy an image or screenshot, then paste it here.") }
                return
            }
            do {
                let image = try self.store.importImage(source, pastedAt: pastedAt)
                DispatchQueue.main.async { self.deliver(BoardEvent(type: "pasted", image: image)) }
            } catch BoardError.imageTooLarge {
                DispatchQueue.main.async { self.notice("That image is too large to add.") }
            } catch {
                DispatchQueue.main.async { self.notice("The clipboard image couldn’t be added.") }
            }
        }
    }

    private func exportImage(_ id: String, suggestedName: String) {
        let ext = (try? store.load())?.images.first(where: { $0.id == id })?.originalExtension
        let source = ext.map { store.originalURL(id, ext: $0) } ?? store.imageURL(id)
        guard FileManager.default.fileExists(atPath: source.path) else {
            notice("The selected file is unavailable.")
            return
        }
        let invalid = CharacterSet.controlCharacters.union(CharacterSet(charactersIn: "/\\:"))
        let safe = suggestedName.components(separatedBy: invalid).joined(separator: "-")
            .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ".")))
        let base = String(safe.prefix(90))
        let panel = NSSavePanel()
        let suffix = ext ?? "png"
        if !suffix.isEmpty, let type = UTType(filenameExtension: suffix) { panel.allowedContentTypes = [type] }
        let stem = base.isEmpty ? (ext == nil ? "image" : "file") : base
        panel.nameFieldStringValue = suffix.isEmpty || stem.lowercased().hasSuffix("." + suffix.lowercased())
            ? stem : stem + "." + suffix
        panel.beginSheetModal(for: window) { response in
            guard response == .OK, let url = panel.url else { return }
            self.importQueue.async {
                do { try self.store.exportCopy(of: source, to: url) }
                catch { DispatchQueue.main.async { self.notice("Couldn’t export the file.") } }
            }
        }
    }

    @objc private func exportSelectedImage() { deliver(BoardEvent(type: "export-image")) }
    @objc private func removeImage() { deliver(BoardEvent(type: "remove-image")) }
    @objc private func undoEdit() { deliver(BoardEvent(type: "undo")) }
    @objc private func zoomIn() { deliver(BoardEvent(type: "zoom-in")) }
    @objc private func zoomOut() { deliver(BoardEvent(type: "zoom-out")) }
    @objc private func actualSize() { deliver(BoardEvent(type: "zoom-reset")) }
    @objc private func fit() { deliver(BoardEvent(type: "fit")) }

    private func installMenu() {
        let menu = NSMenu()
        NSApp.mainMenu = menu

        func submenu(_ title: String) -> NSMenu {
            let root = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            let child = NSMenu(title: title)
            root.submenu = child
            menu.addItem(root)
            return child
        }

        func add(_ menu: NSMenu, _ title: String, _ action: Selector, _ key: String, target: AnyObject? = nil) {
            let item = menu.addItem(withTitle: title, action: action, keyEquivalent: key)
            item.target = target
        }

        let app = submenu("Paste")
        add(app, "About Paste", #selector(NSApplication.orderFrontStandardAboutPanel(_:)), "", target: NSApp)
        app.addItem(.separator())
        add(app, "Quit Paste", #selector(NSApplication.terminate(_:)), "q", target: NSApp)
        let file = submenu("File")
        let picker = file.addItem(withTitle: "Import Files…", action: #selector(chooseFiles), keyEquivalent: "i")
        picker.keyEquivalentModifierMask = .control
        picker.target = self
        add(file, "Export…", #selector(exportSelectedImage), "s", target: self)
        let edit = submenu("Edit")
        add(edit, "Undo", #selector(undoEdit), "z", target: self)
        add(edit, "Paste Image", #selector(pasteImage), "v", target: self)
        add(edit, "Remove Item", #selector(removeImage), "", target: self)
        let view = submenu("View")
        add(view, "Zoom In", #selector(zoomIn), "=", target: self)
        add(view, "Zoom Out", #selector(zoomOut), "-", target: self)
        add(view, "Actual Size", #selector(actualSize), "0", target: self)
        add(view, "Fit Board", #selector(fit), "1", target: self)
        let windows = submenu("Window")
        add(windows, "Close", #selector(NSWindow.performClose(_:)), "w")
        add(windows, "Minimize", #selector(NSWindow.performMiniaturize(_:)), "m")
        NSApp.windowsMenu = windows
    }

    private func expectJS(_ script: String, _ description: String, attempts: Int = 50,
                          then: @escaping () -> Void) {
        guard attempts > 0 else { testFailure(description); return }
        browser.evaluateJavaScript(script) { result, error in
            if result as? Bool == true { then() }
            else {
                if let error, attempts == 1 { self.testFailure(description + ": " + error.localizedDescription); return }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                    self.expectJS(script, description, attempts: attempts - 1, then: then)
                }
            }
        }
    }

    private func beginTest() {
        expectTheme(.aqua, background: "rgb(255, 255, 255)", accent: "rgb(196, 49, 23)", grid: "56, 58, 59") {
            self.testCursorAssets {
                self.clipboard.clearContents()
                self.clipboard.setString("A plain-text fixture", forType: .string)
                self.pasteImage()
                let rejected = """
                    document.querySelectorAll('.tile').length === 0 &&
                    document.querySelector('[role="status"]')?.textContent.includes('Copy an image')
                    """
                self.expectJS(rejected, "a text-only clipboard was not rejected") { self.testImagePaste() }
            }
        }
    }

    private func testCursorAssets(then: @escaping () -> Void) {
        let load = """
            const cursors = ['arrow', 'hand', 'plus', 'text', 'horizontal', 'vertical', 'diagonal-up', 'diagonal-down'];
            const loaded = await Promise.all(cursors.map(name => new Promise(resolve => {
              const image = new Image();
              image.onload = () => resolve(image.naturalWidth === 24 && image.naturalHeight === 24);
              image.onerror = () => resolve(false);
              image.src = '/cursors/' + name + '.svg';
            })));
            const board = getComputedStyle(document.querySelector('.board'));
            const missing = cursors.filter((_, index) => !loaded[index]);
            const size = board.backgroundSize;
            const menuCursor = getComputedStyle(document.querySelector('.date-filter')).cursor;
            return {missing, size, menuCursor};
            """
        browser.callAsyncJavaScript(load, arguments: [:], in: nil, in: .page) { result in
            guard case .success(let value) = result, let state = value as? [String: Any]
            else { self.testFailure("could not load the tomato cursor assets: " + String(describing: result)); return }
            let missing = state["missing"] as? [String] ?? []
            let size = state["size"] as? String ?? ""
            let menuCursor = state["menuCursor"] as? String ?? ""
            guard missing.isEmpty, size.split(separator: ",").allSatisfy({
                $0.trimmingCharacters(in: .whitespaces) == "32px 32px"
            }), menuCursor.contains("/cursors/hand.svg") else {
                self.testFailure("unexpected canvas cursor or grid: " + String(describing: state))
                return
            }
            then()
        }
    }

    private func expectTheme(_ appearance: NSAppearance.Name, background: String, accent: String, grid: String,
                             then: @escaping () -> Void) {
        window.appearance = NSAppearance(named: appearance)
        let script = """
            (() => {
              const canvas = document.querySelector('.board');
              const accent = document.querySelector('.selected, .empty kbd');
              if (!canvas || !accent) return false;
              const color = getComputedStyle(accent)[accent.matches('kbd') ? 'color' : 'outlineColor'];
              const style = getComputedStyle(canvas);
              return style.backgroundColor === '\(background)' && color === '\(accent)'
                && style.backgroundImage.includes('radial-gradient')
                && style.backgroundPosition === '0px 0px'
                && style.backgroundImage.includes('\(grid)') && style.cursor.includes('/cursors/plus.svg');
            })()
            """
        expectJS(script, "the board did not update to " + appearance.rawValue, then: then)
    }

    private func testImagePaste() {
        guard let context = CGContext(data: nil, width: 40, height: 24, bitsPerComponent: 8,
                                      bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { testFailure("test image context unavailable"); return }
        context.setFillColor(red: 0.2, green: 0.4, blue: 0.3, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: 40, height: 24))
        guard let image = context.makeImage(),
              let png = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])
        else { testFailure("test PNG unavailable"); return }
        clipboard.clearContents()
        clipboard.setData(png, forType: .png)
        guard let commandV = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command,
                                             timestamp: 0, windowNumber: 0, context: nil,
                                             characters: "v", charactersIgnoringModifiers: "v",
                                             isARepeat: false, keyCode: 9),
              NSApp.mainMenu?.performKeyEquivalent(with: commandV) == true
        else { testFailure("Command–V did not reach the paste command"); return }
        awaitTestState(80)
    }

    private func awaitTestState(_ attempts: Int) {
        guard attempts > 0 else { testFailure("clipboard image never appeared"); return }
        let check = """
            (() => {
              const image = document.querySelector('.tile img');
              return Boolean(image && image.complete && image.naturalWidth === 40);
            })()
            """
        browser.evaluateJavaScript(check) { result, error in
            if let error { self.testFailure(error.localizedDescription); return }
            if result as? Bool == true { self.testZoomAndPan() }
            else {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.10) {
                    self.awaitTestState(attempts - 1)
                }
            }
        }
    }

    private func testZoomAndPan() {
        zoomIn()
        let input = """
            (() => {
              const board = document.querySelector('.board');
              const camera = () => window.pasteDeskReceive({type: 'snapshot'}).camera;
              board.dispatchEvent(new WheelEvent('wheel', {deltaX: 48, deltaY: 23, cancelable: true}));
              const panned = camera();
              const point = {x: 130, y: 90};
              const rect = board.getBoundingClientRect();
              const options = {clientX: rect.left + point.x, clientY: rect.top + point.y, cancelable: true};
              const anchor = state => ({
                x: (point.x - state.x) / state.zoom,
                y: (point.y - state.y) / state.zoom
              });
              board.dispatchEvent(new WheelEvent('wheel', {...options, deltaY: -80}));
              const zoomed = camera();
              board.dispatchEvent(new WheelEvent('wheel', {...options, deltaY: 80}));
              const restored = camera();
              const near = (a, b) => Math.abs(a - b) < 0.00001;
              return zoomed.zoom > panned.zoom
                && near(anchor(zoomed).x, anchor(panned).x) && near(anchor(zoomed).y, anchor(panned).y)
                && near(restored.zoom, panned.zoom) && near(restored.x, panned.x) && near(restored.y, panned.y);
            })()
            """
        browser.evaluateJavaScript(input) { result, error in
            guard error == nil, result as? Bool == true
            else { self.testFailure("plain wheel zoom did not preserve the position under the pointer"); return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                do {
                    let board = try self.store.load()
                    guard board.images.count == 1, board.images[0].width == 40,
                          abs(board.camera.zoom - 1.25) < 0.00001, board.camera.x < -48, board.camera.y < -23
                    else { self.testFailure("paste, zoom or pan was not saved"); return }
                    self.pasteImage()
                    self.testDuplicateAndCopyID()
                } catch { self.testFailure(error.localizedDescription) }
            }
        }
    }

    private func testDuplicateAndCopyID(_ attempts: Int = 40) {
        guard attempts > 0 else { testFailure("duplicate paste did not produce two images"); return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.10) {
            do {
                let board = try self.store.load()
                guard board.images.count == 2 else { self.testDuplicateAndCopyID(attempts - 1); return }
                let id = board.images[1].id
                guard UUID(uuidString: id) != nil, id != board.images[0].id
                else { self.testFailure("two pastes of the same image must have different UUIDs"); return }
                let click = """
                    (() => {
                      if (document.querySelector('.image-id')?.textContent !== '\(id)') return false;
                      const copy = document.querySelector('[aria-label="Copy image UUID"]');
                      if (!copy) return false;
                      copy.click();
                      return true;
                    })()
                    """
                self.browser.evaluateJavaScript(click) { value, error in
                    guard error == nil, value as? Bool == true
                    else { self.testFailure("the selected image UUID or its copy control did not appear"); return }
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.20) {
                        guard self.clipboard.string(forType: .string) == id
                        else { self.testFailure("Copy ID did not put the selected UUID on the clipboard"); return }
                        self.testModel { self.testAppearanceAndResize() }
                    }
                }
            } catch { self.testFailure(error.localizedDescription) }
        }
    }

    private func testModel(then: @escaping () -> Void) {
        let named = """
            (() => {
              const images = window.pasteDeskReceive?.({type: 'snapshot'}).images;
              return images?.length === 2 && images.every(image => image.name === 'image');
            })()
            """
        expectJS(named, "the bundled detector did not process both images", attempts: 260) {
            let rename = """
                (() => {
                  const input = document.querySelector('.image-name');
                  if (!input || input.value !== 'image') return false;
                  Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value').set.call(input, 'my-image');
                  input.dispatchEvent(new Event('input', {bubbles: true}));
                  return true;
                })()
                """
            self.browser.evaluateJavaScript(rename) { value, _ in
                guard value as? Bool == true
                else { self.testFailure("the suggested name wasn't editable"); return }
                let check = "window.pasteDeskReceive?.({type: 'snapshot'}).images[1]?.name === 'my-image'"
                self.expectJS(check, "the edited name did not reach the board", then: then)
            }
        }
    }

    private func testAppearanceAndResize() {
        expectTheme(.darkAqua, background: "rgb(32, 32, 32)", accent: "rgb(255, 119, 94)", grid: "248, 245, 233") {
            self.expectTheme(.aqua, background: "rgb(255, 255, 255)", accent: "rgb(196, 49, 23)", grid: "56, 58, 59") {
                self.testFreeMoveWithSnap()
            }
        }
    }

    private func testFreeMoveWithSnap() {
        guard let board = try? store.load(), board.images.count == 2, board.snapping != false
        else { testFailure("board was not ready for the Snap test"); return }
        let start = board.images[1]
        let x = start.x + 200 / board.camera.zoom
        let y = start.y + 213 / board.camera.zoom
        dragHandle("body", x: 200, y: 213) {
            let moved = """
                (() => {
                  const image = window.pasteDeskReceive({type: 'snapshot'}).images[1];
                  return Math.abs(image.x - \(x)) < 0.001 && Math.abs(image.y - \(y)) < 0.001;
                })()
                """
            self.expectJS(moved, "Snap moved the image to a grid line") {
                self.dragHandle("e", x: 17, y: 0) {
                    let width = 40 + 17 / board.camera.zoom
                    let resized = "Math.abs(window.pasteDeskReceive({type: 'snapshot'}).images[1].width - \(width)) < 0.001"
                    self.expectJS(resized, "Snap resized the image to a grid line") {
                        self.undoEdit()
                        let undone = "window.pasteDeskReceive({type: 'snapshot'}).images[1].width === 40"
                        self.expectJS(undone, "Undo did not restore the resized image") {
                            self.testResizeAndSnap()
                        }
                    }
                }
            }
        }
    }

    private func dragHandle(_ edge: String, x: Int, y: Int, disableSnap: Bool = false,
                            then: @escaping () -> Void) {
        let drag = """
            (() => {
              const board = document.querySelector('.board');
              const tile = document.querySelector('.selected');
              const snap = document.querySelector('[aria-label="Snap"]');
              if (!board || !tile || !snap) return false;
              const cursors = {
                n: 'vertical', s: 'vertical', e: 'horizontal', w: 'horizontal',
                ne: 'diagonal-up', sw: 'diagonal-up', nw: 'diagonal-down', se: 'diagonal-down'
              };
              for (const [direction, cursor] of Object.entries(cursors)) {
                const zone = tile.querySelector('[data-resize="' + direction + '"]');
                if (!zone || !getComputedStyle(zone).cursor.includes('/cursors/' + cursor + '.svg')) return false;
              }
              if (\(disableSnap)) snap.click();
              const handle = '\(edge)' === 'body' ? tile : tile.querySelector('[data-resize="\(edge)"]');
              const capture = board.setPointerCapture;
              board.setPointerCapture = () => {}; // Synthetic pointers have no native capture.
              const options = {pointerId: 1, bubbles: true, button: 0};
              try {
                handle.dispatchEvent(new PointerEvent('pointerdown', options));
                board.dispatchEvent(new PointerEvent('pointermove', {...options, clientX: \(x), clientY: \(y)}));
                board.dispatchEvent(new PointerEvent('pointerup', {...options, clientX: \(x), clientY: \(y)}));
              } finally {
                board.setPointerCapture = capture;
              }
              return true;
            })()
            """
        browser.evaluateJavaScript(drag) { value, error in
            guard error == nil, value as? Bool == true
            else { self.testFailure("the directional resize zones were missing"); return }
            then()
        }
    }

    private func testResizeAndSnap() {
        dragHandle("se", x: 50, y: 30, disableSnap: true) {
            let resized = """
                (() => {
                  const state = window.pasteDeskReceive?.({type: 'snapshot'});
                  return state?.snapping === false && Math.abs(state.images[1].width - 80) < 0.001
                    && Math.abs(state.images[1].height - 48) < 0.001;
                })()
                """
            self.expectJS(resized, "corner resizing did not preserve the aspect ratio") {
                self.testSideResizeAndControlUndo()
            }
        }
    }

    private func testSideResizeAndControlUndo() {
        dragHandle("w", x: -25, y: 12) {
            let sideResized = """
                (() => {
                  const image = window.pasteDeskReceive?.({type: 'snapshot'}).images[1];
                  return Math.abs(image.width - 100) < 0.001 && Math.abs(image.height - 48) < 0.001;
                })()
                """
            self.expectJS(sideResized, "side resizing changed the wrong axis") {
                let key = "window.dispatchEvent(new KeyboardEvent('keydown', {key:'z', ctrlKey:true, cancelable:true}))"
                self.browser.evaluateJavaScript(key) { _, error in
                    guard error == nil else { self.testFailure("Control–Z did not reach the canvas"); return }
                    let restored = "Math.abs(window.pasteDeskReceive?.({type: 'snapshot'}).images[1].width - 80) < 0.001"
                    self.expectJS(restored, "Control–Z did not undo side resizing") {
                        self.testRemoveAndUndo()
                    }
                }
            }
        }
    }

    private func testRemoveAndUndo() {
        browser.evaluateJavaScript("window.dispatchEvent(new KeyboardEvent('keydown', {key:'Delete'}))") { _, error in
            if let error { self.testFailure(error.localizedDescription); return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                do {
                    guard try self.store.load().images.count == 1
                    else { self.testFailure("Delete did not remove the selected image"); return }
                    self.undoEdit()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                        do {
                            guard try self.store.load().images.count == 2
                            else { self.testFailure("Undo did not restore the image"); return }
                            try self.prepareDateFixture()
                            self.loaded = false
                            self.browser.reload()
                            self.testReopen()
                        } catch { self.testFailure(error.localizedDescription) }
                    }
                } catch { self.testFailure(error.localizedDescription) }
            }
        }
    }

    private func prepareDateFixture() throws {
        var board = try store.load()
        let currentID = board.images[0].id
        guard let fileDate = store.originalPasteDate(for: currentID),
              let earlier = Calendar.current.date(from: DateComponents(year: 2001, month: 2, day: 3, hour: 12)),
              let pasteDate = board.images[0].pastedAt,
              abs(pasteDate - fileDate) < 60_000 else { throw BoardError.invalidBoard }
        // Simulate reopening an image saved before Paste tracked paste dates.
        board.images[0].pastedAt = nil
        board.images[1].pastedAt = pasteTimestamp(earlier)
        try store.save(board)
        guard try store.load().images[0].pastedAt == fileDate else { throw BoardError.invalidBoard }
    }

    private func testReopen(_ attempts: Int = 40) {
        guard attempts > 0 else { testFailure("saved board did not reload"); return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.10) {
            guard self.loaded else { self.testReopen(attempts - 1); return }
            let restored = """
                (() => {
                  const snap = document.querySelector('[aria-label="Snap"]');
                  const board = window.pasteDeskReceive?.({type: 'snapshot'});
                  return document.querySelectorAll('.tile').length === 2
                    && document.querySelector('.tile img')?.naturalWidth === 40
                    && snap?.getAttribute('aria-pressed') === 'false'
                    && board.images[0].name === 'image' && board.images[1].name === 'my-image'
                    && Math.abs(board.images[1].width - 80) < 0.001
                    && Math.abs(board.images[1].height - 48) < 0.001;
                })()
                """
            self.browser.evaluateJavaScript(restored) { value, _ in
                guard value as? Bool == true else { self.testReopen(attempts - 1); return }
                self.testDateFilters { self.testFinderImport { self.testOptionalPhotoFixtures() } }
            }
        }
    }

    private func chooseDateFilter(_ value: String, then: @escaping () -> Void) {
        let choose = """
            (() => {
              const select = document.querySelector('.date-filter');
              if (!select) return false;
              select.value = '\(value)';
              select.dispatchEvent(new Event('change', {bubbles: true}));
              return true;
            })()
            """
        browser.evaluateJavaScript(choose) { result, _ in
            guard result as? Bool == true else { self.testFailure("date filter menu was missing"); return }
            then()
        }
    }

    private func testDateFilters(then: @escaping () -> Void) {
        chooseDateFilter("last7") {
            self.expectJS("document.querySelectorAll('.tile').length === 1",
                          "Last 7 days did not filter the board") {
                self.chooseDateFilter("custom") {
                    let fillDates = """
                        (() => {
                          const dates = document.querySelectorAll('.date-range input');
                          if (dates.length !== 2) return false;
                          const set = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value').set;
                          for (const date of dates) {
                            set.call(date, '2001-02-03');
                            date.dispatchEvent(new Event('input', {bubbles: true}));
                          }
                          return true;
                        })()
                        """
                    self.expectJS(fillDates, "custom date inputs did not appear") {
                        let olderImage = """
                            document.querySelectorAll('.tile').length === 1 &&
                            document.querySelector('.tile').dataset.imageId ===
                            window.pasteDeskReceive({type: 'snapshot'}).images[1].id
                            """
                        self.expectJS(olderImage, "custom dates did not show the older image") {
                            self.chooseDateFilter("all") {
                                self.expectJS("document.querySelectorAll('.tile').length === 2",
                                              "All dates did not restore both images", then: then)
                            }
                        }
                    }
                }
            }
        }
    }

    private func testFinderImport(then: @escaping () -> Void) {
        do {
            let item = try store.load().images[0]
            let input = store.folder.appendingPathComponent("large.png")
            try FileManager.default.copyItem(at: store.imageURL(item.id), to: input)
            let handle = try FileHandle(forWritingTo: input)
            try handle.truncate(atOffset: 20_000_001)
            try handle.close()
            testSelection = [input, store.imageURL(item.id)]
            defer { testSelection = nil }
            guard let shortcut = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .control,
                                                   timestamp: 0, windowNumber: 0, context: nil,
                                                   characters: "\t", charactersIgnoringModifiers: "i",
                                                   isARepeat: false, keyCode: 34),
                  NSApp.mainMenu?.performKeyEquivalent(with: shortcut) == true else {
                testFailure("Control–I did not reach the importer")
                return
            }
            expectJS("!!document.querySelector('.squeeze.working .tube')", "missing squeeze animation") {
                let success = """
                    document.querySelectorAll('.tile').length === 4 &&
                    document.querySelector('.squeeze.success')?.textContent.includes('successfully squeezed :)') &&
                    document.querySelector('.tile.selected img')?.naturalWidth === 40
                    """
                self.expectJS(success, "missing multi-file import or success popup", attempts: 100) {
                    self.undoEdit()
                    self.expectJS("document.querySelectorAll('.tile').length === 2", "batch undo failed") {
                        let pasteboard = NSPasteboard.withUniqueName()
                        defer { pasteboard.releaseGlobally() }
                        guard pasteboard.writeObjects([self.store.imageURL(item.id) as NSURL]),
                              self.browser.acceptFiles(pasteboard, at: NSPoint(x: 220, y: 180)) else {
                            self.testFailure("File drop rejected")
                            return
                        }
                        let placed = """
                            (() => {
                              const tile = document.querySelector('.tile.selected')?.getBoundingClientRect();
                              return document.querySelectorAll('.tile').length === 3 && tile &&
                                Math.abs(tile.x + tile.width / 2 - 220) < 2 &&
                                Math.abs(tile.y + tile.height / 2 - 180) < 2;
                            })()
                            """
                        self.expectJS(placed, "Dropped file misplaced") {
                            self.undoEdit()
                            self.expectJS("document.querySelectorAll('.tile').length === 2", "Drop undo failed", then: then)
                        }
                    }
                }
            }
        } catch { testFailure(error.localizedDescription) }
    }

    private func testOptionalPhotoFixtures() {
        let args = CommandLine.arguments
        if let flag = args.firstIndex(of: "--vision-fixtures"), args.indices.contains(flag + 1) {
            let fixtures = URL(fileURLWithPath: args[flag + 1], isDirectory: true)
            testPhoto("phone", in: fixtures, expectedCount: 3) {
                self.testPhoto("book", in: fixtures, expectedCount: 4) { self.finishTests() }
            }
        } else {
            finishTests()
        }
    }

    private func testPhoto(_ label: String, in folder: URL, expectedCount: Int, then: @escaping () -> Void) {
        let photo = folder.appendingPathComponent(label).appendingPathExtension("jpg")
        guard let data = try? Data(contentsOf: photo) else { testFailure("missing photo: " + label); return }
        clipboard.clearContents()
        clipboard.setData(data, forType: .init(UTType.jpeg.identifier))
        pasteImage()
        let received = """
            (() => {
              const images = window.pasteDeskReceive?.({type: 'snapshot'}).images;
              return images?.length === \(expectedCount) && typeof images.at(-1)?.name === 'string';
            })()
            """
        expectJS(received, "timed out recognizing the " + label + " photo", attempts: 230) {
            do {
                let name = try self.store.load().images.last?.name
                guard name?.components(separatedBy: "-and-").contains(label) == true else {
                    self.testFailure("expected " + label + ", received " + (name ?? "(no name)"))
                    return
                }
                print("Named the \(label) photo \(name ?? "image").png")
                then()
            } catch { self.testFailure(error.localizedDescription) }
        }
    }

    private func finishTests() {
        clipboard.releaseGlobally()
        try? FileManager.default.removeItem(at: store.folder)
        print("Verified paste-date filtering and migration, offline naming, editable filenames, fixed 32-point dots, pointer-centered wheel zoom, tomato cursor assets, free movement and resizing with Snap enabled, Control–Z, clipboard and board reload.")
        exit(0)
    }

    private func testFailure(_ message: String) {
        FileHandle.standardError.write(Data(("Self-test failed: " + message + "\n").utf8))
        clipboard.releaseGlobally()
        try? FileManager.default.removeItem(at: store.folder)
        exit(1)
    }
}

#if FILE_TESTS
try await runFileTests()
#else
let testMode = CommandLine.arguments.contains("--self-test")
let folder = testMode
    ? FileManager.default.temporaryDirectory.appendingPathComponent("paste-desk-test-" + UUID().uuidString)
    : FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Paste Desk", isDirectory: true)
let app = NSApplication.shared
private let delegate = AppDelegate(store: BoardStore(folder: folder),
                           clipboard: testMode ? .withUniqueName() : .general, testMode: testMode)
app.setActivationPolicy(testMode ? .prohibited : .regular)
app.delegate = delegate
app.run()
#endif
