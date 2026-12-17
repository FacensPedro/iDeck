import Foundation

/// Appends `value` to a ";"-separated environment variable, creating it if unset and
/// skipping entries that are already present.
func appendEnvironmentList(_ key: String, _ value: String) {
    let current = getenv(key).map { String(cString: $0) } ?? ""
    var entries = current.split(separator: ";").map(String.init)
    for entry in value.split(separator: ";").map(String.init) where !entries.contains(entry) {
        entries.append(entry)
    }
    setenv(key, entries.joined(separator: ";"), 1)
}

class GraphicsConfig {
    /// The performance panel (FPS, CPU, memory, frame time) at the top right of the running
    /// game: one switch, in Settings and in the game's menu, off by default, applied at once.
    /// It is iDeck's own panel; Metal's system overlay stays off (it cannot be switched or
    /// placed while a game runs).
    static let performanceHUDKey = "performanceHUD"

    static func applyPerformanceHUD() {
        unsetenv("MTL_HUD_ENABLED")
        unsetenv("MTL_HUD_OPACITY")
        UserDefaults.standard.set(false, forKey: "MetalHudEnabled")
        UserDefaults.standard.set(false, forKey: "MetalHUDForceEnabled")
    }
    
    func applyGraphicsEnvironment() {
        // DXVK reads DXVK_HUD only when its D3D9/D3D10/D3D11
        // implementation is loaded by the Windows game. DXMT and the
        // Madeira native D3D12-to-Metal renderer ignore this variable.
        // Keep the overlay automatic without forcing the Metal driver HUD
        // on every game, and respect an explicit external DXVK_HUD choice.
        setenv("DXVK_HUD", "devinfo,fps", 0)
        Self.applyPerformanceHUD()
        
        setenv("MVK_CONFIG_FULL_IMAGE_VIEW_SWIZZLE", "1", 1)
        setenv("MVK_ALLOW_METAL_FENCES", "1", 1)
        
        // Native D3D overrides (dxgi/d3d1x=n) never belong to a launch here:
        // strip any a previous game left in WINEDLLOVERRIDES.
        let current = getenv("WINEDLLOVERRIDES").map { String(cString: $0) }
        if let overrides = Self.d3dOverrides(current: current, enabled: false) {
            setenv("WINEDLLOVERRIDES", overrides, 1)
        } else {
            unsetenv("WINEDLLOVERRIDES")
        }
    }
    static func d3dOverrides(current: String?, enabled: Bool) -> String? {
        let managed = Set(["dxgi=n", "d3d11=n", "d3d10=n", "d3d12=n"])
        var options = (current ?? "").split(separator: ";").map(String.init).filter {
            !managed.contains($0.trimmingCharacters(in: .whitespaces).lowercased())
        }
        if enabled {
            options.append(contentsOf: ["dxgi=n", "d3d11=n", "d3d10=n", "d3d12=n"])
        }
        let result = options.joined(separator: ";")
        return result.isEmpty ? nil : result
    }

}
