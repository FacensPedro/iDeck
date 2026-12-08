import pathlib, unittest
R = pathlib.Path(__file__).resolve().parents[2]
read = lambda p: (R / p).read_text()

class NativeCoreRoom(unittest.TestCase):
    def test_wine_pool_is_released_before_the_native_cores_load(self):
        start = read("iDeck/Runtime/Consoles/ConsoleLaunch.swift")
        xenia = start[start.index("enum XeniaCore"):]
        self.assertLess(xenia.index("MadeiraWinePool.release()"), xenia.index("handle = dlopen(path"))
        dukex = start[start.index("enum DukeXCore"):start.index("enum XeniaCore")]
        self.assertLess(dukex.index("MadeiraWinePool.release()"), dukex.index("dlopen(path"))
        self.assertIn("largestFreeRunBelow8GB()", xenia)
        self.assertLess(xenia.index("coreRoomBelow8GB()"), xenia.index("handle = dlopen(path"))

    def test_launch_reservations_are_released(self):
        helper = read("iDeck/MadeiraJIT/StikJITHelper.swift")
        body = helper.split("static func releaseLaunchReservationsForNativeCore")[1]
        self.assertIn("exeWinExtension", body)
        self.assertIn("madeira_early_window_base", body)
        self.assertNotIn("holdNativeCoreRegionAtLaunch", read("iDeck/iDeckApp.swift"))

    def test_ea_app_installer_is_skipped_in_dock_installs(self):
        dock = read("iDeck/Vendor/Madeira/DockInstallers.swift")
        self.assertIn("static func isEAAppInstaller", dock)
        self.assertIn("EA app installer skipped", dock)
        self.assertIn('hasPrefix("eaappinstaller")', dock)

if __name__ == "__main__":
    unittest.main()
