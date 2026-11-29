// ConsoleBIOSSettingsView.swift
// 3.3: Settings › Console BIOS. Each console's own system files, which iDeck cannot
// provide, are added here once; its emulator finds them when a game starts.

import SwiftUI
import UniformTypeIdentifiers

struct ConsoleBIOSSettingsView: View {
    @ObservedObject private var consoles = ConsoleGames.shared
    @State private var importing: ConsoleGames.XboxFile?
    @State private var message: String?
    @State private var refresh = 0

    var body: some View {
        Form {
            Section {
                ForEach(ConsoleGames.XboxFile.allCases, id: \.self) { file in
                    Button { importing = file } label: {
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
            } footer: {
                Text(tr("xemu needs your Xbox's MCPX boot ROM, its BIOS and a hard disk image. iDeck cannot provide them."))
            }
            Section {
                LabeledContent(tr("BIOS"), value: tr("Not needed"))
            } header: {
                Text("Xbox 360")
            } footer: {
                Text(tr("Xenia Canary runs Xbox 360 games without the console's system files."))
            }
            if let message {
                Section { Text(message).foregroundColor(.red) }
            }
        }
        .navigationTitle(tr("Console BIOS"))
        .fileImporter(isPresented: Binding(get: { importing != nil }, set: { if !$0 { importing = nil } }),
                      allowedContentTypes: [.data], allowsMultipleSelection: false) { result in
            guard let file = importing else { return }
            importing = nil
            guard case .success(let urls) = result, let url = urls.first else { return }
            do {
                try consoles.importXboxFile(from: url, as: file)
                message = nil
            } catch {
                message = error.localizedDescription
            }
            refresh += 1
        }
    }
}
