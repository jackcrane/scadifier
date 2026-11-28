# Bundled OpenSCAD

Scadifier ships an unmodified official OpenSCAD build as its compiler, copied to
`Scadifier.app/Contents/SharedSupport/OpenSCAD.app`. It is too large for git (about
180 MB), so `fetch.sh` downloads it, checks its checksum and signature, and
leaves it here. `make build`, `make test` and `make release` run the script for
you. Run it once by hand before building from Xcode on a fresh clone.

## Pinned version

2026.11.27, a development snapshot. The latest stable release, 2021.01, is
Intel-only and much older.

## Changing the compiler

- **Another official build:** edit `VERSION` and `SHA256` in `fetch.sh`. Download
  checksums are published next to each file on https://files.openscad.org.
  Old snapshots are eventually removed from that server, so a pin that no longer
  downloads needs bumping.
- **A custom build:** place it here as `OpenSCAD.app` and remove the fetch step,
  or choose it in Settings › Compiler (it must be in `/Applications`).
- **A different kind of compiler:** conform to `CompilerBackend`.

A replacement must accept `-o /dev/null --export-format csg -` with the program
on standard input, and report problems as `ERROR:` / `WARNING:` lines on standard
error. Otherwise it needs its own `CompilerBackend`.

## License

OpenSCAD is licensed under the GNU GPL, version 2 or later. Distributing
Scadifier with it brings the GPL's obligations for that copy, including offering
its source: https://github.com/openscad/openscad
