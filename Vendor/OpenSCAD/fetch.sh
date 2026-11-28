#!/bin/sh
# Puts the pinned OpenSCAD build at Vendor/OpenSCAD/OpenSCAD.app, from where Xcode
# copies it into Scadifier. Does nothing if that version is already there.
set -eu

VERSION=2026.11.27
SHA256=279cda53cb64806f5c473b27baf9fd13a54a598fd2f5f725a20674f3e6bb1dca
TEAM=28U8KJ6T2P  # OpenSCAD's Developer ID team

cd "$(dirname "$0")"
APP=OpenSCAD.app
if [ -d "$APP" ] && [ "$(cat .version 2>/dev/null)" = "$VERSION" ]; then
    exit 0
fi

work=$(mktemp -d)
trap 'hdiutil detach -quiet "$work/mount" 2>/dev/null || true; rm -rf "$work"' EXIT

if [ $# -gt 0 ]; then
    dmg=$1  # an already downloaded copy
else
    dmg="$work/OpenSCAD.dmg"
    echo "Downloading OpenSCAD $VERSION..."
    curl --fail --location --progress-bar -o "$dmg" \
        "https://files.openscad.org/snapshots/OpenSCAD-$VERSION.dmg"
fi
echo "$SHA256  $dmg" | shasum -a 256 --check --status || {
    echo "Checksum mismatch for $dmg" >&2
    exit 1
}

hdiutil attach -quiet -nobrowse -readonly -mountpoint "$work/mount" "$dmg"
rm -rf "$APP"
ditto "$work/mount/OpenSCAD.app" "$APP"
codesign --verify --deep --strict \
    -R "=anchor apple generic and certificate leaf[subject.OU] = \"$TEAM\"" "$APP"
echo "$VERSION" > .version
echo "OpenSCAD $VERSION is ready."
