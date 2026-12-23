import pathlib
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]


class DxmtEventPollSleepTest(unittest.TestCase):
    def test_busy_waits_on_the_gpu_sleep(self):
        series = (ROOT / "patches/series.txt").read_text()
        self.assertIn("backports dxmt   dxmt-ios-event-poll-sleep.patch", series)
        patch = (ROOT / "patches/dxmt-ios-event-poll-sleep.patch").read_text()
        # an answered query starts the count again, so only a real wait sleeps
        self.assertIn("if (hr != S_FALSE)\n+        idle_event_polls_ = 0;", patch)
        self.assertIn("else if (++idle_event_polls_ % 512 == 0)\n+        ::Sleep(1);", patch)


if __name__ == "__main__":
    unittest.main()
