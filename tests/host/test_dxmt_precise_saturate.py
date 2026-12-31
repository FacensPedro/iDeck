import pathlib
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]


class DxmtPreciseSaturateTest(unittest.TestCase):
    def test_saturate_turns_nan_into_a_number(self):
        series = (ROOT / "patches/series.txt").read_text()
        self.assertIn("backports dxmt   dxmt-ios-precise-saturate.patch", series)
        patch = (ROOT / "patches/dxmt-ios-precise-saturate.patch").read_text()
        self.assertEqual(patch.count("Value_ = Saturated("), 2)
        # shaders compiled the old way must not come back from the cache
        self.assertIn('env::getEnvVar("DXMT_PRECISE_SATURATE") == "0" ? "" : "_sat",', patch)
        self.assertIn('env::getEnvVar("MADEIRA_DXMT_TEMP_REGS") == "1" ? "_tregs" : "", ".db");', patch)


if __name__ == "__main__":
    unittest.main()
