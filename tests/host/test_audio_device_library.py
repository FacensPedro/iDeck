import pathlib
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]


class AudioDeviceLibraryTests(unittest.TestCase):
    def test_both_prebuilt_mmdevapi_copies_are_rebuilt(self):
        script = (ROOT / "scripts/build_madeira_components.sh").read_text()
        self.assertIn('build/wine-pe/build-modules.sh" mmdevapi', script)
        self.assertIn('app/Madeira/aarch64-windows/mmdevapi.dll" "$MMDEVAPI"', script)

    def test_both_prebuilt_bcrypt_copies_are_rebuilt(self):
        script = (ROOT / "scripts/build_madeira_components.sh").read_text()
        self.assertIn('build/wine-pe/build-modules.sh" bcrypt', script)
        self.assertIn('app/Madeira/aarch64-windows/bcrypt.dll" "$BCRYPT"', script)

    def test_service_manager_may_start_when_steam_prepares_a_program(self):
        dock = (ROOT / "iDeck/Vendor/Madeira/MadeiraDock.swift").read_text()
        self.assertIn('setenv("MADEIRA_EC_NATIVE_CHILD", "1", 1)', dock)

    def test_memory_log_patch_is_applied(self):
        series = (ROOT / "patches/series.txt").read_text()
        self.assertIn("madeira-vm-log-limit.patch", series)


if __name__ == "__main__":
    unittest.main()
