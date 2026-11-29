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
            LazyVGrid(columns: tileColumns, alignment: .leading, spacing: 18) {
                // 3.3: adding a game sits beside the games, as a tile of their size.
                addTile
                ForEach(installedGames + windowsLibrary.executableURLs.map { ShelfItem.exe($0.path) }, id: \.self) { item in
                    VStack(spacing: 8) {
                        shelfTile(item)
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
        switch ext {
        case "xiso": importConsoleGame(url, console: .xbox)
        case "xex", "zar": importConsoleGame(url, console: .xbox360)
        case "iso":
            // 3.3: the disc says its console (default.xbe or default.xex); asked only
            // when it says neither.
            if let console = ConsoleGames.detect(url) { importConsoleGame(url, console: console) } else { pendingDiscImage = url }
        case "zip", "7z":
            // A game in a .zip or .7z: its console from the file inside, or asked for an .iso.
            do {
                let inside = try ConsoleGames.consoleInside(url)
                defer { if let cleanup = inside.cleanup { try? FileManager.default.removeItem(at: cleanup) } }
                if let console = inside.console { importConsoleGame(inside.file, console: console) } else { pendingDiscImage = url }
            } catch {
                installMessage = error.localizedDescription
                isShowingInstallResult = true
            }
        default: return false
        }
        return true
    }

    private func importConsoleGame(_ url: URL, console: GameConsole) {
        do { try consoleGames.importGame(from: url, console: console) }
        catch {
            installMessage = error.localizedDescription
            isShowingInstallResult = true
        }
    }

    private var tileColumns: [GridItem] {
        [GridItem(.adaptive(minimum: shelfTileWidth + 22, maximum: shelfTileWidth + 60), spacing: isCompact ? 12 : 18)]
    }

    private func tileCaption(_ text: String) -> some View {
        Text(text)
            .font(.caption.weight(.medium))
            .foregroundColor(textColor)
            .lineLimit(2, reservesSpace: true)
            .multilineTextAlignment(.center)
            .frame(maxWidth: shelfTileWidth + 22)
    }

    /// A tile like the games', with a plus: Windows programs and console games.
    private var addTile: some View {
        VStack(spacing: 8) {
            Button { isExecutablePickerPresented = true } label: {
                ZStack {
                    LinearGradient(colors: [panelColor.opacity(0.85), panelColor], startPoint: .top, endPoint: .bottom)
                    Image(systemName: "plus")
                        .font(.system(size: shelfTileWidth * 0.36, weight: .semibold))
                        .foregroundColor(textColor)
                }
                .frame(width: shelfTileWidth, height: shelfTileHeight)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(lineColor.opacity(0.7), style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
            }
            .buttonStyle(ShelfPressStyle())
            .accessibilityLabel(tr("Add a game"))
            Text(tr(".exe and ROMs"))
                .font(.caption2.weight(.medium))
                .foregroundColor(faintText)
                .lineLimit(2, reservesSpace: true)
                .multilineTextAlignment(.center)
                .frame(maxWidth: shelfTileWidth + 22)
        }
    }

    private func consoleTile(_ game: ConsoleGame) -> some View {
        VStack(spacing: 8) {
            Button { launchConsoleGame(game) } label: {
                ZStack(alignment: .bottom) {
                    if let cover = game.cover {
                        GOGArtworkView(urls: [cover], fallbackColor: panelColor, fill: true)
                    } else {
                    LinearGradient(colors: game.console == .xbox
                                   ? [Color(red: 0.10, green: 0.32, blue: 0.12), Color(red: 0.04, green: 0.12, blue: 0.05)]
                                   : [Color(red: 0.36, green: 0.62, blue: 0.10), Color(red: 0.08, green: 0.20, blue: 0.04)],
                                   startPoint: .top, endPoint: .bottom)
                    Image(systemName: "gamecontroller.fill")
                        .font(.system(size: shelfTileWidth * 0.34))
                        .foregroundColor(.white.opacity(0.9))
                        .frame(maxHeight: .infinity)
                    Text(game.console.title)
                        .font(.system(size: 9, weight: .bold))
                        .foregroundColor(.white)
                        .padding(.bottom, 6)
                    }
                }
                .frame(width: shelfTileWidth, height: shelfTileHeight)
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
