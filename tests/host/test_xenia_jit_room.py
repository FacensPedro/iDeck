import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


class XeniaJitRoomTests(unittest.TestCase):
    def test_launch_reservations_are_released_before_the_core_loads(self):
        launch = (ROOT / "iDeck/Runtime/Consoles/ConsoleLaunch.swift").read_text()
        xenia = launch[launch.index("enum XeniaCore"):]
        self.assertLess(xenia.index("releaseLaunchReservationsForNativeCore()"),
                        xenia.index("dlopen(path"))
        helper = (ROOT / "iDeck/MadeiraJIT/StikJITHelper.swift").read_text()
        body = helper[helper.index("func releaseLaunchReservationsForNativeCore"):]
        body = body[:body.index("/// madeira-bcd exe-window-mb")]
        self.assertIn("vm_deallocate(mach_task_self_, appPoolBase", body)
        self.assertIn("vm_deallocate(mach_task_self_, appWindowBase", body)


if __name__ == "__main__":
    unittest.main()
