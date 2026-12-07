import pathlib, unittest
R = pathlib.Path(__file__).resolve().parents[2]
read = lambda p: (R / p).read_text()

class XeniaNativeHold(unittest.TestCase):
    def test_hold_is_taken_at_launch_and_released_before_the_core_loads(self):
        helper = read("iDeck/MadeiraJIT/StikJITHelper.swift")
        self.assertIn("static func holdNativeCoreRegionAtLaunch()", helper)
        self.assertIn("nativeCoreHold", helper.split("releaseLaunchReservationsForNativeCore")[1])
        self.assertIn("exeWinExtension", helper.split("releaseLaunchReservationsForNativeCore")[1])
        self.assertIn("holdNativeCoreRegionAtLaunch()", read("iDeck/iDeckApp.swift"))
        start = read("iDeck/Runtime/Consoles/ConsoleLaunch.swift")
        self.assertLess(start.index("releaseLaunchReservationsForNativeCore()"), start.index("handle = dlopen(path", start.index("releaseLaunchReservationsForNativeCore()")))
        self.assertIn("largestFreeRunBelow8GB()", start)

if __name__ == "__main__":
    unittest.main()
