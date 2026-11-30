# Bundled git

Scadifier runs the user's own git if they have one. It also ships one, so that
nobody has to install it. That is copied to
`Scadifier.app/Contents/SharedSupport/Git` and signed with the app. The binaries
come from [dugite-native](https://github.com/desktop/dugite-native), the git that
GitHub Desktop bundles; `fetch.sh` downloads both architectures, checks their
checksums and joins them into universal binaries. `make` runs it for you. Run
`make git` once before building from Xcode on a fresh clone.

## Pinned version

git 2.56.1 (dugite-native build 238326e).

To change it, edit `VERSION`, `BUILD` and the two checksums in `fetch.sh`. The
checksums are published beside each download.

## What is left out

Git LFS, Git Credential Manager and the script commands. https goes through the
system's libcurl, and SSH through the system's ssh.

## License

git is licensed under the GNU GPL, version 2. Distributing Scadifier with it
brings the GPL's obligations for that copy, including offering its source:
https://github.com/git/git
