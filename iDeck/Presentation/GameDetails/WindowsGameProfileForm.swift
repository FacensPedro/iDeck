// WindowsGameProfileForm.swift
// Split from MainView.swift (iDeck 3.0 architecture).

import SwiftUI

/// A game's settings, in the order of its settings page: compatibility, performance,
/// launch arguments, controls, graphics and display.
struct WindowsGameProfileForm: View {
    @Binding var profile: WindowsGameProfile

    private func library(_ id: String) -> Binding<Bool> {
        Binding(
            get: { profile.runtime.additionalLibraries.contains(id) },
            set: { on in
                profile.runtime.additionalLibraries.removeAll { $0 == id }
                if on { profile.runtime.additionalLibraries.append(id) }
            })
    }
    @ObservedObject private var input = InputManager.shared
    @AppStorage("controllerLeftSensitivity") private var leftSensitivity = 1.0
    @AppStorage("controllerRightSensitivity") private var rightSensitivity = 1.0
    @AppStorage("controllerDeadzone") private var deadzone = 0.10

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            DetailCard(title: tr("Compatibility")) {
                DetailToggleRow(title: tr("Use recommended settings"), isOn: $profile.useRecommended,
                                icon: "checkmark.seal.fill", iconColor: .green)
                DetailPickerRow(title: tr("Code checks"), selection: $profile.codeChecks,
                                choices: WindowsGameProfile.codeCheckModes,
                                icon: "checkmark.shield.fill", iconColor: .orange)
                DetailToggleRow(title: tr("Fix this game automatically"), isOn: $profile.automaticFixes,
                                icon: "wand.and.stars", iconColor: .purple)
                Text(tr("When the same supported failure happens twice, iDeck tries a matching fix and checks the next run. A fix is reverted if the same failure continues."))
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .padding(.horizontal, 14)
                DetailButtonRow(title: tr("Reset to Recommended"), systemImage: "arrow.counterclockwise",
                                showsDivider: false) {
                    GameRecommendations.applySwitches(for: profile.id, to: &profile)
                }
                DetailButtonRow(title: tr("Restore Default Profile"), systemImage: "arrow.uturn.backward",
                                showsDivider: false) {
                    let id = profile.id
                    let title = profile.title
                    let artwork = profile.artworkFilename
                    profile = WindowsGameProfile(id: id, title: title, artworkFilename: artwork)
                }
            }
            if WineLinuxSession.bundled {
                DetailCard(title: tr("Engine"), footer: tr("Wine Linux is experimental: 64-bit DirectX 11 games, with their own Windows folders and saves. Close iDeck before switching engines.")) {
                    DetailPickerRow(title: tr("Engine"), selection: $profile.runtime.engine,
                                    choices: WindowsGameRuntimeSettings.engineChoices, showsDivider: false,
                                    icon: "engine.combustion.fill", iconColor: .orange)
                }
            }
            DetailCard(title: tr("Performance")) {
                // 0: iDeck decides (every core the device gives the game), shown as Automatic.
                DetailPickerRow(title: tr("CPU cores"), selection: Binding(
                                    get: { profile.cpuCount == 0 ? tr("Automatic") : String(profile.cpuCount) },
                                    set: { profile.cpuCount = Int($0) ?? 0 }),
                                choices: WindowsGameProfile.cpuCounts.map { $0 == 0 ? tr("Automatic") : String($0) },
                                icon: "cpu", iconColor: .blue)
                DetailPickerRow(title: tr("JIT pool"), selection: Binding(
                                    get: { profile.jitPoolMiB == 0 ? tr("Automatic") : "\(profile.jitPoolMiB) MB" },
                                    set: { value in profile.jitPoolMiB = Int(value.split(separator: " ").first ?? "") ?? 0 }),
                                choices: WindowsGameProfile.jitPoolChoices.map { $0 == 0 ? tr("Automatic") : "\($0) MB" },
                                icon: "memorychip", iconColor: .orange)
                DetailToggleRow(title: tr("Fast synchronization"), isOn: $profile.fastSync,
                                icon: "bolt.fill", iconColor: .yellow)
                DetailToggleRow(title: tr("Save memory in Unreal games"), isOn: $profile.unrealSaving, showsDivider: false,
                                icon: "eye.slash.fill", iconColor: .teal)
                Text(tr("Draws less of what is hidden or far away and limits texture memory. Only for Unreal Engine games; distant objects may appear later."))
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .padding(.horizontal, 14)
            }
            DetailCard(title: tr("Runtime overrides"), footer: tr("Overrides apply only to this game's Wine process. Unsupported Wine builds and unverified libraries are not loaded.")) {
                DetailValueRow(title: tr("Detected architecture"),
                               value: profile.runtime.detectedArchitecture.uppercased(),
                               icon: "cpu", iconColor: .blue)
                DetailValueRow(title: tr("Detected APIs"),
                               value: profile.runtime.detectedGraphicsAPIs.isEmpty
                                    ? tr("Not scanned") : profile.runtime.detectedGraphicsAPIs.joined(separator: ", "),
                               icon: "rectangle.3.group", iconColor: .teal)
                DetailValueRow(title: tr("Detected DirectX"),
                               value: profile.runtime.detectedDirectX,
                               icon: "cube.transparent", iconColor: .indigo)
                DetailValueRow(title: tr("Selected backend"),
                               value: profile.runtime.selectedGraphicsBackend,
                               icon: "display", iconColor: .indigo)
                DetailValueRow(title: tr("Missing dependencies"),
                               value: profile.runtime.missingDependencies.isEmpty
                                    ? tr("None currently reported")
                                    : profile.runtime.missingDependencies.joined(separator: ", "),
                               icon: "exclamationmark.triangle", iconColor: profile.runtime.missingDependencies.isEmpty ? .green : .orange)
                DetailValueRow(title: tr("Wine version"),
                               value: profile.runtime.wineBuildID == "bundled"
                                    ? tr("Bundled (only installed build)") : tr("Unavailable; bundled build will be used"),
                               icon: "wineglass", iconColor: .orange)
                TextField(tr("Soft memory budget in MiB (0 = automatic)"), text: Binding(
                    get: { profile.runtime.memoryLimitMiB == 0 ? "" : String(profile.runtime.memoryLimitMiB) },
                    set: { profile.runtime.memoryLimitMiB = max(0, Int($0) ?? 0) }
                ))
                    .keyboardType(.numberPad)
                    .foregroundColor(.white)
                    .padding(.horizontal, 16)
                    .frame(minHeight: 46)
                VStack(alignment: .leading, spacing: 6) {
                    Text(tr("FEX options (KEY=VALUE, one per line)")).font(.caption).foregroundColor(.secondary)
                    DraftTextInput(value: $profile.runtime.fexOptionsText, multiline: true) {
                        var copy = WindowsGameRuntimeSettings()
                        copy.fexOptionsText = $0
                        return copy.fexOptionsText
                    }
                }
                .padding(.horizontal, 12)
                VStack(alignment: .leading, spacing: 6) {
                    Text(tr("DLL overrides (name=native/builtin, one per line)")).font(.caption).foregroundColor(.secondary)
                    DraftTextInput(value: $profile.runtime.dllOverridesText, multiline: true) {
                        var copy = WindowsGameRuntimeSettings()
                        copy.dllOverridesText = $0
                        return copy.dllOverridesText
                    }
                }
                .padding(.horizontal, 12)
                Text(tr("Extra libraries, downloaded from Microsoft and put next to the game at its next start."))
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .padding(.horizontal, 16)
                ForEach(AutoDLLManager.packages, id: \.id) { item in
                    DetailToggleRow(title: item.title, isOn: library(item.id),
                                    icon: "shippingbox.fill", iconColor: .brown)
                }
            }
            DetailCard(title: tr("Launch arguments")) {
                TextField(tr("Example: -windowed"), text: $profile.arguments)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .foregroundColor(.white)
                    .padding(.horizontal, 16)
                    .frame(minHeight: 48)
            }
            // 3.1: no controller choice; iDeck picks the API from the controller itself.
            // Only the controller's own settings are here (shared with Settings › Controls).
            DetailCard(title: tr("Controls"), footer: tr("The controller type is chosen automatically.")) {
                DetailValueRow(title: tr("Connected controller"),
                               value: input.isControllerConnected ? input.controllerName : tr("Not connected"),
                               icon: "gamecontroller.fill", iconColor: .green)
                ControllerSliderRow(title: tr("Left stick sensitivity"), value: $leftSensitivity, range: 0.25...2.0, format: "%.2fx")
                ControllerSliderRow(title: tr("Right stick sensitivity"), value: $rightSensitivity, range: 0.25...2.0, format: "%.2fx")
                ControllerSliderRow(title: tr("Stick dead zone"), value: $deadzone, range: 0...0.35, format: "%.2f")
            }
            DetailCard(title: tr("Graphics")) {
                DetailPickerRow(title: tr("Graphics backend"), selection: $profile.runtime.graphicsBackendPreference,
                                choices: WindowsGameRuntimeSettings.graphicsBackendChoices,
                                icon: "display", iconColor: .indigo)
                DetailPickerRow(title: tr("Direct3D 12"), selection: $profile.d3d12Renderer,
                                choices: WindowsGameProfile.d3d12Renderers,
                                icon: "cube.transparent.fill", iconColor: .indigo)
                DetailPickerRow(title: tr("Vulkan"), selection: $profile.vulkanMode, choices: WindowsGameProfile.vulkanModes,
                                icon: "flame.fill", iconColor: .red)
                DetailPickerRow(title: tr("OpenGL"), selection: $profile.openGLBackend,
                                choices: WindowsGameProfile.openGLBackends, showsDivider: false,
                                icon: "circle.hexagongrid.fill", iconColor: .teal)
            }
            DetailCard(title: tr("Display")) {
                DetailPickerRow(title: tr("Resolution"), selection: $profile.resolution,
                                choices: ["Device native", "960x540", "1280x720", "1600x900", "1920x1080"],
                                icon: "rectangle.on.rectangle", iconColor: .blue)
                DetailPickerRow(title: tr("Surface scaling"), selection: $profile.surfaceScaling,
                                choices: ["fit", "fill", "stretch", "aspect"],
                                icon: "arrow.up.left.and.arrow.down.right", iconColor: .blue)
                DetailPickerRow(title: tr("Frame rate limit"), selection: $profile.fpsLimit,
                                choices: WindowsGameProfile.fpsLimits,
                                icon: "speedometer", iconColor: .orange)
                DetailPickerRow(title: "MetalFX", selection: WindowsGameProfile.metalFXAllowed
                                    ? $profile.metalFXMode : .constant("Off"),
                                choices: WindowsGameProfile.metalFXModes, showsDivider: false,
                                icon: "sparkles", iconColor: .purple)
                    .disabled(!WindowsGameProfile.metalFXAllowed)
                if !WindowsGameProfile.metalFXAllowed {
                    Text(tr("Device not compatible with MetalFX"))
                        .font(.caption)
                        .foregroundColor(.gray)
                        .padding(.horizontal, 14)
                        .padding(.bottom, 10)
                }
            }
        }
    }
}

/// A slider row in a game's settings card.
struct ControllerSliderRow: View {
    let title: String
    @Binding var value: Double
    let range: ClosedRange<Double>
    let format: String

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title).foregroundColor(.white)
                Spacer()
                Text(String(format: format, value)).foregroundColor(.gray)
            }
            Slider(value: $value, in: range, step: 0.01)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
    }
}

/// Keeps what is being typed. The setting only stores complete entries, so binding
/// the field to it directly erased a line before its "=" could be typed.
private struct DraftTextInput: View {
    var title = ""
    @Binding var value: String
    var multiline = false
    /// What `value` reads back as after storing a text.
    let stored: (String) -> String
    @State private var draft = ""

    var body: some View {
        Group {
            if multiline {
                TextEditor(text: $draft)
                    .frame(minHeight: 76)
                    .scrollContentBackground(.hidden)
            } else {
                TextField(title, text: $draft)
                    .frame(minHeight: 46)
            }
        }
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .foregroundColor(.white)
        .onAppear { draft = value }
        .onChange(of: draft) { _, text in if stored(text) != value { value = text } }
        // A change from outside (Restore Default Profile).
        .onChange(of: value) { _, new in if stored(draft) != new { draft = new } }
    }
}
