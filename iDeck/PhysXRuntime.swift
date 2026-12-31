// PhysXRuntime.swift
// NVIDIA PhysX System Software, installed only when asked for in Settings.

import Combine
import Foundation

/// NVIDIA's own two installers, downloaded from NVIDIA and checked before they run
/// (pins as Madeira's): 9.21.0713 for most PhysX games and the Legacy package for
/// games up to about 2007. Nothing of NVIDIA's is bundled with iDeck.
enum PhysXPin {
    struct Package: Sendable {
        let id: String
        let name: String
        let fileName: String
        let url: URL
        let sha256: String
        let bytes: Int64
        /// The silent-install switches.
        let arguments: String
        var isPackage: Bool { fileName.lowercased().hasSuffix(".msi") }
    }

    static let system = Package(
        id: "ideck-physx-system", name: "NVIDIA PhysX System Software 9.21.0713",
        fileName: "PhysX_9.21.0713_SystemSoftware.exe",
        url: URL(string: "https://us.download.nvidia.com/Windows/9.21.0713/PhysX_9.21.0713_SystemSoftware.exe")!,
        sha256: "26d62c5c347c15cb27c3be92bf10706113511b48b28aecc09f61ee58b3b62778", bytes: 27_152_680,
        arguments: "/s")
    static let legacy = Package(
        id: "ideck-physx-legacy", name: "NVIDIA PhysX Legacy System Software 9.13.0604",
        fileName: "PhysX-9.13.0604-SystemSoftware-Legacy.msi",
        url: URL(string: "https://us.download.nvidia.com/Windows/9.13.0604/PhysX-9.13.0604-SystemSoftware-Legacy.msi")!,
        sha256: "2b78df4a9004f5c4220d62c363709e5ac5e2e58df9f2284df0254cbfa4970d91", bytes: 20_154_368,
        arguments: "/qn")

    /// The Legacy package needs Windows Installer.
    static var packages: [Package] { DockInstallers.bundleHasMsiexec ? [system, legacy] : [system] }
}

@MainActor final class PhysXRuntime: ObservableObject {
    static let shared = PhysXRuntime()

    @Published private(set) var downloaded = false
    @Published private(set) var installed = false
    @Published private(set) var busy = false
    @Published var error: String?

    private static let windowsFolder = "C:\\ideck-games\\physx"
    private static var folder: URL { MadeiraDock.drive.appendingPathComponent("ideck-games/physx", isDirectory: true) }

    private init() {}

    /// The kept file has the pinned size; its SHA-256 was checked when it was downloaded.
    private static func kept(_ package: PhysXPin.Package) -> Bool {
        let file = folder.appendingPathComponent(package.fileName)
        return (try? file.resourceValues(forKeys: [.fileSizeKey]))?.fileSize == Int(package.bytes)
    }

    func refresh() {
        downloaded = PhysXPin.packages.allSatisfy(Self.kept)
        installed = PhysXPin.packages.allSatisfy { GOGSetup.state($0.id, drive: MadeiraDock.drive) == .done }
    }

    func download() {
        guard !busy else { return }
        busy = true
        error = nil
        Task {
            do {
                try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
                for package in PhysXPin.packages where !Self.kept(package) {
                    let (temporary, response) = try await URLSession.shared.download(from: package.url)
                    defer { try? FileManager.default.removeItem(at: temporary) }
                    let sum = try await Task.detached { try FileChecksum.sha256(of: temporary) }.value
                    guard (response as? HTTPURLResponse)?.statusCode == 200, sum == package.sha256 else {
                        throw CocoaError(.fileReadCorruptFile)
                    }
                    let destination = Self.folder.appendingPathComponent(package.fileName)
                    try? FileManager.default.removeItem(at: destination)
                    try FileManager.default.moveItem(at: temporary, to: destination)
                }
            } catch {
                self.error = error.localizedDescription
                AppLog.record("[physx] download failed: \(error.localizedDescription)")
            }
            busy = false
            refresh()
        }
    }

    /// Writes the batch that runs both installers, one after the other, and returns
    /// cmd.exe's arguments for it; nil when it cannot be written.
    func prepareInstall() -> String? {
        let drive = MadeiraDock.drive
        let packages = PhysXPin.packages.filter(Self.kept)
        GOGSetup.forget(packages.map(\.id), drive: drive)
        let programs = packages.map {
            GOGSetupProgram(id: $0.id, name: $0.name, executable: $0.fileName, arguments: $0.arguments)
        }
        let lines = GOGSetup.batchLines(programs, folder: Self.windowsFolder, drive: drive)
        guard !lines.isEmpty else { return nil }
        let batch = Self.windowsFolder + "\\install.bat"
        guard let url = GOGSetup.hostURL(batch, drive: drive) else { return nil }
        do {
            try Data((["@echo off"] + lines).joined(separator: "\r\n").appending("\r\n").utf8).write(to: url, options: .atomic)
        } catch {
            self.error = error.localizedDescription
            return nil
        }
        return "/c \"\(batch)\""
    }
}
