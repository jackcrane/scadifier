# Releasing

## What runs

| Workflow | When | What it does |
| -------- | ---- | ------------ |
| `ci.yml` | Pull requests, pushes to `main` | Lints and tests the API and Mac app, builds both. Pushes to `main` publish `ghcr.io/jackcrane/scadifier-api:main`. |
| `release.yml` | A `v1.2.3` tag | Runs CI, publishes the image as `:1.2.3`, `:1.2` and `:latest`, and attaches a signed, notarized `Scadifier.dmg` to a GitHub release. |

The image is built for `linux/amd64`.

## One-time setup

In the repository's settings, create an environment named `release`, limit it to
`v*` tags, and give it these.

| Kind     | Name                        | Value |
| -------- | --------------------------- | ----- |
| Variable | `SCADIFIER_WEB_URL`         | `https://` address of the deployed server |
| Secret   | `DEVELOPER_ID_P12_BASE64`   | The "Developer ID Application" certificate with its private key |
| Secret   | `DEVELOPER_ID_P12_PASSWORD` | The password chosen when exporting it |
| Secret   | `APPLE_API_KEY_BASE64`      | An App Store Connect API key (`.p8`) |
| Secret   | `APPLE_API_KEY_ID`          | That key's ID |
| Secret   | `APPLE_API_ISSUER_ID`       | The issuer ID shown above the list of keys |

For the certificate, open Keychain Access, select the certificate under My
Certificates, export it as a `.p12`, then copy it as text:

```sh
base64 -i certificate.p12 | pbcopy
```

For the API key, open App Store Connect ▸ Users and Access ▸ Integrations, make a
team key with the Developer role, and download it. It can only be downloaded once.

```sh
base64 -i AuthKey_XXXXXXXXXX.p8 | pbcopy
```

Delete both files afterward.

The team ID is written in `release.yml`.

## Making a release

```sh
git tag v0.1.0
git push origin v0.1.0
```

The tag sets the app's version. The download address that always serves the newest
release is
`https://github.com/jackcrane/scadifier/releases/latest/download/Scadifier.dmg`.
