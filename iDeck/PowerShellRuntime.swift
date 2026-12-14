import Combine
import CryptoKit
import Foundation

enum PowerShellRuntimePin {
    static let version = "7.6.6"
    static let url = URL(string: "https://github.com/PowerShell/PowerShell/releases/download/v7.6.6/PowerShell-7.6.6-win-x64.zip")!
    static let sha256 = "02fe458be20493fbdf43f61ea20610b811ee6c738ab1676c61b9cfcd1a33c860"
    static let archiveBytes: Int64 = 106_328_873
}

enum PowerShellRuntimeFailure: LocalizedError {
    case message(String)

    var errorDescription: String? {
        if case .message(let value) = self { return value }
        return nil
    }
}

/// Installs the official Windows x64 PowerShell distribution into the active Wine prefix.
/// It is deliberately separate from Wine Mono, which provides .NET Framework compatibility.
@MainActor final class PowerShellRuntime: ObservableObject {
    static let shared = PowerShellRuntime()

    enum Phase: Equatable {
        case idle
        case downloading(Double)
        case verifying
        case extracting
        case installing
    }

    @Published private(set) var installed = false
    /// A PowerShell of another version is in the prefix: the button says Update.
    @Published private(set) var outdated = false
    /// 0...1 while downloading; nil otherwise.
    var downloadFraction: Double? {
        if case .downloading(let fraction) = phase { return fraction }
        return nil
    }
    private var installTask: Task<Void, Never>?
    @Published private(set) var phase: Phase = .idle
    @Published var error: String?

    private init() {}

    var busy: Bool { phase != .idle }

    var status: String {
        switch phase {
        case .idle:
            return installed ? tr("PowerShell %@ installed", PowerShellRuntimePin.version) : tr("Not installed")
        case .downloading(let fraction):
            let current = Int((Double(PowerShellRuntimePin.archiveBytes) * fraction / 1_000_000).rounded())
            let total = Int((Double(PowerShellRuntimePin.archiveBytes) / 1_000_000).rounded())
            return tr("Downloading… %d of %d MB", current, total)
        case .verifying: return tr("Verifying SHA-256…")
        case .extracting: return tr("Extracting PowerShell…")
        case .installing: return tr("Installing into the Wine prefix…")
        }
    }

    static func installDirectory(in prefix: URL) -> URL {
        prefix.appendingPathComponent("drive_c/Program Files/PowerShell/7", isDirectory: true)
    }

    func refresh(in prefix: URL = MadeiraDock.prefix) {
        installed = Self.isInstalled(in: prefix)
        outdated = !installed && FileManager.default.fileExists(
            atPath: Self.installDirectory(in: prefix).appendingPathComponent("pwsh.exe").path)
    }

    /// Stops a download or an unpacking in progress; what was fetched is discarded.
    func cancel() {
        installTask?.cancel()
    }

    func install(in prefix: URL = MadeiraDock.prefix) {
        guard !busy else { return }
        error = nil
        guard PrefixInstaller.isPrefixInstalled(at: prefix) else {
            error = tr("Prepare the Windows environment before installing PowerShell.")
            return
        }
        guard wine_process_is_running() == 0, wineserver_is_running() == 0 else {
            error = tr("Close the Windows session before installing PowerShell.")
            return
        }

        phase = .downloading(0)
        installTask = Task { [weak self] in
            guard let self else { return }
            do {
                try await self.performInstall(in: prefix)
                self.error = nil
            } catch is CancellationError {
                self.error = nil
            } catch let failure as URLError where failure.code == .cancelled {
                self.error = nil
            } catch {
                self.error = error.localizedDescription
                AppLog.record("[powershell] install failed: \(error.localizedDescription)")
            }
            self.refresh(in: prefix)
            self.phase = .idle
            self.installTask = nil
        }
    }

    func remove(in prefix: URL = MadeiraDock.prefix) {
        guard !busy else { return }
        guard wine_process_is_running() == 0, wineserver_is_running() == 0 else {
            error = tr("Close the Windows session before removing PowerShell.")
            return
        }
        do {
            try FileManager.default.removeItem(at: Self.installDirectory(in: prefix))
            installed = false
            outdated = false
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    static func isInstalled(in prefix: URL) -> Bool {
        let folder = installDirectory(in: prefix)
        let marker = folder.appendingPathComponent(".ideck-version")
        guard let recorded = try? String(contentsOf: marker, encoding: .utf8),
              recorded.contains(PowerShellRuntimePin.version),
              recorded.contains(PowerShellRuntimePin.sha256) else { return false }
        for name in ["pwsh.exe", "pwsh.dll", "System.Management.Automation.dll",
                     "hostfxr.dll", "coreclr.dll"] {
            guard FileManager.default.fileExists(atPath: folder.appendingPathComponent(name).path) else {
                return false
            }
        }
        return peMachine(folder.appendingPathComponent("pwsh.exe")) == 0x8664
            && peMachine(folder.appendingPathComponent("coreclr.dll")) == 0x8664
    }

    private func performInstall(in prefix: URL) async throws {
        let fileManager = FileManager.default
        let parent = prefix.appendingPathComponent("drive_c/Program Files/PowerShell", isDirectory: true)
        try fileManager.createDirectory(at: parent, withIntermediateDirectories: true)

        let available = (try? parent.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
            .volumeAvailableCapacityForImportantUsage) ?? 0
        let minimumFree = PowerShellRuntimePin.archiveBytes * 3 + 150_000_000
        guard available >= minimumFree else {
            throw PowerShellRuntimeFailure.message(tr("PowerShell needs approximately %d MB of free storage while installing.",
                                                      Int((Double(minimumFree) / 1_000_000).rounded())))
        }

        let (archive, response) = try await ObservedDownload.run(
            URLRequest(url: PowerShellRuntimePin.url),
            expected: PowerShellRuntimePin.archiveBytes
        ) { [weak self] written, total in
            let fraction = total > 0 ? min(Double(written) / Double(total), 1) : 0
            Task { @MainActor in self?.phase = .downloading(fraction) }
        }
        defer { try? fileManager.removeItem(at: archive) }
        guard response.statusCode == 200 else {
            throw PowerShellRuntimeFailure.message(tr("PowerShell download failed (HTTP %d).", response.statusCode))
        }

        phase = .verifying
        let digest = try await Task.detached(priority: .utility) {
            try FileChecksum.sha256(of: archive)
        }.value
        guard digest == PowerShellRuntimePin.sha256 else {
            throw PowerShellRuntimeFailure.message(tr("The PowerShell package failed its SHA-256 check."))
        }

        let staging = parent.appendingPathComponent(".ideck-staging-\(UUID().uuidString)", isDirectory: true)
        let destination = Self.installDirectory(in: prefix)
        let backup = parent.appendingPathComponent(".ideck-backup", isDirectory: true)
        defer { try? fileManager.removeItem(at: staging) }

        phase = .extracting
        let extracted = try await Task.detached(priority: .userInitiated) {
            try PowerShellArchiveExtractor.extract(archive: archive, to: staging)
        }.value
        guard extracted > 0, Self.distributionIsValid(at: staging) else {
            throw PowerShellRuntimeFailure.message(tr("The extracted PowerShell distribution is incomplete or has the wrong architecture."))
        }

        let marker = staging.appendingPathComponent(".ideck-version")
        try Data("\(PowerShellRuntimePin.version)\n\(PowerShellRuntimePin.sha256)\n".utf8)
            .write(to: marker, options: .atomic)

        phase = .installing
        try? fileManager.removeItem(at: backup)
        var movedPrevious = false
        if fileManager.fileExists(atPath: destination.path) {
            try fileManager.moveItem(at: destination, to: backup)
            movedPrevious = true
        }
        do {
            try fileManager.moveItem(at: staging, to: destination)
        } catch {
            if movedPrevious { try? fileManager.moveItem(at: backup, to: destination) }
            throw error
        }
        try? fileManager.removeItem(at: backup)
        AppLog.record("[powershell] installed version=\(PowerShellRuntimePin.version) files=\(extracted)")
    }

    private static func distributionIsValid(at folder: URL) -> Bool {
        let required = ["pwsh.exe", "pwsh.dll", "System.Management.Automation.dll",
                        "hostfxr.dll", "coreclr.dll"]
        guard required.allSatisfy({
            FileManager.default.fileExists(atPath: folder.appendingPathComponent($0).path)
        }) else { return false }
        return peMachine(folder.appendingPathComponent("pwsh.exe")) == 0x8664
            && peMachine(folder.appendingPathComponent("hostfxr.dll")) == 0x8664
            && peMachine(folder.appendingPathComponent("coreclr.dll")) == 0x8664
    }

    private static func peMachine(_ file: URL) -> UInt16 {
        guard let handle = try? FileHandle(forReadingFrom: file) else { return 0 }
        defer { try? handle.close() }
        guard let dos = try? handle.read(upToCount: 64), dos.count == 64,
              dos[0] == 0x4D, dos[1] == 0x5A else { return 0 }
        let offset = UInt64(dos[0x3C]) | UInt64(dos[0x3D]) << 8 |
            UInt64(dos[0x3E]) << 16 | UInt64(dos[0x3F]) << 24
        guard offset >= 64, offset < 64 << 20,
              (try? handle.seek(toOffset: offset)) != nil,
              let header = try? handle.read(upToCount: 6), header.count == 6,
              header[0] == 0x50, header[1] == 0x45, header[2] == 0, header[3] == 0 else { return 0 }
        return UInt16(header[4]) | UInt16(header[5]) << 8
    }
}
