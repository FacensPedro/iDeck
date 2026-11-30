// BugReportScreen.swift
// Split from BugReportView.swift (iDeck 3.0 architecture).

import SwiftUI
import QuickLook

struct BugReportView: View {
    @StateObject private var model = BugReportModel()
    @State private var expanded: Set<String> = []
    // Both groups start collapsed: the report opens as a short summary.
    @State private var bugsOpen = false
    @State private var jitOpen = false
    @State private var showClearConfirmation = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            List {
                if let finding = model.wineFinding {
                    Section(tr("Diagnosis")) {
                        Label(tr(finding), systemImage: "stethoscope")
                            .foregroundColor(.orange)
                    }
                }
                let jitIssues = model.issues.filter { $0.source == .jit }
                if !jitIssues.isEmpty {
                    Section {
                        if jitOpen { ForEach(jitIssues) { issue in issueRow(issue) } }
                    } header: {
                        Button { withAnimation { jitOpen.toggle() } } label: {
                            HStack {
                                Text(tr("JIT") + " (\(jitIssues.count))")
                                Spacer()
                                Image(systemName: "chevron.down").rotationEffect(.degrees(jitOpen ? 0 : -90))
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
                let gameIssues = model.issues.filter { $0.source != .jit }
                Section {
                    if model.isScanning && gameIssues.isEmpty {
                        HStack { ProgressView(); Text(tr("Reading logs...")).foregroundColor(.gray) }
                    } else if gameIssues.isEmpty {
                        Label(tr("No bugs found in the logs."), systemImage: "checkmark.seal")
                            .foregroundColor(.green)
                    } else if bugsOpen {
                        ForEach(gameIssues) { issue in issueRow(issue) }
                    }
                } header: {
                    // Show detected problems immediately. Users may collapse
                    // the section, but should never need to discover a hidden list.
                    Button {
                        withAnimation { bugsOpen.toggle() }
                    } label: {
                        HStack {
                            Text(tr("Bugs found") + (gameIssues.isEmpty ? "" : " (\(gameIssues.count))"))
                            Spacer()
                            if !gameIssues.isEmpty {
                                Image(systemName: "chevron.down").rotationEffect(.degrees(bugsOpen ? 0 : -90))
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
                // 3.3.1: the report first, then one row per log (what it is, its size and
                // time, copy and preview side by side), and clearing apart at the end.
                Section {
                    Button { model.copyAll() } label: {
                        actionLabel(tr("Copy bug report"), detail: tr("Every bug found, with the device and versions"),
                                    icon: "doc.on.doc.fill", tint: .accentColor)
                    }
                    .disabled(model.issues.isEmpty)
                    Button { model.previewReport() } label: {
                        actionLabel(tr("Preview bug report"), detail: tr("See it as it will be shared"),
                                    icon: "eye.fill", tint: .accentColor)
                    }
                    .disabled(model.issues.isEmpty)
                } header: {
                    Text(tr("Report"))
                }
                Section {
                    logRow(tr("Last Wine log"), icon: "terminal.fill", url: BugReportModel.wineLogURL,
                           available: model.hasWineLog, copy: { model.copyWineLog() },
                           preview: { model.previewLog(BugReportModel.wineLogURL, name: "Wine-log") })
                    logRow(tr("Wine log of the last failed launch"), icon: "exclamationmark.triangle.fill",
                           url: SystemCoordinator.failedWineLogURL, available: model.hasFailedWineLog,
                           copy: { model.copyFailedWineLog() },
                           preview: { model.previewLog(SystemCoordinator.failedWineLogURL, name: "Wine-log-failed-launch") })
                    logRow(tr("iDeck log"), icon: "list.bullet.rectangle.fill", url: AppLog.fileURL,
                           available: model.hasAppLog, copy: { model.copyLog(AppLog.fileURL) },
                           preview: { model.previewLog(AppLog.fileURL, name: "iDeck-log") })
                } header: {
                    Text(tr("Logs"))
                } footer: {
                    Text(tr("Logs never include passwords, account names, email addresses or IP addresses."))
                }
                Section {
                    // Always available: a log written after the last read, or one the
                    // download guard held, left this button greyed out as if empty.
                    Button(role: .destructive) { showClearConfirmation = true } label: {
                        actionLabel(tr("Clear logs"),
                                    detail: BugReportModel.clearableSize.map { tr("%@ of logs, game logs included", $0) }
                                        ?? tr("Wine, iDeck and game logs"),
                                    icon: "trash.fill", tint: .red)
                    }
                }
            }
            .scrollContentBackground(.hidden)
            // On the list, not next to the notice alert below: two .alert modifiers on
            // one view show only one of them, which left Clear logs doing nothing.
            // A centred alert over the whole Bugs & logs screen, not a popover on the button.
            .alert(tr("Clear diagnostic logs?"), isPresented: $showClearConfirmation) {
                Button(tr("Clear logs"), role: .destructive) { model.clearLogs() }
                Button(tr("Cancel"), role: .cancel) { }
            } message: {
                Text(tr("The Wine and iDeck logs, the last failed launch's log, benchmark reports and every game's session log are deleted. This cannot be undone; games and settings are not changed."))
            }
        }
        .quickLookPreview($model.previewURL)
        .navigationTitle(tr("Bugs & logs"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button { Task { await model.scan(force: true) } } label: { Image(systemName: "arrow.clockwise") }
                    .disabled(model.isScanning)
            }
        }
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

    /// A row's title with a line under it and a tinted symbol, as Settings shows them.
    private func actionLabel(_ title: String, detail: String, icon: String, tint: Color) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(.white)
                .frame(width: 30, height: 30)
                .background(tint, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).foregroundColor(tint == .red ? .red : .white)
                Text(detail).font(.caption).foregroundColor(.gray)
            }
        }
        .padding(.vertical, 2)
    }

    /// One log: name, size and time, then Copy and Preview.
    private func logRow(_ title: String, icon: String, url: URL?, available: Bool,
                        copy: @escaping () -> Void, preview: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .semibold))
                .foregroundColor(.white)
                .frame(width: 30, height: 30)
                .background(Color.gray.opacity(available ? 0.55 : 0.25), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).foregroundColor(available ? .white : .gray)
                Text(available ? (BugReportModel.details(url) ?? tr("Empty")) : tr("No log yet"))
                    .font(.caption).foregroundColor(.gray)
            }
            Spacer(minLength: 8)
            Button(action: preview) { Image(systemName: "eye") }
                .buttonStyle(.bordered)
                .accessibilityLabel(tr("Preview"))
            Button(action: copy) { Label(tr("Copy"), systemImage: "doc.on.doc").labelStyle(.titleAndIcon) }
                .buttonStyle(.borderedProminent)
        }
        .disabled(!available)
        .padding(.vertical, 2)
    }

    private func issueRow(_ issue: LogIssue) -> some View {
        let isOpen = expanded.contains(issue.id)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: issue.severity > 1 ? "xmark.octagon.fill" : "exclamationmark.triangle.fill")
                    .foregroundColor(issue.severity > 1 ? .red : .orange)
                Text(issue.source.rawValue)
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 6).padding(.vertical, 2)
                    .background(Color.white.opacity(0.12), in: Capsule())
                if issue.count > 1 {
                    Text("×\(issue.count)").font(.caption2).foregroundColor(.gray)
                }
                Spacer()
                Button { model.copy(issue) } label: { Image(systemName: "doc.on.doc") }
                    .buttonStyle(.borderless)
                    .accessibilityLabel(tr("Copy bug"))
            }
            Text(issue.line)
                .font(.system(.caption, design: .monospaced))
                .foregroundColor(.white)
                .lineLimit(isOpen ? nil : 2)
                .textSelection(.enabled)
        }
        .contentShape(Rectangle())
        .onTapGesture {
            if isOpen { expanded.remove(issue.id) } else { expanded.insert(issue.id) }
        }
    }
}
