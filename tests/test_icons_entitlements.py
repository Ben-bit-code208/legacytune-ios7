import pathlib
import plistlib
import struct
import unittest

ROOT = pathlib.Path(__file__).resolve().parent.parent
RES = ROOT / "Resources"
EXPECTED_ICONS = {
    "Icon.png": 57, "Icon@2x.png": 114, "Icon-60@2x.png": 120,
    "Icon-60@3x.png": 180, "Icon-72.png": 72, "Icon-72@2x.png": 144,
    "Icon-76.png": 76, "Icon-76@2x.png": 152,
}
EXPECTED_LAUNCH = {
    "Default.png": (320, 480), "Default@2x.png": (640, 960),
    "Default-568h@2x.png": (640, 1136),
}


def png_size(path):
    data = path.read_bytes()[:24]
    assert data[:8] == b"\x89PNG\r\n\x1a\n", path
    return struct.unpack(">II", data[16:24])


class IconsEntitlementsTest(unittest.TestCase):
    def test_icons_exist_with_ios7_sizes(self):
        for name, size in EXPECTED_ICONS.items():
            self.assertEqual(png_size(RES / name), (size, size), name)
        for name, size in EXPECTED_LAUNCH.items():
            self.assertEqual(png_size(RES / name), size, name)

    def test_info_plist_icons_and_platform(self):
        with open(RES / "Info.plist", "rb") as fh:
            plist = plistlib.load(fh)
        self.assertEqual(set(plist["CFBundleIconFiles"]), set(EXPECTED_ICONS))
        primary = plist["CFBundleIcons"]["CFBundlePrimaryIcon"]
        self.assertEqual(set(primary["CFBundleIconFiles"]), set(EXPECTED_ICONS))
        self.assertEqual(plist["CFBundleSupportedPlatforms"], ["iPhoneOS"])
        self.assertEqual(plist["UIDeviceFamily"], [1, 2])
        self.assertEqual(plist["MinimumOSVersion"], "7.0")

    def test_entitlements_match_bundle_id(self):
        with open(ROOT / "entitlements.plist", "rb") as fh:
            ent = plistlib.load(fh)
        self.assertEqual(ent["application-identifier"],
                         "com.ben-bit-code208.legacytune")
        self.assertTrue(ent["get-task-allow"])
        self.assertIn("com.ben-bit-code208.legacytune",
                      ent["keychain-access-groups"])

    def test_makefile_signs_with_entitlements(self):
        makefile = (ROOT / "Makefile").read_text()
        self.assertIn("entitlements.plist", makefile)
        self.assertIn("-Icom.ben-bit-code208.legacytune", makefile)
        self.assertIn("LegacyTune_RESOURCE_DIRS = Resources", makefile)


if __name__ == "__main__":
    unittest.main()
