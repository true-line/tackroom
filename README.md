# Tackroom

Locks up your AI harnesses' dot folders.

Harnesses keep credentials in folders such as `~/.codex`, where anything running as you can read them. Tackroom moves each folder into its own macOS group container and leaves a link in its place. macOS then blocks other apps from the container unless you allow them.

```
tackroom list
tackroom protect codex
tackroom restore codex
```

Quit the harness first. After `protect`, open it and allow access when macOS asks, or grant it in System Settings > Privacy & Security.

## Build

Needs macOS 15 or later for the protection, and an Apple Developer certificate in your keychain.

```
scripts/build.sh
dist/tackroom list
```

## Status

Early. The move and restore logic is tested. Still to be confirmed on a real Mac with a signed build:

- a harness keeps its access after it relaunches and after it updates
- access to one harness's container doesn't open another's
- an app without access is blocked

## Limits

- Anything with Full Disk Access can still read the containers.
- State a harness keeps outside its folder isn't covered, such as `~/.claude.json`.
- Credentials that were exposed before may already be in backups, so rotate them after you protect a harness.
- An update can replace the link with a real folder. `tackroom list` shows this as a conflict, and Tackroom won't overwrite either copy.
- Run `tackroom restore` for each harness before you remove Tackroom.

Harness locations are in [`Harness.swift`](Sources/TackroomCore/Harness.swift). Entries marked `verified: false` are based on convention, not vendor documentation.
