# LegacyTune

Unofficial Spotify Web API client for jailbroken iOS 7 devices (armv7, e.g.
iPhone 4), written in Objective-C/UIKit. Maintainer: Ben-bit-code208.

**Disclaimer:** LegacyTune is not affiliated with, endorsed by, or sponsored
by Spotify. It contains no Spotify code, logos, or other Spotify assets.
"Spotify" is a trademark of its respective owner. Use at your own risk and
within Spotify's Developer Terms.

## Honest limits (Free vs. Premium)

- This app uses only the official Spotify Web API with OAuth
  Authorization Code + PKCE. No client secret is embedded or needed.
- Full-track playback does **not** happen inside this app. Spotify does not
  offer full playback to third-party apps for Free accounts, and this project
  does not circumvent that: no ad blocking, no DRM circumvention, no
  Free-account full-playback hack.
- What works: login, search (tracks / playlists / podcasts), your playlists,
  listing Spotify Connect devices, play/pause on a Connect device, and 30s
  track previews where the API returns a `preview_url`.
- Connect playback follows Spotify's own rules for your account and the
  target device (in practice, controlling playback generally requires
  Premium). If Spotify rejects a request, the app shows Spotify's error.

## DNS-over-HTTPS setting

Settings offer DoH Off / Cloudflare / Google / Custom URL. Honest scope:

- This is classic DoH (JSON over HTTPS) used for a diagnostic lookup only.
- It is **not** DoH3: iOS 7 has no HTTP/3 stack.
- It does **not** replace the system DNS resolver; normal app traffic still
  uses system DNS. The setting is stored and the test lookup shows whether
  the chosen endpoint answers.

## Setup: your own Spotify Client ID

1. Create an app in the Spotify Developer Dashboard (free).
2. Add the redirect URI exactly: `legacytune://callback`
3. In LegacyTune > Settings, paste your Client ID, then tap "Log in".
   Login opens the browser; after approval Spotify redirects back into the
   app via the `legacytune://` scheme.

Tokens are stored in the app's `NSUserDefaults` in this MVP (moving them to
the Keychain is a known TODO). Never commit tokens or a client secret.

## Build (Theos, armv7 / iOS 7)

Requirements: a jailbroken iOS 7 device for testing, Theos, and an
iPhoneOS 7.x SDK in Theos (modern Xcode SDKs dropped armv7/iOS 7 targets,
so a current Mac/Xcode alone will not build this).

```sh
export THEOS=/path/to/theos
make clean
make package        # builds .deb for iphoneos-arm
make install        # optional: install to a device via THEOS_DEVICE_IP
```

The `Makefile` pins `ARCHS = armv7` and deployment target iOS 7.0. If your
Theos SDK is newer, expect to patch SDK availability checks; that is a
toolchain limitation, not something this repo can fix.

## CI

Public repo: GitHub Actions (`.github/workflows/ci.yml`) runs on Ubuntu:
Python spec tests (PKCE test vector, authorization/DoH URL building),
static source checks (no secrets, no forbidden circumvention features,
required files), YAML validation, and uploads a source ZIP as a build
artifact. The public CI does not compile the iOS binary.

Private build repo only: `.github/workflows/build-ipa.yml`
(`workflow_dispatch`, Ubuntu) installs Theos plus an iPhoneOS SDK from
theos/sdks (preferring 7.x; if no 7.x SDK is available there it falls back
to the 9.3 SDK while keeping the iOS 7.0 deployment target and armv7),
builds `LegacyTune.app` with the `Makefile` above, packages it as
`Payload/LegacyTune.app` in `LegacyTune-unsigned.ipa`, and uploads the IPA
plus build logs as artifacts.

The IPA is **unsigned** (pseudo-signed with `ldid -S` only): install it on
a jailbroken device via AppSync Unified / IPA Installer. It is not signed
with an Apple identity and cannot be installed via the App Store or on a
non-jailbroken device.

## Tests locally

```sh
python3 -m unittest discover -s tests -v
python3 scripts/validate.py
```

## License

MIT, see `LICENSE`.
