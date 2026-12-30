// SPDX-License-Identifier: GPL-3.0-only
// How a game whose Engine is Wine Linux starts from iDeck's library.

import Foundation
import Darwin

extension SystemCoordinator {
    func launchOnWineLinux(executable: URL, id: String, title: String, arguments: String) {
        MainActor.assumeIsolated {
            let session = WineLinuxSession.shared
            if let reason = session.blockReason(executable: executable) {
                setWindowsStatus("Cannot launch: " + reason)
                return
            }
            jitResume = { [weak self] in
                self?.launchOnWineLinux(executable: executable, id: id, title: title, arguments: arguments)
            }
            guard ensureJITForGameLaunch() else { return }
            _ = executable.startAccessingSecurityScopedResource()
            let location = WineLinuxGame.locate(executable)
            let game = WineLinuxGame(key: WineLinuxGame.key(for: id), title: title, folder: location.folder,
                                     program: location.program,
                                     arguments: WindowsLaunchArguments.parse(arguments)
                                         ?? arguments.split(separator: " ").map(String.init))
            if let error = session.start(game) {
                setWindowsStatus("Execution Error: " + error)
            } else {
                setWindowsStatus("Windows Ready")
            }
        }
    }
}
