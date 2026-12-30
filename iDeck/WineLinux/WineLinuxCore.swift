// SPDX-License-Identifier: GPL-3.0-only
// The C interface of ObeliskCore.framework (integration/ObeliskCore/ObeliskCore.h in Madeira;
// Wine Linux engine by @twentyrru). The framework is opened only when a Linux game starts.

import Foundation

struct WineLinuxCore: @unchecked Sendable {
    typealias Done = @convention(c) (UnsafeMutableRawPointer?, Int32) -> Void
    typealias Version = @convention(c) () -> UInt32
    typealias Arena = @convention(c) (UnsafeMutableRawPointer?, Int, UnsafeMutablePointer<CChar>?, Int) -> UnsafePointer<CChar>?
    typealias Run = @convention(c) (UnsafePointer<CChar>?, UnsafePointer<CChar>?, UnsafePointer<UnsafePointer<CChar>?>?, Int32, Done?, UnsafeMutableRawPointer?) -> Int32
    typealias Probe = @convention(c) (UnsafeMutableRawPointer?, UnsafeMutableRawPointer?) -> Int32
    typealias DisplayStart = @convention(c) (UnsafePointer<CChar>?, Int32, Int32) -> Int32
    typealias Layer = @convention(c) () -> UnsafeMutableRawPointer?
    typealias Touch = @convention(c) (Int32, Double, Double) -> Void
    typealias Scroll = @convention(c) (Int32, Double, Double, Double, Double) -> Void
    typealias TypeText = @convention(c) (UInt32, Int32, UnsafePointer<CChar>?) -> Void
    typealias Key = @convention(c) (UInt32, Int32, UInt32) -> Void
    typealias Void0 = @convention(c) () -> Void
    typealias ServerStart = @convention(c) (UnsafePointer<CChar>?) -> Int32
    typealias RenderStart = @convention(c) (UnsafePointer<CChar>?, UnsafePointer<CChar>?) -> Int32
    typealias SizeSetter = @convention(c) (Int) -> Void
    typealias IntSetter = @convention(c) (Int32) -> Void
    typealias HostMode = @convention(c) () -> Int32
    typealias HostState = @convention(c) (Int32, Int32, UInt16, UInt8, UInt8, Int16, Int16, Int16, Int16) -> Void
    typealias Pointer = @convention(c) (Double, Double, UInt32, UInt32) -> Void

    static let abi: UInt32 = 5

    let arena: Arena
    let run: Run
    let probe: Probe
    let displayStart: DisplayStart
    let layer: Layer
    let touch: Touch
    let scroll: Scroll
    let typeText: TypeText
    let key: Key
    let releaseKeys: Void0
    let renderStart: RenderStart
    let inputStart: ServerStart
    let metalCountersInstall: Void0
    let setCodeCacheMax: SizeSetter
    let setThermal: IntSetter
    let hostMode: HostMode
    let hostState: HostState
    let pointer: Pointer

    struct Failure: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    static func framework(_ name: String) -> URL? {
        guard let url = Bundle.main.privateFrameworksURL?.appendingPathComponent("\(name).framework/\(name)"),
              FileManager.default.fileExists(atPath: url.path) else { return nil }
        return url
    }

    init() throws {
        // The image stays loaded for the life of the app.
        guard let path = Self.framework("ObeliskCore")?.path, let handle = dlopen(path, RTLD_NOW | RTLD_LOCAL) else {
            throw Failure(message: "The Wine Linux engine could not be loaded: \(dlerror().map { String(cString: $0) } ?? "not in this IPA")")
        }
        func symbol<T>(_ name: String, _: T.Type) throws -> T {
            guard let found = dlsym(handle, name) else { throw Failure(message: "The Wine Linux engine lacks \(name).") }
            return unsafeBitCast(found, to: T.self)
        }
        let version = try symbol("md_obelisk_abi_version", Version.self)()
        guard version == Self.abi else { throw Failure(message: "Unsupported Wine Linux engine version \(version).") }
        arena = try symbol("md_obelisk_arena_open", Arena.self)
        run = try symbol("md_obelisk_run", Run.self)
        probe = try symbol("md_obelisk_jit_probe", Probe.self)
        displayStart = try symbol("md_obelisk_display_start", DisplayStart.self)
        layer = try symbol("md_obelisk_display_layer", Layer.self)
        touch = try symbol("md_obelisk_display_touch", Touch.self)
        scroll = try symbol("md_obelisk_display_scroll", Scroll.self)
        typeText = try symbol("md_obelisk_display_type", TypeText.self)
        key = try symbol("md_obelisk_display_key", Key.self)
        releaseKeys = try symbol("md_obelisk_display_release_keys", Void0.self)
        renderStart = try symbol("md_obelisk_render_start", RenderStart.self)
        inputStart = try symbol("md_obelisk_input_start", ServerStart.self)
        metalCountersInstall = try symbol("md_obelisk_metal_counters_install", Void0.self)
        setCodeCacheMax = try symbol("md_obelisk_set_code_cache_max", SizeSetter.self)
        setThermal = try symbol("md_obelisk_set_thermal", IntSetter.self)
        hostMode = try symbol("md_obelisk_input_use_host_state", HostMode.self)
        hostState = try symbol("md_obelisk_input_set_host_state", HostState.self)
        pointer = try symbol("md_obelisk_display_pointer", Pointer.self)
    }
}
