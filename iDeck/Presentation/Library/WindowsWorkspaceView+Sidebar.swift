// WindowsWorkspaceView+Sidebar.swift
// 3.3: the library's sidebar (iDeck at the top, three tabs, Settings at the bottom)
// and the page each tab shows.

import SwiftUI

/// The sidebar's tabs. Settings is not a tab: it opens its own sheet.
enum LibrarySection: String, CaseIterable {
    case installed, stores

    var title: String {
        switch self {
        case .installed: return "Installed games"
        case .stores: return "Stores"
        }
    }

    var symbol: String {
        switch self {
        case .installed: return "square.stack.3d.down.right.fill"
        case .stores: return "bag.fill"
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
            ForEach(LibrarySection.allCases, id: \.self) { section in
                sidebarRow(title: tr(section.title), symbol: section.symbol, selected: librarySection == section) {
                    withAnimation(.easeInOut(duration: 0.18)) { librarySection = section }
                    if section == .stores, case .store = shelf {} else if section == .stores {
                        shelf = .store(ShelfItem.savedStore)
                    }
                }
            }

            }

            Spacer(minLength: 12)

            if !collapsed {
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

    @ViewBuilder
    var sectionPage: some View {
        switch librarySection {
        case .stores:
            HStack(alignment: .center, spacing: 14) {
                Text(tr("Stores")).font(.title2.weight(.bold)).foregroundColor(textColor)
                Spacer(minLength: 8)
            }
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
            Text(tr("Installed games")).font(.title2.weight(.bold)).foregroundColor(textColor)
            if let name = consoleGames.importing {
                HStack(spacing: 10) {
                    ProgressView()
                    Text(tr("Importing %@...", name))
                        .font(.subheadline)
                        .foregroundColor(faintText)
                        .lineLimit(1)
                }
            }
            LazyVGrid(columns: tileColumns, alignment: .leading, spacing: 18) {
                // 3.3: adding a game sits beside the games, as a tile of their size.
                addTile
                ForEach(installedGames + windowsLibrary.executableURLs.map { ShelfItem.exe($0.path) }, id: \.self) { item in
                    VStack(spacing: 8) {
                        shelfTile(item, large: true)
                        tileCaption(shelfTitle(item))
                    }
                }
                ForEach(consoleGames.games) { game in
                    consoleTile(game)
                }
            }
        }
        .onAppear { consoleGames.refresh() }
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

    /// The + tile's picker: a Windows program, or a console game (by its extension).
    func addPickedFile(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        let known: GameConsole? = ext == "xiso" ? .xbox : (ext == "xex" || ext == "zar") ? .xbox360 : nil
        guard ["xiso", "xex", "zar", "iso", "zip", "7z"].contains(ext) else { return false }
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

    private func consoleTile(_ game: ConsoleGame) -> some View {
        VStack(spacing: 8) {
            // 3.3.1: a page like a store game's (cover, Launch, Game settings, Remove).
            Button { selectedConsoleGame = game } label: {
                ZStack(alignment: .bottom) {
                    if !game.covers.isEmpty {
                        GOGArtworkView(urls: game.covers, fallbackColor: panelColor, fill: true,
                                       fallbackTitle: game.title)
                    } else {
                    LinearGradient(colors: game.console == .xbox
                                   ? [Color(red: 0.10, green: 0.32, blue: 0.12), Color(red: 0.04, green: 0.12, blue: 0.05)]
                                   : [Color(red: 0.36, green: 0.62, blue: 0.10), Color(red: 0.08, green: 0.20, blue: 0.04)],
                                   startPoint: .top, endPoint: .bottom)
                    Image(systemName: "gamecontroller.fill")
                        .font(.system(size: installedTileWidth * 0.34))
                        .foregroundColor(.white.opacity(0.9))
                        .frame(maxHeight: .infinity)
                    Text(game.console.title)
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(.white)
                        .padding(.bottom, 6)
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
        if game.console == .xbox, !consoleGames.missingXboxFiles.isEmpty {
            installMessage = tr("Add your Xbox's system files first in Settings › Consoles › BIOS: %@.",
                                consoleGames.missingXboxFiles.map { tr($0.title) }.joined(separator: ", "))
            isShowingInstallResult = true
            return
        }
        coordinator.prewarmJITForLaunch()
        Task { @MainActor in
            do {
                coordinator.setWindowsStatus(tr("Downloading %@...", emulator.name))
                let exe = try await emulator.install()
                var profile = windowsLibrary.profile(for: "console:" + game.id, title: game.title)
                if game.console == .xbox {
                    consoleGames.writeXemuConfig(beside: exe)
                    profile.arguments = "-dvd_path \"\(game.windowsPath)\""
                } else {
                    profile.arguments = "\"\(game.windowsPath)\""
                    // Xenia's code needs AVX, which the x86 translation then provides.
                    profile.avxEnabled = true
                }
                coordinator.launchWindowsProgram(at: exe, profile: profile, detectInstaller: false)
            } catch {
                coordinator.setWindowsStatus("Windows Ready")
                installMessage = error.localizedDescription
                isShowingInstallResult = true
            }
        }
    }


}

/// An Xbox or Xbox 360 game's page: the store games' page (cover, title, Launch,
/// Game settings, Remove), with what the disc says about the game.
struct ConsoleGameDetailsSheet: View {
    let game: ConsoleGame
    @ObservedObject var library: WindowsLibraryStore
    @ObservedObject var coordinator: SystemCoordinator
    let launch: (ConsoleGame) -> Void
    let remove: (ConsoleGame) -> Void

    private var sizeText: String? {
        guard let size = (try? game.url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize else { return nil }
        return ByteCountFormatter.string(fromByteCount: Int64(size), countStyle: .file)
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
                    DetailRow(title: tr("Title ID"), showsDivider: true) { Text(id).foregroundColor(.gray).monospaced() }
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
