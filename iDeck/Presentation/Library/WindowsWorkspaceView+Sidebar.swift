// WindowsWorkspaceView+Sidebar.swift
// 3.3: the library's sidebar (iDeck at the top, three tabs, Settings at the bottom)
// and the page each tab shows.

import SwiftUI

/// The library's two pages, chosen at its top as the initial setup's JIT choice is:
/// Home (the stores) and Installed. 3.4: one sidebar tab holds both.
enum LibrarySection: String, CaseIterable {
    case installed, stores

    /// 3.4: the installed games are Home; the stores are the Library.
    var title: String {
        switch self {
        case .installed: return "Home"
        case .stores: return "Library"
        }
    }
}

/// 3.4: Installed's categories, each shown once it has a game, and minimizable.
enum InstalledCategory: String, CaseIterable {
    case windows, xbox, xbox360, ps1, ps2, ps3

    var title: String {
        switch self {
        case .windows: return "Windows"
        case .xbox: return GameConsole.xbox.title
        case .xbox360: return GameConsole.xbox360.title
        case .ps1: return GameConsole.ps1.title
        case .ps2: return GameConsole.ps2.title
        case .ps3: return GameConsole.ps3.title
        }
    }

    var console: GameConsole? {
        switch self {
        case .windows: return nil
        case .xbox: return .xbox
        case .xbox360: return .xbox360
        case .ps1: return .ps1
        case .ps2: return .ps2
        case .ps3: return .ps3
        }
    }
}

extension WindowsWorkspaceView {
    /// Minimized: only the button that brings the sidebar back stays on screen.
    var collapsed: Bool { sidebarCollapsed }

    /// Narrow (symbols only), and narrower still when minimized.
    var sidebarWidth: CGFloat { collapsed ? 52 : 92 }

    var sidebar: some View {
        VStack(alignment: .leading, spacing: 6) {
            // 3.3: iDeck's symbol on top and the minimize button under it, at the same
            // place whether the sidebar is minimized or not.
            VStack(spacing: 8) {
                Image("iDeckLogo")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 36, height: 36)
                    .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                    .accessibilityLabel("iDeck")
                    .accessibilityAddTraits(.isHeader)
                Button {
                    withAnimation(.easeInOut(duration: 0.2)) { sidebarCollapsed.toggle() }
                } label: {
                    Image(systemName: "sidebar.left")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundColor(textColor.opacity(0.8))
                        .frame(width: 40, height: 40)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tr(collapsed ? "Expand the sidebar" : "Minimize the sidebar"))
            }
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.bottom, 12)

            if !collapsed {
            // 3.4: one tab, the library; Home and Installed are chosen at its top.
            sidebarRow(title: tr("Home"), symbol: "house.fill", selected: !isUpdatesPresented) {
                withAnimation(.easeInOut(duration: 0.18)) { isUpdatesPresented = false }
            }
            }

            Spacer(minLength: 12)

            if !collapsed {
            // 3.4: Updates sits here instead of in Settings.
            sidebarRow(title: tr("Updates"), symbol: "arrow.down.app.fill", selected: isUpdatesPresented) {
                withAnimation(.easeInOut(duration: 0.18)) { isUpdatesPresented = true }
            }
            sidebarRow(title: tr("Settings"), symbol: "gearshape.fill", selected: false) {
                isSettingsPresented = true
            }
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 14)
        .frame(width: sidebarWidth)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(panelColor.ignoresSafeArea())
        .overlay(alignment: .trailing) { lineColor.frame(width: 1).ignoresSafeArea() }
    }

    var faintText: Color { textColor.opacity(0.55) }

    private func sidebarRow(title: String, symbol: String, selected: Bool,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            // 3.3: symbols only; the name is the accessibility label.
            Image(systemName: symbol)
                .font(.system(size: 20, weight: .semibold))
                .foregroundColor(selected ? textColor : faintText)
                .frame(maxWidth: .infinity, minHeight: 48)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(selected ? lineColor : Color.clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // MARK: Pages

    /// Home and Installed, side by side as the initial setup's JIT choice.
    private var pagePicker: some View {
        Picker(tr("Library"), selection: Binding(
            get: { librarySection },
            set: { section in
                withAnimation(.easeInOut(duration: 0.18)) { librarySection = section }
                if section == .stores, case .store = shelf {} else if section == .stores {
                    shelf = .store(ShelfItem.savedStore)
                }
            })) {
            ForEach(LibrarySection.allCases, id: \.self) { section in
                Text(tr(section.title)).tag(section)
            }
        }
        .pickerStyle(.segmented)
        .frame(maxWidth: 360)
        .frame(maxWidth: .infinity, alignment: .center)
    }

    @ViewBuilder
    var sectionPage: some View {
        pagePicker
        switch librarySection {
        case .stores:
            consoleShelf
            shelfContent
        case .installed:
            installedPage
        }
    }

    /// Store games installed or installing, from every store.
    var installedGames: [ShelfItem] {
        shelfGames.filter { if case .exe = $0 { return false } else { return true } }
    }

    private var installedPage: some View {
        VStack(alignment: .leading, spacing: 18) {
            LazyVGrid(columns: tileColumns, alignment: .leading, spacing: 18) {
                // 3.3: adding a game sits beside the games, as a tile of their size.
                addTile
                // 3.3.1: the game being imported is a tile among the games, with its
                // percentage, and stays there if iDeck is closed and opened again.
                if let name = consoleGames.importing ?? pendingImportName {
                    importingTile(name, progress: consoleGames.importProgress)
                }
            }
            // 3.4: a category for Windows games and one per console, each shown once it
            // has a game, and minimizable.
            ForEach(InstalledCategory.allCases, id: \.self) { category in
                categorySection(category)
            }
        }
        .onAppear {
            consoleGames.refresh()
            consoleGames.resumePendingImport()
        }
        // 3.3: an Xbox disc image whose console the file cannot tell (.iso).
        // The image is handed to the buttons (presenting:): read from the state in the
        // action, it could already be cleared by the dialog closing.
        .confirmationDialog(tr("Which console is this game for?"), isPresented: Binding(
            get: { pendingDiscImage != nil }, set: { if !$0 { pendingDiscImage = nil } }),
            presenting: pendingDiscImage) { url in
            ForEach(GameConsole.allCases) { console in
                Button(console.title) { importConsoleGame(url, console: console) }
            }
        }
    }

    private var windowsItems: [ShelfItem] {
        installedGames + windowsLibrary.executableURLs.map { ShelfItem.exe($0.path) }
    }

    private func isCollapsed(_ category: InstalledCategory) -> Bool {
        collapsedCategories.split(separator: ",").contains(Substring(category.rawValue))
    }

    private func toggle(_ category: InstalledCategory) {
        var set = Set(collapsedCategories.split(separator: ",").map(String.init))
        if set.contains(category.rawValue) { set.remove(category.rawValue) } else { set.insert(category.rawValue) }
        withAnimation(.easeInOut(duration: 0.18)) { collapsedCategories = set.sorted().joined(separator: ",") }
    }

    @ViewBuilder
    private func categorySection(_ category: InstalledCategory) -> some View {
        let games = category.console.map { console in consoleGames.games.filter { $0.console == console } } ?? []
        let count = category == .windows ? windowsItems.count : games.count
        if count > 0 {
            VStack(alignment: .leading, spacing: 12) {
                Button { toggle(category) } label: {
                    HStack(spacing: 8) {
                        Text(tr(category.title)).font(.title3.weight(.bold)).foregroundColor(textColor)
                        Text("\(count)").font(.subheadline.weight(.semibold)).foregroundColor(faintText)
                        Image(systemName: "chevron.down")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundColor(faintText)
                            .rotationEffect(.degrees(isCollapsed(category) ? -90 : 0))
                        Spacer(minLength: 0)
                    }
                    .padding(.leading, 10)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tr(category.title))
                .accessibilityValue(tr(isCollapsed(category) ? "Minimized" : "Expanded"))
                if !isCollapsed(category) {
                    LazyVGrid(columns: tileColumns, alignment: .leading, spacing: 18) {
                        if category == .windows {
                            ForEach(windowsItems, id: \.self) { item in
                                VStack(spacing: 8) {
                                    shelfTile(item, large: true)
                                    tileCaption(shelfTitle(item))
                                }
                            }
                        } else {
                            ForEach(games) { game in consoleTile(game) }
                        }
                    }
                }
            }
        }
    }

    /// The + tile's picker: a Windows program, or a console game (by its extension, or
    /// a folder: a PS3 game). The console is read from the game itself where it can be.
    func addPickedFile(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        let known: GameConsole?
        switch ext {
        case "xiso": known = .xbox
        case "xex", "zar": known = .xbox360
        case "cue", "pbp", "ecm", "m3u": known = .ps1
        case "cso": known = .ps2
        default: known = nil
        }
        let folder = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
        let consoleFiles: Set<String> = ["xiso", "xex", "zar", "iso", "zip", "7z", "cue", "pbp", "ecm", "m3u",
                                         "cso", "chd", "bin", "img", "dec"]
        guard folder || consoleFiles.contains(ext) else { return false }
        importConsoleGame(url, console: known)
        return true
    }

    /// Unpacks, reads the console from the disc and copies the game, off the main
    /// thread; asks for the console only when the disc says neither.
    private func importConsoleGame(_ url: URL, console: GameConsole?) {
        Task { @MainActor in
            do {
                if let unknown = try await consoleGames.importPicked(url, console: console) {
                    pendingDiscImage = unknown
                }
            } catch {
                installMessage = error.localizedDescription
                isShowingInstallResult = true
            }
        }
    }

    /// The import saved before iDeck was closed, until it starts again.
    private var pendingImportName: String? {
        UserDefaults.standard.data(forKey: ConsoleGames.pendingKey)
            .flatMap { try? JSONDecoder().decode(ConsoleGames.PendingImport.self, from: $0) }?.name
    }

    private func importingTile(_ name: String, progress: Double?) -> some View {
        VStack(spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 14, style: .continuous).fill(panelColor)
                VStack(spacing: 12) {
                    if let progress {
                        ZStack {
                            Circle().stroke(Color.white.opacity(0.15), lineWidth: 6)
                            Circle().trim(from: 0, to: progress)
                                .stroke(Color.accentColor, style: StrokeStyle(lineWidth: 6, lineCap: .round))
                                .rotationEffect(.degrees(-90))
                                .animation(.linear(duration: 0.25), value: progress)
                            Text("\(Int(progress * 100))%")
                                .font(.headline.monospacedDigit())
                                .foregroundColor(textColor)
                        }
                        .frame(width: installedTileWidth * 0.42, height: installedTileWidth * 0.42)
                    } else {
                        ProgressView().controlSize(.large)
                    }
                    Text(progress == nil ? tr("Preparing...") : tr("Unpacking"))
                        .font(.caption.weight(.semibold))
                        .foregroundColor(faintText)
                }
            }
            .frame(width: installedTileWidth, height: installedTileHeight)
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(lineColor.opacity(0.7), lineWidth: 1))
            .accessibilityElement(children: .combine)
            .accessibilityLabel(tr("Importing %@...", name))
            tileCaption(name)
        }
    }

    private var tileColumns: [GridItem] {
        [GridItem(.adaptive(minimum: installedTileWidth + 22, maximum: installedTileWidth + 60), spacing: isCompact ? 12 : 18)]
    }

    private func tileCaption(_ text: String) -> some View {
        Text(text)
            .font((isCompact ? Font.footnote : Font.subheadline).weight(.semibold))
            .foregroundColor(textColor)
            .lineLimit(2, reservesSpace: true)
            .multilineTextAlignment(.center)
            .frame(maxWidth: installedTileWidth + 22)
    }

    /// A tile like the games', with a plus: Windows programs and console games.
    private var addTile: some View {
        VStack(spacing: 8) {
            Button { isExecutablePickerPresented = true } label: {
                ZStack {
                    LinearGradient(colors: [panelColor.opacity(0.85), panelColor], startPoint: .top, endPoint: .bottom)
                    Image(systemName: "plus")
                        .font(.system(size: installedTileWidth * 0.36, weight: .semibold))
                        .foregroundColor(textColor)
                }
                .frame(width: installedTileWidth, height: installedTileHeight)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(lineColor.opacity(0.7), style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
            }
            .buttonStyle(ShelfPressStyle())
            .accessibilityLabel(tr("Add a game"))
            Text(tr(".exe and ROMs"))
                .font(.footnote.weight(.medium))
                .foregroundColor(faintText)
                .lineLimit(2, reservesSpace: true)
                .multilineTextAlignment(.center)
                .frame(maxWidth: installedTileWidth + 22)
        }
    }

    /// A tile's colours while its cover is not there: each console's own.
    static func consoleColors(_ console: GameConsole) -> [Color] {
        switch console {
        case .xbox: return [Color(red: 0.10, green: 0.32, blue: 0.12), Color(red: 0.04, green: 0.12, blue: 0.05)]
        case .xbox360: return [Color(red: 0.36, green: 0.62, blue: 0.10), Color(red: 0.08, green: 0.20, blue: 0.04)]
        case .ps1: return [Color(white: 0.62), Color(white: 0.30)]
        case .ps2: return [Color(red: 0.10, green: 0.16, blue: 0.42), Color(red: 0.02, green: 0.03, blue: 0.10)]
        case .ps3: return [Color(white: 0.28), Color(white: 0.05)]
        }
    }

    private func consoleTile(_ game: ConsoleGame) -> some View {
        VStack(spacing: 8) {
            // 3.3: a page like a store game's (cover, Launch, Game settings, Remove).
            Button { selectedConsoleGame = game } label: {
                ZStack(alignment: .bottom) {
                    if !game.covers.isEmpty {
                        // 3.3: nothing written on a console game's cover (the name is under the tile).
                        GOGArtworkView(urls: game.covers, fallbackColor: panelColor, fill: true, keepsRight: true)
                    } else {
                    LinearGradient(colors: Self.consoleColors(game.console), startPoint: .top, endPoint: .bottom)
                    Image(systemName: "gamecontroller.fill")
                        .font(.system(size: installedTileWidth * 0.34))
                        .foregroundColor(.white.opacity(0.9))
                        .frame(maxHeight: .infinity)
                    }
                }
                .frame(width: installedTileWidth, height: installedTileHeight)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(lineColor.opacity(0.7), lineWidth: 1))
            }
            .buttonStyle(ShelfPressStyle())
            .contextMenu {
                Button(role: .destructive) { consoleGames.remove(game) } label: {
                    Label(tr("Remove"), systemImage: "trash")
                }
            }
            .accessibilityLabel("\(game.title), \(game.console.title)")
            tileCaption(game.title)
        }
    }

    /// Downloads the console's emulator on first use, then starts it with the game.
    func launchConsoleGame(_ game: ConsoleGame) {
        let emulator = ConsoleEmulator.of(game.console)
        do {
            try ConsoleLaunch.check(game.console)
        } catch {
            installMessage = error.localizedDescription
            isShowingInstallResult = true
            return
        }
        // 3.4: Xbox 360 games run with XeniOS, built into iDeck, when the IPA has it.
        if game.console == .xbox360, XeniOSCore.available {
            if let failure = XeniOSCore.start(game.launchURL) {
                installMessage = failure
                isShowingInstallResult = true
            }
            return
        }
        coordinator.prewarmJITForLaunch()
        Task { @MainActor in
            do {
                coordinator.setWindowsStatus(tr("Downloading %@...", emulator.name))
                let exe = try await emulator.install()
                // 3.3: Qt 6 emulators import Windows' ICU (icuuc.dll), which Wine lacks.
                if ICUForwarders.needed(in: exe.deletingLastPathComponent()) {
                    coordinator.setWindowsStatus(tr("Downloading %@...", "ICU"))
                    try await ICUForwarders.ensure(in: exe.deletingLastPathComponent())
                }
                // 3.4: Qt 6's window plugin imports mscms (colour profiles). Calling Wine's
                // ARM64EC mscms from the x64 plugin ended at an empty address in the runtime
                // (c000001d, mscms.dll+0x50580) on every PS1 start, and with mscms turned
                // off qwindows.dll could not load at all. A small x64 mscms.dll beside the
                // emulator answers "no colour profile" and Qt draws in sRGB.
                if FileManager.default.fileExists(atPath: exe.deletingLastPathComponent().appendingPathComponent("Qt6Core.dll").path) {
                    QtColorStub.install(beside: exe)
                    if wine_process_is_running() == 0, wineserver_is_running() == 0 {
                        let key = "Software\\Wine\\AppDefaults\\" + exe.lastPathComponent + "\\DllOverrides"
                        _ = try? EARegistry.write([SteamInstallValue(hive: .user, key: key, name: "mscms", data: .string("native,builtin"),
                                                                     followsInstall: true)], prefix: MadeiraDock.prefix)
                    }
                }
                var profile = windowsLibrary.profile(for: "console:" + game.id, title: game.title)
                if game.console == .xbox {
                    consoleGames.writeXemuConfig(beside: exe)
                    profile.vulkanMode = "On"      // MoltenVK for xemu's Vulkan renderer
                }
                let firmware = ConsoleLaunch.installsPS3Firmware(game.console)
                profile.arguments = ConsoleLaunch.prepare(game, exe: exe)
                // Xenia's code needs AVX, which the x86 translation then provides.
                // Xenia's Windows build needs AVX. 3.4: iDeck's own xemu build targets x86-64-v2
                // (no AVX), so xemu runs without the slower AVX translation.
                if game.console == .xbox360 { profile.avxEnabled = true }
                // 3.3: the console's own controller on screen (a DualShock for PlayStation games).
                VirtualPadStyle.current = game.console.padStyle
                coordinator.launchWindowsProgram(at: exe, profile: profile, detectInstaller: false)
                if firmware {
                    installMessage = tr("RPCS3 is installing the PlayStation 3 system software. When it finishes, close it and start the game again.")
                    isShowingInstallResult = true
                }
            } catch {
                coordinator.setWindowsStatus("Windows Ready")
                installMessage = error.localizedDescription
                isShowingInstallResult = true
            }
        }
    }


}

/// A console game's page (Xbox, Xbox 360, PlayStation 1 to 3): the store games' page
/// (cover, title, Launch, Game settings, Remove), with what the disc says about the game.
struct ConsoleGameDetailsSheet: View {
    let game: ConsoleGame
    @ObservedObject var library: WindowsLibraryStore
    @ObservedObject var coordinator: SystemCoordinator
    let launch: (ConsoleGame) -> Void
    let remove: (ConsoleGame) -> Void

    /// The file's size, or a game folder's total.
    private var sizeText: String? {
        let keys: Set<URLResourceKey> = [.fileSizeKey, .isDirectoryKey]
        guard let values = try? game.url.resourceValues(forKeys: keys) else { return nil }
        var total = Int64(values.fileSize ?? 0)
        if values.isDirectory == true, let walker = FileManager.default.enumerator(at: game.url, includingPropertiesForKeys: [.fileSizeKey]) {
            total = 0
            for case let file as URL in walker { total += Int64((try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
        }
        return total > 0 ? ByteCountFormatter.string(fromByteCount: total, countStyle: .file) : nil
    }

    var body: some View {
        var page = StoreGameDetailsView(
            title: game.title, store: .gog, profileID: "console:" + game.id,
            covers: game.covers, banners: [], installed: true, progress: nil,
            sizeText: sizeText, errorText: nil, canInstall: false,
            onLaunch: { launch(game) }, onInstall: {}, onStop: {},
            onUninstall: { remove(game); return true },
            library: library, coordinator: coordinator) {
            DetailCard(title: game.console.title) {
                DetailRow(title: tr("Console"), showsDivider: true) { Text(game.console.title).foregroundColor(.gray) }
                if let id = game.titleID {
                    DetailRow(title: game.console.isPlayStation ? tr("Serial") : tr("Title ID"), showsDivider: true) {
                        Text(id).foregroundColor(.gray).monospaced()
                    }
                }
                DetailRow(title: tr("Emulator"), showsDivider: true) {
                    Text(ConsoleEmulator.of(game.console).name).foregroundColor(.gray)
                }
                DetailRow(title: tr("File"), showsDivider: false) {
                    Text(game.fileName).foregroundColor(.gray).lineLimit(1).truncationMode(.middle)
                }
            }
        }
        page.showsAchievements = false
        return page
    }
}
