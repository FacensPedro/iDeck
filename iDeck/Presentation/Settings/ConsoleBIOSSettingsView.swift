// ConsoleBIOSSettingsView.swift
// 3.3: Settings › Consoles › BIOS. Each console's own system files, which iDeck cannot
// provide, are added here once; its emulator finds them when a game starts.

import SwiftUI
import UniformTypeIdentifiers

struct ConsoleBIOSSettingsView: View {
    @ObservedObject private var consoles = ConsoleGames.shared
    @State private var importing: ConsoleGames.XboxFile?
    /// The file being picked, kept apart from `importing`: the picker sets its
    /// presentation to false (clearing `importing`) before its result arrives, and
    /// the picked file was then dropped without a word (3.3.1).
    @State private var target: ConsoleGames.XboxFile?
    @State private var message: String?
    @State private var refresh = 0

    var body: some View {
        Form {
            Section {
                ForEach(ConsoleGames.XboxFile.allCases, id: \.self) { file in
                    Button { target = file; importing = file } label: {
                        HStack {
                            Text(tr(file.title)).foregroundColor(.primary)
                            Spacer()
                            let present = FileManager.default.fileExists(atPath: file.url.path)
                            Text(present ? tr("Added") : tr("Missing"))
                                .foregroundColor(present ? .green : .secondary)
                            Image(systemName: present ? "checkmark.circle.fill" : "plus.circle")
                                .foregroundColor(present ? .green : .accentColor)
                        }
                    }
                    .id("\(file.rawValue)-\(refresh)")
                }
            } header: {
                Text("Xbox")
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
                Section { Text(message).foregroundColor(.red) }
            }
        }
        .navigationTitle("BIOS")
        .fileImporter(isPresented: Binding(get: { importing != nil }, set: { if !$0 { importing = nil } }),
                      allowedContentTypes: [.data], allowsMultipleSelection: false) { result in
            guard let file = target else { return }
            target = nil
            importing = nil
            guard case .success(let urls) = result, let url = urls.first else { return }
            Task { @MainActor in
                do {
                    try await consoles.importXboxFile(from: url, as: file)
                    message = nil
                } catch {
                    message = error.localizedDescription
                }
                refresh += 1
            }
        }
    }
}
