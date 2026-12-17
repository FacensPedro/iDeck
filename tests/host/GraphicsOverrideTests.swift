import Foundation

@main
struct GraphicsOverrideTests {
    static func main() {
        assert(GraphicsConfig.d3dOverrides(current: nil, enabled: false) == nil)
        assert(GraphicsConfig.d3dOverrides(current: nil, enabled: true) == "dxgi=n;d3d11=n;d3d10=n;d3d12=n")
        assert(GraphicsConfig.d3dOverrides(current: "dxgi=n;d3d11=n;d3d10=n;d3d12=n", enabled: false) == nil)
        assert(GraphicsConfig.d3dOverrides(current: "mmdevapi=b;dxgi=n;d3d11=n", enabled: false) == "mmdevapi=b")
        assert(GraphicsConfig.d3dOverrides(current: "mmdevapi=b;dxgi=n", enabled: true) == "mmdevapi=b;dxgi=n;d3d11=n;d3d10=n;d3d12=n")
        assert(GraphicsConfig.d3dOverrides(current: "dwrite=n,b;dxgi=n", enabled: false) == "dwrite=n,b")
        let config = GraphicsConfig()
        unsetenv("DXVK_HUD")
        UserDefaults.standard.set(false, forKey: GraphicsConfig.performanceHUDKey)
        config.applyGraphicsEnvironment()
        assert(String(cString: getenv("DXVK_HUD")!) == "devinfo,fps")
        assert(getenv("MTL_HUD_ENABLED") == nil)
        UserDefaults.standard.set(true, forKey: GraphicsConfig.performanceHUDKey)
        config.applyGraphicsEnvironment()
        assert(getenv("MTL_HUD_ENABLED") == nil)   // the panel is iDeck's own, not Metal's overlay
        UserDefaults.standard.set(false, forKey: GraphicsConfig.performanceHUDKey)
        config.applyGraphicsEnvironment()
        assert(getenv("MTL_HUD_ENABLED") == nil)
        setenv("DXVK_HUD", "fps,frametimes", 1)
        config.applyGraphicsEnvironment()
        assert(String(cString: getenv("DXVK_HUD")!) == "fps,frametimes")

        setenv("WINEDLLOVERRIDES", "mmdevapi=b;dxgi=n;d3d11=n", 1)
        config.applyGraphicsEnvironment()
        assert(!(getenv("WINEDLLOVERRIDES").map { String(cString: $0) } ?? "").contains("dxgi=n"))
        print("PASS: managed DXMT override settings do not leak between games")
    }
}
