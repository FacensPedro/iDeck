import unittest
from pathlib import Path

PAD = (Path(__file__).resolve().parents[2] / "iDeck/Presentation/Session/VirtualXboxController.swift").read_text()


class VirtualPadStaysAlive(unittest.TestCase):
    def test_control_frames_survive_the_pad_disappearing(self):
        self.assertNotIn("pad.regions = [:]", PAD)

    def test_an_old_pad_does_not_switch_off_the_new_one(self):
        self.assertIn("if Mount.live <= 0 {", PAD)

    def test_pad_is_switched_on_again_when_the_app_returns(self):
        self.assertIn("UIApplication.didBecomeActiveNotification", PAD)


if __name__ == "__main__":
    unittest.main()
