// IDeckFirstRunSetupView.swift
// Split from MainView.swift (iDeck 3.0 architecture).

import SwiftUI

/// The ways into JIT the setup offers, each with its own guide.
enum JITGuide {
    case onDevice, pairingFile, stikDebug

    var method: JITMethod {
        switch self {
        case .onDevice, .pairingFile: return .builtIn
        case .stikDebug: return .stikDebug
        }
    }

    var symbol: String {
        switch self {
        case .onDevice: return "iphone.radiowaves.left.and.right"
        case .pairingFile: return "doc.badge.plus"
        case .stikDebug: return "ant"
        }
    }

    var title: String {
        switch self {
        case .onDevice: return tr("Pair on this device")
        case .pairingFile: return tr("In-app with pairing file")
        case .stikDebug: return method.title
        }
    }
}

struct IDeckFirstRunSetupView: View {
    @Environment(\.verticalSizeClass) var setupHeight
    var compactPhone: Bool { setupHeight == .compact && UIDevice.current.userInterfaceIdiom == .phone }
    @ObservedObject var coordinator: SystemCoordinator
    let onFinish: () -> Void

    @AppStorage(SystemCoordinator.jitMethodKey) var jitMethod = JITMethod.automatic.rawValue
    /// The guide open in the JIT step; nil shows the choices.
    @State var jitGuide: JITGuide?
    @ObservedObject var pairing = OnDevicePairing.shared
    @ObservedObject var wineMono = WineMonoModel.shared
    @AppStorage("firstRunSetup.step.v5") var step = 0
    /// The JIT step counts as done only after a method was picked here: the stored
    /// default ("stikdebug") used to show the step finished before any choice.
    @AppStorage("firstRunSetup.jitMethodChosen") var jitMethodChosen = false
    @State var installing = false
    @State var installerStatus = ""
    @State var refresh = 0
    @State var pairingImporterPresented = false
    @State var eaAppInstalled = false
    @State var ubisoftConnectInstalled = false
    /// Install was tapped in the launchers step: the EA app and Ubisoft Connect follow
    /// once the Madeira Dock has finished installing.
    @State var storeClientsAfterDock = false

    private enum Step: Int, CaseIterable {
        case welcome, localDevVPN, jit, wineRuntime, visualCpp, wineMono, launchers
        var title: String {
            switch self {
            case .welcome: return "Welcome"
            case .localDevVPN: return "LocalDevVPN"
            case .wineRuntime: return "Wine Runtime"
            case .visualCpp: return "Visual C++"
            case .wineMono: return "Wine Mono"
            case .launchers: return "Launchers"
            case .jit: return "JIT"
            }
        }
        var icon: String {
            switch self {
            case .welcome: return "gamecontroller.fill"
            case .localDevVPN: return "network"
            case .wineRuntime: return "arrow.down.circle.fill"
            case .visualCpp: return "shippingbox.fill"
            case .wineMono: return "gearshape.2.fill"
            case .launchers: return "square.grid.2x2.fill"
            case .jit: return "bolt.fill"
            }
        }
        var tint: Color {
            switch self {
            case .welcome: return .blue
            case .localDevVPN: return .teal
            case .wineRuntime: return .green
            case .visualCpp: return .blue
            case .wineMono: return .purple
            case .launchers: return .red
            case .jit: return .orange
            }
        }
    }

    // Palette (0.1.0, as Madeira's setup): the system's grouped colours, light or dark.
    let background = Color(uiColor: .systemGroupedBackground)
    let surface = Color(uiColor: .secondarySystemGroupedBackground)
    let hairline = Color.primary.opacity(0.08)

    var documents: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }
    var prefixReady: Bool { PrefixInstaller.isPrefixInstalled(at: MadeiraDock.prefix) }
    var wineRuntimeReady: Bool {
        MadeiraRuntime.available && MadeiraRuntime.packages.allSatisfy { MadeiraRuntime.installed($0.id) }
    }
    /// The Windows runtime itself is part of the IPA; the Wine environment (prefix)
    /// is prepared by the Visual C++ step before the runtimes go into it.
    var vcReady: Bool {
        VisualCRuntimeBootstrap.installed(in: MadeiraDock.prefix, documents: documents)
            && VisualCRuntimeLegacy.installed(documents: documents)
    }
    var steamDLLsReady: Bool {
        guard let folder = SteamDLLRepair.sourceFolder else { return false }
        let root = MadeiraDock.prefix.appendingPathComponent("drive_c")
            .appendingPathComponent(SteamRuntimeFiles.relativeRoot, isDirectory: true)
        return (SteamDLLRepair.mediaLibraries + [SteamDLLRepair.sdlLibrary]).allSatisfy {
            SteamDLLRepair.validX64DLL(folder.appendingPathComponent($0))
                || SteamDLLRepair.validX64DLL(root.appendingPathComponent($0))
        }
    }

    private func done(_ item: Step) -> Bool {
        switch item {
        case .welcome: return false
        case .localDevVPN: return LocalDevVPN.isInstalled
        case .wineRuntime: return wineRuntimeReady
        case .visualCpp: return prefixReady && vcReady
        case .wineMono: return wineMono.installed
        case .launchers: return dockReady && eaAppInstalled && ubisoftConnectInstalled
        case .jit:
            return jitMethodChosen
                && ((JITMethod(rawValue: jitMethod) ?? .automatic).resolved != .builtIn || coordinator.hasPairingFile)
        }
    }

    var body: some View {
        let current = Step(rawValue: step) ?? .welcome
        NavigationStack {
            ZStack {
                background.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: setupHeight == .compact ? 10 : 28) {
                        if setupHeight == .compact {
                            HStack(spacing: 16) {
                                header(current)
                            }
                        } else {
                            header(current)
                        }
                        VStack(alignment: .leading, spacing: 20) {
                            switch current {
                            case .welcome: welcomeStep
                            case .localDevVPN: localDevVPNStep
                            case .jit: jitStep
                            case .wineRuntime: wineRuntimeStep
                            case .visualCpp: visualCppStep
                            case .wineMono: wineMonoStep
                            case .launchers: launchersStep
                            }
                        }
                        .id(refresh)
                        .padding(24)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(hairline, lineWidth: 1))
                        if setupHeight != .compact { footer(current) }
                    }
                    .padding(.horizontal, 24)
                    .padding(.vertical, setupHeight == .compact ? 8 : 32)
                    .frame(maxWidth: setupHeight == .compact ? 840 : 640)
                    .frame(maxWidth: .infinity)
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if setupHeight == .compact {
                    footer(current).padding(.horizontal, 20).padding(.vertical, 4).background(background)
                }
            }
            .navigationBarHidden(true)
        }
        .fileImporter(isPresented: $pairingImporterPresented,
                      allowedContentTypes: [.propertyList, .xml, .json, .data]) { result in
            if case .success(let url) = result { coordinator.importPairingFile(at: url) }
        }
        .onAppear {
            let defaults = UserDefaults.standard
            if !defaults.bool(forKey: "firstRunSetup.step.v5.migrated") {
                let oldStep = defaults.integer(forKey: "firstRunSetup.step.v4")
                step = oldStep >= 3 ? oldStep + 1 : oldStep
                defaults.set(true, forKey: "firstRunSetup.step.v5.migrated")
            }
            coordinator.refreshJITStatus()
            coordinator.refreshPairingFileState()
            wineMono.refresh()
        }
        .task {
            // The launchers' rows follow what their installers put in the prefix.
            while !Task.isCancelled {
                await refreshLaunchers()
                try? await Task.sleep(nanoseconds: 2_000_000_000)
            }
        }
    }

    // MARK: - Layout

    private func header(_ current: Step) -> some View {
        HStack(alignment: .center, spacing: 14) {
            Image(systemName: "square.stack.3d.up.fill")
                .font(.system(size: compactPhone ? 16 : 22, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: compactPhone ? 34 : 48, height: compactPhone ? 34 : 48)
                .background(LinearGradient(colors: [Color.blue, Color.indigo], startPoint: .topLeading, endPoint: .bottomTrailing),
                            in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text("Welcome to iDeck")
                    .font(.system(size: compactPhone ? 20 : 26, weight: .bold))
                    .foregroundStyle(.primary)
                Text(current == .welcome ? "Set up Windows games on your \(UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone")"
                     : "Step \(current.rawValue) of \(Step.allCases.count - 1) · \(current.title)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
    }

    private func footer(_ current: Step) -> some View {
        HStack(spacing: 12) {
            if step > 0 {
                Button { withAnimation(.easeInOut(duration: 0.2)) { step -= 1 } } label: {
                    Label("Back", systemImage: "chevron.left").frame(minWidth: 90)
                }
                .buttonStyle(.bordered)
            }
            Spacer()
            if current == .welcome {
                Button { step = 0; onFinish() } label: { Text("Skip setup").frame(minWidth: 90) }
                    .buttonStyle(.bordered)
                Button { withAnimation(.easeInOut(duration: 0.2)) { step += 1 } } label: {
                    Label("Get started", systemImage: "arrow.right").frame(minWidth: 140)
                }
                .buttonStyle(.borderedProminent)
            } else if current != .launchers {
                Button { withAnimation(.easeInOut(duration: 0.2)) { step += 1 } } label: {
                    HStack(spacing: 6) { Text("Continue"); Image(systemName: "chevron.right") }.frame(minWidth: 120)
                }
                .buttonStyle(.borderedProminent)
                .disabled(installing || wineMono.busy
                          || (current == .wineRuntime && !wineRuntimeReady)
                          || (current == .visualCpp && !(prefixReady && vcReady))
                          || (current == .wineMono && !wineMono.installed)
                          || (current == .launchers && !dockReady))
            } else {
                Button { step = 0; onFinish() } label: { Text("Start using iDeck").frame(minWidth: 160) }
                    .buttonStyle(.borderedProminent)
                    .tint(.green)
            }
        }
        .controlSize(.large)
        .disabled(installing)
    }

    /// The top of a step: tinted icon tile, title and one line of explanation.
    private func stepHeader(_ item: Step, _ subtitle: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: item.icon)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(item.tint)
                .frame(width: 40, height: 40)
                .background(item.tint.opacity(0.15), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 4) {
                Text(item.title).font(.title3.weight(.semibold)).foregroundStyle(.primary)
                Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// Component rows inside a step, drawn as a grouped list.
    private func componentList<Content: View>(@ViewBuilder _ rows: () -> Content) -> some View {
        VStack(spacing: 0) { rows() }
            .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(hairline, lineWidth: 1))
    }

    private func statusRow(_ title: String, _ ready: Bool, detail: String? = nil, badge: Bool = true) -> some View {
        HStack(spacing: 12) {
            Image(systemName: ready ? "checkmark.circle.fill" : "circle.dashed")
                .font(.system(size: 17))
                .foregroundStyle(ready ? Color.green : Color.secondary)
            Text(title).font(.body).foregroundStyle(.primary)
            Spacer(minLength: 8)
            if badge {
                Text(detail ?? (ready ? "Installed" : "Not installed"))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(ready ? Color.green : Color.secondary)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background((ready ? Color.green : Color.primary).opacity(0.1), in: Capsule())
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
    }

    private func primaryButton(_ title: String, systemImage: String, disabled: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: systemImage).frame(maxWidth: .infinity)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .disabled(disabled)
    }

    private func note(_ text: String, warning: Bool = false) -> some View {
        Label(text, systemImage: warning ? "exclamationmark.triangle.fill" : "info.circle")
            .font(.caption)
            .foregroundStyle(warning ? Color.orange : Color.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    var progressNote: some View {
        HStack(spacing: 10) {
            ProgressView().controlSize(.small)
            Text(installerStatus.isEmpty ? coordinator.windowsStatus : installerStatus)
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    // MARK: - Visual C++

    var wineRuntimeStep: some View {
        VStack(alignment: .leading, spacing: 18) {
            stepHeader(.wineRuntime, "Download iDeck's Madeira Wine x64 and x86 runtime files.")
            componentList {
                statusRow("Wine x64 + x86 runtime", wineRuntimeReady)
            }
            primaryButton(wineRuntimeReady ? "Installed" : (installing ? "Downloading…" : "Download and install"),
                          systemImage: wineRuntimeReady ? "checkmark" : "arrow.down.circle",
                          disabled: installing || wineRuntimeReady || !MadeiraRuntime.available) {
                installWineRuntime()
            }
            if installing { progressNote }
            else if !installerStatus.isEmpty { note(installerStatus) }
            if !MadeiraRuntime.available {
                note("This IPA does not include the Windows runtime. Install an iDeck IPA with the native Madeira runtime.", warning: true)
            }
            Text("This installs the Madeira Wine x64 and x86 runtime files used by iDeck.")
                .font(.caption)
                .foregroundStyle(.secondary)
            if WineLinuxSession.bundled {
                Divider()
                WineLinuxRuntimeCard()
            }
        }
    }

    var visualCppStep: some View {
        VStack(alignment: .leading, spacing: 18) {
            stepHeader(.visualCpp, "Most games need it.")
            componentList {
                statusRow("Microsoft Visual C++ 2005–2022", vcReady)
            }
            primaryButton(prefixReady && vcReady ? "Installed" : (installing ? "Installing…" : "Install"),
                          systemImage: prefixReady && vcReady ? "checkmark" : "arrow.down.circle",
                          disabled: installing || (prefixReady && vcReady) || !wineRuntimeReady) {
                installVisualCpp()
            }
            if installing { progressNote }
            else if !installerStatus.isEmpty { note(installerStatus) }
            if !wineRuntimeReady {
                note("Install the Wine Runtime step first.", warning: true)
            }
        }
    }

    // MARK: - Wine Mono

    var wineMonoStep: some View {
        VStack(alignment: .leading, spacing: 18) {
            stepHeader(.wineMono, "For games built on .NET.")
            componentList {
                statusRow("Wine Mono \(WineMonoPin.version)", wineMono.installed, badge: false)
            }
            primaryButton(wineMono.installed ? "Installed" : (wineMono.busy ? "Installing…" : "Install"),
                          systemImage: wineMono.installed ? "checkmark" : "arrow.down.circle",
                          disabled: wineMono.installed || wineMono.busy) {
                wineMono.install()
            }
            if wineMono.busy {
                HStack(spacing: 10) { ProgressView().controlSize(.small); Text(wineMono.status).font(.caption).foregroundStyle(.secondary) }
            }
            if let error = wineMono.error { note(error, warning: true) }
        }
    }

    /// Prepares the Wine environment, then installs every Visual C++ runtime; each
    /// part is skipped when present.
    private func installWineRuntime() {
        guard !installing else { return }
        // The Wine Linux variant installs its Linux runtime in this step too
        // (install() does nothing when it is already there or running).
        if WineLinuxSession.bundled { WineLinuxRuntimeModel.shared.install() }
        installing = true
        Task { @MainActor in
            defer { installing = false; refresh += 1 }
            guard MadeiraRuntime.available else {
                installerStatus = "This IPA does not include the Madeira Wine runtime."
                return
            }
            for package in MadeiraRuntime.packages where !MadeiraRuntime.installed(package.id) {
                do {
                    try await MadeiraRuntime.install(package.id) { message, fraction in
                        Task { @MainActor in installerStatus = "\(message) \(Int(fraction * 100))%" }
                    }
                } catch {
                    installerStatus = error.localizedDescription
                    return
                }
            }
            installerStatus = wineRuntimeReady
                ? "Wine runtime installed."
                : "Some Wine runtime files are missing. Tap Download and install to retry."
        }
    }

    private func installVisualCpp() {
        guard !installing else { return }
        installing = true
        let docs = documents
        Task { @MainActor in
            defer { installing = false; refresh += 1 }
            if !prefixReady {
                installerStatus = "Preparing the Windows environment…"
                coordinator.openMadeiraWorkspace()
                for _ in 0..<600 where !prefixReady {
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                }
                guard prefixReady else {
                    installerStatus = "The Windows environment could not be prepared: \(coordinator.windowsStatus)"
                    return
                }
            }
            refresh += 1
            // 2015-2022 x64 (vcruntime140 & co.).
            if !VisualCRuntimeBootstrap.installed(in: MadeiraDock.prefix, documents: docs) {
                installerStatus = "Downloading Microsoft Visual C++ 2015-2022 (x64)…"
                let downloaded: Result<URL, Error> = await withCheckedContinuation { done in
                    VisualCRuntimeBootstrap.download(in: MadeiraDock.prefix) { done.resume(returning: $0) }
                }
                guard case .success(let installer) = downloaded else {
                    if case .failure(let error) = downloaded { installerStatus = error.localizedDescription }
                    return
                }
                installerStatus = "Installing Microsoft Visual C++ 2015-2022 (x64)…"
                let installed: Result<Void, Error> = await withCheckedContinuation { done in
                    VisualCRuntimeBootstrap.extractAndInstall(installer: installer, documents: docs) { done.resume(returning: $0) }
                }
                if case .failure(let error) = installed { installerStatus = error.localizedDescription; return }
            }
            // 2005-2013 (x86/x64) and 2015-2022 x86.
            if !VisualCRuntimeLegacy.installed(documents: docs) {
                let failures = await VisualCRuntimeLegacy.installAll(documents: docs) { name in
                    Task { @MainActor in installerStatus = "Installing Microsoft Visual C++ \(name)…" }
                }
                if !failures.isEmpty {
                    installerStatus = "Some runtimes failed: " + failures.joined(separator: "; ") + ". Tap Install to retry."
                    return
                }
            }
            VisualCRuntimeRegistry.write(prefix: MadeiraDock.prefix, documents: docs)
            installerStatus = vcReady ? "Visual C++ installed." : "Some components are missing. Tap Install to retry."
        }
    }

    // MARK: - Launchers

    var launchersBusy: Bool {
        coordinator.storeClientDownload != nil || coordinator.storeSetupInBackground
            || coordinator.windowsStatus.hasPrefix("Running")
            || coordinator.windowsStatus.hasPrefix("Wine started") || coordinator.windowsStatus.hasPrefix("Launching")
            || coordinator.windowsStatus.hasPrefix("Preparing executable")
    }

    /// The Madeira Dock (Steam client and its DLLs) is installed with the launchers.
    var dockReady: Bool {
        MadeiraDock.clientInstalled && steamDLLsReady && !coordinator.steamComponentsInstalling
    }

    var launchersStep: some View {
        VStack(alignment: .leading, spacing: 18) {
            stepHeader(.launchers, "Steam, EA and Ubisoft.")
            componentList {
                statusRow("Madeira Dock", dockReady,
                          detail: MadeiraDock.clientInstalled && !steamDLLsReady ? "Steam DLLs missing" : nil)
                Divider().overlay(hairline).padding(.leading, 43)
                statusRow("EA app", eaAppInstalled)
                Divider().overlay(hairline).padding(.leading, 43)
                statusRow("Ubisoft Connect", ubisoftConnectInstalled)
            }
            primaryButton(done(.launchers) ? "Installed" : (launchersBusy ? "Installing…" : "Install"),
                          systemImage: done(.launchers) ? "checkmark" : "arrow.down.circle",
                          disabled: done(.launchers) || launchersBusy || coordinator.steamComponentsInstalling
                              || !prefixReady || (!dockReady && !MadeiraDock.bundled)) {
                installLaunchers()
            }
            if let progress = coordinator.steamComponentsProgress, coordinator.steamComponentsInstalling || !dockReady {
                note(progress, warning: progress.contains("failed") || progress.contains("missing"))
            }
            if let progress = coordinator.storeClientDownload {
                note(progress)
            } else if launchersBusy {
                // The Visual C++ step's own text stayed in installerStatus and was shown here.
                HStack(spacing: 10) {
                    ProgressView().controlSize(.small)
                    Text(tr("Installing %@...", launchersInstalling))
                        .font(.caption).foregroundStyle(.secondary)
                }
            } else if let error = coordinator.storeClientError {
                note(error, warning: true)
            }
            if !prefixReady {
                note("Install Visual C++ first: it prepares the Windows environment.", warning: true)
            }
        }
        // The launchers install only when Install is tapped.
        .task { await refreshLaunchers() }
        .onChange(of: coordinator.steamComponentsInstalling) { _, busy in
            guard !busy, storeClientsAfterDock else { return }
            storeClientsAfterDock = false
            if dockReady { installLaunchers() }
        }
    }

    /// The Madeira Dock first, then the EA app and Ubisoft Connect: both run Wine installers.
    private func installLaunchers() {
        if dockReady {
            coordinator.installDefaultStoreClients()
        } else {
            storeClientsAfterDock = true
            coordinator.installMadeiraDock()
        }
    }

    /// The launchers the Install button installs, for the progress line.
    var launchersInstalling: String {
        var names: [String] = []
        if !eaAppInstalled { names.append("EA app") }
        if !ubisoftConnectInstalled { names.append("Ubisoft Connect") }
        if !dockReady { names.insert("Madeira Dock", at: 0) }
        return names.isEmpty ? "EA app / Ubisoft Connect" : names.joined(separator: " / ")
    }

    private func refreshLaunchers() async {
        let (ea, ubisoft) = await Task.detached(priority: .utility) {
            (SystemCoordinator.StoreClient.ea.installedURL != nil,
             SystemCoordinator.StoreClient.ubisoft.installedURL != nil)
        }.value
        eaAppInstalled = ea
        ubisoftConnectInstalled = ubisoft
    }

    // MARK: - Welcome and LocalDevVPN (0.1.0: first, as in Madeira's setup)

    var welcomeStep: some View {
        VStack(alignment: .leading, spacing: 18) {
            Image(systemName: "gamecontroller.fill").font(.system(size: 44)).foregroundStyle(.tint)
                .accessibilityHidden(true)
            Text("iDeck runs Windows games on your \(UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone").")
                .font(.title3)
            jitPoint(1, tr("Install LocalDevVPN."), done: LocalDevVPN.isInstalled)
            jitPoint(2, tr("Choose the JIT method."), done: done(.jit))
            jitPoint(3, tr("Download the Wine Runtime."), done: done(.wineRuntime))
            jitPoint(4, tr("Install Visual C++."), done: done(.visualCpp))
            jitPoint(5, tr("Download Wine Mono."), done: done(.wineMono))
            jitPoint(6, tr("Install the store launchers."), done: done(.launchers))
        }
    }

    var localDevVPNStep: some View {
        VStack(alignment: .leading, spacing: 18) {
            stepHeader(.localDevVPN, tr("iDeck uses LocalDevVPN to enable JIT."))
            Label(LocalDevVPN.isInstalled ? tr("LocalDevVPN is installed") : tr("LocalDevVPN is not installed"),
                  systemImage: LocalDevVPN.isInstalled ? "checkmark.circle.fill" : "exclamationmark.circle")
                .font(.headline)
                .foregroundStyle(LocalDevVPN.isInstalled ? Color.green : Color.orange)
            if !LocalDevVPN.isInstalled {
                primaryButton(tr("Get LocalDevVPN"), systemImage: "arrow.down.app", disabled: false) {
                    UIApplication.shared.open(LocalDevVPN.appStore)
                }
            }
        }
    }

    // MARK: - JIT

    var jitStep: some View {
        VStack(alignment: .leading, spacing: 18) {
            stepHeader(.jit, tr("Choose the JIT method."))
            if let guide = jitGuide {
                jitGuidePage(guide)
            } else {
                jitChoice(.onDevice, title: tr("In-app"), symbol: "iphone.radiowaves.left.and.right",
                          detail: !OnDevicePairing.isSupported ? tr("Needs iOS 27 or later.")
                              : tr("No computer needed."),
                          done: pairedWith("onDevice"), enabled: OnDevicePairing.isSupported)
                jitChoice(.pairingFile, title: tr("In-app with pairing file"), symbol: "doc.badge.plus",
                          detail: tr("Uses a pairing file."),
                          done: pairedWith("imported"))
                jitChoice(.stikDebug, title: "StikDebug", symbol: "ant",
                          detail: tr("Uses StikDebug."),
                          done: jitMethodChosen && jitMethod == JITMethod.stikDebug.rawValue)
                Button(tr("I'll do this later")) { step = 0; onFinish() }
                .font(.subheadline)
                .frame(maxWidth: .infinity)
            }
        }
    }

    /// The built-in method is chosen and its pairing came from `source`.
    private func pairedWith(_ source: String) -> Bool {
        jitMethodChosen && jitMethod == JITMethod.builtIn.rawValue && coordinator.hasPairingFile
            && (UserDefaults.standard.string(forKey: SystemCoordinator.pairingSourceKey) ?? "imported") == source
    }

    private func jitChoice(_ guide: JITGuide, title: String, symbol: String, detail: String,
                           done: Bool, enabled: Bool = true) -> some View {
        Button {
            if guide == .stikDebug {
                // StikDebug has nothing to set up inside iDeck: opening its page chooses it,
                // and "Start using iDeck" is the one button that finishes the setup.
                jitMethod = guide.method.rawValue
                jitMethodChosen = true
                coordinator.jitMethodChanged()
            }
            withAnimation(.easeInOut(duration: 0.2)) { jitGuide = guide }
        } label: {
            HStack(spacing: 14) {
                Image(systemName: symbol).font(.title2).foregroundStyle(.orange).frame(width: 36)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.headline).foregroundStyle(.primary)
                    Text(detail).font(.subheadline).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                if done {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                } else {
                    Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                }
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.5)
    }

    @ViewBuilder
    private func jitGuidePage(_ guide: JITGuide) -> some View {
        HStack(spacing: 12) {
            Image(systemName: guide.symbol).font(.title2).foregroundStyle(.orange).frame(width: 36)
            Text(guide.title).font(.title3.bold()).foregroundStyle(.primary)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        switch guide {
        case .onDevice:
            jitPoint(1, tr("Turn on Wi-Fi and tap Start pairing."),
                     done: pairing.phase != .idle || pairedWith("onDevice"))
            jitPoint(2, tr("Settings › Privacy & Security › Developer Mode › Pair with iDeck."),
                     done: pairing.isShowingPin || pairedWith("onDevice"))
            jitPoint(3, tr("Enter the code iDeck shows."),
                     done: pairedWith("onDevice"))
            jitPoint(4, tr("Connect LocalDevVPN."), done: LocalDevVPN.isInstalled)
            OnDevicePairingPanel()
        case .pairingFile:
            jitPoint(1, tr("Import this device's pairing file."), done: coordinator.hasPairingFile)
            Link(tr("How to create a pairing file"), destination: LocalDevVPN.pairingGuide)
                .font(.subheadline)
            jitPoint(2, tr("Connect LocalDevVPN."), done: LocalDevVPN.isInstalled)
            jitPoint(3, tr("When you play, iDeck turns JIT on by itself."))
            if coordinator.hasPairingFile {
                Button(tr("Replace pairing file")) { pairingImporterPresented = true }
                    .buttonStyle(.bordered)
            }
        case .stikDebug:
            if !JITMethod.stikDebug.isInstalled {
                Link(tr("Install StikDebug"), destination: LocalDevVPN.stikDebugDownload)
                    .font(.subheadline)
            }
            detected("StikDebug", JITMethod.stikDebug.isInstalled)
            detected("LocalDevVPN", LocalDevVPN.isInstalled)
        }
        if guide == .onDevice && pairedWith("onDevice") {
            Label(tr("Paired on this device"), systemImage: "checkmark.circle.fill")
                .font(.headline).foregroundStyle(.green)
        }
        if guide == .onDevice && !pairedWith("onDevice") {
            primaryButton(tr("Start pairing"), systemImage: "dot.radiowaves.left.and.right", disabled: pairing.active) {
                pairing.start {
                    try coordinator.storeOnDevicePairing($0)
                    jitMethodChosen = true
                }
            }
        } else if guide == .pairingFile && !coordinator.hasPairingFile {
            primaryButton(tr("Import pairing file"), systemImage: "folder", disabled: false) { pairingImporterPresented = true }
        } else if guide != .stikDebug {
            primaryButton(tr("Continue"),
                          systemImage: "arrow.right", disabled: false) {
                jitMethod = guide.method.rawValue
                jitMethodChosen = true
                coordinator.jitMethodChanged()
                jitGuide = nil
                step = 0
                onFinish()
            }
        }
        if let error = coordinator.jitRequestError {
            Label(error, systemImage: "exclamationmark.circle.fill")
                .font(.subheadline).foregroundStyle(.red)
                .fixedSize(horizontal: false, vertical: true)
        }
        Button(tr("Back to options")) {
            pairing.cancel()
            withAnimation(.easeInOut(duration: 0.2)) { jitGuide = nil }
        }
        .font(.subheadline)
        .frame(maxWidth: .infinity, minHeight: 44)
    }

    /// "StikDebug: Detected / Not detected", read when the page is drawn.
    private func detected(_ name: String, _ installed: Bool) -> some View {
        Label(installed ? tr("%@ detected", name) : tr("%@ not detected", name),
              systemImage: installed ? "checkmark.circle.fill" : "exclamationmark.circle")
            .font(.subheadline)
            .foregroundStyle(installed ? Color.green : Color.orange)
    }

    private func jitPoint(_ number: Int, _ text: String, done: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            ZStack {
                if done {
                    Image(systemName: "checkmark").font(.caption.weight(.bold)).foregroundStyle(.green)
                } else {
                    Text("\(number)").font(.subheadline.weight(.bold)).foregroundStyle(.primary)
                }
            }
            .frame(width: 26, height: 26)
            .background((done ? Color.green : Color.orange).opacity(0.18), in: Circle())
            .accessibilityHidden(true)
            Text(text).font(.subheadline).foregroundStyle(done ? Color.secondary : Color.primary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}
