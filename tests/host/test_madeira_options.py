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


class SteamRetryTests(unittest.TestCase):
    def test_second_refusal_waits_and_tries_another_server(self):
        root = pathlib.Path(__file__).resolve().parents[2]
        text = (root / "iDeck/SwiftSteam/Core/SteamSession.swift").read_text()
        self.assertIn("logon refused again", text)
        self.assertIn("renewed && attempt < 3", text)


class PadActionButtonTests(unittest.TestCase):
    def test_bottom_buttons_are_iDeck_controls_and_hide_the_top_menu(self):
        root = pathlib.Path(__file__).resolve().parents[2]
        pad = (root / "iDeck/Presentation/Session/VirtualXboxController.swift").read_text()
        self.assertIn("PadActionButton(symbol: \"house.fill\"", pad)
        self.assertIn("VirtualPadActions.shared.close?()", pad)
        self.assertIn("ideck_wineprocess_press_keys", pad)
        session = (root / "iDeck/GameSessionView.swift").read_text()
        self.assertIn("if onScreenPadShown {\n                    // The pad's three buttons", session)
        self.assertIn("confirmClosePad", session)


class PadQuickTapTests(unittest.TestCase):
    def test_taps_are_sent_at_once_and_held_long_enough_to_be_read(self):
        root = pathlib.Path(__file__).resolve().parents[2]
        pad = (root / "iDeck/Presentation/Session/VirtualXboxController.swift").read_text()
        self.assertIn("minimumHold: TimeInterval = 0.2", pad)
        # Buttons, triggers and D-pad read the touch itself, not a SwiftUI drag.
        self.assertIn("pad.set(bit, point != nil)", pad)
        self.assertIn("pad.setTrigger(left: left, point != nil)", pad)
        self.assertEqual(pad.count(".overlay(PadTouch {"), 3)
        self.assertIn("import UIKit.UIGestureRecognizerSubclass", pad)
        self.assertIn("recognizer.delaysTouchesBegan = false", pad)
        session = (root / "iDeck/GameSessionView.swift").read_text()
        self.assertIn(".defersSystemGestures(on: .all)", session)


class FastTranslationTests(unittest.TestCase):
    def test_off_by_default_and_relaxes_memory_order_when_on(self):
        root = pathlib.Path(__file__).resolve().parents[2]
        text = (root / "iDeck/Runtime/MadeiraOptions.swift").read_text()
        self.assertIn("fastTranslation: Bool = false", text)
        self.assertIn('"FEX_TSOENABLED", "FEX_VECTORTSOENABLED", "FEX_MEMCPYSETTSOENABLED"', text)
        view = (root / "iDeck/SettingsView.swift").read_text()
        self.assertIn("var madeiraFastTranslation = false", view)


class MoreWindowsDllTests(unittest.TestCase):
    def test_media_and_system_dlls_are_built_and_winedmo_ones_are_not(self):
        root = pathlib.Path(__file__).resolve().parents[2]
        text = (root / "scripts/arm64ec_extra_modules.txt").read_text()
        for name in ("msmpeg2vdec.dll", "msauddecmft.dll", "dssenh.dll", "softpub.dll", "taskschd.dll"):
            self.assertIn("/arm64ec-windows/" + name, text)
        self.assertNotIn("dlls/mfmp4srcsnk/", text)
