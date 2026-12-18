# Privacy and local data

Paste 1.8 works offline. The board app has no account system, built-in cloud sync or analytics service. The source build downloads dependencies through npm. That is separate from using the installed app.

## What happens when you add a file?

- **Paste an image.** Paste reads the clipboard when you request a paste. It saves a PNG preview and runs the bundled [object detector](model/NOTICE) locally to suggest an editable name. The app does not continuously record clipboard history. **Copy ID** replaces the clipboard contents with the selected item's identifier.
- **Import or drop files.** Paste copies each original into its own storage. It uses macOS image, PDF and Quick Look services to generate previews. For large images, Squeeze reduces the preview size. The full original remains available for export.
- **Export.** You choose the destination. An exported original can still contain embedded metadata, hidden content or additional PDF pages that are absent from the preview.

## What stays on disk?

In Finder, press **⇧⌘G** and enter `~/Library/Application Support/Paste Desk`.

| Location | Contents |
| --- | --- |
| `paste.sqlite` | Board layout, names, dates, identifiers, removed-item records and edit history |
| `Images/` | Clipboard PNGs and generated previews |
| `Originals/` | Copies of imported files |
| `Backups/` | Startup database snapshot and copies of legacy board metadata |
| `board.json` | Pre-upgrade layout, if you migrated from an older version |

**Delete hides an item and retains its files.** Undoing an import also retains files. You can recover them with **Edit → Restore Removed Items…**. The 50-edit limit on undo history does not limit file retention. Removing the app from Applications leaves its data folder in place.

## Protecting your board

Paste does not add a separate password or encryption layer. Anyone with access to the data folder may be able to read its contents. Your Mac's backup tools may retain other copies. Treat the whole folder as sensitive, including old JSON files and database snapshots.

To remove all local board data, quit every copy of Paste, export anything you want to keep and move the entire Paste Desk folder to the Trash. Check the folder name and contents first. This removes every board item, including clipboard images that may exist nowhere else. It leaves files at their original Finder locations and previous exports alone.

For a damaged board, follow [the recovery guide](README.md#upgrading-and-recovering-a-board). To report a privacy concern, see [SECURITY.md](SECURITY.md).
