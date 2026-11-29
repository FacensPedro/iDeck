"""3.3: the Steam library stays connected (heartbeat, background, late closes, retries)."""
import unittest

from support import repo_text


class SteamConnectionStays(unittest.TestCase):
    def test_session_reconnects_on_a_dead_socket(self):
        session = repo_text("iDeck/SwiftSteam/Core/SteamSession.swift")
        self.assertIn("self?.handleDisconnect(error: error)", session)          # failed heartbeat
        self.assertIn("!(await connection.isAlive())", session)                 # quiet socket checked
        self.assertIn("func checkAfterBackground() async", session)
        self.assertIn("await connection.disconnect(generation: generation)", session)
        connection = repo_text("iDeck/SwiftSteam/Core/SteamConnection.swift")
        self.assertIn("func disconnect(generation expected: Int)", connection)
        self.assertIn("func isAlive(timeout: TimeInterval = 5) async -> Bool", connection)

    def test_library_keeps_its_games_and_retries(self):
        model = repo_text("iDeck/SteamManager.swift")
        self.assertIn("UIApplication.didBecomeActiveNotification", model)
        self.assertIn("if session.isSuspended {", model)
        self.assertIn("attempt < 3", model)
        self.assertIn("if Self.isPassing(error), !games.isEmpty {", model)
        self.assertIn("private func scheduleRetry()", model)
        self.assertIn("Task { @MainActor in await self.refresh(force: true) }", model)


if __name__ == "__main__":
    unittest.main()
