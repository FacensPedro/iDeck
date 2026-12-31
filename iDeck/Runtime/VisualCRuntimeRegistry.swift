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

    /// The keys of 2010, 2012 and 2013, for the same reason: their runtimes are
    /// extracted too (VisualCRuntimeLegacy). 2005 and 2008 are looked up by
    /// Windows Installer product codes, which iDeck does not register.
    static var legacyValues: [SteamInstallValue] {
        let releases: [(key: String, major: UInt32, build: UInt32)] = [
            ("10.0\\VC\\VCRedist", 10, 40219),
            ("11.0\\VC\\Runtimes", 11, 61030),
            ("12.0\\VC\\Runtimes", 12, 40664),
        ]
        return releases.flatMap { release in
            ["SOFTWARE", "SOFTWARE\\Wow6432Node"].flatMap { root in
                ["x86", "x64"].flatMap { arch -> [SteamInstallValue] in
                    let key = "\(root)\\Microsoft\\VisualStudio\\\(release.key)\\\(arch)"
                    let entries: [(String, UInt32)] = [("Installed", 1), ("Major", release.major),
                                                       ("Minor", 0), ("Bld", release.build)]
                    return entries.map {
                        SteamInstallValue(hive: .machine, key: key, name: $0.0, data: .dword($0.1), followsInstall: false)
                    }
                }
            }
        }
    }

    /// Written while no Windows session runs, once the runtime's DLLs are in place.
    static func write(prefix: URL, documents: URL? = nil) {
        guard wine_process_is_running() == 0, wineserver_is_running() == 0,
              VisualCRuntimeBootstrap.installed(in: prefix, documents: documents) else { return }
        var wanted = values
        if let documents, VisualCRuntimeLegacy.installed(documents: documents) { wanted += legacyValues }
        do {
            let changed = try EARegistry.write(wanted, prefix: prefix)
            if changed > 0 { AppLog.record("[vc-runtime] \(changed) registry line(s) written: Visual C++ reads as installed") }
        } catch {
            AppLog.record("[vc-runtime] registry not written: \(error.localizedDescription)")
        }
    }
}
