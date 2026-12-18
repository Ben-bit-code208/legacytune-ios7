"""Tests for scripts/patch-sdk-stubs.py (missing liblaunch.tbd in 9.3 SDK)."""
import importlib.util
import pathlib
import tempfile
import unittest

ROOT = pathlib.Path(__file__).resolve().parent.parent
spec = importlib.util.spec_from_file_location(
    "patch_sdk_stubs", ROOT / "scripts" / "patch-sdk-stubs.py")
patch = importlib.util.module_from_spec(spec)
spec.loader.exec_module(patch)


def make_sdk(root, libsystem_text, extra_files=()):
    lib = root / "usr" / "lib"
    lib.mkdir(parents=True)
    (lib / "libSystem.tbd").write_text(libsystem_text)
    for rel in extra_files:
        path = root / rel
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text("stub")


class TestPatchSdkStubs(unittest.TestCase):
    def test_creates_missing_liblaunch_stub(self):
        with tempfile.TemporaryDirectory() as tmp:
            sdk = pathlib.Path(tmp)
            make_sdk(sdk, "re-exports:\n  - libraries: "
                          "[ /usr/lib/system/liblaunch.dylib, "
                          "/usr/lib/libc++.dylib ]\n",
                     extra_files=["usr/lib/libc++.tbd"])
            created = patch.patch_sdk(sdk)
            self.assertEqual([p.name for p in created], ["liblaunch.tbd"])
            text = created[0].read_text()
            self.assertIn("platform: ios", text)
            self.assertIn("armv7", text)
            self.assertIn(
                "install-name: /usr/lib/system/liblaunch.dylib", text)
            # Idempotent: second run creates nothing.
            self.assertEqual(patch.patch_sdk(sdk), [])

    def test_no_stub_when_library_present(self):
        with tempfile.TemporaryDirectory() as tmp:
            sdk = pathlib.Path(tmp)
            make_sdk(sdk, "[ /usr/lib/system/liblaunch.dylib ]\n",
                     extra_files=["usr/lib/system/liblaunch.dylib"])
            self.assertEqual(patch.patch_sdk(sdk), [])


if __name__ == "__main__":
    unittest.main()
