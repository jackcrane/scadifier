#!/bin/sh
# Puts the pinned git at Vendor/Git/bin, from where Xcode copies it into Scadifier.
# Does nothing if that version is already there.
# Usage: fetch.sh [arm64.tar.gz x64.tar.gz]
set -eu

VERSION=2.56.1
BUILD=238326e
SHA256_arm64=a882ec6882416b57d212a22bac845ae27944f96cf73453a864f6a12c17863a79
SHA256_x64=3fdb0c2f102fe0273d64b5d5fb77315c19f2b4648a154593723cb9ed98f2bc7d

cd "$(dirname "$0")"
if [ -x bin/git ] && [ "$(cat .version 2>/dev/null)" = "$VERSION-$BUILD" ]; then
    exit 0
fi

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

for arch in arm64 x64; do
    if [ $# -ge 2 ]; then
        if [ "$arch" = arm64 ]; then archive=$1; else archive=$2; fi
    else
        name="dugite-native-v$VERSION-$BUILD-macOS-$arch.tar.gz"
        archive="$work/$name"
        echo "Downloading git $VERSION ($arch)..."
        curl --fail --location --progress-bar -o "$archive" \
            "https://github.com/desktop/dugite-native/releases/download/v$VERSION/$name"
    fi
    eval "sum=\$SHA256_$arch"
    echo "$sum  $archive" | shasum -a 256 --check --status || {
        echo "Checksum mismatch for $archive" >&2
        exit 1
    }
    mkdir "$work/$arch"
    tar -xzf "$archive" -C "$work/$arch"
done

# Only what the app runs: git itself, which holds the built-in commands, and the
# helper for https remotes. The rest (LFS, a credential manager, scripts) is left.
rm -rf bin
mkdir bin
lipo -create "$work/arm64/bin/git" "$work/x64/bin/git" -output bin/git
lipo -create "$work/arm64/libexec/git-core/git-remote-http" \
    "$work/x64/libexec/git-core/git-remote-http" -output bin/git-remote-http
# A copy, not a link: git looks the helper up by the URL's scheme.
cp bin/git-remote-http bin/git-remote-https
codesign --force --sign - bin/git bin/git-remote-http bin/git-remote-https
echo "$VERSION-$BUILD" > .version
echo "git $VERSION is ready."
