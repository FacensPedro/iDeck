// IDeckFirstRunSetupView.swift
// Split from MainView.swift (iDeck 3.0 architecture).

import SwiftUI

/// The ways into JIT the setup offers, each with its own guide.
enum JITGuide {
    case onDevice, pairingFile, stikDebug, hedgehog

    var method: JITMethod {
        switch self {
        case .onDevice, .pairingFile: return .builtIn
        case .stikDebug: return .stikDebug
        case .hedgehog: return .hedgehog
        }
    }

    var symbol: String {
        switch self {
        case .onDevice: return "iphone.radiowaves.left.and.right"
        case .pairingFile: return "doc.badge.plus"
        case .stikDebug: return "ant"
        case .hedgehog: return "hare"
        }
    }

    var title: String {
        switch self {
        case .onDevice: return tr("Pair on this device")
        case .pairingFile: return tr("In-app with pairing file")
        case .stikDebug, .hedgehog: return method.title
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
    @AppStorage("firstRunSetup.step.v3") var step = 0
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
        case visualCpp, wineMono, launchers, jit, summary
        var title: String {
            switch self {
            case .visualCpp: return "Visual C++"
            case .wineMono: return "Wine Mono"
            case .launchers: return "Launchers"
            case .jit: return "JIT"
            case .summary: return "Summary"
            }
        }
        var icon: String {
            switch self {
            case .visualCpp: return "shippingbox.fill"
            case .wineMono: return "gearshape.2.fill"
            case .launchers: return "square.grid.2x2.fill"
            case .jit: return "bolt.fill"
            case .summary: return "checkmark.seal.fill"
            }
        }
        var tint: Color {
            switch self {
            case .visualCpp: return .blue
            case .wineMono: return .purple
            case .launchers: return .red
            case .jit: return .orange
            case .summary: return .green
            }
        }
    }

    // Palette: one neutral background, one card surface, one hairline.
    let background = Color(red: 0.043, green: 0.047, blue: 0.063)
    let surface = Color(red: 0.094, green: 0.102, blue: 0.129)
    let hairline = Color.white.opacity(0.08)

    var documents: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }
    var prefixReady: Bool { PrefixInstaller.isPrefixInstalled(at: MadeiraDock.prefix) }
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
        case .visualCpp: return prefixReady && vcReady
        case .wineMono: return wineMono.installed
        case .launchers: return dockReady && eaAppInstalled && ubisoftConnectInstalled
        case .jit:
            return jitMethodChosen
                && ((JITMethod(rawValue: jitMethod) ?? .automatic).resolved != .builtIn || coordinator.hasPairingFile)
        case .summary: return false
        }
    }

    var body: some View {
        let current = Step(rawValue: step) ?? .summary
        NavigationStack {
            ZStack {
                background.ignoresSafeArea()
                ScrollView {
                    VStack(alignment: .leading, spacing: setupHeight == .compact ? 10 : 28) {
                        if setupHeight == .compact {
                            HStack(spacing: 16) {
                                header(current).frame(maxWidth: 270)
                                stepper(current)
                            }
                        } else {
                            header(current)
                            stepper(current)
                        }
                        VStack(alignment: .leading, spacing: 20) {
                            switch current {
                            case .visualCpp: visualCppStep
                            case .wineMono: wineMonoStep
                            case .launchers: launchersStep
                            case .jit: jitStep
                            case .summary: completeStep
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
        .preferredColorScheme(.dark)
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
                    .foregroundStyle(.white)
                Text("Step \(current.rawValue + 1) of \(Step.allCases.count) · \(current.title)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
    }

    /// Numbered steps joined by a line; finished ones show a check. Tappable when idle.
    private func stepper(_ current: Step) -> some View {
        HStack(spacing: 0) {
            ForEach(Step.allCases, id: \.rawValue) { item in
                let isCurrent = item == current
                let finished = done(item) && !isCurrent
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) { step = item.rawValue }
                } label: {
                    VStack(spacing: 6) {
                        ZStack {
                            Circle()
                                .fill(isCurrent ? item.tint : (finished ? Color.green.opacity(0.18) : surface))
                                .overlay(Circle().stroke(isCurrent ? Color.clear : hairline, lineWidth: 1))
                                .frame(width: compactPhone ? 24 : 32, height: compactPhone ? 24 : 32)
                            if finished {
                                Image(systemName: "checkmark").font(.system(size: 13, weight: .bold)).foregroundStyle(.green)
                            } else {
                                Text("\(item.rawValue + 1)")
                                    .font(.system(size: 13, weight: .semibold, design: .rounded))
                                    .foregroundStyle(isCurrent ? .white : .secondary)
                            }
                        }
                        Text(item.title)
                            .font(.caption2.weight(isCurrent ? .semibold : .regular))
                            .foregroundStyle(isCurrent ? .white : .secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.plain)
                .disabled(installing || wineMono.busy)
                if item != Step.allCases.last {
                    Rectangle()
                        .fill(done(item) ? Color.green.opacity(0.5) : hairline)
                        .frame(height: 1)
                        .frame(maxWidth: 28)
                        .offset(y: -10)
                }
            }
        }
    }

    private func footer(_ current: Step) -> some View {
        HStack(spacing: 12) {
            if step > 0 {
                Button { withAnimation(.easeInOut(duration: 0.2)) { step -= 1 } } label: {
                    Label("Back", systemImage: "chevron.left").frame(minWidth: 90)
                }
                .buttonStyle(.bordered)
                .tint(.white)
            }
            Spacer()
            if current != .summary {
                Button { withAnimation(.easeInOut(duration: 0.2)) { step += 1 } } label: {
                    HStack(spacing: 6) { Text("Continue"); Image(systemName: "chevron.right") }.frame(minWidth: 120)
                }
                .buttonStyle(.borderedProminent)
                .disabled(installing || wineMono.busy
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
                Text(item.title).font(.title3.weight(.semibold)).foregroundStyle(.white)
                Text(subtitle).font(.subheadline).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    /// Component rows inside a step, drawn as a grouped list.
    private func componentList<Content: View>(@ViewBuilder _ rows: () -> Content) -> some View {
        VStack(spacing: 0) { rows() }
            .background(Color.white.opacity(0.03), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(hairline, lineWidth: 1))
    }

    private func statusRow(_ title: String, _ ready: Bool, detail: String? = nil, badge: Bool = true) -> some View {
        HStack(spacing: 12) {
            Image(systemName: ready ? "checkmark.circle.fill" : "circle.dashed")
                .font(.system(size: 17))
                .foregroundStyle(ready ? Color.green : Color.secondary)
            Text(title).font(.body).foregroundStyle(.white)
            Spacer(minLength: 8)
            if badge {
                Text(detail ?? (ready ? "Installed" : "Not installed"))
                    .font(.caption.weight(.medium))
                    .foregroundStyle(ready ? Color.green : Color.secondary)
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background((ready ? Color.green : Color.white).opacity(0.1), in: Capsule())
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

    var visualCppStep: some View {
        VStack(alignment: .leading, spacing: 18) {
            stepHeader(.visualCpp, "Installs Microsoft Visual C++ 2005–2022, which most games and programs need.")
            componentList {
                statusRow("Microsoft Visual C++ 2005–2022", vcReady)
            }
            primaryButton(prefixReady && vcReady ? "Installed" : (installing ? "Installing…" : "Install"),
                          systemImage: prefixReady && vcReady ? "checkmark" : "arrow.down.circle",
                          disabled: installing || (prefixReady && vcReady) || !MadeiraRuntime.available) {
                installVisualCpp()
            }
            if installing { progressNote }
            else if !installerStatus.isEmpty { note(installerStatus) }
            if !MadeiraRuntime.available {
                note("This IPA does not include the Windows runtime. Install a native iDeck IPA.", warning: true)
            }
        }
    }

    // MARK: - Wine Mono

    var wineMonoStep: some View {
        VStack(alignment: .leading, spacing: 18) {
            stepHeader(.wineMono, "Installs Wine Mono, the .NET Framework that programs and launchers built with .NET need.")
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
            note("Downloaded from WineHQ, about \(Int((Double(WineMonoPin.tarBytes) / 1_000_000).rounded())) MB.")
        }
    }

    /// Prepares the Wine environment, then installs every Visual C++ runtime; each
    /// part is skipped when present.
    private func installVisualCpp() {
        guard !installing else { return }
        installing = true
        let docs = documents
        Task { @MainActor in
            defer { installing = false; refresh += 1 }
            // An IPA built with a split runtime downloads Wine's Windows files first.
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
            stepHeader(.launchers, "Installs the Madeira Dock (Steam), the EA app and Ubisoft Connect, so their games can start.")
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
            } else {
                note("Sign in to EA and Ubisoft in Settings › Stores & launchers to see your games.")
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

    // MARK: - JIT

    var jitStep: some View {
        VStack(alignment: .leading, spacing: 18) {
            stepHeader(.jit, tr("JIT lets iDeck run Windows code and console cores. Choose how your device gets it."))
            if let guide = jitGuide {
                jitGuidePage(guide)
            } else {
                jitChoice(.onDevice, title: tr("In-app"), symbol: "iphone.radiowaves.left.and.right",
                          detail: !OnDevicePairing.isSupported ? tr("Needs iOS 27 or later.")
                              : tr("Pair this device with iDeck in Settings. No computer needed."),
                          done: pairedWith("onDevice"), enabled: OnDevicePairing.isSupported)
                jitChoice(.pairingFile, title: tr("In-app with pairing file"), symbol: "doc.badge.plus",
                          detail: tr("Use a pairing file made on a computer."),
                          done: pairedWith("imported"))
                jitChoice(.stikDebug, title: "StikDebug", symbol: "ant",
                          detail: tr("Enable JIT with the StikDebug app."),
                          done: jitMethodChosen && jitMethod == JITMethod.stikDebug.rawValue)
                jitChoice(.hedgehog, title: "Hedgehog", symbol: "hare",
                          detail: tr("Enable JIT with the Hedgehog app."),
                          done: jitMethodChosen && jitMethod == JITMethod.hedgehog.rawValue)
                Button(tr("I'll do this later")) {
                    withAnimation(.easeInOut(duration: 0.2)) { step += 1 }
                }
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
            withAnimation(.easeInOut(duration: 0.2)) { jitGuide = guide }
        } label: {
            HStack(spacing: 14) {
                Image(systemName: symbol).font(.title2).foregroundStyle(.orange).frame(width: 36)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.headline).foregroundStyle(.white)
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
            Text(guide.title).font(.title3.bold()).foregroundStyle(.white)
        }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        switch guide {
        case .onDevice:
            jitPoint(1, tr("Turn on Wi-Fi, then tap Start pairing and allow Local Network access."),
                     done: pairing.phase != .idle || pairedWith("onDevice"))
            jitPoint(2, tr("Open Settings › Privacy & Security › Developer Mode, scroll down and tap “Pair with iDeck”. Keep Wi-Fi on."),
                     done: pairing.isShowingPin || pairedWith("onDevice"))
            jitPoint(3, tr("Enter the code iDeck shows. It is also sent as a notification."),
                     done: pairedWith("onDevice"))
            jitPoint(4, tr("Install LocalDevVPN and connect it."))
            OnDevicePairingPanel()
        case .pairingFile:
            jitPoint(1, tr("Import this device's pairing file."), done: coordinator.hasPairingFile)
            Link(tr("How to create a pairing file"), destination: LocalDevVPN.pairingGuide)
                .font(.subheadline)
            jitPoint(2, tr("Install LocalDevVPN and connect it."))
            jitPoint(3, tr("When you play, iDeck turns JIT on by itself."))
            if coordinator.hasPairingFile {
                Button(tr("Replace pairing file")) { pairingImporterPresented = true }
                    .buttonStyle(.bordered)
            }
        case .stikDebug:
            jitPoint(1, tr("Install StikDebug and import this device's pairing file there."),
                     done: JITMethod.stikDebug.isInstalled)
            Link(tr("Install StikDebug"), destination: LocalDevVPN.stikDebugDownload)
                .font(.subheadline)
            jitPoint(2, tr("Install LocalDevVPN and connect it."))
            jitPoint(3, tr("When you play, iDeck opens StikDebug to enable JIT, then comes back."))
        case .hedgehog:
            jitPoint(1, tr("Install Hedgehog and set up this device's pairing file there."),
                     done: JITMethod.hedgehog.isInstalled)
            jitPoint(2, tr("Install LocalDevVPN and connect it."))
            jitPoint(3, tr("When you play, iDeck opens Hedgehog to enable JIT, then comes back."))
        }
        if !pairedWith("onDevice") || guide != .onDevice {
            Label(tr("Before you play, connect LocalDevVPN. iDeck enables JIT through it."), systemImage: "network")
                .font(.subheadline).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        Button(LocalDevVPN.actionTitle) { LocalDevVPN.open() }
            .buttonStyle(.bordered).frame(maxWidth: .infinity)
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
        } else {
            primaryButton(guide == .onDevice ? tr("Continue") : tr("Use %@", guide.method.title),
                          systemImage: "arrow.right", disabled: false) {
                jitMethod = guide.method.rawValue
                jitMethodChosen = true
                coordinator.jitMethodChanged()
                withAnimation(.easeInOut(duration: 0.2)) {
                    jitGuide = nil
                    step += 1
                }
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

    private func jitPoint(_ number: Int, _ text: String, done: Bool = false) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            ZStack {
                if done {
                    Image(systemName: "checkmark").font(.caption.weight(.bold)).foregroundStyle(.green)
                } else {
                    Text("\(number)").font(.subheadline.weight(.bold)).foregroundStyle(.white)
                }
            }
            .frame(width: 26, height: 26)
            .background((done ? Color.green : Color.orange).opacity(0.18), in: Circle())
            .accessibilityHidden(true)
            Text(text).font(.subheadline).foregroundStyle(done ? Color.secondary : Color.white)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: - Summary

    var completeStep: some View {
        VStack(alignment: .leading, spacing: 18) {
            stepHeader(.summary, "Everything iDeck needs. Unfinished items can be completed later from Settings.")
            componentList {
                statusRow("Visual C++", prefixReady && vcReady)
                Divider().overlay(hairline).padding(.leading, 43)
                statusRow("Wine Mono", wineMono.installed, badge: false)
                Divider().overlay(hairline).padding(.leading, 43)
                statusRow("Madeira Dock", MadeiraDock.clientInstalled)
                Divider().overlay(hairline).padding(.leading, 43)
                statusRow("EA app", eaAppInstalled)
                Divider().overlay(hairline).padding(.leading, 43)
                statusRow("Ubisoft Connect", ubisoftConnectInstalled)
                Divider().overlay(hairline).padding(.leading, 43)
                statusRow("JIT method", done(.jit), detail: !jitMethodChosen ? "Not chosen" : (JITMethod(rawValue: jitMethod) ?? .automatic).title)
            }
            note(tr("You can change the JIT method or import a pairing file from Settings › JIT."))
        }
    }
}
