// ConsoleBIOSSettingsView.swift
// 3.3: Settings › Consoles › BIOS. Each console's own system files, which iDeck cannot
// provide, are added here once; its emulator finds them when a game starts.
// 3.3.1: one Install BIOS button. Several files, or a .zip or .7z with them, are
// picked at once and each is recognised; the rows only say what is installed.

import SwiftUI
import UniformTypeIdentifiers

struct ConsoleBIOSSettingsView: View {
    @ObservedObject private var consoles = ConsoleGames.shared
    @State private var picking = false
    @State private var message: String?
    @State private var failed = false
    @State private var refresh = 0

    var body: some View {
        Form {
            Section {
                ForEach(ConsoleGames.XboxFile.allCases, id: \.self) { file in
                    let present = FileManager.default.fileExists(atPath: file.url.path)
                    LabeledContent(tr(file.title)) {
                        Text(present ? tr("Installed") : tr("Missing"))
                            .foregroundColor(present ? .green : .secondary)
                    }
                    .id("\(file.rawValue)-\(refresh)")
                }
                Button {
                    picking = true
                } label: {
                    Label(consoles.missingXboxFiles.isEmpty ? tr("Replace BIOS") : tr("Install BIOS"),
                          systemImage: "square.and.arrow.down")
                }
                .disabled(consoles.importing != nil)
            } header: {
                Text("Xbox")
            } footer: {
                Text(tr("Pick the files together, or a .zip or .7z with them: iDeck recognises each one."))
            }
            Section {
                LabeledContent("BIOS", value: tr("Included"))
            } header: {
                Text("Xbox 360")
            }
            if let name = consoles.importing {
                Section { HStack { ProgressView(); Text(tr("Importing %@...", name)) } }
            }
            if let message {
                Section { Text(message).foregroundColor(failed ? .red : .green) }
            }
        }
        .navigationTitle("BIOS")
        .fileImporter(isPresented: $picking, allowedContentTypes: [.data], allowsMultipleSelection: true) { result in
            guard case .success(let urls) = result, !urls.isEmpty else { return }
            Task { @MainActor in
                do {
                    let installed = try await consoles.installXboxFiles(from: urls)
                    failed = false
                    message = tr("Installed: %@", installed.map { tr($0.title) }.joined(separator: ", "))
                } catch {
                    failed = true
                    message = error.localizedDescription
                }
                refresh += 1
            }
        }
    }
}
