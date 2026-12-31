import pathlib, unittest
ROOT = pathlib.Path(__file__).resolve().parents[2]
P = ROOT / "patches"

class EcBindSlotSync(unittest.TestCase):
    def test_series_order(self):
        s = (P / "series.txt").read_text()
        self.assertLess(s.index("madeira-iat-jit-sync-after-bind.patch"), s.index("madeira-ec-bind-slot-sync.patch"))

    def test_slot_synced_at_redirect(self):
        t = (P / "madeira-ec-bind-slot-sync.patch").read_text()
        self.assertIn("+                    WINE_UNIX_CALL( unix_ios_sync_pe_write, &sync );", t)
        self.assertIn("sizeof(ULONG_PTR)", t)

if __name__ == "__main__":
    unittest.main()
