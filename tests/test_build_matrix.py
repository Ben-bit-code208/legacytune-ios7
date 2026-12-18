import pathlib
import unittest

ROOT = pathlib.Path(__file__).resolve().parent.parent


class BuildMatrixTest(unittest.TestCase):
    def test_workflow_matrix_both_arches(self):
        wf = (ROOT / ".github/workflows/build-ipa.yml").read_text()
        for needle in ["matrix:", "fail-fast: false",
                       "arch: armv7", 'sdk: "9.3"', 'deployment: "7.0"',
                       "artifact: LegacyTune-armv7-unsigned",
                       "arch: arm64", 'sdk: "11.4"', 'deployment: "11.0"',
                       "artifact: LegacyTune-arm64-unsigned",
                       "MinimumOSVersion", "build-ipa-logs-",
                       "GITHUB_PATH", "command -v ldid", "LDID="]:
            self.assertIn(needle, wf)

    def test_makefile_arch_specific(self):
        mk = (ROOT / "Makefile").read_text()
        for needle in ["ARCHS ?= armv7", "LT_ARCH", "arm64",
                       "LT_SDK ?= 11.4", "LT_DEPLOYMENT ?= 11.0",
                       "LT_SDK ?= 9.3", "LT_DEPLOYMENT ?= 7.0",
                       "LegacyTune_LIBRARIES = System closure dyld c++abi",
                       "$(LT_ARCH)-apple-ios$(LT_DEPLOYMENT)"]:
            self.assertIn(needle, mk)

    def test_readme_spectrum(self):
        readme = (ROOT / "README.md").read_text()
        for needle in ["iOS 7-10, armv7", "iOS 11+, arm64",
                       "iOS 5/6", "not built", "iOS 1-4", "not possible"]:
            self.assertIn(needle, readme)


if __name__ == "__main__":
    unittest.main()
