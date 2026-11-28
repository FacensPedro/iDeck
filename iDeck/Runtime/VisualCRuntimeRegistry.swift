// VisualCRuntimeRegistry.swift
// Kept apart from VisualCRuntimeBootstrap.swift, which the native bridge tests compile alone.

import Foundation

/// The registry entries Microsoft's Visual C++ 2015-2022 installer leaves. iDeck puts
/// the runtime's DLLs in place without running that installer, so installers that
/// check these keys (the Rockstar Games Launcher's) ran their own vc_redist, which
/// never finished under Wine: they stayed on "Installing Visual C++ 2015-2019
/// Redistributables". With the keys, they see Visual C++ installed and go on.
enum VisualCRuntimeRegistry {
    static let version = (major: UInt32(14), minor: UInt32(44), build: UInt32(35211))

    static var values: [SteamInstallValue] {
        let keys = ["SOFTWARE\\Microsoft\\VisualStudio\\14.0\\VC\\Runtimes\\x64",
                    "SOFTWARE\\Microsoft\\VisualStudio\\14.0\\VC\\Runtimes\\x86",
                    "SOFTWARE\\Wow6432Node\\Microsoft\\VisualStudio\\14.0\\VC\\Runtimes\\x64",
                    "SOFTWARE\\Wow6432Node\\Microsoft\\VisualStudio\\14.0\\VC\\Runtimes\\x86"]
        let text = "v\(version.major).\(version.minor).\(version.build).00"
        return keys.flatMap { key in [
            SteamInstallValue(hive: .machine, key: key, name: "Installed", data: .dword(1), followsInstall: false),
            SteamInstallValue(hive: .machine, key: key, name: "Major", data: .dword(version.major), followsInstall: false),
            SteamInstallValue(hive: .machine, key: key, name: "Minor", data: .dword(version.minor), followsInstall: false),
            SteamInstallValue(hive: .machine, key: key, name: "Bld", data: .dword(version.build), followsInstall: false),
            SteamInstallValue(hive: .machine, key: key, name: "Rbld", data: .dword(0), followsInstall: false),
            SteamInstallValue(hive: .machine, key: key, name: "Version", data: .string(text), followsInstall: false),
        ] }
    }

    /// Written while no Windows session runs, once the runtime's DLLs are in place.
    static func write(prefix: URL, documents: URL? = nil) {
        guard wine_process_is_running() == 0, wineserver_is_running() == 0,
              VisualCRuntimeBootstrap.installed(in: prefix, documents: documents) else { return }
        do {
            let changed = try EARegistry.write(values, prefix: prefix)
            if changed > 0 { AppLog.record("[vc-runtime] \(changed) registry line(s) written: Visual C++ 2015-2022 reads as installed") }
        } catch {
            AppLog.record("[vc-runtime] registry not written: \(error.localizedDescription)")
        }
    }
}
