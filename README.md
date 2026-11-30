# Paste Desk

Paste Desk is a local screenshot board for macOS. Its interface uses React Native Web with a small AppKit and WebKit host.

## Use it

- Copy an image, switch to Paste Desk, and press **⌘V**. To capture a region straight to the clipboard, use **Control–Shift–⌘–4**.
- Drag an image to arrange it. Drag the background, scroll in either direction, or hold **Space** and drag to pan.
- Pinch or hold **⌘** while scrolling to zoom. **⌘=** and **⌘−** also zoom. **⌘0** resets zoom and **⌘1** fits all images.
- Select an image and press **Delete** to remove it. **⌘Z** restores the last removed image during the current session.

The board and PNG copies of pasted images are stored in `~/Library/Application Support/Paste Desk`. The app uses that folder and your clipboard. It runs offline and only reads the clipboard when you paste.

## Build from source

On macOS 13 or later with the Xcode Command Line Tools and Node.js installed, run:

```sh
npm ci
npm run build
open "build/Paste Desk.app"
```

The build produces a locally signed app for the Mac's current architecture. To verify the clipboard-to-board flow with a private test clipboard and temporary storage:

```sh
"build/Paste Desk.app/Contents/MacOS/PasteDesk" --self-test
```
