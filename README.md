# Scadifier

A macOS app built with SwiftUI.

## Requirements

- macOS 15 or later to run
- Xcode 26 or later to build

## Getting started

Open `Scadifier.xcodeproj` in Xcode and press ⌘R, or use the command line:

| Command        | What it does                          |
| -------------- | ------------------------------------- |
| `make run`     | Build the Debug app and launch it     |
| `make build`   | Build the Debug app                   |
| `make test`    | Run the unit tests                    |
| `make release` | Build the Release configuration       |
| `make format`  | Format sources with `swift-format`    |
| `make lint`    | Check formatting without changing it  |
| `make clean`   | Delete the local `build/` directory   |

## Layout

```
Scadifier/
  App/          Entry point, scenes, menu commands, app-wide modifiers
  Features/     One folder per feature, holding its views and view state
  Core/         UI-independent code: models, preferences, services
  Resources/    Asset catalog and string catalog
ScadifierTests/  Unit tests, mirroring the app's folders
Config/         Build settings (.xcconfig), Info.plist, entitlements
```

## Conventions

- One primary type per file, with the file named after the type.
- A new feature gets its own folder under `Features/`. Code used by more than
  one feature moves to `Core/` (logic) or a new `Shared/` folder (reusable views).
- `Scadifier/` and `ScadifierTests/` are folder-synced in Xcode: files added on
  disk join the target automatically, with no project file edits.
- Change build settings in `Config/*.xcconfig`, not in Xcode's Build Settings
  editor. Values set in the editor silently override the files.
- Code is `MainActor`-isolated by default. Mark work that should run off the
  main thread `nonisolated` or `@concurrent`.

## Signing

The app is signed to run locally. To use your own team, create
`Config/Local.xcconfig` (git-ignored):

```
DEVELOPMENT_TEAM = YOURTEAMID
CODE_SIGN_IDENTITY = Apple Development
```
