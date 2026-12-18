# Contributing to Paste

Start with the smallest example that shows the problem. A blank board and two sample images are often enough. For security concerns, follow [private reporting guidance](SECURITY.md) before sharing details.

## Run a local build

Use macOS 13 or later with Git, Xcode Command Line Tools, Node.js and npm. From the repository root, create a branch from an up-to-date main branch.

```sh
git switch main
git pull --ff-only
git switch -c fix/board-alignment
npm ci
npm run build
```

The example branch name is for a snapping fix. Choose a name that describes your change. If you use a fork, sync it with the upstream repository first.

**A normal launch opens your real board.** Run the isolated tests below before opening a development build. Quit other copies and [back up the entire board folder](README.md#upgrading-and-recovering-a-board) before testing manually.

## Where to make changes

| Area | Start here |
| --- | --- |
| Canvas, keyboard controls and selection | [App.jsx](App.jsx), [style.css](style.css) |
| Alignment, resizing and drop placement | [geometry.mjs](geometry.mjs), [imports.mjs](imports.mjs) |
| Date ranges and reversible edits | [dates.mjs](dates.mjs), [history.mjs](history.mjs) |
| macOS menus, clipboard, file previews and storage | [Paste.swift](Paste.swift), [SQLite.swift](SQLite.swift) |
| On-device naming | [DetectorWorker.js](DetectorWorker.js), [detector-client.mjs](detector-client.mjs), [naming.mjs](naming.mjs) |
| App and disk image builds | [build.sh](build.sh), [installer.sh](installer.sh) |

## Test the change

Run the checks that cover your changes. Rebuild before testing the packaged app.

```sh
npm test
bash test-files.sh
npm run build
"build/Paste.app/Contents/MacOS/Paste" --self-test
```

- The JavaScript tests cover layout, dates, history and naming.
- The Swift file tests create temporary fixtures for imports, export, SQLite migration and recovery.
- The app self-test uses a private clipboard and a temporary board. For optional model checks, see [Build from source](README.md#build-from-source).

For a storage change, include a failure case and verify that the files remain intact. For a visual change, try both appearances and Reduce Motion. Use sample artwork for screenshots and hide personal paths.

## Open a pull request

Describe the user-visible change, how you tested it and anything still unverified. Link a related issue if one exists. Review the staged diff for personal files, generated apps, signing material and local databases. Include the source and tests needed to reproduce the change.

If you change the bundled model, review the [model notice](model/NOTICE) and [license](model/LICENSE) and document the source of the new weights.

## Continuous integration

Pull requests targeting `main` and pushes to `main` run two checks in parallel.

- **JavaScript tests** runs `npm test` on Linux with Node.js 22.
- **macOS tests and installer** runs the native file tests, builds the app once through `npm run installer`, mounts the DMG read-only and checks the Applications shortcut and app signature. It runs the packaged app's isolated self-test before ejecting the image.

CI uses read-only repository access. It does not publish the disk image or use distribution credentials. Dependabot checks npm packages and workflow actions weekly.
