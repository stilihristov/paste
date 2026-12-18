# Paste

A local board for screenshots, images and files on **macOS 13+**. Drop references side by side, try a few layouts and export the original when you need it. Everything works offline.

![Paste walkthrough showing Form.png dropped between two posters, resized from a corner, aligned with Snap, then filtered by date](docs/paste.gif)

## Try it with three references

1. **Collect.** Drag files from Finder onto the board. To add a screenshot, press **⌃⇧⌘4**, select a region, then press **⌘V** in Paste.
2. **Compare.** Drag a corner to resize proportionally. Drag an edge to change just the width or height. Only the board layout changes.
3. **Arrange.** Drag a print beside another. **Snap** helps line up their edges. Hold **Option** to place it freely.

## Drop a 30 MB image

Find the file in Finder and drag it onto the board. For images over 20 MB, the tube squeezes while Paste prepares a smaller preview. The yellow confirmation appears after the board is saved. Turn on Reduce Motion in macOS for a still illustration.

![Selecting Paste-30MB.png in Downloads, dropping it onto the board and watching the Squeeze animation finish](docs/squeeze.gif)

Paste keeps the full original. Press **⌘S** to export it, even if you resized the preview. The same applies to PDFs, where the board shows just the first page.

## Find yesterday’s references

Open **All dates** and choose **Today**, **Yesterday** or **Last 7 days**. Paste uses the day you added each item. **Custom dates** includes both end dates. Return to **All dates** to see everything in its original position.

![Switching between today's Echo poster, yesterday's Alpine poster and all three prints from the last seven days](docs/dates.gif)

## Light and dark

Paste follows **System Settings → Appearance** on your Mac. Choose **Light** or **Dark** to switch, or **Auto** to follow the time of day. The comparison below plays automatically.

![A sliding divider reveals the same three posters on light and dark boards](docs/theme.gif)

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

Paste suggests editable names for clipboard images and exports them as PNGs. Clipboard image naming uses the bundled COCO-SSD Lite model. The worker starts on paste and stops after 30 seconds of inactivity.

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
