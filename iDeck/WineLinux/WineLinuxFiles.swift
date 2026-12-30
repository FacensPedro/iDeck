// SPDX-License-Identifier: GPL-3.0-only
// The files a Linux start needs: the game's prefix folder, Neptune's guest DLLs and the guest
// script. From Madeira's ObeliskLinux.swift (Wine Linux engine by @twentyrru).

import Foundation

enum WineLinuxFiles {
    static func home(_ key: String) -> URL {
        WineLinuxRuntimeModel.support.appendingPathComponent("games/\(key)", isDirectory: true)
    }

    static func prepare(_ game: WineLinuxGame) throws -> (root: URL, wine: URL, home: URL, log: URL) {
        let fm = FileManager.default
        let runtime = WineLinuxRuntimeModel.runtime
        let root = runtime.appendingPathComponent("root", isDirectory: true)
        let wine = runtime.appendingPathComponent("wine", isDirectory: true)
        guard fm.fileExists(atPath: wine.appendingPathComponent("bin/wineserver").path) else {
            throw WineLinuxCore.Failure(message: "The Linux runtime is incomplete. Remove it and install it again.")
        }
        for folder in ["run/obelisk", "opt/wine", "opt/game", "home/user"] {
            try fm.createDirectory(at: root.appendingPathComponent(folder), withIntermediateDirectories: true)
        }
        let home = Self.home(game.key)
        try fm.createDirectory(at: home, withIntermediateDirectories: true)

        // Direct3D in the guest must be the runtime's own Neptune DLLs, matching the engine.
        let windows = runtime.appendingPathComponent("windows", isDirectory: true)
        let staged = home.appendingPathComponent(".obelisk-neptune", isDirectory: true)
        let system32 = home.appendingPathComponent("prefix/drive_c/windows/system32", isDirectory: true)
        let hasPrefix = fm.fileExists(atPath: home.appendingPathComponent("prefix/system.reg").path)
        try? fm.removeItem(at: staged)
        try fm.createDirectory(at: staged, withIntermediateDirectories: true)
        for name in try fm.contentsOfDirectory(atPath: windows.path) where name.lowercased().hasSuffix(".dll") {
            let source = windows.appendingPathComponent(name)
            try fm.copyItem(at: source, to: staged.appendingPathComponent(name))
            if hasPrefix {
                let target = system32.appendingPathComponent(name)
                try? fm.removeItem(at: target)
                try fm.copyItem(at: source, to: target)
            }
        }

        let script = home.appendingPathComponent(".obelisk-launch")
        try launchScript.write(to: script, atomically: true, encoding: .utf8)
        chmod(script.path, 0o755)
        try? fm.removeItem(at: home.appendingPathComponent(".obelisk-stop"))
        let lines = game.arguments.map { $0.replacingOccurrences(of: "\n", with: " ") + "\n" }.joined()
        try lines.write(to: home.appendingPathComponent(".obelisk-args"), atomically: true, encoding: .utf8)

        let logs = fm.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("logs", isDirectory: true)
        try fm.createDirectory(at: logs, withIntermediateDirectories: true)
        return (root, wine, home, logs.appendingPathComponent("wine-linux-game.log"))
    }

    /// Runs in the guest: makes the prefix on the first start, starts the game and waits for
    /// iDeck's stop request (a launcher can exit while its game runs).
    private static let launchScript = """
    #!/bin/sh
    set -u
    args_file=/home/user/.obelisk-args
    stop_file=/home/user/.obelisk-stop
    exe=$1
    set --
    if [ -f "$args_file" ]; then
        while IFS= read -r arg; do set -- "$@" "$arg"; done < "$args_file"
        rm -f -- "$args_file"
    fi
    export USER=user LOGNAME=user LANG=en_US.UTF-8 WINEARCH=win64 WINEPREFIX=/home/user/prefix
    export WINEDLLOVERRIDES='mscoree,mshtml=;winemenubuilder.exe=d;d3d11,dxgi,d3d12=n'
    export VTEST_SOCKET_NAME=/run/obelisk/vtest.sock NPT_DEBUG=force_vtest WSD_SOCKET=/run/obelisk/wsd.sock
    if [ ! -f "$WINEPREFIX/system.reg" ]; then
        echo "[linux-game] creating the prefix" >&2
        /opt/wine/bin/wine wineboot -i || exit 3
        /opt/wine/bin/wineserver -w
        n=0; while [ ! -f "$WINEPREFIX/system.reg" ] && [ $n -lt 60 ]; do sleep 1; n=$((n+1)); done
        [ -f "$WINEPREFIX/system.reg" ] || exit 3
        mkdir -p "$WINEPREFIX/drive_c/windows/system32"
        for dll in /home/user/.obelisk-neptune/*.dll; do
            [ -f "$dll" ] && cp -f "$dll" "$WINEPREFIX/drive_c/windows/system32/"
        done
    fi
    cd "$(dirname "$exe")" || exit 4
    /opt/wine/bin/wineserver -p0
    /opt/wine/bin/wine "$exe" "$@" &
    game=$!
    status=
    while :; do
        if [ -z "$status" ] && ! kill -0 "$game" 2>/dev/null; then
            wait "$game"; status=$?
            echo "[linux-game] the program ended, status $status" >&2
        fi
        if [ -e "$stop_file" ]; then /opt/wine/bin/wineserver -k; break; fi
        sleep 2
    done
    exit "${status:-0}"
    """
}
