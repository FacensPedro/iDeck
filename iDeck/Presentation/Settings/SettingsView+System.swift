// Settings: JIT, controls, graphics, storage, Windows runtime and memory.
// Split from SettingsView.swift (iDeck 3.0 architecture).

import SwiftUI
import UIKit

extension SettingsView {
    var jitPage: some View {
        Form {
            settingsSection(title: tr("JIT & Debugging")) {
                statusRow
            }
            Section {
                Picker(tr("JIT method"), selection: $jitMethod) {
                    ForEach(JITMethod.allCases) { Text($0.title).tag($0.rawValue) }
                }
                Button {
                    isJITSetupPresented = true
                } label: {
                    Label(tr("JIT setup"), systemImage: "bolt.badge.clock")
                }
                Button {
                    UserDefaults.standard.set(false, forKey: "firstRunSetup.complete.v1")
                    dismissSettings()
                } label: {
                    Label(tr("Run setup again"), systemImage: "wand.and.stars")
                }
                if JITMethod(rawValue: jitMethod) ?? .automatic == .automatic {
                    Text(JITMethod.automaticDescription)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } header: {
                Text("JIT")
            } footer: {
                Text(tr("Pick how iDeck turns JIT on. JIT setup holds the pairing file, LocalDevVPN and the checks of each method."))
            }
            Section {
                Picker(selection: $wineJITPoolMiB) {
                    Text(tr("Automatic")).tag(0)
                    ForEach([384, 512, 560, 624, 640, 768, 896, 1152], id: \.self) { size in
                        Text("\(size) MiB").tag(size)
                    }
                } label: {
                    Text(tr("Wine JIT pool"))
                }
                if winePoolChangeRequiresRestart {
                    Text(tr("Restart iDeck before the new Wine JIT pool size can take effect."))
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }
        }
        .navigationTitle(tr("JIT & Debugging"))
        .sheet(isPresented: $isJITSetupPresented) { JITSetupView(coordinator: coordinator) }
        .onChange(of: jitMethod) { _, _ in coordinator.jitMethodChanged() }
    }

    @ViewBuilder
    private var statusRow: some View {
        HStack(spacing: 12) {
            Image(systemName: coordinator.isJITEnabled ? "checkmark.shield.fill" : "shield.lefthalf.filled")
                .font(.title2)
                .foregroundStyle(coordinator.isJITEnabled ? .green : .orange)
            VStack(alignment: .leading, spacing: 2) {
                Text(coordinator.isJITEnabled ? tr("JIT detected") : tr("JIT not detected"))
                    .font(.headline)
            }
        }
        .padding(.vertical, 4)
        if coordinator.isJITEnabled {
            LabeledContent(tr("Debugger connection")) {
                // Once Wine's JIT pool is prepared iDeck lets the debugger go on purpose
                // (early detach): that is the finished state, not a lost connection.
                if coordinator.isStikDebugAttached {
                    Text(tr("Attached")).foregroundStyle(.green)
                } else if coordinator.isWineJITPrepared {
                    Text(tr("Connected")).foregroundStyle(.green)
                } else {
                    Text(tr("Detached")).foregroundStyle(.orange)
                }
            }
        }
        if coordinator.isJITEnabled && !coordinator.isStikDebugAttached && !coordinator.isWineJITPrepared {
            let provider = (JITMethod(rawValue: jitMethod) ?? .automatic).resolved.title
            Text(tr("JIT permission is active, but %@ is not connected. Use the button below to reconnect before starting Wine.", provider))
                .font(.caption)
                .foregroundStyle(.orange)
        }
        if !coordinator.isJITEnabled || (!coordinator.isStikDebugAttached && !coordinator.isWineJITPrepared) {
            Button {
                coordinator.requestStikDebugJIT()
            } label: {
                Label(tr(coordinator.isJITEnabled ? "Reconnect JIT debugger" : "Enable JIT"), systemImage: "bolt.fill")
            }
        }
    }

    var controlsPage: some View {
        Form {
            settingsSection(title: tr("Controller")) {
                // 3.1: no controller API choice; iDeck picks it from the controller itself.
                Toggle(tr("Virtual controller"), isOn: Binding(
                    get: { virtualXboxController },
                    set: { virtualXboxController = $0; if $0 { touchMouseEnabled = false } }))
                Toggle(tr("Touch screen"), isOn: Binding(
                    get: { touchMouseEnabled },
                    set: { touchMouseEnabled = $0; if $0 { virtualXboxController = false } }))
                LabeledContent(tr("Connected controller")) {
                    Text(inputManager.isControllerConnected ? inputManager.controllerName : tr("Not connected"))
                        .foregroundStyle(inputManager.isControllerConnected ? .green : .secondary)
                }
                if inputManager.isControllerConnected {
                    sensitivityRow(title: tr("Left stick sensitivity"), value: $controllerLeftSensitivity)
                    sensitivityRow(title: tr("Right stick sensitivity"), value: $controllerRightSensitivity)
                    VStack(alignment: .leading, spacing: 6) {
                        LabeledContent(tr("Stick dead zone"), value: String(format: "%.2f", controllerDeadzone))
                        Slider(value: $controllerDeadzone, in: 0...0.35, step: 0.01)
                    }
                }
            }
        }
        .navigationTitle(tr("Controls"))
    }

    var graphicsPage: some View {
        Form {
            // The everyday choices only; renderers, memory and sync are under Advanced.
            settingsSection(title: tr("Graphics & Performance")) {
                // FPS, CPU, memory and frame time at the top right of the running game, at once.
                toggleRow(title: tr("Performance panel"), isOn: $performanceHUD)
                toggleRow(title: tr("Key bar (Alt+Tab, Alt+Enter, Win, Insert)"), isOn: $keyBarEnabled)
                // 3.1: always listed. Only a display faster than 60 Hz (ProMotion, 120 Hz)
                // can choose it; on the others it stays off and locked.
                let promotion = UIScreen.main.maximumFramesPerSecond > 60
                toggleRow(title: tr("Hold Display at Maximum Rate"),
                          isOn: promotion ? $coordinator.isMaxRefreshRateEnabled : .constant(false))
                    .disabled(!promotion)
                if !promotion {
                    Text(tr("This display runs at 60 Hz: 120 Hz needs a ProMotion screen."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                toggleRow(title: tr("Pause games in the background"), isOn: $pauseGamesInBackground)
                toggleRow(title: "iDeck Virtual Swap", isOn: $virtualSwap)
            }
            // Switches for crashes only some games have; each is off until a game needs it.
            settingsSection(title: tr("Experimental")) {
                toggleRow(title: tr("Run AMD instructions (CLZERO, MONITORX, MWAITX)"), isOn: $madeiraAMDInstructions)
                toggleRow(title: tr("Lock memory setup when threads start and end"), isOn: $madeiraThreadLock)
                toggleRow(title: tr("Wait while a file is being mapped"), isOn: $madeiraSectionDefer)
                Text(tr("For a game that crashes with an illegal instruction, one that starts and stops many threads at once, or one that loses data in shared memory. Applies from the next game you start."))
                    .font(.footnote).foregroundStyle(.secondary)
                toggleRow(title: tr("Fast x86/x64 translation"), isOn: $madeiraFastTranslation)
                Text(tr("Games can run faster, but some crash or freeze with it. Turn it off if that happens. Applies from the next game you start."))
                    .font(.footnote).foregroundStyle(.secondary)
            }
            // Each part of a session on its own level; a game's page still wins.
            settingsSection(title: "Resource Governor") {
                ForEach(ResourceDomain.allCases, id: \.self) { domain in
                    ResourceLevelPicker(domain: domain)
                }
            }
            Section {
                NavigationLink(tr("Advanced")) {
                    Form {
                        MadeiraGraphicsSettings()
                        MadeiraMemorySyncSettings()
                    }
                    .navigationTitle(tr("Advanced"))
                }
            }
        }
        .navigationTitle(tr("Graphics & Performance"))
    }

    private func capacityText(_ capacity: (free: Int64, total: Int64)?) -> String {
        guard let capacity else { return tr("Not connected") }
        return tr("%@ free of %@", ByteCountFormatter.string(fromByteCount: capacity.free, countStyle: .file),
                  ByteCountFormatter.string(fromByteCount: capacity.total, countStyle: .file))
    }

    var storagePage: some View {
        Form {
            Section(tr("Download destination")) {
                let destination = cloudStorage.downloadMode == .cloud
                    ? (cloudStorage.cloudFolderName(cloudStorage.selectedProvider) ?? cloudStorage.selectedProvider.title)
                    : tr("This device")
                LabeledContent(tr("Current destination"), value: destination)

                NavigationLink {
                    cloudStoragePage
                } label: {
                    SettingsRow(
                        icon: "cloud.fill",
                        color: .blue,
                        title: tr("Open cloud storage"),
                        value: cloudStorage.downloadMode == .cloud ? tr("Active") : nil
                    )
                }

                Text(tr("Manage cloud accounts, select a provider and choose the folder where downloads are sent."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Section(tr("Free space")) {
                let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
                LabeledContent(UIDevice.current.model, value: capacityText(ExternalDrives.capacity(of: documents)))
                ForEach(externalDrives.folders) { folder in
                    LabeledContent("\(folder.name) (\(folder.letter):)", value: capacityText(externalDrives.capacity(folder)))
                }
            }
            Section {
                NavigationLink { ExternalDrivesSettingsView() } label: {
                    SettingsRow(icon: "externaldrive.fill", color: .teal, title: tr("Manage storage locations"),
                                value: externalDrives.folders.isEmpty ? tr("None") : "\(externalDrives.folders.count)")
                }
                if cloudStorage.downloadMode == .device, let missing = externalDrives.installFolderMissing {
                    Text(tr("The install drive \"%@\" is not connected; new games go to this device.", missing))
                        .font(.caption).foregroundStyle(.orange)
                }
            }
            Section {
                toggleRow(title: tr("Continue downloads in the background"), isOn: $continueDownloadsInBackground)
                toggleRow(title: tr("Download notifications"), isOn: $downloadNotifications)
                    .disabled(notificationsDenied)
            } header: {
                Text(tr("Downloads"))
            }
        }
        .navigationTitle(tr("Storage & Downloads"))
    }

    var cloudStoragePage: some View {
        Form {
            Section(tr("Download destination")) {
                Picker(tr("Download mode"), selection: $cloudStorage.downloadMode) {
                    ForEach(CloudDownloadMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                }
                .pickerStyle(.segmented)

                if cloudStorage.downloadMode == .device {
                    Text(tr("Choosing a cloud folder is available only when cloud-download mode is active. Device and cloud modes are mutually exclusive."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    Picker(tr("Cloud service"), selection: $cloudStorage.selectedProvider) {
                        ForEach(CloudStorageProvider.allCases) { provider in
                            Label(provider.title, systemImage: provider.symbol).tag(provider)
                        }
                    }
                    // The folder picker greys these providers out (Google Drive on
                    // iPad, 2027-01-02): their apps do not offer folder selection.
                    Text(tr("%@ may not let iDeck choose its folder: if it is greyed out in Files, it cannot be used as a download destination.",
                            cloudStorage.selectedProvider.title))
                        .font(.caption)
                        .foregroundStyle(.orange)
                    // Optional account sign-in, only in builds that carry a client ID.
                    if cloudStorage.isConfigured(cloudStorage.selectedProvider) ||
                        cloudStorage.isConnected(cloudStorage.selectedProvider) {
                        cloudProviderAccountSection(cloudStorage.selectedProvider)
                    }

                    Button {
                        isCloudFolderPickerPresented = true
                    } label: {
                        Label(tr("Choose destination folder"), systemImage: "folder.badge.plus")
                    }

                    if let folder = cloudStorage.cloudFolderName(cloudStorage.selectedProvider) {
                        LabeledContent(tr("Upload destination"), value: folder)
                            .foregroundStyle(.green)
                    } else {
                        Text(tr("Choose a folder from the selected cloud provider in the Files picker."))
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }

                    Text(tr("Cloud mode and device-download mode are mutually exclusive. New Steam, Epic Games and GOG installs are written to the selected provider folder. iOS or the provider may still cache data locally while files are written or used by Wine."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if let error = cloudStorage.lastError {
                    Text(error).font(.footnote).foregroundStyle(.orange)
                }
                if let error = externalDrives.lastError {
                    Text(error).font(.footnote).foregroundStyle(.orange)
                }
            }

            CloudGameCopySection()
        }
        .fileImporter(isPresented: $isCloudFolderPickerPresented, allowedContentTypes: [.folder]) { result in
            switch result {
            case .success(let url):
                externalDrives.add(url, cloudProvider: cloudStorage.selectedProvider.rawValue)
                cloudStorage.lastError = externalDrives.lastError
            case .failure(let error):
                cloudStorage.lastError = error.localizedDescription
            }
        }
        .navigationTitle(tr("Cloud storage"))
    }

    @ViewBuilder
    private func cloudProviderAccountSection(_ provider: CloudStorageProvider) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(cloudStorage.accountName(provider) ?? provider.title)
                Text(cloudStorage.isConnected(provider) ? tr("Connected") :
                     (cloudStorage.isConfigured(provider) ? tr("Not connected") : tr("App registration required")))
                    .font(.caption).foregroundStyle(cloudStorage.isConnected(provider) ? .green : .secondary)
            }
            Spacer()
            if cloudStorage.isConnected(provider) {
                Button(tr("Disconnect"), role: .destructive) { cloudStorage.disconnect(provider) }
                    .font(.caption)
            } else {
                Button {
                    Task { await cloudStorage.connect(provider) }
                } label: {
                    if cloudStorage.connectingProvider == provider {
                        ProgressView().controlSize(.small)
                    } else {
                        Text(tr("Sign in"))
                    }
                }
                .disabled(!cloudStorage.isConfigured(provider) || cloudStorage.connectingProvider != nil)
            }
        }
        if !cloudStorage.isConfigured(provider) {
            Text(tr("The iDeck developer must register this provider once and add its public OAuth client ID to the build. iDeck generates the callback URL automatically; users do not need to configure it."))
                .font(.caption).foregroundStyle(.orange)
        }
    }


    var compatibilityPage: some View {
        let entries = GameCompatibility.entries()
        return Form {
            if entries.isEmpty {
                Section {
                    Text(tr("No game sessions recorded yet."))
                        .foregroundStyle(.secondary)
                }
            } else {
                Section(tr("Tracked games")) {
                    ForEach(entries) { entry in
                        let title = compatibilityLibrary.profiles[entry.id]?.title ?? entry.id
                        VStack(alignment: .leading, spacing: 8) {
                            Text(title).font(.headline)
                            HStack(spacing: 12) {
                                Label("\(entry.profile.sessions)", systemImage: "play.circle")
                                Label("\(entry.profile.crashes)", systemImage: "exclamationmark.triangle")
                                if entry.profile.consecutiveCrashes > 0 {
                                    Label("\(entry.profile.consecutiveCrashes)", systemImage: "arrow.trianglehead.2.clockwise")
                                }
                            }
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            LabeledContent(tr("Peak memory"), value: entry.profile.peakMiB > 0
                                           ? "\(entry.profile.peakMiB) MiB" : tr("Unknown"))
                            LabeledContent(tr("Lowest available memory"), value: entry.profile.lowestAvailableMiB > 0
                                           ? "\(entry.profile.lowestAvailableMiB) MiB" : tr("Unknown"))
                            LabeledContent(tr("Last JIT pool"), value: entry.profile.lastPoolMiB > 0
                                           ? "\(entry.profile.lastPoolMiB) MiB" : tr("Unknown"))
                            LabeledContent(tr("Last good pool"), value: entry.profile.lastGoodPoolMiB > 0
                                           ? "\(entry.profile.lastGoodPoolMiB) MiB" : tr("Unknown"))
                            if !entry.profile.lastReason.isEmpty {
                                Text(entry.profile.lastReason).font(.caption).foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Text(entry.profile.updated.formatted(date: .abbreviated, time: .shortened))
                                .font(.caption2).foregroundStyle(.tertiary)
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
        }
        .navigationTitle(tr("Compatibility"))
    }

    private var physxSection: some View {
        settingsSection(title: "NVIDIA PhysX") {
            LabeledContent("PhysX", value: tr(physx.installed ? "Installed" : "Not installed"))
                .onAppear { physx.refresh() }
            Text(tr("Optional. Some older games need NVIDIA PhysX to start. iDeck downloads NVIDIA's installers from NVIDIA and runs them in Windows. NVIDIA's licence terms apply."))
                .font(.caption)
                .foregroundStyle(.secondary)
            if let error = physx.error { Text(error).font(.caption).foregroundStyle(.red) }
            if physx.busy {
                ProgressView(tr("Downloading PhysX..."))
            } else if !physx.downloaded {
                Button { physx.download() } label: {
                    Label(tr("Download PhysX"), systemImage: "arrow.down.circle")
                }
            } else {
                Button {
                    coordinator.pendingPhysXInstall = true
                    dismissSettings()
                } label: {
                    Label(tr(physx.installed ? "Reinstall PhysX" : "Install PhysX"), systemImage: "square.and.arrow.down")
                }
                .disabled(!PrefixInstaller.isPrefixInstalled(at: MadeiraDock.prefix)
                          || wine_process_is_running() != 0 || wineserver_is_running() != 0)
            }
        }
    }

    var runtimePage: some View {
        Form {
            settingsSection(title: tr("Windows runtime")) {
                Button(tr("Undo automatic DLLs")) {
                    let removed = AutoDLLManager.rollbackAll()
                    autoDLLNotice = tr("%d DLL(s) removed.", removed)
                }
                .disabled(AutoDLLManager.ledger().isEmpty)
                if let autoDLLNotice { Text(autoDLLNotice).font(.footnote).foregroundStyle(.secondary) }
                let runtime = MadeiraBundleIdentity.profile
                LabeledContent(tr("IPA runtime")) {
                    Text(tr(MadeiraBundleIdentity.isNative ? "Madeira-native" : "Interface-only"))
                        .foregroundStyle(MadeiraBundleIdentity.isNative ? .green : .orange)
                }
                LabeledContent(tr("Graphics profile"), value: MadeiraBundleIdentity.graphicsProfile)
                LabeledContent("Direct3D 11 (DXMT)",
                               value: tr(MadeiraBundleIdentity.d3d11Available ? "Bundled" : "Not bundled"))
                LabeledContent("Direct3D 12 (Madeira)",
                               value: tr(MadeiraBundleIdentity.d3d12Available ? "Bundled" : "Not bundled"))
                LabeledContent("WoW64", value: tr((runtime["wow64Enabled"] as? Bool ?? false) ? "Bundled" : "Not bundled"))
                LabeledContent("Wine Mono", value: tr((runtime["wineMonoBundled"] as? Bool ?? false) ? "Bundled" : "Not bundled"))
                WineGeckoRow()
                LabeledContent("Metal Shader Converter",
                               value: tr((runtime["metalShaderConverterBundled"] as? Bool ?? false) ? "Bundled" : "Not bundled"))
                LabeledContent(tr("Madeira Dock"), value: tr(MadeiraDock.bundled ? "Bundled" : "Not bundled"))
                if !MadeiraBundleIdentity.isNative {
                    Text(tr(MadeiraBundleIdentity.missingRuntimeMessage))
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }
            physxSection
            settingsSection(title: tr("PowerShell 7")) {
                LabeledContent(tr("Version"), value: powershell.installed ? PowerShellRuntimePin.version
                               : (powershell.outdated ? tr("Older version installed") : tr("Not installed")))
                Text(tr("PowerShell 7 provides the modern .NET runtime used by Windows tools and scripts. It is separate from Wine Mono and is installed only when requested."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Button {
                    if powershell.installed {
                        powershell.remove(in: MadeiraDock.prefix)
                    } else {
                        powershell.install(in: MadeiraDock.prefix)
                    }
                } label: {
                    Label(powershell.installed ? tr("Remove PowerShell")
                          : (powershell.outdated ? tr("Update PowerShell") : tr("Install PowerShell")),
                          systemImage: powershell.installed ? "trash" : "arrow.down.circle")
                }
                .disabled(powershell.busy || wine_process_is_running() != 0 || wineserver_is_running() != 0)
                if powershell.busy {
                    VStack(alignment: .leading, spacing: 6) {
                        if let fraction = powershell.downloadFraction {
                            ProgressView(value: fraction)
                        } else {
                            ProgressView().controlSize(.small)
                        }
                        HStack {
                            Text(powershell.status).font(.caption).foregroundStyle(.secondary)
                            Spacer()
                            Button(tr("Cancel")) { powershell.cancel() }.font(.caption)
                        }
                    }
                }
                if let error = powershell.error {
                    Text(error).font(.footnote).foregroundStyle(.orange)
                }
                Text(tr("The x64 distribution is installed in C:\\Program Files\\PowerShell\\7. Windows processes can resolve pwsh.exe through Wine's WINEPATH."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            memoryPlusSection
        }
        .task { powershell.refresh(in: MadeiraDock.prefix) }
        .navigationTitle(tr("Windows runtime"))
    }

    private func memoryPlusValue(_ state: MemoryPlus.State) -> Text {
        switch state {
        case .granted: return Text(tr("Active")).foregroundColor(.green)
        case .missing: return Text(tr("Not granted")).foregroundColor(.orange)
        case .unknown: return Text(tr("Unknown")).foregroundColor(.secondary)
        }
    }

    /// Memory+ as this installed copy has it, and GetMoreRam's steps when it is missing.
    private var memoryPlusSection: some View {
        settingsSection(title: "Memory+") {
            LabeledContent(tr("Increased Memory Limit")) { memoryPlusValue(MemoryPlus.increasedLimit) }
            LabeledContent(tr("Extended Virtual Addressing")) { memoryPlusValue(MemoryPlus.extendedAddressing) }
            LabeledContent(tr("Memory iOS still allows"), value: "\(ResourceGovernor.availableMiB()) MB")
            LabeledContent("App ID") {
                Text(MemoryPlus.appID).font(.caption.monospaced()).textSelection(.enabled)
            }
            Button(tr("Copy App ID")) { UIPasteboard.general.string = MemoryPlus.appID }
            Link(tr("Open GetMoreRam"), destination: MemoryPlus.getMoreRamURL)
        }
    }
}

/// Wine Gecko (the engine behind Windows' embedded web pages) is otherwise only
/// downloaded on its own over an unmetered network.
private struct WineGeckoRow: View {
    @State private var ready = false
    @State private var busy = false

    var body: some View {
        LabeledContent("Wine Gecko", value: tr(ready ? "Downloaded" : "Not downloaded"))
            .task { await refresh() }
        if !ready {
            Button {
                busy = true
                Task {
                    await WineGeckoDownloadManager.shared.prepare(prefix: MadeiraDock.prefix, userRequested: true)
                    await refresh()
                    busy = false
                }
            } label: {
                Label(tr("Download Wine Gecko"), systemImage: "arrow.down.circle")
            }
            .disabled(busy || !PrefixInstaller.isPrefixInstalled(at: MadeiraDock.prefix)
                      || wine_process_is_running() != 0 || wineserver_is_running() != 0)
        }
    }

    // The installers are large; their checksums are read off the main thread.
    private func refresh() async {
        let prefix = MadeiraDock.prefix
        ready = await Task.detached { WineGeckoRuntime.cached(prefix: prefix) }.value
    }
}

/// Google Drive, and others like it, do not let an app pick their folder, but they
/// do receive what Files copies to them. This hands an installed game to the Files
/// export picker, as its folder or as one .zip for a provider that refuses folders.
private struct CloudGameCopySection: View {
    private struct Game: Identifiable {
        let url: URL
        let store: String
        var id: String { url.path }
        var name: String { url.lastPathComponent }
    }
    private struct Export: Identifiable {
        let url: URL
        var id: String { url.path }
    }

    @State private var games: [Game] = []
    @State private var export: Export?
    @State private var packing = false
    @State private var failure: String?

    private static var zipFolder: URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("CloudExport", isDirectory: true)
    }

    var body: some View {
        Section {
            if games.isEmpty {
                Text(tr("No installed games to copy.")).font(.caption).foregroundStyle(.secondary)
            }
            ForEach(games) { game in
                Menu {
                    Button(tr("Send folder")) { export = Export(url: game.url.resolvingSymlinksInPath()) }
                    Button(tr("Send as .zip")) { pack(game) }
                } label: {
                    LabeledContent(game.name, value: game.store)
                }
                .disabled(packing)
            }
            if packing {
                ProgressView(tr("Creating the .zip file…"))
            }
            if let failure {
                Text(failure).font(.footnote).foregroundStyle(.orange)
            }
        } header: {
            Text(tr("Copy a game to the cloud"))
        } footer: {
            Text(tr("Works without signing in: choose Google Drive or another service in Files to receive a copy. The game stays on the device. A .zip needs free space as large as the game."))
        }
        .onAppear(perform: load)
        .sheet(item: $export, onDismiss: { try? FileManager.default.removeItem(at: Self.zipFolder) }) { item in
            ExportPicker(url: item.url).ignoresSafeArea()
        }
    }

    private func load() {
        let drive = MadeiraDock.drive
        let roots = [("Steam", SteamInstallPaths.common(drive: drive)),
                     ("Epic", drive.appendingPathComponent("Program Files/Epic Games", isDirectory: true)),
                     ("GOG", drive.appendingPathComponent("GOG Games", isDirectory: true))]
        games = roots.flatMap { store, root in
            let names = (try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []
            return names.filter { !$0.hasPrefix(".") }.sorted().compactMap { name -> Game? in
                let url = root.appendingPathComponent(name, isDirectory: true)
                var isFolder: ObjCBool = false
                // Follows the link of a game installed on another drive.
                guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isFolder),
                      isFolder.boolValue else { return nil }
                return Game(url: url, store: store)
            }
        }
    }

    private func pack(_ game: Game) {
        packing = true
        failure = nil
        let source = game.url.resolvingSymlinksInPath()
        let folder = Self.zipFolder
        let target = folder.appendingPathComponent(game.name + ".zip")
        Task {
            let problem = await Task.detached { () -> String? in
                var coordinationError: NSError?
                var moveError: Error?
                // Reading a folder "for uploading" gives a .zip that lives only in this block.
                NSFileCoordinator().coordinate(readingItemAt: source, options: .forUploading,
                                               error: &coordinationError) { zip in
                    do {
                        try? FileManager.default.removeItem(at: folder)
                        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                        try FileManager.default.moveItem(at: zip, to: target)
                    } catch {
                        moveError = error
                    }
                }
                return (coordinationError ?? moveError)?.localizedDescription
            }.value
            packing = false
            if let problem { failure = problem } else { export = Export(url: target) }
        }
    }

    private struct ExportPicker: UIViewControllerRepresentable {
        let url: URL
        func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
            UIDocumentPickerViewController(forExporting: [url], asCopy: true)
        }
        func updateUIViewController(_ controller: UIDocumentPickerViewController, context: Context) {}
    }
}
