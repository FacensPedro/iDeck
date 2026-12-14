import shutil
import stat
import subprocess
import tempfile
import unittest
import warnings
import zipfile
from pathlib import Path

from support import ROOT, repo_text

RUNNER = r"""
import Foundation

@main
struct PowerShellZipHostTests {
    static func main() throws {
        let good = URL(fileURLWithPath: CommandLine.arguments[1])
        let unsafe = URL(fileURLWithPath: CommandLine.arguments[2])
        let symlink = URL(fileURLWithPath: CommandLine.arguments[3])
        let duplicate = URL(fileURLWithPath: CommandLine.arguments[4])
        let output = URL(fileURLWithPath: CommandLine.arguments[5])
        try PowerShellArchiveExtractor.extract(archive: good, to: output)
        let root = output.appendingPathComponent("bin")
        let executable = try String(contentsOf: root.appendingPathComponent("pwsh.exe"), encoding: .utf8)
        let library = try String(contentsOf: root.appendingPathComponent("pwsh.dll"), encoding: .utf8)
        precondition(executable == "powershell-exe")
        precondition(library == "powershell-dll")
        for input in [unsafe, symlink, duplicate] {
            do {
                try PowerShellArchiveExtractor.extract(
                    archive: input,
                    to: output.appendingPathComponent(UUID().uuidString)
                )
                fatalError("The unsafe ZIP fixture was accepted")
            } catch {
                continue
            }
        }
        print("PASS: PowerShell ZIP extraction and unsafe-entry rejection")
    }
}
"""


class PowerShellRuntimeTests(unittest.TestCase):
    def test_runtime_pin_and_wine_path(self):
        runtime = repo_text("iDeck/PowerShellRuntime.swift")
        environment = repo_text("iDeck/Runtime/WindowsEnvironment+Runtime.swift")
        settings = repo_text("iDeck/Presentation/Settings/SettingsView+System.swift")
        self.assertIn('static let version = "7.6.6"', runtime)
        self.assertIn("PowerShell-7.6.6-win-x64.zip", runtime)
        self.assertIn("02fe458be20493fbdf43f61ea20610b811ee6c738ab1676c61b9cfcd1a33c860", runtime)
        self.assertIn('setenv("WINEPATH", "C:\\\\Program Files\\\\PowerShell\\\\7", 1)', environment)
        self.assertIn('settingsSection(title: tr("PowerShell 7"))', settings)
        self.assertIn("powershell.install(in: MadeiraDock.prefix)", settings)
        self.assertIn("powershell.remove(in: MadeiraDock.prefix)", settings)

    def test_extractor_enforces_path_architecture_and_size_checks(self):
        source = repo_text("iDeck/PowerShellArchiveExtractor.swift")
        for required in (
            "ZIP64 archives", "symbolic links", "unsafePath", "maximumExpandedBytes",
            "maximumFileBytes", "seenPaths", "O_NOFOLLOW", "ideck_zip_inflate_to_fd",
        ):
            with self.subTest(required=required):
                self.assertIn(required, source)
        runtime = repo_text("iDeck/PowerShellRuntime.swift")
        self.assertIn('peMachine(folder.appendingPathComponent("pwsh.exe")) == 0x8664', runtime)
        self.assertIn("PowerShellRuntimePin.sha256", runtime)

    @unittest.skipUnless(shutil.which("xcrun"), "Runs on the macOS GitHub Actions host (iOS Build)")
    def test_real_zip_extraction(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            good = root / "PowerShell.zip"
            unsafe = root / "unsafe.zip"
            symlink = root / "symlink.zip"
            duplicate = root / "duplicate.zip"
            output = root / "out"
            archive_root = "PowerShell-7.6.6-win-x64"

            with zipfile.ZipFile(good, "w", compression=zipfile.ZIP_DEFLATED) as archive:
                archive.writestr(f"{archive_root}/", b"")
                archive.writestr(f"{archive_root}/bin/", b"")
                archive.writestr(f"{archive_root}/bin/pwsh.exe", b"powershell-exe")
                archive.writestr(f"{archive_root}/bin/pwsh.dll", b"powershell-dll")

            with zipfile.ZipFile(unsafe, "w", compression=zipfile.ZIP_STORED) as archive:
                archive.writestr(f"{archive_root}/../escape.txt", b"unsafe")

            link = zipfile.ZipInfo(f"{archive_root}/bin/evil-link")
            link.create_system = 3
            link.external_attr = (stat.S_IFLNK | 0o777) << 16
            with zipfile.ZipFile(symlink, "w", compression=zipfile.ZIP_STORED) as archive:
                archive.writestr(link, "pwsh.exe")

            with warnings.catch_warnings():
                warnings.simplefilter("ignore", UserWarning)
                with zipfile.ZipFile(duplicate, "w", compression=zipfile.ZIP_STORED) as archive:
                    archive.writestr(f"{archive_root}/bin/pwsh.exe", b"one")
                    archive.writestr(f"{archive_root}/bin/PWSH.EXE", b"two")

            bridge = root / "PowerShellZipBridge.h"
            bridge.write_text(
                f'#include "{(ROOT / "iDeck/NativeRuntime/Bridges/ZipNative.h").as_posix()}"\n',
                encoding="utf-8",
            )
            runner = root / "Runner.swift"
            runner.write_text(RUNNER, encoding="utf-8")
            native = root / "ZipNative.o"
            subprocess.run(
                [
                    "xcrun", "clang", "-O2", "-I",
                    str(ROOT / "iDeck/NativeRuntime/Bridges"), "-c",
                    str(ROOT / "iDeck/NativeRuntime/Bridges/ZipNative.c"),
                    "-o", str(native),
                ],
                check=True,
            )
            binary = root / "powershell-zip-tests"
            subprocess.run(
                [
                    "xcrun", "swiftc", "-O2", "-import-objc-header", str(bridge),
                    str(ROOT / "iDeck/PowerShellArchiveExtractor.swift"),
                    str(runner), str(native), "-lz", "-o", str(binary),
                ],
                check=True,
            )
            subprocess.run(
                [str(binary), str(good), str(unsafe), str(symlink), str(duplicate), str(output)],
                check=True,
            )


if __name__ == "__main__":
    unittest.main()
