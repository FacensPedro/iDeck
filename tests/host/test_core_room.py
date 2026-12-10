import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
HELPER = (ROOT / "iDeck/MadeiraJIT/StikJITHelper.swift").read_text()
APP = (ROOT / "iDeck/iDeckApp.swift").read_text()


class CoreRoomTests(unittest.TestCase):
    def test_the_xbox_360_core_room_is_held_at_launch_and_given_back(self):
        self.assertIn("StikJITHelper.holdCoreRoomAtLaunch()", APP)
        release = HELPER[HELPER.index("static func releaseLaunchReservationsForNativeCore"):]
        self.assertIn("releaseCoreRoom()", release[:300])
        pool = HELPER[HELPER.index("static func allocatePool"):]
        self.assertIn("releaseCoreRoom()", pool[:600])

    def test_the_reserve_stays_out_of_the_windows_window_area(self):
        self.assertIn("hint + coreReserveSize <= 0x140000000 || hint >= 0x180000000", HELPER)


if __name__ == "__main__":
    unittest.main()
