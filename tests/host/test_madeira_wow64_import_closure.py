import importlib.util
import os
import subprocess
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]
SPEC = importlib.util.spec_from_file_location(
    "madeira_wow64_import_closure",
    ROOT / "scripts/patch_madeira_wow64_import_closure.py",
)
module = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(module)


class MadeiraWoW64ImportClosureTests(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = Path(self.temp.name)
        self.script = self.root / "build/wine-i386/build.sh"
        self.script.parent.mkdir(parents=True)
        self.dest = self.root / "i386-windows"
        self.dest.mkdir()
        (self.dest / "ntdll.dll").write_bytes(b"MZ" + bytes(64))
        (self.dest / "kernel32.dll").write_bytes(b"MZ" + bytes(64))
        self.objdump = self.root / "objdump"
        self.calls = self.root / "objdump-calls.txt"
        self.objdump.write_text(
            "#!/usr/bin/env python3\n"
            "import os, sys\n"
            "with open(os.environ['OBJDUMP_CALLS'], 'a', encoding='utf-8') as out:\n"
            "    out.write(sys.argv[-1] + '\\n')\n"
            "path = sys.argv[-1]\n"
            "if path.endswith('ntdll.dll'):\n"
            "    for _ in range(24000): print('  DLL Name: KERNEL32.dll')\n"
            "    print('  DLL Name: API-MS-WIN-CORE-SYNCH-L1-1-0.dll')\n"
            "    print('  DLL Name: Missing.DLL')\n"
            "else:\n"
            "    print('  DLL Name: ntdll.dll')\n",
            encoding="utf-8",
        )
        self.objdump.chmod(0o755)
        original = (
            module.START
            + 'missing=0\n'
            + 'present="$(ls "$DEST" | tr \'[:upper:]\' \'[:lower:]\')"\n'
            + 'for f in "$DEST"/*; do\n'
            + '  while IFS= read -r imp; do\n'
            + '    l="$(echo "$imp" | tr \'[:upper:]\' \'[:lower:]\')"\n'
            + '    ' + module.LEGACY_CHECKERS[0] + '\n'
            + '  done < <("$OBJDUMP" -p "$f" 2>/dev/null | sed -n \'s/^ *DLL Name: //p\')\n'
            + 'done\n'
            + 'if [ $# -eq 0 ] && [ -z "' + "$" + '{SKIP_DXMT:-}' + '" ]; then\n'
            + module.END_SUFFIX
            + '\n'
        )
        self.script.write_text(
            "#!/usr/bin/env bash\nset -euo pipefail\n"
            + 'DEST="$TEST_DEST"\n'
            + 'OBJDUMP="$TEST_OBJDUMP"\n'
            + "SKIP_DXMT=1\n"
            + original,
            encoding="utf-8",
        )
        self.script.chmod(0o755)

    def run_patched_audit(self):
        env = dict(os.environ)
        env.update({
            "TEST_DEST": str(self.dest),
            "TEST_OBJDUMP": str(self.objdump),
            "OBJDUMP_CALLS": str(self.calls),
        })
        return subprocess.run(
            ["bash", str(self.script), "partial"],
            env=env, capture_output=True, text=True, check=False,
        )

    def test_patch_is_idempotent_and_replaces_per_import_grep_with_one_awK_pass(self):
        self.assertTrue(module.patch(self.root))
        self.assertFalse(module.patch(self.root))
        script = self.script.read_text(encoding="utf-8")
        self.assertIn(module.PATCHED_MARKER, script)
        self.assertIn("awk -F", script)
        self.assertNotIn("grep -Fx", script)
        result = self.run_patched_audit()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("missing import: ntdll.dll -> Missing.DLL", result.stdout)
        self.assertIn("2 files in app/Madeira/i386-windows, 1 missing imports", result.stdout)
        self.assertEqual(len(self.calls.read_text(encoding="utf-8").splitlines()), 2)

    def test_refuse_unknown_upstream_revision(self):
        original = self.script.read_text(encoding="utf-8").replace(
            module.LEGACY_CHECKERS[0], "exit 99",
        )
        self.script.write_text(original, encoding="utf-8")
        with self.assertRaisesRegex(ValueError, "Unexpected pinned Madeira"):
            module.patch(self.root)
        self.assertEqual(self.script.read_text(encoding="utf-8"), original)

    def test_accept_known_upstream_grep_variants(self):
        for checker in module.LEGACY_CHECKERS[1:]:
            with self.subTest(checker=checker):
                self.setUp()
                source = self.script.read_text(encoding="utf-8").replace(
                    module.LEGACY_CHECKERS[0], checker,
                )
                self.script.write_text(source, encoding="utf-8")
                self.assertTrue(module.patch(self.root))

    def test_large_import_table_is_scanned_without_per_import_processes(self):
        self.assertTrue(module.patch(self.root))
        result = self.run_patched_audit()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(len(self.calls.read_text(encoding="utf-8").splitlines()), 2)
        self.assertEqual(result.stdout.count("missing import:"), 1)
        self.assertNotIn("API-MS-WIN", result.stdout)
        self.assertIn("missing import: ntdll.dll -> Missing.DLL", result.stdout)


if __name__ == "__main__":
    unittest.main()
