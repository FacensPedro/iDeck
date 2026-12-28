import SwiftUI

/// The in-game menu (gear button): a card like XeniOS's pause menu. Resume and Quit Game
/// on top; Controls, Settings, Graphics, Display and the Wine log below it.
/// 3.4: replaces the plain settings form.
struct SessionControlsSheet: View {
    @ObservedObject var coordinator: SystemCoordinator
    var logURL: URL?
    @StateObject private var library = WindowsLibraryStore()
    @AppStorage("touchMouseEnabled") private var touch = true
    @AppStorage(VirtualXboxController.enabledKey) private var virtualPad = false
    @AppStorage(SteamCloudAutoSave.key) private var autoSave = false
    @AppStorage(GraphicsConfig.performanceHUDKey) private var performanceHUD = false
    @Environment(\.dismiss) private var dismiss
    @State private var page: Page = .home
    @State private var paused = false
    @State private var pauseFailed = false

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
        // Every way out of the menu (Resume, Edit Controls, Quit Game) lets the game run again.
        .onDisappear { setPaused(false) }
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
            Toggle(tr("Performance panel"), isOn: $performanceHUD)
        }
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
            Toggle(tr("Performance panel"), isOn: $performanceHUD)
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
            HStack(spacing: 10) {
                Button { dismiss() } label: {
                    Label(tr("Resume"), systemImage: "play.fill")
                        .font(.title3.weight(.medium)).foregroundStyle(.black)
                        .frame(maxWidth: .infinity, minHeight: 52)
                        .background(Capsule().fill(.white))
                }
                // For games with no pause of their own.
                if GamePause.available {
                    Button { setPaused(!paused) } label: {
                        Label(tr(paused ? "Paused" : "Pause"), systemImage: "pause.fill")
                            .font(.title3.weight(.medium)).foregroundStyle(paused ? .black : .white)
                            .frame(maxWidth: .infinity, minHeight: 52)
                            .background(Capsule().fill(paused ? Color.yellow : .white.opacity(0.10)))
                    }
                }
            }
            if pauseFailed {
                Text(tr("This game can't be paused.")).font(.footnote).foregroundStyle(.secondary)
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

    private func setPaused(_ on: Bool) {
        guard on != paused else { return }
        paused = on
        pauseFailed = false
        GamePause.set(on)
        guard on else { return }
        // A game that shows its pictures another way (OpenGL) never waits.
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) {
            guard paused, !GamePause.holding else { return }
            setPaused(false)
            pauseFailed = true
        }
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

/// Madeira's Pause (build/host/madeira_pause.c): the game stands still at its
/// next picture, sound and all. Off: env.MADEIRA_PAUSE_GAME = 0.
enum GamePause {
    private typealias Set = @convention(c) (Int32) -> Void
    private typealias Waiting = @convention(c) () -> Int32

    static var available: Bool {
        NativeSymbol.address("ideck_game_pause") != nil && MadeiraConfig.flag("MADEIRA_PAUSE_GAME")
    }

    static var holding: Bool {
        guard let symbol = NativeSymbol.address("ideck_game_pause_waiting") else { return false }
        return unsafeBitCast(symbol, to: Waiting.self)() > 0
    }

    static func set(_ on: Bool) {
        guard let symbol = NativeSymbol.address("ideck_game_pause") else { return }
        unsafeBitCast(symbol, to: Set.self)(on ? 1 : 0)
    }
}

/// Steam Cloud "Auto Save": sync a game's saves when its page opens. Off by default.
enum SteamCloudAutoSave {
    static let key = "iDeck.steamCloud.autoSaveEnabled"
}
