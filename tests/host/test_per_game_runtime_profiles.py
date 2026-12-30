import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


class PerGameRuntimeProfileTests(unittest.TestCase):
    def read(self, path):
        return (ROOT / path).read_text(encoding="utf-8")

    def test_profile_persists_runtime_overrides_with_safe_defaults(self):
        models = self.read("iDeck/WindowsLibraryModels.swift")
        self.assertIn("struct WindowsGameRuntimeSettings: Codable, Equatable", models)
        self.assertIn("var runtime: WindowsGameRuntimeSettings", models)
        self.assertIn("resolutionDefaults, automaticFixes, runtime", models)
        self.assertIn("decodeIfPresent(WindowsGameRuntimeSettings.self", models)
        self.assertIn("validatedFEXOptions", models)
        self.assertIn("validatedDLLOverrides", models)
        self.assertIn("graphicsBackendPreference", models)
        self.assertIn("graphicsBackendChoices", models)
        self.assertIn("missingDependencies", models)
        self.assertIn("DependencyCheck.profileKey(id)", models)
        self.assertIn("func removeProfile(for id: String)", models)
        self.assertIn("removeObject(forKey: DependencyCheck.profileKey(id))", models)
        self.assertIn("private enum CodingKeys: String, CodingKey", models)
        self.assertIn("private static func parseAssignments", models)
        self.assertIn("resolvingSymlinksInPath().standardizedFileURL.path.lowercased()", models)
        self.assertIn("let legacyID = \"windows:\" + url.lastPathComponent.lowercased()", models)

    def test_profiles_survive_updates_and_fields_keep_drafts(self):
        models = self.read("iDeck/WindowsLibraryModels.swift")
        self.assertIn('with: "*", options: .regularExpression', models)
        runtime = self.read("iDeck/Runtime/WindowsEnvironment+Profile.swift")
        self.assertNotIn('profileOverrides[name] = "native"', runtime)
        form = self.read("iDeck/Presentation/GameDetails/WindowsGameProfileForm.swift")
        self.assertIn("DraftTextInput(value: $profile.runtime.fexOptionsText", form)

    def test_runtime_applies_only_allowlisted_per_game_environment(self):
        runtime = self.read("iDeck/Runtime/WindowsEnvironment+Profile.swift")
        self.assertIn("profile.runtime.validatedFEXOptions", runtime)
        self.assertIn("sessionGraphicsBackendPreference = profile.runtime.graphicsBackendPreference", runtime)
        self.assertIn('profileOverrides[name] = "builtin"', runtime)
        self.assertIn('for key in ["FEX_SMCCHECKS"]', runtime)
        self.assertNotIn('unsetenv("MADEIRA_CPU_COUNT")', runtime)
        self.assertIn('setenv("WINEDLLOVERRIDES"', runtime)
        self.assertIn('unsetenv("WINEDLLOVERRIDES")', runtime)
        self.assertIn('profile.runtime.wineBuildID != "bundled"', runtime)
        self.assertIn("not installed; using the bundled Wine build", runtime)
        dependencies = self.read("iDeck/SessionCompatibility.swift")
        self.assertIn("profileID: String? = nil", dependencies)
        self.assertIn("UserDefaults.standard.set(Array(dependencies), forKey: key)", dependencies)

    def test_launch_persists_pe_architecture_and_detected_graphics_backend(self):
        launch = self.read("iDeck/Application/SystemCoordinator+Launch.swift")
        self.assertIn('machine == 0x014c ? "x86"', launch)
        self.assertIn('machine == 0x8664 ? "x64"', launch)
        self.assertIn('selectedGraphicsBackend = "DXMT"', launch)
        self.assertIn('selectedGraphicsBackend = "WineD3D"', launch)
        self.assertIn("WindowsLibraryStore().save(profileToSave)", launch)

    def test_store_and_standalone_launches_persist_detected_runtime_metadata(self):
        environment = self.read("iDeck/WindowsEnvironment.swift")
        models = self.read("iDeck/WindowsLibraryModels.swift")
        graphics = self.read("iDeck/Runtime/WindowsEnvironment+Graphics.swift")
        self.assertIn('WindowsGameRuntimeSettings.detectionKey("architecture"', graphics)
        self.assertIn('WindowsGameRuntimeSettings.detectionKey("apis"', graphics)
        self.assertIn('let isRuntimeHelper = ["dockhost.exe", "cmd.exe"]', environment)
        self.assertIn("profileID: subject == nil || self.sessionProfileID.isEmpty ? nil : self.sessionProfileID", environment)
        self.assertIn("overlayRuntimeDetection(on: &profile)", models)
        self.assertIn("overlayRuntimeDetection(on: &saved)", models)

    def test_memory_budget_is_a_soft_resource_planning_limit(self):
        resources = self.read("iDeck/Runtime/Resources/ResourceDomains.swift")
        self.assertIn("budgetedAvailableMiB", resources)
        self.assertIn("profile.runtime.memoryLimitMiB", resources)
        self.assertIn("Soft per-game planning budget", resources)
        self.assertIn("soft memory budget", resources)
        self.assertIn('profile.runtime.validatedFEXOptions["MADEIRA_CPU_COUNT"] == nil', resources)
        self.assertIn('profile.runtime.validatedFEXOptions["FEX_X87REDUCEDPRECISION"] == nil', resources)

    def test_game_settings_can_restore_defaults_and_edit_runtime_overrides(self):
        form = self.read("iDeck/Presentation/GameDetails/WindowsGameProfileForm.swift")
        self.assertIn("Restore Default Profile", form)
        self.assertIn("$profile.runtime.fexOptionsText", form)
        self.assertIn("$profile.runtime.dllOverridesText", form)
        self.assertIn("AutoDLLManager.packages", form)
        self.assertIn("$profile.runtime.graphicsBackendPreference", form)
        self.assertIn("profile.runtime.missingDependencies.joined(separator: \", \")", form)


if __name__ == "__main__":
    unittest.main()