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
            sidebarRow(title: tr("Home"), symbol: "house.fill",
                       selected: !isUpdatesPresented && librarySection == .installed) {
                withAnimation(.easeInOut(duration: 0.18)) {
                    isUpdatesPresented = false
                    librarySection = .installed
                }
            }
            // The stores' symbols under Home: each opens that store's page.
            ForEach([GameStore.steam, .gog, .epic, .ea], id: \.self) { store in
                storeRow(store)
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

    private func storeRow(_ store: GameStore) -> some View {
        let selected = !isUpdatesPresented && librarySection == .stores
            && { if case .store(let current) = currentShelf { return current == store } else { return false } }()
        return Button {
            withAnimation(.easeInOut(duration: 0.18)) {
                isUpdatesPresented = false
                librarySection = .stores
                shelf = .store(store)
            }
        } label: {
            Image(storeAsset(store))
                .renderingMode(store == .steam || store == .ea || store == .ubisoft ? .original : .template)
                .resizable()
                .scaledToFit()
                .foregroundColor(selected ? textColor : faintText)
                .opacity(selected ? 1 : 0.8)
                .padding(10)
                .frame(maxWidth: .infinity, minHeight: 44, maxHeight: 44)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(selected ? lineColor : Color.clear))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(shelfTitle(.store(store)))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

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
            // The stores are chosen in the sidebar, under Home.
            shelfContent
                .onChange(of: shelf) { _, item in
                    if case .store(let store) = item { lastStore = ShelfItem.storeKey(store) }
                }
        case .installed:
            installedPage
        }
    }

    /// Store games installed or installing, from every store.
    var installedGames: [ShelfItem] {
        shelfGames.filter { if case .exe = $0 { return false } else { return true } }
    }

    private var installedPage: some View {
        LazyVGrid(columns: tileColumns, alignment: .leading, spacing: 18) {
            ForEach(windowsItems, id: \.self) { item in
                VStack(spacing: 8) {
                    shelfTile(item, large: true)
                    tileCaption(shelfTitle(item))
                }
            }
        }
    }

    private var windowsItems: [ShelfItem] {
        installedGames + windowsLibrary.executableURLs.map { ShelfItem.exe($0.path) }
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
}
