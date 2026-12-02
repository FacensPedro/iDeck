// ConsoleBIOSSettingsView.swift
// 3.3: Settings › Consoles › BIOS. Each console's own system files, which iDeck cannot
// provide, are added here once; its emulator finds them when a game starts.
// One Install BIOS button: several files, or a .zip or .7z with them, are picked at
// once and each is recognised; the rows only say what is installed.

import SwiftUI
import UniformTypeIdentifiers

struct ConsoleBIOSSettingsView: View {
    @ObservedObject private var consoles = ConsoleGames.shared
    @State private var picking = false
    @State private var message: String?
    @State private var refresh = 0

    private typealias SystemFile = ConsoleGames.SystemFile

    var body: some View {
        Form {
            Section {
                Button {
                    picking = true
                } label: {
                    Label(tr("Install BIOS"), systemImage: "square.and.arrow.down")
                }
                .disabled(consoles.installingSystem != nil)
            } footer: {
                Text(tr("Pick the files together, or a .zip or .7z with them: iDeck recognises each one."))
            }
            consoleSection(.xbox)
            Section {
                LabeledContent("BIOS", value: tr("Included"))
            } header: {
                Text("Xbox 360")
            }
            if let name = consoles.installingSystem {
                Section { HStack { ProgressView(); Text(tr("Importing %@...", name)) } }
            }
            if let message {
                Section { Text(message).foregroundColor(.red) }
            }
        }
        .navigationTitle("BIOS")
        .fileImporter(isPresented: $picking, allowedContentTypes: [.data], allowsMultipleSelection: true) { result in
            guard case .success(let urls) = result, !urls.isEmpty else { return }
            Task { @MainActor in
                do {
                    // 3.3: the rows say what is installed; only a failure gets a line.
                    try await consoles.installSystemFiles(from: urls)
                    message = nil
                } catch {
                    message = error.localizedDescription
                }
                refresh += 1
            }
        }
    }

    private func consoleSection(_ console: GameConsole) -> some View {
        Section {
            ForEach(SystemFile.of(console), id: \.self) { status($0) }
        } header: {
            Text(console.title)
        }
    }

    private func status(_ file: SystemFile) -> some View {
        let present = file.isPresent
        return LabeledContent(tr(file.title)) {
            Text(present ? tr("Installed") : tr("Missing"))
                .foregroundColor(present ? .green : .secondary)
        }
        .id("\(file.rawValue)-\(refresh)")
    }
}
