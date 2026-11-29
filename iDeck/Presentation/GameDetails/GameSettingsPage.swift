// GameSettingsPage.swift
// iDeck 3.1: a game's settings and achievements, each on its own page inside the
// game's details.

import SwiftUI

/// The back button at the top left of a page pushed inside a game's details.
struct GameDetailsBackButton: ToolbarContent {
    let dismiss: DismissAction

    var body: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button { dismiss() } label: {
                Label(tr("Back"), systemImage: "chevron.left")
                    .labelStyle(.titleAndIcon)
            }
        }
    }
}

/// "Game settings" on a game's details: compatibility, performance, launch arguments,
/// controls, graphics and display, then the game's language and what its store adds
/// (version, update, repair, optional content).
struct GameSettingsPage<StoreSettings: View>: View {
    @Binding var profile: WindowsGameProfile
    let profileID: String
    var languages: [String]? = nil
    var audioLanguages: Set<String> = []
    var subtitleLanguages: Set<String> = []
    var onLanguageChosen: ((String?) -> Void)? = nil
    @ViewBuilder var storeSettings: StoreSettings
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                WindowsGameProfileForm(profile: $profile)
                if GameLanguage.showsChoice(profileID) {
                    GameLanguageCard(profileID: profileID, available: languages ?? GameLanguage.known(profileID),
                                     audio: audioLanguages, subtitles: subtitleLanguages,
                                     onChosen: onLanguageChosen)
                }
                storeSettings
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(22)
        }
        .background(Color.black.ignoresSafeArea())
        .navigationTitle(tr("Game settings"))
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar { GameDetailsBackButton(dismiss: dismiss) }
    }
}

/// "Achievements" on a game's details. Steam's come from its public store data; the
/// other stores do not give iDeck their achievement lists yet.
struct GameTrophiesPage: View {
    let store: GameStore
    let steamAppID: UInt32?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                if let steamAppID {
                    SteamAchievementsCard(appID: steamAppID, showsEmpty: true)
                } else {
                    DetailCard(title: tr("Achievements")) {
                        DetailRow(title: tr("This store does not share its achievements with iDeck yet."),
                                  showsDivider: false) { EmptyView() }
                    }
                }
            }
            // The full width: an empty column left a black stripe in the middle of the sheet.
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(22)
        }
        .background(Color.black.ignoresSafeArea())
        .navigationTitle(tr("Achievements"))
        .navigationBarTitleDisplayMode(.inline)
        .navigationBarBackButtonHidden(true)
        .toolbar { GameDetailsBackButton(dismiss: dismiss) }
    }
}

/// The two buttons of a game's details that open its pages.
struct GameDetailsPageLinks<StoreSettings: View>: View {
    @Binding var profile: WindowsGameProfile
    let profileID: String
    let store: GameStore
    var steamAppID: UInt32? = nil
    var languages: [String]? = nil
    var audioLanguages: Set<String> = []
    var subtitleLanguages: Set<String> = []
    var onLanguageChosen: ((String?) -> Void)? = nil
    var showsAchievements = true
    @ViewBuilder var storeSettings: StoreSettings

    var body: some View {
        DetailCard(title: tr("Game")) {
            NavigationLink {
                GameSettingsPage(profile: $profile, profileID: profileID, languages: languages,
                                 audioLanguages: audioLanguages, subtitleLanguages: subtitleLanguages,
                                 onLanguageChosen: onLanguageChosen) { storeSettings }
            } label: {
                pageRow(tr("Game settings"), icon: "gearshape.fill", color: .gray, divider: showsAchievements)
            }
            if showsAchievements {
                NavigationLink {
                    GameTrophiesPage(store: store, steamAppID: steamAppID)
                } label: {
                    pageRow(tr("Achievements"), icon: "trophy.fill", color: .yellow, divider: false)
                }
            }
        }
    }

    private func pageRow(_ title: String, icon: String, color: Color, divider: Bool = true) -> some View {
        DetailRow(title: title, showsDivider: divider, icon: icon, iconColor: color) {
            Image(systemName: "chevron.right").foregroundColor(.gray)
        }
        .contentShape(Rectangle())
    }
}
