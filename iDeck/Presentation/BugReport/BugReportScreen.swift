// BugReportScreen.swift
// Split from BugReportView.swift (iDeck 3.0 architecture).

import SwiftUI

/// Bugs & logs: what iDeck found, and two actions on the logs, copy them all or
/// delete them all. The logs themselves are not shown.
struct BugReportView: View {
    @StateObject private var model = BugReportModel()
    @State private var showClearConfirmation = false

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                summaryCard
                if let finding = model.wineFinding {
                    Label(tr(finding), systemImage: "stethoscope")
                        .font(.subheadline)
                        .foregroundStyle(.orange)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .settingsCard()
                }
                Button { model.copyAllLogs() } label: {
                    actionCard(tr("Copy all logs"), icon: "doc.on.doc.fill", colors: [.blue, .indigo])
                }
                .disabled(model.isCopying || !model.hasLogs)
                Button { showClearConfirmation = true } label: {
                    actionCard(tr("Delete all logs"), icon: "trash.fill", colors: [.red, .pink])
                }
                Text(tr("Logs never include passwords, account names, email addresses or IP addresses."))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .buttonStyle(.plain)
            .frame(maxWidth: 620)
            .padding(20)
            .frame(maxWidth: .infinity)
        }
        .background(SettingsBackground())
        // On the scroll view, not next to the notice alert below: two .alert
        // modifiers on one view show only one of them.
        .alert(tr("Delete all logs?"), isPresented: $showClearConfirmation) {
            Button(tr("Delete all logs"), role: .destructive) { model.clearLogs() }
            Button(tr("Cancel"), role: .cancel) { }
        } message: {
            Text(tr("The Wine and iDeck logs, the last failed launch's log, benchmark reports and every game's session log are deleted. This cannot be undone; games and settings are not changed."))
        }
        .navigationTitle(tr("Bugs & logs"))
        .navigationBarTitleDisplayMode(.inline)
        .task {
            // New errors may be written by Wine after the screen opens.
            // Rescan only while Bugs & logs is visible; cancellation stops
            // polling when the user leaves this page.
            await model.scan(force: true)
            while !Task.isCancelled {
                do { try await Task.sleep(nanoseconds: 5_000_000_000) }
                catch { break }
                guard !Task.isCancelled else { break }
                await model.scan()
            }
        }
        .alert(model.notice ?? "", isPresented: Binding(
            get: { model.notice != nil }, set: { if !$0 { model.notice = nil } })) {
            Button(tr("OK"), role: .cancel) {}
        }
    }

    private var summaryCard: some View {
        let count = model.issues.count
        let tint: Color = model.isScanning && count == 0 ? .blue : (count == 0 ? .green : .orange)
        return VStack(spacing: 10) {
            Image(systemName: count == 0 ? "checkmark.seal.fill" : "ladybug.fill")
                .font(.system(size: 30, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 68, height: 68)
                .background(tint.gradient, in: Circle())
                .shadow(color: tint.opacity(0.45), radius: 14, y: 6)
            if model.isScanning && count == 0 {
                Text(tr("Reading logs...")).font(.headline)
            } else {
                Text(count == 0 ? tr("No bugs found in the logs.") : tr("%d problem(s) found", count))
                    .font(.headline)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
        .settingsCard()
    }

    private func actionCard(_ title: String, icon: String, colors: [Color]) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon)
            Text(title)
        }
        .font(.headline)
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity, minHeight: 56)
        .background(LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing),
                    in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}
