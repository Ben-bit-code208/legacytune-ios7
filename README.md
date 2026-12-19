# LegacyTune

Unofficial Spotify Web API client for jailbroken iOS devices, written in
Objective-C/UIKit. Maintainer: Ben-bit-code208.

## Supported spectrum

- **iOS 7-10, armv7** (e.g. iPhone 4): `LegacyTune-armv7-unsigned.ipa`,
  iOS 7.0 deployment target.
- **iOS 11+, arm64**: `LegacyTune-arm64-unsigned.ipa`, iOS 11.0
  deployment target.
- **iOS 5/6**: experimental only, not built. It would need a custom
  TLS 1.2 stack and API backports; no IPA is produced for it.
- **iOS 1-4**: not possible. Those systems lack TLS 1.2 / modern
  certificates and the APIs the Spotify Web API login needs, so the
  API will not talk to them regardless of app code.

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

## Alternative login: local pair server

If the in-app browser redirect is unreliable on iOS 7, use the local
pair server in `pair-server/` (Python standard library only, no
dependencies). It recreates the device-pair pattern legally with your
own Client ID and PKCE: the app shows an 8-character code, you approve
the Spotify login in a browser on your computer/phone, and the app
polls the server and receives the tokens once. Tokens stay in the
server's RAM only; stop the server right after logging in.

```sh
python3 pair-server/pair_server.py --redirect-uri http://127.0.0.1:8765/callback
```

In LegacyTune > Settings, set **Pair server** to
`http://<LAN-IP-of-that-machine>:8765` and tap **Pair login (local
server)**. Register the redirect URI in the Spotify Dashboard exactly
as used, e.g. `http://127.0.0.1:8765/callback` when the browser runs
on the same machine as the server (loopback is the plain-HTTP form
Spotify accepts). Full details and LAN safety notes:
`pair-server/README.md`. Never port-forward the pair server.

GitHub Pages cannot replace it: static hosting can only display a
callback code, it cannot exchange the code for tokens or hold pair
sessions for polling, so a tiny local backend is the way.


## Build (Theos, armv7 / arm64)

Requirements: a jailbroken device for testing, Theos, and a device
iPhoneOS SDK in Theos. theos/sdks has no 7.x SDK; its oldest device SDK
is 9.3, which still has armv7 stubs, so the armv7 slice compiles
against the 9.3 SDK with an iOS 7.0 deployment target. The arm64 slice
uses the iPhoneOS 11.4 SDK with an iOS 11.0 deployment target. Modern
Xcode SDKs dropped armv7, so a current Mac/Xcode alone will not build
the armv7 slice. Never use an iPhoneSimulator SDK for these builds.

```sh
export THEOS=/path/to/theos
make clean
make ARCHS=armv7 package   # iOS 7-10 slice
make clean
make ARCHS=arm64 package   # iOS 11+ slice
```

The `Makefile` derives SDK, deployment target and the explicit
`-target <arch>-apple-ios<deployment>` triple from `ARCHS` (default
`armv7`), so the linker does not treat the output as a simulator
binary.

One armv7/iOS 7 trap: `NSMutableURLRequest` and `NSURLSession` must
not be referenced directly. Built against the 9.3 SDK stubs, their
`_OBJC_CLASS_$_` symbols bind to CFNetwork, but on iOS 7 those classes
live in Foundation, so dyld killed the app at launch ("Symbol not
found: _OBJC_CLASS_$_NSMutableURLRequest, Expected in: CFNetwork",
verified on iPhone 4). `src/LTURLLoadingCompat.h` resolves both
classes via `NSClassFromString` instead, which emits no class symbol;
CFNetwork is deliberately not linked explicitly. A bind-opcode audit
of the armv7 IPA confirmed these were the only two CFNetwork-bound
symbols.

## CI

Public repo: GitHub Actions (`.github/workflows/ci.yml`) runs on Ubuntu:
Python spec tests (PKCE test vector, authorization/DoH URL building),
static source checks (no secrets, no forbidden circumvention features,
required files), YAML validation, and uploads a source ZIP as a build
artifact. The public CI does not compile the iOS binary.

Private build repo only: `.github/workflows/build-ipa.yml`
(`workflow_dispatch`, Ubuntu) is a matrix over both slices. Each leg
installs Theos plus its device SDK from theos/sdks (armv7: iPhoneOS
9.3 SDK, deployment iOS 7.0; arm64: iPhoneOS 11.4 SDK, deployment
iOS 11.0). Some SDK copies miss re-exported system libraries (the 9.3
`libSystem.tbd` re-exports `/usr/lib/system/liblaunch.dylib`, which is
missing from that SDK copy; the 11.4 copy also lacks libdispatch,
libclosure, libcommonCrypto and friends); `scripts/patch-sdk-stubs.py`
creates minimal device `.tbd` stubs for such missing re-exports in the
throwaway CI SDK copy, listing the public GCD/blocks/CommonCrypto/
stack-protector symbols the app references, so ld64 can resolve the
chain (the real libraries exist on the device). The arm64 slice also
links `-lclosure`, `-ldyld` and `-lc++abi` explicitly (the script creates
`usr/lib/libclosure.tbd` / `usr/lib/libdyld.tbd` /
`usr/lib/libc++abi.tbd` (for `__Unwind_Resume` from the
`@try`/`@catch` crash-log code) plus their
`usr/lib/system/` counterparts), because the block runtime symbols
and `dyld_stub_binder` (needed for lazy binding, run 50335493752)
did not resolve through libSystem's re-exports alone in the 11.4
copy. The arm64 slice deliberately stays on the 11.4 SDK with iOS
11.0 deployment instead of jumping to a newer theos/sdks SDK
(14.5/15.6/16.5 are available there): their newer `.tbd`
format/headers are a risk with the clang-11 Linux toolchain, and a
targeted libdyld stub fixes the one missing symbol. The armv7 slice
(9.3 SDK, iOS 7.0) is unchanged. The script never
modifies `libSystem.tbd` itself: appending an exports block to it
broke both slices (run 50334616260), so known symbols only ever land
in sub-library stubs. Each leg builds `LegacyTune.app`,
sets `MinimumOSVersion` for its slice (7.0 / 11.0), verifies the
binary architecture, packages `Payload/LegacyTune.app` as
`LegacyTune-armv7-unsigned.ipa` / `LegacyTune-arm64-unsigned.ipa`,
and uploads the IPA plus build logs as artifacts
(`LegacyTune-armv7-unsigned`, `LegacyTune-arm64-unsigned`).

The IPAs are **unsigned** (pseudo-signed with `ldid -S` only): install it on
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
