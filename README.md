# Scadifier

A macOS app built with SwiftUI.

## Requirements

- macOS 15 or later to run
- Xcode 26 or later to build

## Getting started

Open `Scadifier.xcodeproj` in Xcode and press ⌘R, or use the command line:

Command line builds go to `~/Library/Developer/Xcode/DerivedData/Scadifier-cli`.

| Command        | What it does                          |
| -------------- | ------------------------------------- |
| `make run`     | Build the Debug app and launch it     |
| `make build`   | Build the Debug app                   |
| `make test`    | Run the unit tests                    |
| `make release` | Build the Release configuration       |
| `make format`  | Format sources with `swift-format`    |
| `make lint`    | Check formatting without changing it  |
| `make clean`   | Delete the command line build output  |

## Layout

```
Scadifier/
  App/          Entry point, scenes, menu commands, app-wide modifiers
  Features/     One folder per feature, holding its views and view state
  Core/         UI-independent code: models, preferences, services
  Resources/    Asset catalog and string catalog
ScadifierTests/  Unit tests, mirroring the app's folders
Vendor/          Pinned Tree-sitter, OpenSCAD and git
Config/         Build settings (.xcconfig), Info.plist, entitlements
```

## Command palette

⇧⌘P (View ▸ Command Palette…) searches the app's commands: sidebar panels, files,
viewport and render styles, evaluation, editing, the assistant and appearance.
Typing also finds open and recent files and the file's own definitions. New menu
commands belong in `Features/CommandPalette/CommandCatalog.swift` too.

## Files

The app opens on a welcome window: New File, New Project and Open on one side,
recent files and projects on the other. A file inside a recent project is listed as
that project. New Project makes a folder holding a
`main.scad`.

Each window holds several `.scad` files, as tabs in the title bar. The File menu
has New (⌘N), New Window (⇧⌘N), Open (⌘O), Open Recent, Close (⌘W), Save (⌘S)
and Save As (⇧⌘S); ⌃Tab moves between tabs. Closing the last tab leaves the window
open and empty. Coming back to a window reloads any
tab whose file another application has written, unless the tab has unsaved changes;
saving one of those asks first. Double-clicking a tab saves a new file,
or renames a saved one, which keeps its conversations. Names are typed on the tab
or in the Outline; Return takes one and Escape leaves the old. Drag a tab to move
it along the row.

An assistant conversation belongs to the file it was first used on, or to the
project for a file inside one. While another file or project is in front it can be
read but not written to. A first save keeps a file's
conversations; Save As on a saved file makes a new file, without them.
`Core/Files/FileIdentity.swift` tells files apart by path, on this Mac only.

### Projects

File ▸ Open Folder (⇧⌘O) makes a folder the window's project. The Outline then
lists its `.scad` files, nested folders included, each opening to show what it
declares. `include`, `use` and `import` paths start from the file's own folder, as
in OpenSCAD, and from the project folder for a file not saved yet. They read
what is on disk, so save a file for others to see its changes. Library folders
outside the project are not read.
A file opened without its folder builds, but cannot reach its neighbors.
Convert to Project, below its outline, makes a folder and moves the file into it.

⌘-click or ⌥-click an `include` or `use` to open the file it names. Right-click a
file or folder in the Outline to make, rename, duplicate or trash it. Trashing
something that other files include or use warns first, and renaming offers to
rewrite their paths (`Core/Project/ProjectReferences.swift`).

### Git

The sidebar's Git panel follows VS Code's Source Control. Above are the commit
message, Commit (⌘↩, off while the message is blank), and the merge, staged and
unstaged changes; below is the commit graph. Without anything staged, Commit takes
every change. With nothing to commit and the branch ahead of or behind the remote,
the button becomes Sync Changes; the panel fetches every three minutes while it is
open to know. The branch menu and … menu hold the rest. There is at most one remote,
named `remote` (one already called something else is used as it is). `main` cannot be
renamed or deleted. The Outline colors files and folders by their git status.

Differences and history open in a Git tab beside the files. Clicking a changed file
compares it with the last commit, as code to begin with; clicking a commit in the
graph or history starts with Visual instead. Visual shows the model before and after,
with a view between them that is gray where they are the same solid and red where
they differ, all turning together; Code shows the lines. The Model picker groups the
files by whether their geometry, code, both or neither changed. A part whose solid
is the same shows as code instead, and where no part's solid differs there is only
code, with no Visual to choose. History draws every branch in a column
of its own, with `main` first, and what each commit changed.

A merge with conflicts opens the resolver in the same tab. Each conflict can accept
the current side, the incoming one, both, or text edited by hand, with the result shown in
3D beside both sides; the assistant can be asked to settle them. Nothing is final
until the merge is finished, and it can be cancelled.

The user's own git is used if there is one (Homebrew, MacPorts, Nix, Xcode or its
command line tools, 2.31 or later), with their configuration, credential helpers,
`gh` login and SSH keys. Otherwise the app runs the git it bundles; see
`Vendor/Git/README.md`. Settings ▸ Git says which. With their own git, the name and
email are only shown, as git has them; with the bundled one they are entered there.
Logins entered in the app, which, like the account's tokens, are kept
unencrypted in its preferences. The same commands are in ⇧⌘P, and the assistant has
tools for them. Files on their own have no git yet. Repository hooks are not run,
and only a repository whose `.git` is in the project folder itself is seen.
`Core/Git` runs git; `Features/Git` holds the panel and the assistant's tools.

### No sandbox

The app is not sandboxed, as the user's git could not run or read its settings from
inside one. `App/SandboxMigration.swift` brings over what sandboxed builds saved.

## Code editor

A native TextKit 1 editor (`NSTextView`). TextKit 1 was chosen over TextKit 2
for exact line positions (gutter, minimap) and glyph-level folding.

- `Core/Syntax`: Tree-sitter parsing on a background queue. The main thread sends
  edits and receives results tagged with a text version; stale ones are dropped.
- `Core/Completion`: add a `SymbolSource` to offer more than built-ins.
- `Core/Diagnostics`: `CompilerBackend` is the seam for another compiler.
- `Core/Theme`: every color and metric. The bundled theme matches Xcode's.
- `Vendor/TreeSitter/VENDORED.md`: pinned commits and local grammar patches.

### Render styles

The viewer's cube menu and Model ▸ Render Style (⌥⌘1 to ⌥⌘7) switch between
Shaded with Edges (the default), Shaded, Outline, Hidden Lines, Wireframe, X-Ray and
Overhangs. Overhangs marks faces more than 45° past vertical, for printing with
Z up. The last style chosen is remembered.

### Markup

The pencil in the viewer's toolbar turns on a pen for drawing on the model, with
the camera held still. What is drawn is sent to the assistant with the next
message, and the assistant can ask for it.

### Dimensions

The viewer's cube menu ▸ Dimensions calls out the sizes of what can be seen, in the
model's own units and after ASME Y14.5: overall size, steps and hole centers measured from
the lowest face on each axis, and diameters and radii. Evenly spaced holes get their
spacing, as in "5× 0.25". At most eight show, the most important first, and only for
what is on screen.
`Core/Geometry/ModelDimensions.swift` finds them and
`Features/Viewer/DimensionLayout.swift` places them.

### Outline

The sidebar's Outline lists includes, top-level variables, functions, modules
and the shapes they draw. `/* [Name] */` and `// MARK: Name` comments become
headings. `Core/Syntax/SyntaxOutline.swift` builds it in the background.

### Errors

The sidebar's Errors panel lists syntax and compiler errors and warnings.
Clicking one goes to its line. Fix with AI sends the list to the assistant; the
sparkles beside an entry send just that one. Its context menu can copy it. These
always use Haiku, whichever model is picked for new conversations.

### Logs

The sidebar's Logs panel shows what the file's `echo()` calls print, as of the
last check. Each entry names its values and shows its line, which clicking it highlights.
⌘-clicking an `echo` in the editor goes the other way, to its first entry. OpenSCAD does not
report either, so the checked copy of the file passes each `echo` a numbering
argument first (`Core/Diagnostics/EchoInstrumentation.swift`).

### Account

Settings ▸ Account ▸ Log In… shows the web app's login page in a sheet. The
server in [`api/`](api/README.md) serves it, so build `app/` and start that
server first. The sheet closes once you log in. A refresh
token and a short-lived access token are kept, unencrypted, in the app's
preferences until you log out.
The app renews them at launch and every five minutes after, so a login only ends
if the app goes 90 days without reaching the server.
The app loads `SCADIFIER_WEB_URL` from
`Config/App.xcconfig`, `http://localhost:3000` by default.

### Assistant

The sidebar's AI tab (⇧⌘A) is a modeling assistant. It runs in the app: it edits
the document, compiles it, renders and measures the result, and checks its work
before saying it is done. In a project it can read, create, edit, move, open and
validate the project's `.scad` files, saving what it changes; for a file on its own
it can offer to convert it to a project. All model traffic goes through `api/`, which holds the
AI provider's key; set `ANTHROPIC_API_KEY` in `api/.env`. Log in first. See
[`docs/agent/`](docs/agent/AUDIT.md) for the design, and
[what is not built yet](docs/agent/DEVIATIONS.md).

### Compiler

Scadifier bundles an official OpenSCAD build for diagnostics. `make` fetches it;
before building from Xcode on a fresh clone, run `make compiler` once. See
`Vendor/OpenSCAD/README.md` for the pinned version and how to replace it.
A git for people without one is bundled the same way (`make git`).

### Git tests

The git tests run real repositories in temporary folders, with your git and with the
bundled one (run `make git` first), apart from your settings, logins and Trash.
Remotes are local folders, and logins are checked against a server inside the test.

### Test time limit

Every test suite is marked `.quick`: a test running past half a second ends its
process and fails rather than hanging. A test that needs longer says so with
`.quick(.seconds(…))`. Tests run one at a time.

### Optional tests

```sh
# Time large files in an optimized build; reports land in the temporary directory.
TEST_RUNNER_SCADIFIER_PROFILE=1 xcodebuild test -project Scadifier.xcodeproj \
  -scheme Scadifier -configuration Release ENABLE_TESTABILITY=YES \
  ENABLE_HARDENED_RUNTIME=NO -only-testing:ScadifierTests/PerformanceTests
```

To open a generated large file in a Debug build, set `SCADIFIER_OPEN=generate:5000`.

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

Releases are signed and notarized by GitHub Actions; see
[docs/RELEASING.md](docs/RELEASING.md). Locally, the app is signed to run locally. To use your own team, create
`Config/Local.xcconfig` (git-ignored):

```
DEVELOPMENT_TEAM = YOURTEAMID
CODE_SIGN_IDENTITY = Apple Development
```
