import pathlib
import re
import unittest

ROOT = pathlib.Path(__file__).resolve().parent.parent


class URLLoadingCompatTest(unittest.TestCase):
    """Regression: dyld launch crash on iOS 7 (iPhone 4).

    Direct [NSMutableURLRequest ...] / [NSURLSession ...] references
    built against the 9.3 SDK emit _OBJC_CLASS_$_ symbols bound to
    CFNetwork, where those classes do not live on iOS 7 (Foundation).
    Both classes must be resolved via NSClassFromString instead.
    """

    def test_no_direct_class_references(self):
        for path in sorted((ROOT / "src").glob("*.m")):
            text = path.read_text()
            # Strip comments so the explanation in the compat files
            # does not count as a reference.
            text = re.sub(r"//[^\n]*", "", text)
            self.assertNotIn("[NSMutableURLRequest", text, path.name)
            self.assertNotIn("[NSURLSession", text, path.name)

    def test_runtime_lookup_helper(self):
        helper = (ROOT / "src/LTURLLoadingCompat.m").read_text()
        self.assertIn('NSClassFromString(@"NSMutableURLRequest")', helper)
        self.assertIn('NSClassFromString(@"NSURLSession")', helper)
        for name in ["src/LTSpotifyClient.m", "src/LTDoHResolver.m"]:
            text = (ROOT / name).read_text()
            self.assertIn("LTMutableURLRequestWithURL(", text, name)
            self.assertIn("LTSharedURLSession()", text, name)
            self.assertIn('#import "LTURLLoadingCompat.h"', text, name)

    def test_makefile_no_cfnetwork(self):
        mk = (ROOT / "Makefile").read_text()
        match = re.search(r"^LegacyTune_FRAMEWORKS\s*=\s*(.+)$", mk, re.M)
        self.assertIsNotNone(match)
        frameworks = match.group(1).split()
        self.assertNotIn("CFNetwork", frameworks)
        self.assertLess(frameworks.index("Foundation"),
                        frameworks.index("UIKit"))


if __name__ == "__main__":
    unittest.main()
