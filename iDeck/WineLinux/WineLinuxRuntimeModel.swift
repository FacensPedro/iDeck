// SPDX-License-Identifier: GPL-3.0-only
// Download, verification and removal of the Wine Linux runtime.

import SwiftUI

@MainActor
final class WineLinuxRuntimeModel: NSObject, ObservableObject {
    static let shared = WineLinuxRuntimeModel()

    @Published private(set) var installed = false
    @Published private(set) var busy = false
    @Published private(set) var status = ""
    @Published private(set) var fraction = 0.0
    @Published private(set) var error: String?

    nonisolated static var support: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("ObeliskLinux", isDirectory: true)
    }
    nonisolated static var runtime: URL { support.appendingPathComponent("runtime", isDirectory: true) }

    /// The stamp is written last, after a complete unpack of the release this engine needs.
    nonisolated static var isInstalled: Bool {
        let stamp = (try? String(contentsOf: runtime.appendingPathComponent("root.etat"), encoding: .utf8)) ?? ""
        return stamp.hasPrefix("complète") && stamp.contains(" \(LinuxRuntimeRelease.version) ")
    }

    private override init() {
        super.init()
        refresh()
    }

    func refresh() { installed = Self.isInstalled }

    func install() {
        guard !busy, !installed else { return }
        busy = true
        error = nil
        fraction = 0
        status = tr("Downloading the Linux runtime…")
        UIApplication.shared.isIdleTimerDisabled = true
        Task {
            do {
                try await Self.installRuntime { [weak self] text, value in
                    Task { @MainActor in
                        guard let self, self.busy else { return }
                        self.status = text
                        self.fraction = value
                    }
                }
                AppLog.record("[wine-linux] runtime \(LinuxRuntimeRelease.version) installed")
            } catch {
                self.error = error.localizedDescription
                AppLog.record("[wine-linux] runtime install failed: \(error.localizedDescription)")
            }
            busy = false
            status = ""
            UIApplication.shared.isIdleTimerDisabled = false
            refresh()
        }
    }

    func remove() {
        guard !busy else { return }
        do {
            if FileManager.default.fileExists(atPath: Self.runtime.path) {
                try FileManager.default.removeItem(at: Self.runtime)
            }
            error = nil
        } catch { self.error = error.localizedDescription }
        refresh()
    }

    /// Runs off the main thread: the download, the SHA-256 check and the unpack.
    private nonisolated static func installRuntime(progress: @escaping @Sendable (String, Double) -> Void) async throws {
        let fm = FileManager.default
        var support = Self.support
        try fm.createDirectory(at: support, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try support.setResourceValues(values)
        let free = try support.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
            .volumeAvailableCapacityForImportantUsage ?? 0
        guard free > LinuxRuntimeRelease.size + 2_600_000_000 else {
            throw LinuxRuntimeError.message("The Linux runtime needs about 3.1 GB of free space while it installs.")
        }

        let archive = support.appendingPathComponent("runtime-download.tar.xz")
        let staging = support.appendingPathComponent("runtime.partial", isDirectory: true)
        defer {
            try? fm.removeItem(at: archive)
            try? fm.removeItem(at: staging)
        }
        try? fm.removeItem(at: archive)
        try? fm.removeItem(at: staging)

        let observer = DownloadObserver { received in
            let done = min(Double(received) / Double(LinuxRuntimeRelease.size), 1)
            progress("Downloading… \(received / 1_000_000) of \(LinuxRuntimeRelease.size / 1_000_000) MB", done)
        }
        let (file, response) = try await URLSession.shared.download(from: LinuxRuntimeRelease.url, delegate: observer)
        observer.invalidate()
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw LinuxRuntimeError.message("GitHub did not send the runtime. Try again later.")
        }
        try fm.moveItem(at: file, to: archive)

        progress("Checking the download…", 0)
        guard try LinuxRuntimeInstaller.sha256(of: archive) == LinuxRuntimeRelease.sha256 else {
            throw LinuxRuntimeError.message("The downloaded file does not match the expected release. Try again.")
        }
        var last = -1
        let result = try LinuxRuntimeInstaller.unpack(tarXZ: archive, into: staging) { read in
            let percent = min(99, Int(read * 100 / LinuxRuntimeRelease.size))
            guard percent != last else { return }
            last = percent
            progress("Installing… \(percent)%", Double(percent) / 100)
        }
        if fm.fileExists(atPath: runtime.path) { try fm.removeItem(at: runtime) }
        try fm.moveItem(at: staging, to: runtime)
        try "complète \(ISO8601DateFormatter().string(from: Date())) \(LinuxRuntimeRelease.version) \(result.files) files \(result.links) links\n"
            .write(to: runtime.appendingPathComponent("root.etat"), atomically: true, encoding: .utf8)
    }
}

/// Byte progress of the one download, observed on its task.
private final class DownloadObserver: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let report: @Sendable (Int64) -> Void
    private var observation: NSKeyValueObservation?
    init(report: @escaping @Sendable (Int64) -> Void) { self.report = report }
    func urlSession(_ session: URLSession, didCreateTask task: URLSessionTask) {
        observation = task.observe(\.countOfBytesReceived) { [report] task, _ in report(task.countOfBytesReceived) }
    }
    func invalidate() { observation = nil }
}

/// The install row shared by the initial setup and Settings.
struct WineLinuxRuntimeCard: View {
    @ObservedObject private var model = WineLinuxRuntimeModel.shared
    var removable = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(tr("Wine Linux (experimental)")).font(.body.weight(.semibold))
                Spacer()
                Text(model.installed ? tr("Installed") : tr("Not installed"))
                    .font(.caption)
                    .foregroundStyle(model.installed ? Color.green : Color.secondary)
            }
            Text(tr("A second engine for 64-bit DirectX 11 games. About 506 MB to download."))
                .font(.caption).foregroundStyle(.secondary)
            if model.busy {
                ProgressView(value: model.fraction)
                Text(model.status).font(.caption).foregroundStyle(.secondary)
            } else if !model.installed {
                Button { model.install() } label: {
                    Label(tr("Install Wine Linux"), systemImage: "arrow.down.circle").frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
            } else if removable {
                Button(tr("Remove the Linux runtime"), role: .destructive) { model.remove() }
                    .buttonStyle(.bordered)
            }
            if let error = model.error { Text(error).font(.caption).foregroundStyle(.orange) }
        }
        .onAppear { model.refresh() }
    }
}
