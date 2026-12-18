# Paste

A local board for screenshots, images and files on **macOS 13+**. Drop references side by side, try a few layouts and export the original when you need it. Everything works offline.

![Paste walkthrough showing Form.png dropped between two posters, resized from a corner, aligned with Snap, then filtered by date](docs/paste.gif)

## Try it with three references

1. **Collect.** Drag files from Finder onto the board. To add a screenshot, press **⌃⇧⌘4**, select a region, then press **⌘V** in Paste.
2. **Compare.** Drag a corner to resize proportionally. Drag an edge to change just the width or height. Only the board layout changes.
3. **Arrange.** Drag a print beside another. **Snap** helps line up their edges. Hold **Option** to place it freely.
4. **Find today's work.** Choose **All dates → Today** to hide older references. Choose **All dates** again to restore the full layout. Custom ranges include both dates and use the local time you added each item.

## Why keep a board?

- **Keep the original.** Paste stores a local copy of each imported file. A PDF shows its first page on the board, but **⌘S** exports the entire PDF. Files without a preview get a named card.
- **Give screenshots useful names.** An on-device model suggests names for clipboard images. Edit the name in the footer and export a PNG. Each item also has a unique ID you can copy.
- **Stay oriented.** Zoom toward the pointer while the background dots stay still. Paste follows your Mac's light or dark appearance.
- **Keep large images manageable.** Above 20 MB, Paste shows the Squeeze animation while preparing a preview up to 2,560 pixels on its longest side. Other imported image previews go up to 4,096 pixels. Reduce Motion keeps the illustration still.

## Board controls

| Action | Shortcut or gesture |
| --- | --- |
| Import one or more files | **⌃I** or **Import** |
| Pan | Drag the background, hold **Space** and drag, or scroll horizontally |
| Zoom | Scroll vertically, pinch, **⌘=** or **⌘−** |
| Reset zoom / fit all | **⌘0** / **⌘1** |
| Remove selected item | **Delete** |
| Undo a paste, import, move, resize or removal | **⌘Z** or **⌃Z** during the current session |
| Export selected item | **⌘S** |

## Local storage and privacy

Paste saves the board, previews and imported originals in `~/Library/Application Support/Paste Desk`. Allow space for the full files even when their previews are small. Removing an item from the board can leave copies on disk until the next load. Recovery files can delay cleanup further.

Clipboard image naming uses the bundled COCO-SSD Lite model. The worker starts on paste and stops after 30 seconds of inactivity.

## Build from source

On macOS 13 or later with the Xcode Command Line Tools and Node.js installed, run:

```sh
npm ci
npm run build
open "build/Paste.app"
```

The build produces a locally signed app for the Mac's current architecture. The app uses React Native Web inside an AppKit and WebKit host. Run the JavaScript, file handling and app integration tests with the following commands.

```sh
npm test
bash test-files.sh
"build/Paste.app/Contents/MacOS/Paste" --self-test
```

The integration test uses a private clipboard, temporary board storage, and its own window appearance settings.

To verify real object detection, pass `--vision-fixtures /path/to/fixtures` alongside `--self-test`. The folder should contain `phone.jpg` and `book.jpg` showing one prominent object each.

## Mac installer

After `npm ci`, run `npm run installer` on macOS. This builds a fresh app for
the current CPU and verifies a compressed disk image in `build/`.

Open the DMG, drag Paste onto Applications, then eject the disk image.
Quit Paste before upgrading. Only replace an existing Paste.app if it is
this board app. Board data stays in Application Support.

The local build is ad hoc signed and the disk image is unsigned. Gatekeeper
may block downloaded copies. Public distribution requires Developer ID
signing and notarization.
