import SwiftUI
import Security
import UserNotifications
import UniformTypeIdentifiers

/// Settings: a page of the app with a card for each category, each opening its own page.
struct SettingsView: View {
    @ObservedObject var coordinator: SystemCoordinator
    var openStore: (SystemCoordinator.StoreClient) -> Void
    @Environment(\.scenePhase) private var scenePhase
    /// Leaves the Settings page for the library.
    var onClose: () -> Void
    func dismissSettings() { onClose() }
    @StateObject var inputManager = InputManager.shared
    @AppStorage("controllerLeftSensitivity") var controllerLeftSensitivity = 1.0
    @AppStorage("controllerRightSensitivity") var controllerRightSensitivity = 1.0
    @AppStorage("controllerDeadzone") var controllerDeadzone = 0.10
    @AppStorage(VirtualXboxController.enabledKey) var virtualXboxController = false
    @AppStorage("touchMouseEnabled") var touchMouseEnabled = true
    @AppStorage(VirtualSwap.enabledKey) var virtualSwap = true
    @AppStorage(GraphicsConfig.performanceHUDKey) var performanceHUD = false
    @AppStorage(KeyBar.enabledKey) var keyBarEnabled = false
    @AppStorage(MadeiraOptions.amdInstructionsStorageKey) var madeiraAMDInstructions = false
    @AppStorage(MadeiraOptions.threadLockStorageKey) var madeiraThreadLock = false
    @AppStorage(MadeiraOptions.sectionDeferStorageKey) var madeiraSectionDefer = false
    @AppStorage(MadeiraOptions.fastTranslationStorageKey) var madeiraFastTranslation = false
    @State var autoDLLNotice: String?
    @AppStorage("wineJITPoolMiB") var wineJITPoolMiB = 560
    @AppStorage(BackgroundDownloads.continuedKey) var continueDownloadsInBackground = true
    @AppStorage(BackgroundDownloads.notificationsKey) var downloadNotifications = true
    @AppStorage(SystemCoordinator.jitMethodKey) var jitMethod = JITMethod.automatic.rawValue
    @State var winePoolChangeRequiresRestart = false
    @AppStorage(ResourceGovernor.pauseInBackgroundKey) var pauseGamesInBackground = true
    @StateObject var updater = UpdateChecker()
    @State var ubisoftAccountName = UbisoftSavedSession.load()?.name ?? ""
    @State var ubisoftLoginPresented = false
    /// The saved Ubisoft session could not be renewed. The account stays saved (only
    /// Sign out removes it, as for the other stores); signing in again updates it.
    @State var ubisoftSessionExpired = false
    @State var isSteamSignInPresented = false
    @ObservedObject var gogLibrary = GOGLibraryModel.shared
    @ObservedObject var epicLibrary = EpicLibrary.shared
    @ObservedObject var eaLibrary = EALibrary.shared
    @State var isEASignInPresented = false
    @ObservedObject var externalDrives = ExternalDrives.shared
    @StateObject var compatibilityLibrary = WindowsLibraryStore()
    @ObservedObject var cloudStorage = CloudStorageManager.shared
    @State var isCloudFolderPickerPresented = false
    @ObservedObject var powershell = PowerShellRuntime.shared
    @ObservedObject var physx = PhysXRuntime.shared
    @State var isGOGSignInPresented = false
    @State var isEpicSignInPresented = false
    @State var isJITSetupPresented = false
    /// iDeck's notifications were refused in iOS Settings.
    @State var notificationsDenied = false
    @AppStorage(AppLanguage.storageKey) var appLanguage = AppLanguage.system.rawValue

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 22) {
                    overviewSection

                    cardSection(title: tr("Services")) {
                        NavigationLink { accountsPage.settingsSubpage() } label: {
                            card { SettingsRow(icon: "square.grid.2x2.fill", color: .blue, title: tr("Stores")) }
                        }
                    }

                    cardSection(title: tr("Windows")) {
                        NavigationLink { jitPage.settingsSubpage() } label: {
                            card {
                                SettingsRow(icon: "bolt.fill", color: .orange, title: tr("JIT & Debugging"),
                                            value: coordinator.isJITEnabled ? tr("Active") : tr("Off"))
                            }
                        }
                        NavigationLink { graphicsPage.settingsSubpage() } label: {
                            card { SettingsRow(icon: "sparkles.tv.fill", color: .pink, title: tr("Graphics & Performance")) }
                        }
                        NavigationLink { controlsPage.settingsSubpage() } label: {
                            card {
                                SettingsRow(icon: "gamecontroller", color: .indigo, title: tr("Controls"),
                                            value: inputManager.isControllerConnected ? inputManager.controllerName : nil)
                            }
                        }
                        NavigationLink { storagePage.settingsSubpage() } label: {
                            card {
                                SettingsRow(icon: "externaldrive.fill", color: .teal, title: tr("Storage & Downloads"),
                                            value: externalDrives.folders.isEmpty ? nil : "\(externalDrives.folders.count)")
                            }
                        }
                        NavigationLink { compatibilityPage.settingsSubpage() } label: {
                            card {
                                SettingsRow(icon: "checkmark.seal.fill", color: .green, title: tr("Compatibility"),
                                            value: GameCompatibility.entries().isEmpty ? nil : "\(GameCompatibility.entries().count)")
                            }
                        }
                        NavigationLink { runtimePage.settingsSubpage() } label: {
                            // The runtime kind is shown only on the page, as "IPA runtime".
                            card { SettingsRow(icon: "cpu.fill", color: .green, title: tr("Windows runtime")) }
                        }
                    }

                    cardSection(title: tr("General")) {
                        Button {
                            UserDefaults.standard.set(false, forKey: "firstRunSetup.complete.v1")
                            onClose()
                        } label: {
                            card { SettingsRow(icon: "wand.and.stars", color: .indigo, title: tr("Initial setup")) }
                        }
                        .accessibilityHint(tr("Opens the initial setup again"))

                        languagePicker.settingsCard()
                    }

                    cardSection(title: tr("Support")) {
                        NavigationLink(destination: BugReportView()) {
                            card { SettingsRow(icon: "ladybug.fill", color: .red, title: tr("Bugs & logs")) }
                        }
                    }
                }
                .buttonStyle(.plain)
                .frame(maxWidth: 900)
                .padding(20)
                .frame(maxWidth: .infinity)
            }
            .background(SettingsBackground())
            .task { await restoreUbisoftSession() }
            .navigationTitle(tr("Settings"))
        }
        .sheet(isPresented: $isSteamSignInPresented) { SteamSignInView() }
        .sheet(isPresented: $isGOGSignInPresented) { GOGSignInView() }
        .sheet(isPresented: $isEpicSignInPresented) { EpicSignInView() }
        .task {
            inputManager.refreshControllers()
            coordinator.refreshJITStatus()
            coordinator.refreshPairingFileState()
            await refreshNotificationPermission()
            await updater.check()
        }
        .onChange(of: downloadNotifications) { _, on in
            // Turning it on asks iOS; Don't Allow (now or earlier) turns it back off.
            guard on else { return }
            Task {
                let center = UNUserNotificationCenter.current()
                var status = await center.notificationSettings().authorizationStatus
                if status == .notDetermined {
                    _ = try? await center.requestAuthorization(options: [.alert, .sound])
                    status = await center.notificationSettings().authorizationStatus
                }
                if status == .denied || status == .notDetermined {
                    downloadNotifications = false
                    notificationsDenied = status == .denied
                }
            }
        }
        .onChange(of: wineJITPoolMiB) { _, selected in
            winePoolChangeRequiresRestart = !coordinator.updateWineJITPoolPreference(selected)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                coordinator.refreshJITStatus()
                Task { await refreshNotificationPermission() }
            }
        }
        .preferredColorScheme(.dark)
    }

    // MARK: Overview

    private var overviewSection: some View {
        HStack(spacing: 14) {
            Image("iDeckLogo")
                .resizable()
                .scaledToFit()
                .frame(width: 52, height: 52)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text("iDeck").font(.headline)
                Text("v\(updater.currentVersion)").font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 4) {
                HStack(spacing: 6) {
                    SettingsStatusPill(text: coordinator.isJITEnabled ? tr("JIT active") : tr("JIT off"),
                               color: coordinator.isJITEnabled ? .green : .orange)
                    // 3.3: Memory+ beside JIT: both iOS memory capabilities granted, or not.
                    let memoryPlus = MemoryPlus.increasedLimit == .granted && MemoryPlus.extendedAddressing == .granted
                    SettingsStatusPill(text: memoryPlus ? tr("Memory+ active") : tr("Memory+ off"),
                               color: memoryPlus ? .green : .orange)
                }
                // 3.3: on a jailbreak, JIT and Memory+ come without StikDebug or GetMoreRam.
                if JailbreakEnvironment.isJailbroken || JailbreakEnvironment.isTrollStore {
                    SettingsStatusPill(text: JailbreakEnvironment.isJailbroken ? tr("Jailbreak detected") : "TrollStore",
                                       color: .blue)
                }
            }
        }
        .padding(18)
        .background(LinearGradient(colors: [Color.indigo.opacity(0.45), Color.blue.opacity(0.14)],
                                   startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Color.white.opacity(0.12)))
    }

    private func cardSection<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.title3.weight(.bold))
                .accessibilityAddTraits(.isHeader)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 280), spacing: 12)], spacing: 12) {
                content()
            }
        }
    }

    private func card<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 8) {
            content()
            Image(systemName: "chevron.right")
                .font(.footnote.weight(.semibold))
                .foregroundStyle(.tertiary)
        }
        .settingsCard()
        .contentShape(Rectangle())
    }

    // MARK: Accounts

    // MARK: JIT

    // MARK: Controls

    // MARK: Graphics

    // MARK: Storage

    // MARK: Runtime

    // MARK: Memory+

    // MARK: General

    // MARK: Building blocks

}

