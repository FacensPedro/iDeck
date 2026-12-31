// Settings: language and shared rows.
// Split from SettingsView.swift (iDeck 3.0 architecture).

import SwiftUI
import UserNotifications

extension SettingsView {
    var languagePicker: some View {
        HStack(spacing: 8) {
            SettingsRow(icon: "globe", color: .blue, title: tr("Language"))
            Picker(tr("Language"), selection: $appLanguage) {
                ForEach(AppLanguage.allCases) { language in
                    Text(language.displayName).tag(language.rawValue)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
        }
    }

    func settingsSection<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        Section(title) { content() }
    }

    func sensitivityRow(title: String, value: Binding<Double>) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            LabeledContent(title, value: String(format: "%.2fx", value.wrappedValue))
            Slider(value: value, in: 0.25...2.0, step: 0.05)
        }
    }

    /// Reads iDeck's notification permission; when refused, Download notifications
    /// is switched off and greyed out.
    func refreshNotificationPermission() async {
        let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        notificationsDenied = status == .denied
        // Only an allowed permission shows the switch on: "Don't Allow" or a prompt
        // that was dismissed showed it on before.
        if status != .authorized && status != .provisional && status != .ephemeral { downloadNotifications = false }
    }

    func toggleRow(title: String, isOn: Binding<Bool>) -> some View {
        Toggle(title, isOn: isOn)
    }
}
