import SwiftUI

enum WorkspaceTab: Hashable {
    case library
    case stores
    case settings
}

private struct BottomNavigationGlass: ViewModifier {
    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.glassEffect(.regular, in: Capsule())
        } else {
            content.background(.ultraThinMaterial, in: Capsule())
        }
    }
}

extension WindowsWorkspaceView {
    var bottomNavigationBar: some View {
        HStack(spacing: 5) {
            workspaceTabButton(.library, title: tr("Library"), symbol: "books.vertical.fill")
            workspaceTabButton(.stores, title: tr("Stores"), symbol: "storefront.fill")
            workspaceTabButton(.settings, title: tr("Settings"), symbol: "gearshape.fill")
        }
        .padding(7)
        .modifier(BottomNavigationGlass())
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.16), lineWidth: 1))
        .shadow(color: .black.opacity(0.35), radius: 18, y: 7)
        .frame(maxWidth: 460)
        .padding(.horizontal, 18)
        .padding(.bottom, 7)
        .frame(maxWidth: .infinity)
    }

    private func workspaceTabButton(_ tab: WorkspaceTab, title: String, symbol: String) -> some View {
        let selected = selectedTab == tab
        return Button {
            withAnimation(.spring(response: 0.28, dampingFraction: 0.82)) {
                selectedTab = tab
                if tab == .stores {
                    if case .store = shelf {
                        // Keep the store already selected by the user.
                    } else {
                        shelf = .store(ShelfItem.savedStore)
                    }
                }
            }
            if tab == .settings {
                isSettingsPresented = true
            }
        } label: {
            VStack(spacing: 4) {
                Image(systemName: symbol)
                    .font(.system(size: 17, weight: .semibold))
                Text(title)
                    .font(.caption2.weight(.medium))
                    .lineLimit(1)
            }
            .foregroundStyle(selected ? Color.primary : Color.secondary)
            .frame(maxWidth: .infinity, minHeight: 53)
            .background {
                if selected {
                    Capsule().fill(Color.white.opacity(0.13))
                }
            }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    @ViewBuilder
    var sectionPage: some View {
        switch selectedTab {
        case .library:
            installedPage
        case .stores:
            storesPage
        case .settings:
            installedPage
        }
    }

    private var storesPage: some View {
        VStack(alignment: .leading, spacing: 18) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach([GameStore.steam, .gog, .epic, .ea, .ubisoft], id: \.self) { store in
                        storeButton(store)
                    }
                }
                .padding(.vertical, 2)
            }
            shelfContent
                .onChange(of: shelf) { _, item in
                    if case .store(let store) = item {
                        lastStore = ShelfItem.storeKey(store)
                    }
                }
        }
    }

    private func storeButton(_ store: GameStore) -> some View {
        let selected = selectedStore == store
        return Button {
            withAnimation(.easeInOut(duration: 0.18)) {
                shelf = .store(store)
            }
        } label: {
            VStack(spacing: 6) {
                Image(storeAsset(store))
                    .renderingMode(store == .steam || store == .ea || store == .ubisoft ? .original : .template)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 25, height: 25)
                Text(tr(shelfTitle(.store(store))))
                    .font(.caption2.weight(.medium))
                    .lineLimit(1)
            }
            .foregroundStyle(selected ? Color.primary : Color.secondary)
            .frame(minWidth: 67, minHeight: 64)
            .padding(.horizontal, 7)
            .background(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .fill(selected ? lineColor : panelColor)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 13, style: .continuous)
                    .strokeBorder(selected ? Color.white.opacity(0.18) : lineColor, lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(shelfTitle(.store(store)))
        .accessibilityAddTraits(selected ? .isSelected : [])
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
        [GridItem(.adaptive(minimum: installedTileWidth + 22, maximum: installedTileWidth + 60),
                  spacing: isCompact ? 12 : 18)]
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
