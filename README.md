# Tackroom

Locks up your AI harnesses' dot folders.

Harnesses keep credentials in folders such as `~/.codex`, where anything running as you can read them. Tackroom moves each folder into its own macOS group container and leaves a link in its place. macOS then blocks other apps from the container unless you allow them.

```
tackroom list
tackroom protect codex
tackroom restore codex
```

Quit the harness first. After `protect`, give the harness access to its container in System Settings > Privacy & Security > Files & Folders. `protect` prints the folder to add.

`restore` asks for Touch ID or your password, so a harness can't use it to undo the protection.

## Build

Needs macOS 27.3 or later, which lets you give an app access to a single folder, and an Apple Developer certificate in your keychain.

```
scripts/build.sh
dist/tackroom list
```

## Status

Early. Don't use it on real folders yet. With a signed build on macOS 27.3.1, an app without access is blocked. Still to be confirmed:

- a harness can be given access to its own container and keeps it after a relaunch and an update
- access to one harness's container doesn't open another's

## How it stays separate

macOS gives the app that launched a tool access to any container the tool opens. Tackroom restarts itself as its own responsible process first, so running it from a harness doesn't let that harness in. This uses a private macOS API, and Tackroom stops if the API is missing.

## Limits

- Anything with Full Disk Access can still read the containers.
- State a harness keeps outside its folder isn't covered, such as `~/.claude.json`.
- Credentials that were exposed before may already be in backups, so rotate them after you protect a harness.
- An update can replace the link with a real folder. `tackroom list` shows this as a conflict, and Tackroom won't overwrite either copy.
- Run `tackroom restore` for each harness before you remove Tackroom.

Harness locations are in [`Harness.swift`](Sources/TackroomCore/Harness.swift). Some come from vendor documentation and some from folder names seen on a Mac, so check `tackroom list` against what your harness uses.
