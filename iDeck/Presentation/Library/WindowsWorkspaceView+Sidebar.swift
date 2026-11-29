// WindowsWorkspaceView+Sidebar.swift
// 3.3: the library's sidebar (iDeck at the top, three tabs, Settings at the bottom)
// and the page each tab shows.

import SwiftUI

/// The sidebar's tabs. Settings is not a tab: it opens its own sheet.
enum LibrarySection: String, CaseIterable {
    case installed, installExe, stores

    var title: String {
        switch self {
        case .installed: return "Installed games"
        case .installExe: return "Install .exe"
        case .stores: return "Stores"
        }
    }

    var symbol: String {
        switch self {
        case .installed: return "square.stack.3d.down.right.fill"
        case .installExe: return "plus.app.fill"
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
            VStack(spacing: 4) {
                if !collapsed {
                    Text("iDeck")
                        .font(.system(size: 22, weight: .bold, design: .rounded))
                        .tracking(-0.5)
                        .foregroundColor(.white)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                        .accessibilityAddTraits(.isHeader)
                }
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
            HStack(spacing: 6) {
                Circle()
                    .fill(coordinator.isJITEnabled ? Color.green : Color.orange)
                    .frame(width: 7, height: 7)
            }
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.bottom, 6)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(coordinator.isJITEnabled ? tr("JIT active") : tr("JIT off"))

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
        case .installExe:
            installExePage
        }
    }

    /// Store games installed or installing, from every store.
    var installedGames: [ShelfItem] {
        shelfGames.filter { if case .exe = $0 { return false } else { return true } }
    }

    private var installedPage: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(tr("Installed games")).font(.title2.weight(.bold)).foregroundColor(textColor)
            if installedGames.isEmpty {
                sectionEmpty(symbol: "square.stack.3d.down.right",
                             text: tr("No games installed yet. Open Stores to install one."))
            } else {
                tileGrid(installedGames)
            }
        }
    }

    private var installExePage: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(tr("Install .exe")).font(.title2.weight(.bold)).foregroundColor(textColor)
            Button { isExecutablePickerPresented = true } label: {
                HStack(spacing: 14) {
                    Image(systemName: "doc.badge.plus")
                        .font(.system(size: 26, weight: .semibold))
                    VStack(alignment: .leading, spacing: 3) {
                        Text(tr("Choose a .exe or .msi"))
                            .font(.headline)
                        Text(tr("Installers and Windows programs from Files. Visual C++ and .NET are set up when they need them."))
                            .font(.subheadline)
                            .foregroundColor(faintText)
                            .multilineTextAlignment(.leading)
                    }
                    Spacer(minLength: 0)
                }
                .foregroundColor(textColor)
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(panelColor)
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(lineColor, lineWidth: 1))
                .clipShape(RoundedRectangle(cornerRadius: 12))
            }
            .buttonStyle(.plain)
            let programs = windowsLibrary.executableURLs.map { ShelfItem.exe($0.path) }
            if !programs.isEmpty {
                Text(tr("Windows programs").uppercased())
                    .font(.system(size: 11, weight: .semibold))
                    .tracking(0.8)
                    .foregroundColor(faintText)
                tileGrid(programs)
            }
        }
    }

    private func tileGrid(_ items: [ShelfItem]) -> some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: shelfTileWidth + 22, maximum: shelfTileWidth + 60),
                                     spacing: isCompact ? 12 : 18)],
                  alignment: .leading, spacing: 18) {
            ForEach(items, id: \.self) { item in
                VStack(spacing: 8) {
                    shelfTile(item)
                    Text(shelfTitle(item))
                        .font(.caption.weight(.medium))
                        .foregroundColor(textColor)
                        .lineLimit(2, reservesSpace: true)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: shelfTileWidth + 22)
                }
            }
        }
    }

    private func sectionEmpty(symbol: String, text: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 30)).foregroundColor(faintText)
            Text(text).font(.subheadline).foregroundColor(faintText).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 40)
    }
}
