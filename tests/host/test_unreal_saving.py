import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


def read(path):
    return (ROOT / path).read_text(encoding="utf-8")


class UnrealSavingTests(unittest.TestCase):
    def test_off_unless_chosen_and_used_by_both_starts(self):
        models = read("iDeck/WindowsLibraryModels.swift")
        self.assertIn("var unrealSaving: Bool = false", models)
        self.assertIn("forKey: .unrealSaving)) ?? false", models)
        self.assertIn("if sessionUnrealSaving, binary.path.contains", read("iDeck/WindowsEnvironment.swift"))
        self.assertIn("profile.unrealSaving && UnrealSaving.isUnrealFolder(gameFolder)",
                      read("iDeck/Application/SystemCoordinator+Dock.swift"))
        self.assertIn("isOn: $profile.unrealSaving", read("iDeck/Presentation/GameDetails/WindowsGameProfileForm.swift"))


if __name__ == "__main__":
    unittest.main()
