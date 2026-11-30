import AppKit
import ImageIO
import UniformTypeIdentifiers
import WebKit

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

    var isValid: Bool {
        UUID(uuidString: id)?.uuidString == id && x.isFinite && y.isFinite
            && width.isFinite && height.isFinite && width > 0 && height > 0
    }
}

private struct Board: Codable {
    var camera = Camera(x: 0, y: 0, zoom: 1)
    var images: [Tile] = []

    var isValid: Bool {
        camera.isValid && images.allSatisfy(\.isValid)
            && Set(images.map(\.id)).count == images.count
    }
}

private struct IncomingImage: Encodable {
    let id: String
    let width: Int
    let height: Int
}

private struct BoardEvent: Encodable {
    let type: String
    var board: Board?
    var image: IncomingImage?
    var message: String?
    var warning: String?
}

private enum BoardError: Error {
    case invalidBoard
    case imageTooLarge
    case unreadableImage
}

private final class BoardStore {
    let folder: URL
    private var images: URL { folder.appendingPathComponent("Images", isDirectory: true) }
    private var manifest: URL { folder.appendingPathComponent("board.json") }

    init(folder: URL) { self.folder = folder }

    func imageURL(_ id: String) -> URL {
        images.appendingPathComponent(id).appendingPathExtension("png")
    }

    func prepare() throws {
        try FileManager.default.createDirectory(at: images, withIntermediateDirectories: true)
    }

    func load() throws -> Board {
        guard FileManager.default.fileExists(atPath: manifest.path) else { return Board() }
        let board = try JSONDecoder().decode(Board.self, from: Data(contentsOf: manifest))
        guard board.isValid else { throw BoardError.invalidBoard }
        return board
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
        let files = (try? FileManager.default.contentsOfDirectory(
            at: images, includingPropertiesForKeys: [.isRegularFileKey], options: [.skipsHiddenFiles]
        )) ?? []
        for url in files {
            let id = url.deletingPathExtension().lastPathComponent
            if url.pathExtension == "png", UUID(uuidString: id)?.uuidString == id, !keep.contains(id) {
                try? FileManager.default.removeItem(at: url)
            }
        }
    }

    func save(_ board: Board) throws {
        guard board.isValid else { throw BoardError.invalidBoard }
        try JSONEncoder().encode(board).write(to: manifest, options: .atomic)
    }

    func importImage(_ source: CGImageSource) throws -> IncomingImage {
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
        let staging = images.appendingPathComponent(".import-" + id)
        defer { try? FileManager.default.removeItem(at: staging) }
        guard let destination = CGImageDestinationCreateWithURL(staging as CFURL, UTType.png.identifier as CFString, 1, nil)
        else { throw BoardError.unreadableImage }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw BoardError.unreadableImage }
        try FileManager.default.moveItem(at: staging, to: imageURL(id))
        return IncomingImage(id: id, width: image.width, height: image.height)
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
        case "/app.css": file = resources.appendingPathComponent("app.css"); mime = "text/css"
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

private final class AppDelegate: NSObject, NSApplicationDelegate, WKScriptMessageHandler, WKNavigationDelegate {
    private let store: BoardStore
    private let clipboard: NSPasteboard
    private var window: NSWindow!
    private var browser: WKWebView!
    private var saveAllowed = true
    private var loaded = false
    private var startupWarning: String?
    private let importQueue = DispatchQueue(label: "local.pastedesk.import")
    private let testMode: Bool
    private var testStarted = false

    init(store: BoardStore, clipboard: NSPasteboard, testMode: Bool) {
        self.store = store
        self.clipboard = clipboard
        self.testMode = testMode
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        do { try store.prepare() }
        catch {
            saveAllowed = false
            startupWarning = "Paste Desk couldn’t open its local storage."
        }

        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .nonPersistent()
        configuration.setURLSchemeHandler(BoardResources(store: store), forURLScheme: "pastedesk")
        configuration.userContentController.add(self, name: "board")
        browser = WKWebView(frame: .zero, configuration: configuration)
        browser.navigationDelegate = self

        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1040, height: 720),
                          styleMask: [.titled, .closable, .miniaturizable, .resizable],
                          backing: .buffered, defer: false)
        window.title = "Paste Desk"
        window.titleVisibility = .hidden
        window.backgroundColor = NSColor(srgbRed: 0.973, green: 0.980, blue: 0.965, alpha: 1)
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
                        startupWarning = "Paste Desk couldn’t read the saved board."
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
        case "save":
            persist(body["board"])
        default: break
        }
    }

    private func persist(_ snapshot: Any?) {
        guard saveAllowed, let fields = snapshot as? [String: Any] else { return }
        do {
            let data = try JSONSerialization.data(withJSONObject: fields)
            try store.save(JSONDecoder().decode(Board.self, from: data))
        } catch {
            notice("The board couldn’t be saved.")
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

    @objc private func pasteImage() {
        guard loaded, saveAllowed else { return }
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
                let image = try self.store.importImage(source)
                DispatchQueue.main.async { self.deliver(BoardEvent(type: "pasted", image: image)) }
            } catch BoardError.imageTooLarge {
                DispatchQueue.main.async { self.notice("That image is too large to add.") }
            } catch {
                DispatchQueue.main.async { self.notice("The clipboard image couldn’t be added.") }
            }
        }
    }

    @objc private func undoRemoval() { deliver(BoardEvent(type: "undo")) }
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

        let app = submenu("Paste Desk")
        add(app, "About Paste Desk", #selector(NSApplication.orderFrontStandardAboutPanel(_:)), "", target: NSApp)
        app.addItem(.separator())
        add(app, "Quit Paste Desk", #selector(NSApplication.terminate(_:)), "q", target: NSApp)
        let edit = submenu("Edit")
        add(edit, "Undo Image Removal", #selector(undoRemoval), "z", target: self)
        add(edit, "Paste Image", #selector(pasteImage), "v", target: self)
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

    private func beginTest() {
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
              board.dispatchEvent(new WheelEvent('wheel', {deltaX: 48, deltaY: 23, cancelable: true}));
              return Boolean(board);
            })()
            """
        browser.evaluateJavaScript(input) { _, error in
            if let error { self.testFailure(error.localizedDescription); return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                do {
                    let board = try self.store.load()
                    guard board.images.count == 1, board.images[0].width == 40,
                          board.camera.zoom == 1.25, board.camera.x < -48, board.camera.y < -23
                    else { self.testFailure("paste, zoom or pan was not saved"); return }
                    self.testRemoveAndUndo()
                } catch { self.testFailure(error.localizedDescription) }
            }
        }
    }

    private func testRemoveAndUndo() {
        browser.evaluateJavaScript("window.dispatchEvent(new KeyboardEvent('keydown', {key:'Delete'}))") { _, error in
            if let error { self.testFailure(error.localizedDescription); return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                do {
                    guard try self.store.load().images.isEmpty
                    else { self.testFailure("Delete did not remove the selected image"); return }
                    self.undoRemoval()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) {
                        do {
                            guard try self.store.load().images.count == 1
                            else { self.testFailure("Undo did not restore the image"); return }
                            self.loaded = false
                            self.browser.reload()
                            self.testReopen()
                        } catch { self.testFailure(error.localizedDescription) }
                    }
                } catch { self.testFailure(error.localizedDescription) }
            }
        }
    }

    private func testReopen(_ attempts: Int = 40) {
        guard attempts > 0 else { testFailure("saved board did not reload"); return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.10) {
            guard self.loaded else { self.testReopen(attempts - 1); return }
            self.browser.evaluateJavaScript("document.querySelector('.tile img')?.naturalWidth === 40") { value, _ in
                guard value as? Bool == true else { self.testReopen(attempts - 1); return }
                self.clipboard.releaseGlobally()
                try? FileManager.default.removeItem(at: self.store.folder)
                print("Verified clipboard paste, image rendering, zoom, pan, removal, undo and board reload.")
                exit(0)
            }
        }
    }

    private func testFailure(_ message: String) {
        FileHandle.standardError.write(Data(("Self-test failed: " + message + "\n").utf8))
        clipboard.releaseGlobally()
        try? FileManager.default.removeItem(at: store.folder)
        exit(1)
    }
}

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
