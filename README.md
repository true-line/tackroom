# Tackroom

Locks up your AI harnesses' dot folders.

Harnesses keep credentials in folders such as `~/.codex`, where anything running as you can read them. Tackroom moves each folder into its own macOS group container and leaves a link in its place. macOS then blocks other apps from the container unless you allow them.

```
tackroom list
tackroom protect codex
tackroom run codex
tackroom restore codex
```

Quit the harness first. After `protect`, it can't read its own folder until you give it access:

- **Command line harness:** start it with `tackroom run`, which shows the full command and asks for Touch ID or your password each time. This works for harnesses with a native program signed by its vendor: Amp, Claude Code, Codex, Copilot, Devin, Factory, Grok, Kiro, OpenCode and Warp.
- **App:** choose the container folder once in the app's own Open dialog. `protect` prints the path. If that isn't enough, also add it for the app under Files & Folders in System Settings.

Don't protect Claude Code if you use it inside the Claude desktop app. The app starts it as a separate program that none of these methods reached in testing.

`restore` also asks for Touch ID or your password, so a harness can't use it to undo the protection.

## Build

Needs macOS 15 or later, which protects group containers, and an Apple Developer certificate in your keychain.

```
scripts/build.sh
dist/tackroom list
```

## Status

Early. Don't rely on it for real folders yet. Tested on macOS 27.3.1 only. Still to be confirmed:

- `tackroom run` with real harnesses, above all Claude Code and Devin, which may separate themselves from the launcher and lose access
- whether an app keeps the access it got from its Open dialog after the Mac restarts

## How it stays separate

macOS gives the app that launched a tool access to any container the tool opens. Tackroom restarts itself as its own responsible process first, so running it from a harness doesn't let that harness in. This uses a private macOS API, and Tackroom stops if the API is missing.

`tackroom run` relies on the same rule. Each harness has its own launcher, signed with access to one container. The launcher checks that the running program is signed by the harness's vendor, and the program inherits the launcher's access. It can't reach another harness's container.

## Limits

- Choosing a protected folder in any app's Open dialog, or dragging it in, can give that app lasting access that System Settings doesn't show.
- Adding a container under Files & Folders in System Settings didn't give Claude Code access in testing.
- Anyone who can sign with your certificate can open the containers. Set its private key to ask before each use in Keychain Access.
- Anything with Full Disk Access can still read the containers.
- State a harness keeps outside its folder isn't covered, such as `~/.claude.json`.
- Credentials that were exposed before may already be in backups, so rotate them after you protect a harness.
- An update can replace the link with a real folder. `tackroom list` shows this as a conflict, and Tackroom won't overwrite either copy.
- Run `tackroom restore` for each harness before you remove Tackroom.

Harness locations are in [`Harness.swift`](Sources/TackroomCore/Harness.swift). Some come from vendor documentation and some from folder names seen on a Mac, so check `tackroom list` against what your harness uses.
