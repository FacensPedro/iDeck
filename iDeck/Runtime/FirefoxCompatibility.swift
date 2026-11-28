// FirefoxCompatibility.swift
// Firefox and Tor Browser under Wine/FEX on iOS.

import Foundation

/// Firefox's JavaScript JITs (Baseline, Ion, Wasm, native RegExp) write and run their
/// own machine code, and its sandbox restricts tokens and job objects Wine does not
/// fully provide. Under the x86 translation on iOS both stopped the browser while it
/// loaded (Tor Browser, 3.1). JavaScript keeps working through SpiderMonkey's
/// interpreters, which run as ordinary translated code.
enum FirefoxCompatibility {
    /// Environment the browser reads at start: no sandbox for any of its processes.
    static let environment: [String: String] = [
        "MOZ_DISABLE_CONTENT_SANDBOX": "1",
        "MOZ_DISABLE_GMP_SANDBOX": "1",
        "MOZ_DISABLE_RDD_SANDBOX": "1",
        "MOZ_DISABLE_GPU_SANDBOX": "1",
        "MOZ_DISABLE_SOCKET_PROCESS_SANDBOX": "1",
        "MOZ_DISABLE_UTILITY_SANDBOX": "1",
    ]

    /// Default preferences dropped beside firefox.exe (defaults/pref is read at
    /// every start; the user's own profile can still change them).
    static let preferences = """
    // iDeck: Firefox under Wine on iOS. JavaScript runs in SpiderMonkey's interpreters.
    pref("javascript.options.baselinejit", false);
    pref("javascript.options.ion", false);
    pref("javascript.options.native_regexp", false);
    pref("javascript.options.wasm_baselinejit", false);
    pref("javascript.options.wasm_optimizingjit", false);
    pref("security.sandbox.content.level", 0);
    pref("security.sandbox.gpu.level", 0);
    pref("layers.acceleration.disabled", true);
    pref("gfx.direct2d.disabled", true);
    pref("media.hardware-video-decoding.enabled", false);

    """

    static let preferencesFile = "ideck-wine.js"

    /// True for Firefox, Tor Browser and their installers.
    static func applies(to executable: URL) -> Bool {
        let name = executable.lastPathComponent.lowercased()
        return name == "firefox.exe" || name.hasPrefix("tor-browser") || name.hasPrefix("firefox")
            || name.hasPrefix("torbrowser")
    }

    /// Sets (or clears) the browser's environment before Wine starts, and writes the
    /// preferences next to an installed firefox.exe.
    static func prepare(for executable: URL) {
        guard applies(to: executable) else {
            for key in environment.keys { unsetenv(key) }
            return
        }
        for (key, value) in environment { setenv(key, value, 1) }
        if executable.lastPathComponent.lowercased() == "firefox.exe" {
            writePreferences(beside: executable)
        }
        SteamLog.event("[firefox] \(executable.lastPathComponent): sandbox off, JavaScript in the interpreters")
    }

    static func writePreferences(beside firefox: URL) {
        let folder = firefox.deletingLastPathComponent()
            .appendingPathComponent("defaults", isDirectory: true)
            .appendingPathComponent("pref", isDirectory: true)
        let file = folder.appendingPathComponent(preferencesFile)
        if (try? String(contentsOf: file, encoding: .utf8)) == preferences { return }
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? preferences.write(to: file, atomically: true, encoding: .utf8)
    }
}
