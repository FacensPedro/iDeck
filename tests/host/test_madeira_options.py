import pathlib
import unittest

ROOT = pathlib.Path(__file__).resolve().parents[2]
SRC = (ROOT / "iDeck/Runtime/MadeiraOptions.swift").read_text()
GRAPHICS = (ROOT / "iDeck/Runtime/WindowsEnvironment+Graphics.swift").read_text()
SETTINGS = (ROOT / "iDeck/Presentation/Settings/SettingsView+System.swift").read_text()


class MadeiraOptionsTests(unittest.TestCase):
    def test_every_switch_of_the_list_is_there(self):
        for key in ["MADEIRA_MCD_FIXES", "MADEIRA_FWTABLE_TOUCH", "MADEIRA_EC_STALE_NOEXEC",
                    "MADEIRA_FEX_UNITY_PLAYER", "MADEIRA_FEX_JIT_EXIT_STACK_RESET",
                    "MADEIRA_FEX_MMX_PUNPCKL_M32", "MADEIRA_FEX_ZEN2_OPS", "MADEIRA_FEX_RPM_THREAD_LOCK",
                    "MADEIRA_SECTION_DEFER_PROT", "MADEIRA_STEAM_UPDATE_HOLD", "MADEIRA_RECORD_READBACK",
                    "MADEIRA_MACHINE_QUERY_LOG", "MADEIRA_GAMEDIR_DLL_LOG"]:
            self.assertEqual(SRC.count(f'"{key}"') + SRC.count(f'"env.{key}'), 1 if key != "MADEIRA_STEAM_UPDATE_HOLD" else 2, key)

    def test_games_and_settings_choose_the_switches(self):
        self.assertIn("minecraftDungeonsAppID = 1672970", SRC)
        self.assertIn("overwatch2AppID = 2357570", SRC)
        self.assertIn("blackOps3AppID = 311210", SRC)
        self.assertIn("if game.isSteam {", SRC)
        self.assertIn("if game.is32Bit { add(\"MADEIRA_FEX_MMX_PUNPCKL_M32\") }", SRC)
        for key in ("madeiraAMDInstructions", "madeiraThreadLock", "madeiraSectionDefer"):
            self.assertIn(key, SETTINGS)

    def test_written_into_the_session_config_without_repeating_a_key(self):
        self.assertIn("MadeiraOptions.add(to: &lines,", GRAPHICS)
        self.assertIn("return !held.contains(key)", SRC)


if __name__ == "__main__":
    unittest.main()


class KeyBarAndAdviceTests(unittest.TestCase):
    def test_key_bar_and_card_are_wired(self):
        root = pathlib.Path(__file__).resolve().parents[2]
        bar = (root / "iDeck/Presentation/Session/KeyBar.swift").read_text()
        for code in ("0x12", "0x09", "0x0D", "0x5B", "0x2D"):
            self.assertIn(code, bar)
        session = (root / "iDeck/GameSessionView.swift").read_text()
        self.assertIn("KeyBar()", session)
        details = (root / "iDeck/Presentation/GameDetails/SteamProgramDetailsView.swift").read_text()
        self.assertIn('tr("Before you play")', details)
        self.assertIn("BeforeYouPlay.notes", details)
