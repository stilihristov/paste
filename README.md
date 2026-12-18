# Paste

Paste is a local file and screenshot board for macOS. Its interface uses React Native Web with a small AppKit and WebKit host.

- Copy an image, switch to Paste, and press **⌘V**. To capture a region straight to the clipboard, use **Control–Shift–⌘–4**.
- Drag files from Finder onto the board to place them around the drop point. Undo the batch with **⌘Z**.
- Press **Control–I**, click **Import**, or choose **File → Import Files…**. Select one or more files in Finder. Paste keeps a local copy of each original. Use **⌘Z** to undo the whole selection.
- TIFF, JPEG, PNG, BMP, HEIC and other supported images appear as previews. PDFs show page one, and multi-frame images show the first frame. Paste requests Quick Look thumbnails for other files and shows a named file card when no preview is available.
- For an image larger than 20 MB (20,000,000 bytes), the tomato tube squeezes while the board preview is prepared. The preview is limited to 2,560 pixels on its longest side. Other image previews are limited to 4,096 pixels. The confirmation appears once the board is saved. Reduce Motion keeps the illustration still.
- **Export** or **⌘S** saves the original imported file in its original format. Clipboard pastes export as PNG.
- Each paste gets a UUID, including repeated pastes of the same image. Select an image to see or copy its ID.
- For clipboard images, Paste suggests an image name from the objects it detects. Edit the name in the footer and choose **Export** or press **⌘S** to save a PNG with that name.
- Drag inside an image to move it. Drag any corner to resize it proportionally, or drag an edge to change just its width or height. The cursor shows the resize direction.
- **Snap** in the footer helps align nearby images as you move or resize them. Hold **Option** while dragging to bypass alignment.
- Use the **All dates** menu to filter by the date an image was pasted, in local time. In **Custom dates**, From and Through include their whole day. Older images use the original PNG file date when it is available.
- Drag the background, hold **Space** and drag, or scroll horizontally to pan.
- Paste follows **System Settings → Appearance**. Background dots stay 32 points apart and remain stationary while you pan or zoom.
- Scroll up or down to zoom toward the pointer. You can also pinch to zoom. **⌘=** and **⌘−** also zoom. **⌘0** resets zoom and **⌘1** fits all images.
- Select an image and press **Delete** to remove it. **Control–Z** or **⌘Z** undoes a paste, move, resize, or removal during the current session.

The board is saved locally and works offline. The bundled COCO-SSD Lite detector runs on-device in a worker that starts on paste and stops after 30 seconds of inactivity. Paste uses the existing `~/Library/Application Support/Paste Desk` folder so boards from the earlier build reopen in Paste.

## Build from source

On macOS 13 or later with the Xcode Command Line Tools and Node.js installed, run:

```sh
npm ci
npm run build
open "build/Paste.app"
```

The build produces a locally signed app for the Mac's current architecture. Run the geometry and naming unit tests and the app integration test with:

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
