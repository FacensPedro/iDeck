import Foundation

/// xNVSE (New Vegas Script Extender), put into Fallout: New Vegas's folder right after
/// the game is installed from Steam. The newest release is read from GitHub
/// (xNVSE/NVSE) and its .7z opened on the device (SevenZipExtract.c), so no Windows
/// program runs. Never throws: a failure is logged and the game stays as it was.
enum NVSEInstaller {
    static let releaseURL = URL(string: "https://api.github.com/repos/xNVSE/NVSE/releases/latest")!
    /// Marks the folder as done, with the release it got.
    static let marker = "nvse_loader.exe"

    static func installed(in folder: URL) -> Bool {
        FileManager.default.fileExists(atPath: folder.appendingPathComponent(marker).path)
    }

    /// FalloutNV.exe is in the folder (any letter case).
    static func isFalloutNewVegas(_ folder: URL) -> Bool {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        return names.contains { $0.lowercased() == "falloutnv.exe" }
    }

    /// The .7z of a release: its name and address, from the GitHub release JSON.
    static func asset(in json: Data) -> (tag: String, name: String, url: URL)? {
        guard let object = try? JSONSerialization.jsonObject(with: json) as? [String: Any],
              let assets = object["assets"] as? [[String: Any]] else { return nil }
        let tag = object["tag_name"] as? String ?? ""
        for asset in assets {
            guard let name = asset["name"] as? String, name.lowercased().hasPrefix("nvse"), name.lowercased().hasSuffix(".7z"),
                  let address = asset["browser_download_url"] as? String, let url = URL(string: address),
                  url.scheme == "https" else { continue }
            return (tag, name, url)
        }
        return nil
    }

    /// Whether an archive file belongs in the game folder: not debug symbols, and not
    /// a path that leaves the folder.
    static func wanted(_ relative: String) -> Bool {
        let parts = relative.split(separator: "/").map(String.init)
        guard !parts.isEmpty, !parts.contains(".."), !relative.hasPrefix("/") else { return false }
        return !relative.lowercased().hasSuffix(".pdb")
    }

    static func installIfNeeded(gameFolder: URL) async {
        let folder = gameFolder
        guard isFalloutNewVegas(folder), !installed(in: folder) else { return }
        let fm = FileManager.default
        let staging = fm.temporaryDirectory.appendingPathComponent("nvse-" + UUID().uuidString, isDirectory: true)
        defer { try? fm.removeItem(at: staging) }
        do {
            var request = URLRequest(url: releaseURL)
            request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            request.setValue("iDeck", forHTTPHeaderField: "User-Agent")
            let (json, response) = try await URLSession.shared.data(for: request)
            guard (response as? HTTPURLResponse)?.statusCode == 200, let release = asset(in: json) else {
                throw CocoaError(.fileReadUnknown, userInfo: [NSLocalizedDescriptionKey: "no NVSE release archive found"])
            }
            try fm.createDirectory(at: staging, withIntermediateDirectories: true)
            let (temporary, download) = try await URLSession.shared.download(from: release.url)
            guard (download as? HTTPURLResponse)?.statusCode == 200 else {
                try? fm.removeItem(at: temporary)
                throw CocoaError(.fileReadUnknown, userInfo: [NSLocalizedDescriptionKey: "the NVSE download failed"])
            }
            let archive = staging.appendingPathComponent("nvse.7z")
            try fm.moveItem(at: temporary, to: archive)
            let unpacked = staging.appendingPathComponent("files", isDirectory: true)
            try fm.createDirectory(at: unpacked, withIntermediateDirectories: true)
            try await Task.detached(priority: .utility) {
                var message = [CChar](repeating: 0, count: 512)
                guard ideck_7z_extract_all(archive.path, unpacked.path, &message, message.count) == 0 else {
                    throw CocoaError(.fileReadCorruptFile, userInfo: [NSLocalizedDescriptionKey: String(cString: message)])
                }
            }.value
            // A single top folder in the archive is its name, not part of the game's.
            var root = unpacked
            let top = (try? fm.contentsOfDirectory(atPath: unpacked.path)) ?? []
            if top.count == 1, (try? unpacked.appendingPathComponent(top[0]).resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
                root = unpacked.appendingPathComponent(top[0], isDirectory: true)
            }
            var copied = 0
            guard let walker = fm.enumerator(at: root, includingPropertiesForKeys: [.isRegularFileKey]) else { return }
            for case let file as URL in walker {
                guard (try? file.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { continue }
                let relative = String(file.path.dropFirst(root.path.count + 1))
                guard wanted(relative) else { continue }
                let target = folder.appendingPathComponent(relative)
                // The player's own settings stay.
                if relative.lowercased().hasSuffix(".ini"), fm.fileExists(atPath: target.path) { continue }
                try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
                if fm.fileExists(atPath: target.path) { try fm.removeItem(at: target) }
                try fm.copyItem(at: file, to: target)
                copied += 1
            }
            guard installed(in: folder) else {
                AppLog.record("[nvse] \(copied) files copied from \(release.name) but \(marker) is missing")
                return
            }
            AppLog.record("[nvse] installed \(release.tag) (\(copied) files) into \(folder.lastPathComponent)")
        } catch {
            AppLog.record("[nvse] not installed (\(error.localizedDescription)); the game stays without it")
        }
    }
}
