// External and cloud-provider folders selected through the iOS Files app.

import Foundation
import SwiftUI

struct ExternalDrivesSettingsView: View {
    @ObservedObject private var drives = ExternalDrives.shared
    @State private var isPickerPresented = false

    var body: some View {
        Form {
            Section {
                if drives.folders.isEmpty {
                    Text(tr("No storage locations"))
                        .foregroundStyle(.secondary)
                }
                ForEach(drives.folders) { folder in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Label("\(folder.letter.uppercased()):  \(folder.name)", systemImage: "externaldrive")
                            Spacer()
                            Text(drives.mounted[folder.id] != nil ? tr("Connected") : tr("Not connected"))
                                .font(.caption)
                                .foregroundStyle(drives.mounted[folder.id] != nil ? .green : .secondary)
                        }
                        Toggle(tr("Install new games here"), isOn: Binding(
                            get: { folder.receivesInstalls },
                            set: { drives.setReceivesInstalls(folder, $0) }))
                            .font(.subheadline)
                    }
                    .swipeActions {
                        Button(tr("Remove"), role: .destructive) { drives.remove(folder) }
                    }
                }
                Button {
                    isPickerPresented = true
                } label: {
                    Label(tr("Add folder from Files"), systemImage: "folder.badge.plus")
                }
            } footer: {
                Text(tr("Choose a folder from Files. iCloud Drive, Google Drive, OneDrive and Dropbox can be used when their Files providers are enabled. iOS and each provider control local caching and upload timing; remote-only storage and partial reads are not guaranteed. Removing a location here keeps its files."))
            }
            if let error = drives.lastError {
                Section {
                    Text(error).foregroundStyle(.orange)
                }
            }
        }
        .navigationTitle(tr("Cloud storage and external drives"))
        .fileImporter(isPresented: $isPickerPresented, allowedContentTypes: [.folder]) { result in
            if case .success(let url) = result { drives.add(url) }
        }
    }
}