// Library: top bar, Steam sign-in button and the all-stores list.
// Split from MainView.swift (iDeck 3.0 architecture).

import SwiftUI

extension WindowsWorkspaceView {

    var topBar: some View {
        HStack(spacing: 12) {
            Text("iDeck")
                .font(.system(size: 24, weight: .bold, design: .rounded))
                .tracking(-0.5)
                .foregroundColor(.white)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
            HStack(spacing: 6) {
                Circle()
                    .fill(coordinator.isJITEnabled ? Color.green : Color.orange)
                    .frame(width: 7, height: 7)
                Text(coordinator.isJITEnabled ? tr("JIT active") : tr("JIT off"))
                    .font(.subheadline.weight(.medium))
                    .foregroundColor(.white)
            }
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
            Button { isSettingsPresented = true } label: {
                Image(systemName: "gearshape.fill")
                    .font(.title3)
                    .foregroundColor(.white)
                    .frame(width: 42, height: 42)
                    .background(panelColor)
                    .overlay(RoundedRectangle(cornerRadius: 9).stroke(lineColor, lineWidth: 1))
                    .clipShape(RoundedRectangle(cornerRadius: 9))
            }
            .accessibilityLabel(tr("Settings"))
        }
        .padding(.horizontal, isCompact ? 14 : 24)
        .padding(.vertical, 10)
        .background(Color.black)
        .overlay(alignment: .bottom) { lineColor.frame(height: 1) }
    }

    /// One game in the combined library, from whichever store owns it.
    enum MixedLibraryEntry: Identifiable {
        case steam(SteamAppInfo)
        case gog(GOGGame)
        case epic(EpicOwnedGame)
        case ea(EAOwnedGame)
        case ubisoft(UbisoftGame)

        var id: String {
            switch self {
            case .steam(let game): return "steam:\(game.appID)"
            case .gog(let game): return "gog:\(game.id)"
            case .epic(let game): return "epic:\(game.id)"
            case .ea(let game): return "ea:\(game.id)"
            case .ubisoft(let game): return "ubisoft:\(game.id)"
            }
        }

        var title: String {
            switch self {
            case .steam(let game): return game.name
            case .gog(let game): return game.title
            case .epic(let game): return game.title
            case .ea(let game): return game.title
            case .ubisoft(let game): return game.title
            }
        }
    }

    private var mixedLibraryCount: Int {
        (coordinator.isSteamConnected ? steamLibrary.games.count : 0) +
        (gogLibrary.isSignedIn ? gogLibrary.games.count : 0) +
        (epicLibrary.signedIn ? epicLibrary.owned.count : 0) +
        (eaLibrary.signedIn ? eaLibrary.owned.count : 0)
    }

    var mixedLibraryLoading: Bool {
        (coordinator.isSteamConnected && steamLibrary.isLoading) ||
        (gogLibrary.isSignedIn && gogLibrary.isLoading) ||
        (epicLibrary.signedIn && epicLibrary.refreshing) ||
        (eaLibrary.signedIn && eaLibrary.refreshing)
    }

    /// Libraries › reload: Steam, GOG and Epic Games lists and what is installed.
    func refreshAllLibraries() {
        reloadInstalledGames()
        if coordinator.isSteamConnected { Task { await steamLibrary.refresh(force: true) } }
        if gogLibrary.isSignedIn { Task { await gogLibrary.refresh() } }
        if epicLibrary.signedIn { Task { await epicLibrary.refreshLibrary() } }
        if eaLibrary.signedIn { Task { await eaLibrary.refreshLibrary() } }
        if ubisoftClientInstalled || ubisoftSignedIn { ubisoftLibrary.refresh() }
    }
}
