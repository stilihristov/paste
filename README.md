# Paste

A local board for screenshots, images and files on **macOS 13+**. Drop references side by side, try a few layouts and export the original when you need it. Everything works offline.

![Paste walkthrough showing Form.png dropped between two posters, resized from a corner, aligned with Snap, then filtered by date](docs/paste.gif)

[Build from source](#build-from-source) · [Mac installer](#mac-installer) · [Changelog](CHANGELOG.md) · [Privacy](PRIVACY.md) · [Contributing](CONTRIBUTING.md)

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
| Undo a paste, import, move, resize or removal | **⌘Z** or **⌃Z** |
| Redo | **⇧⌘Z** |
| Bring back removed items | **Edit → Restore Removed Items…** |
| Export selected item | **⌘S** |

## Local storage and privacy

Paste 1.8 stores the board in `~/Library/Application Support/Paste Desk`. The SQLite database (`paste.sqlite`) holds positions, stacking order, names, dates, view settings and the last 50 undoable edits. Undo and redo survive reopening the app. Previews and full originals stay in `Images` and `Originals`.

**Delete removes an item from the board and keeps its files on disk.** Restore Removed Items brings back all removed items, including undone imports, and starts a new undo history. Paste does not automatically purge them. Allow space for the full files.

### Upgrading and recovering a board

Quit earlier versions before upgrading. Back up the entire Paste Desk folder, including its images. On first launch Paste copies the legacy `board.json` into `Backups`, checks each referenced file and verifies that the board survives a SQLite round trip before switching over. The original JSON stays in place. Earlier versions cannot see SQLite edits, so avoid alternating versions.

Each successful startup saves a metadata snapshot in `Backups/previous.sqlite`. It only covers the board as it was at startup. Keep your own backups of the entire folder.

If storage cannot open, Paste disables saving and leaves existing files in place. Quit Paste and duplicate the entire folder before attempting recovery. For a lost or damaged database, move the damaged `paste.sqlite` and any associated journal, WAL and SHM files aside together. Copy `Backups/previous.sqlite` to `paste.sqlite` in the Paste Desk folder and reopen Paste. If migration failed because a file was missing, restore the missing file from backup and retry.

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

## Feedback and security

[Report a bug or suggest a feature](https://github.com/stilihristov/paste/issues/new/choose). For a security or privacy concern, follow the [private reporting guide](SECURITY.md). Use sample files in public discussions.
