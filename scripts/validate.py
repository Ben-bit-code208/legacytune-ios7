#!/usr/bin/env python3
"""Static checks: required files, no secrets, no circumvention features."""
import pathlib
import plistlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
REQUIRED = [
    "README.md", "LICENSE", "Makefile", "control",
    "Resources/Info.plist", ".github/workflows/ci.yml",
    ".github/workflows/build-ipa.yml", "scripts/patch-sdk-stubs.py",
    "src/main.m", "src/LTAppDelegate.m", "src/LTSpotifyClient.m",
    "pair-server/pair_server.py", "pair-server/README.md",
    "src/LTDoHResolver.m", "src/LTViewControllers.m",
    "src/LTURLLoadingCompat.h", "src/LTURLLoadingCompat.m",
    "entitlements.plist", "Resources/Icon.png", "Resources/Icon@2x.png",
    "Resources/Icon-60@2x.png", "Resources/Default-568h@2x.png",
]
# Patterns that must never appear (secrets / circumvention implementations).
FORBIDDEN = [
    r"client_secret\s*=\s*['\"][^'\"]+",
    r"BEGIN (RSA |EC )?PRIVATE KEY",
    r"ghp_[A-Za-z0-9]{20,}",
    r"widevine.*(bypass|decrypt|extract)",
    r"adblock|ad-blocking implementation",
]
errors = []
for rel in REQUIRED:
    if not (ROOT / rel).is_file():
        errors.append(f"missing {rel}")

for path in ROOT.rglob("*"):
    if path.is_file() and path.suffix in {".m", ".h", ".md", ".yml", ".py", ".plist", ""} \
            and ".git" not in path.parts and path.name != "validate.py":
        text = path.read_text(errors="ignore")
        for pat in FORBIDDEN:
            if re.search(pat, text, re.IGNORECASE):
                errors.append(f"forbidden pattern {pat!r} in {path.relative_to(ROOT)}")

try:
    with open(ROOT / "Resources/Info.plist", "rb") as fh:
        plist = plistlib.load(fh)
    schemes = plist["CFBundleURLTypes"][0]["CFBundleURLSchemes"]
    assert "legacytune" in schemes, "legacytune URL scheme missing"
    assert plist["MinimumOSVersion"] == "7.0"
    assert plist["CFBundleIcons"]["CFBundlePrimaryIcon"]["CFBundleIconFiles"]
    with open(ROOT / "entitlements.plist", "rb") as fh:
        ent = plistlib.load(fh)
    assert ent["application-identifier"] == plist["CFBundleIdentifier"]
    assert ent["get-task-allow"] is True
except Exception as exc:  # noqa: BLE001
    errors.append(f"Info.plist invalid: {exc}")

makefile = (ROOT / "Makefile").read_text()
for needle in ["armv7", "arm64", "11.4", "11.0", "9.3", "7.0",
               "LegacyTune_LIBRARIES = System closure dyld c++abi",
               "dyld_stub_binder"]:
    if needle not in makefile:
        errors.append(f"Makefile missing {needle}")

workflow = (ROOT / ".github/workflows/build-ipa.yml").read_text()
for needle in ["matrix", "LegacyTune-armv7-unsigned",
               "LegacyTune-arm64-unsigned", "MinimumOSVersion",
               "GITHUB_PATH", "command -v ldid"]:
    if needle not in workflow:
        errors.append(f"build-ipa.yml missing {needle}")

# dyld regression (iPhone 4 / iOS 7): direct NSMutableURLRequest /
# NSURLSession class references bind to CFNetwork via the 9.3 SDK
# stubs, but those classes live in Foundation on iOS 7. Runtime
# lookup only; CFNetwork must not be linked explicitly either.
for path in sorted((ROOT / "src").glob("*.m")):
    code = re.sub(r"//[^\n]*", "", path.read_text())
    for bad in ["[NSMutableURLRequest", "[NSURLSession"]:
        if bad in code:
            errors.append(f"direct {bad} reference in {path.name} "
                          "(use LTURLLoadingCompat)")
compat = (ROOT / "src/LTURLLoadingCompat.m").read_text()
for needle in ['NSClassFromString(@"NSMutableURLRequest")',
               'NSClassFromString(@"NSURLSession")']:
    if needle not in compat:
        errors.append(f"LTURLLoadingCompat.m missing {needle}")
frameworks = re.search(r"^LegacyTune_FRAMEWORKS\s*=\s*(.+)$",
                       makefile, re.M)
if not frameworks or "CFNetwork" in frameworks.group(1).split():
    errors.append("Makefile must not link CFNetwork explicitly")

client = (ROOT / "src/LTSpotifyClient.m").read_text()
for needle in ["code_challenge_method=S256", "legacytune://callback",
               "/pair/start", "/pair/poll",
               "accounts.spotify.com/authorize", "api.spotify.com/v1"]:
    if needle not in client:
        errors.append(f"LTSpotifyClient.m missing {needle}")

if errors:
    print("VALIDATION FAILED:")
    for e in errors:
        print(" -", e)
    sys.exit(1)
print("validate.py: all static checks passed")
