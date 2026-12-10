import plistlib
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


def read(name):
    return (ROOT / name).read_text(encoding="utf-8")


class OnDevicePairingTests(unittest.TestCase):
    def test_the_header_matches_the_library(self):
        rust = read("rust/ideck-rppairing/src/lib.rs")
        header = read("iDeck/NativeRuntime/Bridges/IDeckRPPairing.h")
        swift = read("iDeck/Presentation/Settings/JITPairing.swift")
        exported = [line.split("fn ")[1].split("(")[0]
                    for line in rust.splitlines() if 'extern "C" fn ideck_' in line]
        self.assertEqual(len(exported), 11)
        for name in exported:
            self.assertIn(name + "(", header)
            self.assertIn(name, swift)
        self.assertIn('IDeckRPPairing.h"', read("iDeck/iDeck-Bridging-Header.h"))

    def test_the_library_is_built_linked_and_licensed(self):
        project = read("iDeck.xcodeproj/project.pbxproj")
        self.assertEqual(project.count("libideck_rppairing.a -liconv"), 2)
        self.assertEqual(project.count("JITPairing.swift in Sources"), 2)
        build = read("scripts/build_ipa.sh")
        self.assertLess(build.index("bash rust/ideck-rppairing/build.sh"), build.index("xcodebuild build"))
        self.assertIn("LICENSES-rppairing-crates.txt", build)
        self.assertIn("aarch64-apple-ios", read(".github/workflows/ios.yml"))

    def test_ios_lets_ideck_advertise_and_wait(self):
        plist = plistlib.loads((ROOT / "iDeck/Info.plist").read_bytes())
        self.assertIn("_remotepairing-pairable-host._tcp", plist["NSBonjourServices"])
        self.assertIn("$(PRODUCT_BUNDLE_IDENTIFIER).pairing.*", plist["BGTaskSchedulerPermittedIdentifiers"])


if __name__ == "__main__":
    unittest.main()
