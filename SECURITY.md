# Reporting a security issue

If Paste exposes private data, opens an unexpected file or risks losing a board, keep the details private. Avoid attaching real screenshots, board databases, originals, credentials or crash reports containing personal paths to an issue or pull request.

## How to reach the maintainer

1. Open [Security → Advisories](https://github.com/stilihristov/paste/security/advisories). If **Report a vulnerability** is available, use it to send a private report.
2. If the button is missing, use an existing private channel with [the maintainer](https://github.com/stilihristov). If you have no such channel, open a [contact request](https://github.com/stilihristov/paste/issues/new?title=Private%20reporting%20contact&body=Please%20provide%20a%20private%20reporting%20channel.) asking only for a private reporting channel. Wait for one before sharing details.

## What to include privately

- Paste version or commit, macOS version and processor architecture.
- The action that triggered the problem, what you expected and what happened.
- The impact on files, clipboard content or other data.
- Minimal steps using disposable files and a test board, if safe to reproduce.

If you suspect data loss, quit Paste and preserve a copy of the complete Paste Desk folder before further testing. See [board recovery](README.md#upgrading-and-recovering-a-board).

## Running a build

Local development builds use ad hoc signing. A successful local signature check does not establish who published a downloaded build. Review the source and build scripts before running unfamiliar code. Keep signing keys and distribution credentials outside the repository.
