import SwiftUI

/// The in-game menu (gear button): a card like XeniOS's pause menu. Resume and Quit Game
/// on top; Controls, Settings, Graphics, Display and the Wine log below it.
/// 3.4: replaces the plain settings form.
struct SessionControlsSheet: View {
    @ObservedObject var coordinator: SystemCoordinator
    var logURL: URL?
    @StateObject private var library = WindowsLibraryStore()
    @AppStorage("showGamePerformanceOverlay") private var showFPS = true
    @AppStorage("touchMouseEnabled") private var touch = true
    @AppStorage(VirtualXboxController.enabledKey) private var virtualPad = false
    @AppStorage(SteamCloudAutoSave.key) private var autoSave = false
    @AppStorage(GraphicsConfig.performanceHUDKey) private var performanceHUD = false
    @Environment(\.dismiss) private var dismiss
    @State private var page: Page = .home

    /// The touch screen and the on-screen controller are never on together: turning one on turns the other off.
    private var touchBinding: Binding<Bool> {
        Binding(get: { touch }, set: { touch = $0; if $0 { virtualPad = false } })
    }
    private var virtualPadBinding: Binding<Bool> {
        Binding(get: { virtualPad }, set: { virtualPad = $0; if $0 { touch = false } })
    }

    private enum Page: String { case home, controls, settings, graphics, display, achievements }

    private var profile: WindowsGameProfile? {
        coordinator.activeWindowsProfile.map { library.profile(for: $0.id, title: $0.title) }
    }

    private func binding<Value>(_ path: WritableKeyPath<WindowsGameProfile, Value>, _ fallback: Value) -> Binding<Value> {
        Binding(
            get: { profile?[keyPath: path] ?? fallback },
            set: { value in
                guard var current = profile else { return }
                current[keyPath: path] = value
                library.save(current)
            })
    }

    var body: some View {
        ZStack {
            Color.black.opacity(0.35).ignoresSafeArea().onTapGesture { dismiss() }
            card
                .frame(maxWidth: 520)
                .background(RoundedRectangle(cornerRadius: 32, style: .continuous).fill(Color(white: 0.13, opacity: 0.96)))
                .overlay(RoundedRectangle(cornerRadius: 32, style: .continuous).stroke(.white.opacity(0.08)))
                .padding(16)
        }
        .preferredColorScheme(.dark)
        .presentationBackground(.clear)
    }

    @ViewBuilder private var card: some View {
        switch page {
        case .home: home
        case .controls: sub(tr("Controls")) {
            Toggle(tr("Touch screen"), isOn: touchBinding)
            Toggle(tr("Virtual controller"), isOn: virtualPadBinding)
        }
        case .settings: sub(tr("Settings")) {
            Toggle(tr("Touch screen"), isOn: touchBinding)
            Toggle(tr("Virtual controller"), isOn: virtualPadBinding)
            Toggle(tr("Auto Save"), isOn: $autoSave)
            Toggle(tr("Performance overlay (FPS, GPU)"), isOn: $performanceHUD)
        } footer: { tr("The performance overlay shows on the next game you start.") }
        case .graphics: sub(tr("Graphics")) {
            Picker("MetalFX", selection: WindowsGameProfile.metalFXAllowed
                   ? binding(\.metalFXMode, "Off") : .constant("Off")) {
                ForEach(WindowsGameProfile.metalFXModes, id: \.self) { Text(tr($0)).tag($0) }
            }
            .disabled(!WindowsGameProfile.metalFXAllowed)
            Picker(tr("Frame rate limit"), selection: Binding(
                get: { profile?.fpsLimit ?? "60" },
                set: { limit in
                    binding(\.fpsLimit, "60").wrappedValue = limit
                    // The cap is read on every present: it applies now.
                    WindowsEnvironment.applyFrameRateLimit(limit)
                })) {
                ForEach(WindowsGameProfile.fpsLimits, id: \.self) { Text(tr($0)).tag($0) }
            }
        } footer: { tr("The FPS limit applies at once; MetalFX takes effect the next time the game starts. A lower limit uses less CPU, GPU and battery.") }
        case .display: sub(tr("Display")) {
            Toggle(tr("Show FPS"), isOn: $showFPS)
        }
        case .achievements: sub(tr("Achievements")) {
            if let appID = coordinator.activeSteamGameID {
                ScrollView { SteamAchievementsCard(appID: appID, showsEmpty: true) }
                    .frame(maxHeight: 340)
            } else {
                Text(tr("Achievements are shown for Steam games. The other stores are not available yet."))
                    .font(.callout).foregroundStyle(.secondary)
            }
        }
        }
    }

    private var home: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text(coordinator.activeWindowsProfile?.title ?? tr("Windows game"))
                    .font(.title.bold()).lineLimit(1)
                Text(tr("Playing")).font(.callout).foregroundStyle(.secondary)
            }
            Button { dismiss() } label: {
                Label(tr("Resume"), systemImage: "play.fill")
                    .font(.title3.weight(.medium)).foregroundStyle(.black)
                    .frame(maxWidth: .infinity, minHeight: 52)
                    .background(Capsule().fill(.white))
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 3), spacing: 10) {
                tile(tr("Edit Controls"), "hand.raised") {
                    virtualPad = true
                    dismiss()
                    // The pad is mounted by the time the menu has gone.
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { VirtualPadLayout.shared.editing = true }
                }
                tile(tr("Settings"), "slider.horizontal.3") { page = .settings }
                tile(tr("Quit Game"), "power", tint: Color(red: 1, green: 0.45, blue: 0.42)) {
                    dismiss()
                    coordinator.requestCloseWindowsSession()
                }
                tile(tr("Graphics"), "cpu") { page = .graphics }
                tile(tr("Display"), "rectangle.on.rectangle") { page = .display }
                tile(tr("Achievements"), "trophy") { page = .achievements }
            }
            // Bottom row, as in XeniOS's menu.
            if let logURL {
                ShareLink(item: RedactedLogFile(url: logURL), preview: SharePreview("Wine-log.txt")) {
                    Label(tr("Log"), systemImage: "doc.text").font(.title3).foregroundStyle(.white.opacity(0.75))
                        .frame(maxWidth: .infinity)
                }
            }
        }
        .padding(20)
    }

    private func tile(_ title: String, _ symbol: String, tint: Color = .white, action: @escaping () -> Void) -> some View {
        Button(action: action) { tileLabel(title, symbol, tint: tint) }
    }

    private func tileLabel(_ title: String, _ symbol: String, tint: Color) -> some View {
        VStack(spacing: 8) {
            Image(systemName: symbol).font(.system(size: 28, weight: .regular))
            Text(title).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
        }
        .foregroundStyle(tint)
        .frame(maxWidth: .infinity, minHeight: 84)
        .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(.white.opacity(0.10)))
    }

    private func sub<Content: View>(_ title: String, @ViewBuilder content: () -> Content,
                                    footer: () -> String = { "" }) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Button { page = .home } label: { Label(tr("Back"), systemImage: "chevron.left") }
                Spacer()
                Text(title).font(.headline)
                Spacer()
                Button(tr("Done")) { dismiss() }
            }
            VStack(spacing: 12) { content() }
                .disabled(profile == nil && page == .graphics)
            let note = footer()
            if !note.isEmpty { Text(note).font(.footnote).foregroundStyle(.secondary) }
        }
        .padding(20)
    }
}

/// Steam Cloud "Auto Save": sync a game's saves when its page opens. Off by default.
enum SteamCloudAutoSave {
    static let key = "iDeck.steamCloud.autoSaveEnabled"
}
