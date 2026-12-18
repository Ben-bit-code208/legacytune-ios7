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
            self.assertEqual([p.name for p in created],
                             ["liblaunch.tbd", "libclosure.tbd",
                              "libclosure.tbd", "libdyld.tbd",
                              "libdyld.tbd", "libc++abi.tbd"])
            text = created[0].read_text()
            self.assertIn("platform: ios", text)
            self.assertIn("armv7", text)
            self.assertIn(
                "install-name: /usr/lib/system/liblaunch.dylib", text)
            # Idempotent: second run creates nothing.
            self.assertEqual(patch.patch_sdk(sdk), [])

    def test_missing_sublibs_get_known_symbols(self):
        # Regression: 11.4 SDK arm64 link failed with Undefined symbols
        # (_CC_SHA256, __Block_object_assign, ___stack_chk_fail,
        # _dispatch_async, ...) because generated stubs were empty.
        with tempfile.TemporaryDirectory() as tmp:
            sdk = pathlib.Path(tmp)
            make_sdk(sdk, "re-exports:\n  - libraries: "
                          "[ /usr/lib/system/libdispatch.dylib, "
                          "/usr/lib/system/libclosure.dylib, "
                          "/usr/lib/system/libcommonCrypto.dylib, "
                          "/usr/lib/system/libsystem_c.dylib ]\n")
            created = {p.name: p.read_text() for p in patch.patch_sdk(sdk)}
            self.assertIn("_dispatch_async", created["libdispatch.tbd"])
            self.assertIn("__dispatch_main_q", created["libdispatch.tbd"])
            self.assertIn("_dispatch_once", created["libdispatch.tbd"])
            self.assertIn("__Block_object_assign",
                          created["libclosure.tbd"])
            self.assertIn("__NSConcreteGlobalBlock",
                          created["libclosure.tbd"])
            self.assertIn("__NSConcreteStackBlock",
                          created["libclosure.tbd"])
            self.assertIn("_CC_SHA256", created["libcommonCrypto.tbd"])
            self.assertIn("___stack_chk_fail",
                          created["libsystem_c.tbd"])
            self.assertIn("___stack_chk_guard",
                          created["libsystem_c.tbd"])
            for text in created.values():
                self.assertIn("arm64", text)

    def test_existing_stripped_stub_is_augmented(self):
        with tempfile.TemporaryDirectory() as tmp:
            sdk = pathlib.Path(tmp)
            make_sdk(sdk, "[ /usr/lib/system/libdispatch.dylib ]\n",
                     extra_files=[])
            stub = sdk / "usr/lib/system/libdispatch.tbd"
            stub.parent.mkdir(parents=True, exist_ok=True)
            stub.write_text(
                "--- !tapi-tbd-v1\narchs: [ arm64 ]\nplatform: ios\n"
                "install-name: /usr/lib/system/libdispatch.dylib\n"
                "exports:\n  - archs: [ arm64 ]\n"
                "    symbols: [ ]\n...\n")
            patch.patch_sdk(sdk)
            text = stub.read_text()
            self.assertIn("_dispatch_async", text)
            # Idempotent: no duplicate symbols on second run.
            patch.patch_sdk(sdk)
            self.assertEqual(stub.read_text().count("_dispatch_async"), 1)

    def test_no_stub_when_library_present(self):
        with tempfile.TemporaryDirectory() as tmp:
            sdk = pathlib.Path(tmp)
            make_sdk(sdk, "[ /usr/lib/system/liblaunch.dylib ]\n",
                     extra_files=["usr/lib/system/liblaunch.dylib"])
            created = patch.patch_sdk(sdk)
            # No liblaunch stub, only the always-created closure stubs.
            self.assertNotIn("liblaunch.tbd", [p.name for p in created])
            self.assertEqual(patch.patch_sdk(sdk), [])

    def test_libsystem_tbd_never_modified_regression(self):
        # Regression run 50334616260: appending our own exports block
        # to libSystem*.tbd broke BOTH slices (armv7 Undefined
        # CC_SHA256/stack/dispatch; arm64 missing _CC_SHA256 from
        # libSystem.B.tbd + missing dyld_stub_binder) because ld64
        # then treats the stub exports as complete. libSystem*.tbd
        # must stay byte-identical; KNOWN_EXPORTS only lands in
        # sub-library stubs, and -lclosure resolves via the
        # libclosure stubs.
        self.assertNotIn("libSystem.dylib", patch.KNOWN_EXPORTS)
        self.assertNotIn("libSystem.B.dylib", patch.KNOWN_EXPORTS)
        with tempfile.TemporaryDirectory() as tmp:
            sdk = pathlib.Path(tmp)
            libsystem_text = (
                "--- !tapi-tbd-v1\narchs: [ armv7, arm64 ]\n"
                "platform: ios\n"
                "install-name: /usr/lib/libSystem.B.dylib\n"
                "re-exports:\n  - libraries: "
                "[ /usr/lib/system/libdispatch.dylib, "
                "/usr/lib/system/libcommonCrypto.dylib, "
                "/usr/lib/system/libsystem_c.dylib ]\n"
                "exports:\n  - archs: [ armv7 ]\n"
                "    symbols: [ _printf ]\n...\n")
            make_sdk(sdk, libsystem_text)
            # libSystem.B.tbd variant present too, equally untouchable.
            (sdk / "usr/lib/libSystem.B.tbd").write_text(libsystem_text)
            patch.patch_sdk(sdk)
            for rel in ("usr/lib/libSystem.tbd",
                        "usr/lib/libSystem.B.tbd"):
                self.assertEqual((sdk / rel).read_text(), libsystem_text)
            # Known symbols landed in the sub-library stubs instead.
            self.assertIn("_CC_SHA256", (sdk / "usr/lib/system/"
                                         "libcommonCrypto.tbd").read_text())
            self.assertIn("_dispatch_async",
                          (sdk / "usr/lib/system/"
                                 "libdispatch.tbd").read_text())
            self.assertIn("___stack_chk_fail",
                          (sdk / "usr/lib/system/"
                                 "libsystem_c.tbd").read_text())
            # -lclosure stubs in both locations, real install-name.
            for rel in ("usr/lib/libclosure.tbd",
                        "usr/lib/system/libclosure.tbd"):
                text = (sdk / rel).read_text()
                self.assertIn(
                    "install-name: /usr/lib/system/libclosure.dylib",
                    text)
                self.assertIn("__Block_object_assign", text)
                self.assertIn("__NSConcreteGlobalBlock", text)
                self.assertIn("__NSConcreteStackBlock", text)
                self.assertIn("arm64", text)
            # -ldyld stubs export dyld_stub_binder (run 50335493752:
            # arm64 ld failed "symbol dyld_stub_binder not found,
            # needed lazy binding _CC_SHA256" on the 11.4 SDK).
            for rel in ("usr/lib/libdyld.tbd",
                        "usr/lib/system/libdyld.tbd"):
                text = (sdk / rel).read_text()
                self.assertIn(
                    "install-name: /usr/lib/system/libdyld.dylib", text)
                self.assertIn("dyld_stub_binder", text)
                self.assertIn("arm64", text)
            # -lc++abi stub exports __Unwind_Resume for the arm64
            # @try/@catch crash-log code (run 50342816121), without
            # touching libSystem.
            text = (sdk / "usr/lib/libc++abi.tbd").read_text()
            self.assertIn("install-name: /usr/lib/libc++abi.dylib", text)
            self.assertIn("__Unwind_Resume", text)
            self.assertIn("arm64", text)
            # Idempotent, and libSystem still untouched afterwards.
            self.assertEqual(patch.patch_sdk(sdk), [])
            for rel in ("usr/lib/libSystem.tbd",
                        "usr/lib/libSystem.B.tbd"):
                self.assertEqual((sdk / rel).read_text(), libsystem_text)


if __name__ == "__main__":
    unittest.main()
