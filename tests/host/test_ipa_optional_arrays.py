import json
import subprocess
import unittest
from pathlib import Path


from support import ROOT, repo_text
class OptionalNativeArgumentsTests(unittest.TestCase):
    def test_wow64_is_always_present_and_mono_remains_optional(self):
        script = r"""
set -euo pipefail
FLAGS=(--wow64)
if [[ "$1" == "1" ]]; then FLAGS+=(--mono); fi
python3 -c 'import json,sys;print(json.dumps(sys.argv[1:]))' ${FLAGS[@]+"${FLAGS[@]}"}
"""
        for mono in ("0", "1"):
            with self.subTest(mono=mono):
                result = subprocess.run(
                    ["bash", "-c", script, "test-native-options", mono],
                    capture_output=True, text=True, check=True,
                )
                expected = ["--wow64"] + (["--mono"] if mono == "1" else [])
                self.assertEqual(json.loads(result.stdout), expected)
    def test_scripts_protect_all_optional_array_expansions(self):
        cases = [
            (ROOT / "scripts/build_ipa.sh", "KIT_FLAGS"),
            (ROOT / "scripts/build_native_runtime.sh", "KIT_ARGS"),
            (ROOT / ".github/workflows/ios.yml", "OPTIONS"),
        ]
        for path, name in cases:
            content = path.read_text(encoding="utf-8")
            with self.subTest(path=path):
                self.assertIn(name + '[@]+"', content)
        build = repo_text("scripts/build_ipa.sh")
        self.assertNotIn("WOW64_FLAGS[@]", build)

    def test_native_d3d11_and_d3d12_require_wow64(self):
        ipa = repo_text("scripts/build_ipa.sh")
        native = repo_text("scripts/build_native_runtime.sh")
        components = repo_text("scripts/build_madeira_components.sh")
        self.assertIn("export IDECK_BUILD_WOW64=1", native)
        self.assertIn('export IDECK_MADEIRA_GRAPHICS="${IDECK_MADEIRA_GRAPHICS:-d3d11}"', native)
        self.assertIn('export IDECK_PREBUILT_MODE="${IDECK_PREBUILT_MODE:-prefer}"', native)
        self.assertIn('D3D12 requires confirmed rights', native)
        self.assertIn('export IDECK_GRAPHICS_PROFILE="${IDECK_GRAPHICS_PROFILE:-${IDECK_MADEIRA_GRAPHICS:-unified}}"', ipa)
        self.assertIn("export IDECK_BUILD_WOW64=1", ipa)
        self.assertIn("WoW64 is mandatory in native iDeck builds", ipa)
        self.assertIn("WoW64 is mandatory in native iDeck builds", native)
        self.assertIn("export IDECK_BUILD_WOW64=1", components)
        self.assertIn('bash "$MD/build/fex-wow64/build.sh"', components)
        self.assertIn('bash "$MD/build/wine-i386/build.sh"', components)

    def test_native_bundle_always_requires_wow64(self):
        source = repo_text("scripts/build_ipa.sh")
        self.assertIn(
            'python3 scripts/verify_madeira_bundle.py --app "$APP" --require --require-wow64',
            source,
        )


if __name__ == "__main__":
    unittest.main()
