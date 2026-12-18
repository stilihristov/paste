# Changelog

Entries describe changes in the source tree. A version heading does not guarantee that a signed installer is available.

## 1.8.0

- Store the board in SQLite and preserve the original JSON during migration. A missing index with existing files now stops startup from pruning those files.
- Keep up to 50 undoable edits across launches, support **⇧⌘Z** to redo and restore removed items from the Edit menu.
- Drop files from Finder at the pointer position, including on a zoomed board.
- Keep the dotted background stationary while panning and zooming.
- Build a drag-to-Applications disk image with `npm run installer`.

Before upgrading, read [how to back up and recover your board](README.md#upgrading-and-recovering-a-board). Removed files now remain on disk until you remove them yourself.

## [1.7.0](https://github.com/stilihristov/paste/tree/v1.7.0)

- Import multiple files through **⌃I** and undo a batch in one step.
- Preview PDFs, images and other files while keeping the originals for export.
- Show the Squeeze animation while preparing large image previews.

## 1.6.2

The board at this version included offline image naming, date filters, pointer-centered zoom, custom cursors and Snap alignment with nearby images.
