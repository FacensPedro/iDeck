import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


def read(path):
    return (ROOT / path).read_text(encoding="utf-8")


class ClearCrashLogsTests(unittest.TestCase):
    def test_delete_all_logs_removes_crash_records(self):
        model = read("iDeck/Presentation/BugReport/BugReportModel.swift")
        body = model.split("func clearLogs() {", 1)[1].split("static var hardwareSummary", 1)[0]
        for call in ("IOSCrashDiagnostics.clear()", "LaunchReport.key", "SessionMemory.key",
                     "SessionOutcome.endKey"):
            self.assertIn(call, body)

    def test_deleted_crash_reports_are_not_written_again(self):
        source = read("iDeck/NativeRuntime/IOSCrashDiagnostics.swift")
        self.assertIn("payload.timeStampEnd.timeIntervalSince1970 > cleared", source)


if __name__ == "__main__":
    unittest.main()
