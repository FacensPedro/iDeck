// ConsoleBIOSSettingsView.swift
// 3.3: Settings › Consoles › BIOS. Each console's own system files, which iDeck cannot
// provide, are added here once; its emulator finds them when a game starts.
// One Install BIOS button: several files, or a .zip or .7z with them, are picked at
// once and each is recognised (Xbox, PS1, PS2, PS3); the rows only say what is
// installed. The PS3 system software, which Sony publishes, downloads with a button.

import SwiftUI
import UniformTypeIdentifiers

struct ConsoleBIOSSettingsView: View {
    @ObservedObject private var consoles = ConsoleGames.shared
    @State private var picking = false
    @State private var message: String?
    @State private var failed = false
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
                .disabled(consoles.importing != nil)
            } footer: {
                Text(tr("Pick the files together, or a .zip or .7z with them: iDeck recognises each one."))
            }
            consoleSection(.xbox)
            Section {
                LabeledContent("BIOS", value: tr("Included"))
            } header: {
                Text("Xbox 360")
            }
            consoleSection(.ps1)
            consoleSection(.ps2)
            Section {
                // 3.3: only the download symbol, on the row, while the software is missing.
                LabeledContent(tr(SystemFile.ps3Firmware.title)) {
                    if SystemFile.ps3Firmware.isPresent {
                        Text(tr("Installed")).foregroundColor(.green)
                    } else {
                        Button {
                            Task { @MainActor in
                                do {
                                    try await consoles.downloadPS3Firmware()
                                    failed = false
                                    message = tr("Installed: %@", tr("System software"))
                                } catch {
                                    failed = true
                                    message = error.localizedDescription
                                }
                                refresh += 1
                            }
                        } label: {
                            Image(systemName: "arrow.down.circle")
                                .font(.title3)
                        }
                        .buttonStyle(.borderless)
                        .disabled(consoles.importing != nil)
                        .accessibilityLabel(tr("Download"))
                    }
                }
                .id("ps3-\(refresh)")
            } header: {
                Text("PlayStation 3")
            } footer: {
                Text(tr("The PlayStation 3 system software comes from Sony's update server. RPCS3 installs it the first time a PS3 game starts."))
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
                    let installed = try await consoles.installSystemFiles(from: urls)
                    failed = false
                    message = tr("Installed: %@", installed.map { $0.console.title + " " + tr($0.title) }.joined(separator: ", "))
                } catch {
                    failed = true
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
