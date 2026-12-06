// SPDX-License-Identifier: GPL-3.0-or-later
// The JIT menu, ported from Madeira's JITSetup.swift (github.com/willfaust/madeira)
// with Hedgehog added as a method of its own.
// Madeira Converter Exception: see LICENSE-EXCEPTION.md

import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// How iDeck turns JIT on. The raw values are what UserDefaults keeps
/// (SystemCoordinator.jitMethodKey).
enum JITMethod: String, CaseIterable, Identifiable {
    case automatic
    case stikDebug = "stikdebug"
    case hedgehog
    case builtIn

    var id: String { rawValue }

    var title: String {
        switch self {
        case .automatic: return tr("Automatic")
        case .stikDebug: return "StikDebug"
        case .hedgehog: return "Hedgehog"
        case .builtIn: return tr("Built-in StikJIT")
        }
    }

    /// The URL schemes of the JIT app this method hands over to. `stikjit` is
    /// StikDebug's older alias.
    var schemes: [String] {
        switch self {
        case .stikDebug: return ["stikdebug", "stikjit"]
        case .hedgehog: return ["hedgehog"]
        case .automatic, .builtIn: return []
        }
    }

    var isInstalled: Bool {
        schemes.contains { scheme in
            guard let url = URL(string: "\(scheme)://enable-jit") else { return false }
            return UIApplication.shared.canOpenURL(url)
        }
    }

    static var stored: JITMethod {
        UserDefaults.standard.string(forKey: SystemCoordinator.jitMethodKey)
            .flatMap(JITMethod.init(rawValue:)) ?? .automatic
    }

    /// The method a request uses: the stored choice, with Automatic resolved.
    static var current: JITMethod { stored.resolved }

    var resolved: JITMethod {
        guard self == .automatic else { return self }
        if JITMethod.hedgehog.isInstalled { return .hedgehog }
        if JITMethod.stikDebug.isInstalled { return .stikDebug }
        return .builtIn
    }

    static var automaticDescription: String {
        let method = JITMethod.automatic.resolved
        return method == .builtIn
            ? tr("Neither Hedgehog nor StikDebug was detected, so iDeck will use its built-in helper.")
            : tr("%@ is installed, so iDeck will open it directly.", method.title)
    }

    /// Before Hedgehog had its own entry, the "StikDebug" choice opened Hedgehog first
    /// when it was installed. Such a choice becomes "Hedgehog", once.
    static func migrateStoredChoice() {
        let defaults = UserDefaults.standard
        let flag = "jit.method.hedgehogChoice"
        guard !defaults.bool(forKey: flag) else { return }
        defaults.set(true, forKey: flag)
        if defaults.string(forKey: SystemCoordinator.jitMethodKey) == JITMethod.stikDebug.rawValue,
           JITMethod.hedgehog.isInstalled {
            defaults.set(JITMethod.hedgehog.rawValue, forKey: SystemCoordinator.jitMethodKey)
        }
    }
}

/// LocalDevVPN, which every method reaches the device through: open it to connect when
/// it is installed, otherwise its App Store page.
enum LocalDevVPN {
    static let appStore = URL(string: "https://apps.apple.com/us/app/localdevvpn/id6755608044")!
    /// `enable` connects the VPN; `scheme` has LocalDevVPN return to iDeck.
    static let connect = URL(string: "localdevvpn://enable?scheme=ideck")!
    static let pairingGuide = URL(string: "https://github.com/StikDebug/StikDebug-Guide/blob/main/pairing_file.md")!
    static let stikDebugDownload = URL(string: "https://github.com/StikDebug/StikDebug/releases/latest")!

    static var isInstalled: Bool { UIApplication.shared.canOpenURL(URL(string: "localdevvpn://")!) }
    static var actionTitle: String { isInstalled ? tr("Connect LocalDevVPN") : tr("Get LocalDevVPN") }

    static func open() {
        let installed = isInstalled
        AppLog.record("[jit] LocalDevVPN \(installed ? "connect" : "app-store")")
        UIApplication.shared.open(installed ? connect : appStore)
    }
}

/// "Check setup" and "Reset Developer Disk Image" of the built-in helper.
@MainActor
final class JITSetupModel: ObservableObject {
    @Published private(set) var busy = false
    @Published var status: String?
    @Published var error: String?
    @Published private(set) var txmPresent: Bool?

    func check(pairingFile: URL) {
        guard let pairing = try? Data(contentsOf: pairingFile), !pairing.isEmpty else {
            status = nil
            error = tr("Import a pairing file first.")
            return
        }
        send(.prepare(pairingData: pairing), progress: tr("Checking LocalDevVPN and the Developer Disk Image…"))
    }

    func resetDDI() {
        send(.resetDDI, progress: tr("Resetting the Developer Disk Image cache…"))
    }

    private func send(_ request: MadeiraJITRequest, progress: String) {
        busy = true
        error = nil
        status = progress
        IDeckBuiltInJIT.send(request) { [weak self] result in
            guard let self else { return }
            self.busy = false
            switch result {
            case .success(let response):
                self.txmPresent = response.txmPresent
                self.status = response.success ? response.message : nil
                self.error = response.success ? nil : Self.explain(response.message)
            case .failure(let failure):
                self.status = nil
                self.error = failure.localizedDescription
            }
        }
    }

    /// A connection problem gets its plain explanation; anything else is shown as it is.
    private static func explain(_ message: String) -> String {
        let text = message.lowercased()
        let unreachable = ["connectionrefused", "connection refused", "timedout", "timed out",
                           "networkunreachable", "network unreachable", "hostunreachable",
                           "host unreachable", "no route"]
        if unreachable.contains(where: text.contains) {
            return tr("iDeck couldn't reach this device. Connect LocalDevVPN, then try again.")
        }
        return message
    }
}

/// Settings › JIT › JIT setup.
struct JITSetupView: View {
    @ObservedObject var coordinator: SystemCoordinator
    @StateObject private var model = JITSetupModel()
    @ObservedObject private var pairing = OnDevicePairing.shared
    @AppStorage(SystemCoordinator.jitMethodKey) private var jitMethod = JITMethod.automatic.rawValue
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var importing = false
    /// Raised when iDeck comes back to the front, so installed apps are looked up again.
    @State private var refresh = 0

    private var stored: JITMethod { JITMethod(rawValue: jitMethod) ?? .automatic }

    var body: some View {
        let method = stored.resolved
        NavigationStack {
            Form {
                Section {
                    Picker(tr("Method"), selection: $jitMethod) {
                        ForEach(JITMethod.allCases) { Text($0.title).tag($0.rawValue) }
                    }
                    if stored == .automatic {
                        Text(JITMethod.automaticDescription).font(.caption).foregroundStyle(.secondary)
                    }
                    LabeledContent("Hedgehog", value: installed(.hedgehog))
                    LabeledContent("StikDebug", value: installed(.stikDebug))
                    LabeledContent(tr("Built-in helper"),
                                   value: IDeckBuiltInJIT.isAvailable ? tr("Available") : tr("Unavailable"))
                } header: {
                    Text(tr("JIT method"))
                } footer: {
                    Text(tr("Automatic uses Hedgehog or StikDebug when one is installed. iDeck does not silently change methods after a failure."))
                }
                if method == .builtIn {
                    builtInSections
                } else {
                    externalSection(method)
                }
                resultSections
            }
            .id(refresh)
            .navigationTitle(tr("JIT setup"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button(tr("Done")) { dismiss() } }
            }
        }
        .fileImporter(isPresented: $importing,
                      allowedContentTypes: [.propertyList, .xml, .json, .data]) { result in
            guard case .success(let url) = result else { return }
            coordinator.importPairingFile(at: url)
            model.status = trStatus(coordinator.currentStatus)
        }
        .onAppear {
            coordinator.jitRequestError = nil
            coordinator.refreshPairingFileState()
            coordinator.refreshJITStatus()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                refresh += 1
                coordinator.refreshJITStatus()
            }
        }
        .onChange(of: jitMethod) { _, _ in
            model.status = nil
            model.error = nil
            coordinator.jitMethodChanged()
        }
        .preferredColorScheme(.dark)
    }

    private func installed(_ method: JITMethod) -> String {
        method.isInstalled ? tr("Installed") : tr("Not detected")
    }

    @ViewBuilder
    private var builtInSections: some View {
        Section {
            LabeledContent(tr("Pairing"), value: coordinator.hasPairingFile ? tr("File imported") : tr("Not set up"))
            if OnDevicePairing.isSupported {
                Button {
                    model.status = nil
                    model.error = nil
                    pairing.start { try coordinator.storeOnDevicePairing($0) }
                } label: {
                    Label(coordinator.hasPairingFile ? tr("Pair again on this device") : tr("Pair on this device"),
                          systemImage: "iphone.radiowaves.left.and.right")
                }
                .disabled(pairing.active)
                OnDevicePairingPanel()
            } else {
                Text(tr("Pairing on this device needs iOS 27 or later."))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Button {
                pairing.cancel()
                importing = true
            } label: {
                Label(coordinator.hasPairingFile ? tr("Replace pairing file") : tr("Import pairing file"),
                      systemImage: "doc.badge.plus")
            }
            Link(destination: LocalDevVPN.pairingGuide) {
                Label(tr("How to create a pairing file"), systemImage: "questionmark.circle")
            }
            localDevVPNButton
        } header: {
            Text(tr("Built-in StikJIT"))
        } footer: {
            Text(tr("Built-in StikJIT needs a pairing (made on this device or imported) and an active LocalDevVPN connection."))
        }
        Section {
            Button {
                model.check(pairingFile: coordinator.pairingFileURL)
            } label: {
                Label(tr("Check setup"), systemImage: "stethoscope")
            }
            .disabled(model.busy || !coordinator.hasPairingFile)
            enableButton(tr("Enable JIT"))
                .disabled(model.busy || !coordinator.hasPairingFile)
            Button(role: .destructive) {
                model.resetDDI()
            } label: {
                Label(tr("Reset Developer Disk Image"), systemImage: "arrow.counterclockwise")
            }
            .disabled(model.busy)
        }
    }

    private func externalSection(_ method: JITMethod) -> some View {
        Section {
            if method.isInstalled {
                enableButton(tr("Enable JIT with %@", method.title))
            } else if method == .stikDebug {
                Link(destination: LocalDevVPN.stikDebugDownload) {
                    Label(tr("Install StikDebug"), systemImage: "arrow.down.app")
                }
            } else {
                Text(tr("Hedgehog was not detected. Install it on this device, then come back."))
                    .foregroundStyle(.orange)
            }
            localDevVPNButton
        } header: {
            Text(method.title)
        } footer: {
            Text(method == .hedgehog
                 ? tr("Hedgehog needs a pairing file and an active LocalDevVPN connection. iDeck sends its own script automatically, and Hedgehog returns to iDeck once attached.")
                 : tr("StikDebug needs a pairing file and an active LocalDevVPN connection. iDeck sends its own script automatically."))
        }
    }

    private func enableButton(_ title: String) -> some View {
        Button {
            model.status = nil
            model.error = nil
            coordinator.jitRequestError = nil
            coordinator.requestStikDebugJIT()
        } label: {
            Label(title, systemImage: "bolt.fill")
        }
    }

    private var localDevVPNButton: some View {
        Button {
            LocalDevVPN.open()
        } label: {
            Label(LocalDevVPN.actionTitle, systemImage: "network")
        }
    }

    @ViewBuilder
    private var resultSections: some View {
        if model.busy {
            Section {
                HStack(spacing: 12) {
                    ProgressView()
                    Text(model.status ?? "").foregroundStyle(.secondary)
                }
            }
        } else if let error = model.error ?? coordinator.jitRequestError {
            Section {
                Label(error, systemImage: "exclamationmark.circle.fill").foregroundStyle(.red)
            }
        } else if coordinator.isJITEnabled {
            Section {
                Label(tr("JIT detected"), systemImage: "checkmark.circle.fill").foregroundStyle(.green)
            }
        } else if let status = model.status {
            Section {
                Text(status).foregroundStyle(.secondary)
            }
        }
        if let txm = model.txmPresent {
            Section {
                LabeledContent("TXM/SPTM", value: txm ? tr("Present") : tr("Not present"))
            }
        }
    }
}
