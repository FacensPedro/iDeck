import unittest
from pathlib import Path

from support import ROOT, repo_text
BUGS = repo_text("iDeck/BugReportView.swift")

class BugReportLiveVisibilityTests(unittest.TestCase):
    def test_logs_are_only_copied_or_deleted_never_shown(self):
        screen = (ROOT / "iDeck/Presentation/BugReport/BugReportScreen.swift").read_text(encoding="utf-8")
        self.assertIn("model.copyAllLogs()", screen)
        self.assertIn("model.clearLogs()", screen)
        for shown in ("issue.line", "quickLookPreview", "ForEach(", "ShareLink"):
            self.assertNotIn(shown, screen)

    def test_bugs_refresh_while_visible_and_cancel_when_hidden(self):
        self.assertIn("while !Task.isCancelled {", BUGS)
        self.assertIn("Task.sleep(nanoseconds: 5_000_000_000)", BUGS)
        self.assertIn("guard !Task.isCancelled else { break }", BUGS)
        self.assertIn(".task {", BUGS)
        self.assertIn("await model.scan()", BUGS)

    def test_diagnostics_keep_long_wine_errors_and_warning_patterns(self):
        self.assertIn("let original = raw.trimmingCharacters", BUGS)
        self.assertIn("String(original.prefix(1200))", BUGS)
        self.assertIn("String(original.suffix(750))", BUGS)
        for marker in ("warning", "warn:", "missing", "stale", "mprotect", "invalid"):
            self.assertIn('"' + marker + '"', BUGS)

    def test_clear_does_not_resurrect_errors_from_an_inflight_scan(self):
        self.assertIn("private var scanGeneration = 0", BUGS)
        self.assertIn("let generation = scanGeneration", BUGS)
        self.assertIn("guard generation == scanGeneration, !Task.isCancelled else { return }", BUGS)
        self.assertIn("scanGeneration += 1", BUGS)
        self.assertIn("downloadsOrTransfersActive", BUGS)

    def test_both_persistent_logs_are_scanned_and_reports_retain_device_identity(self):
        self.assertIn('appendingPathComponent("iDeck-app-log.txt"', BUGS)
        self.assertIn('appendingPathComponent("madeira-log.txt"', BUGS)
        self.assertIn("LogIssueScanner.scan(appText", BUGS)
        self.assertIn("LogIssueScanner.scan(text, source: .wine", BUGS)
        self.assertIn("Self.gameContext", BUGS)
        self.assertIn("Self.hardwareSummary", BUGS)

if __name__ == "__main__":
    unittest.main()
