// JailbreakEnvironment.swift
// 3.3: a jailbroken iPhone or iPad (or iDeck installed through TrollStore) needs
// neither StikDebug nor GetMoreRam:
// - Memory+: the app's own signature carries its entitlements there, with no
//   provisioning profile to authorize them, so iDeck reads them from the running
//   process instead of the profile (which is absent).
// - JIT: a jailbreak that already lets this process run generated code (CS_DEBUGGED
//   set at spawn, as jailbreak JIT tools do) gets Wine's JIT pool from iDeck itself:
//   an RW region and its executable alias (vm_remap, then vm_protect r-x), placed
//   above the executable window as the debugger-made pool is. StikDebug is not
//   opened. Without that permission, JIT is enabled as on any other device.

import Foundation
import MachO

enum JailbreakEnvironment {
    /// Files and folders only a jailbreak (rootful or rootless) or its package
    /// managers put on the system.
    static let markers = [
        "/var/jb", "/.installed_dopamine", "/.bootstrapped", "/var/binpack", "/private/preboot/jb",
        "/Applications/Cydia.app", "/Applications/Sileo.app", "/Applications/Zebra.app",
        "/var/LIB", "/etc/apt", "/usr/lib/libsubstrate.dylib", "/usr/lib/TweakInject",
    ]
    /// Libraries tweak injectors load into apps.
    static let injectedLibraries = ["substrate", "substitute", "ellekit", "libhooker", "tweakinject"]

    static let isJailbroken: Bool = {
        let fm = FileManager.default
        if markers.contains(where: { fm.fileExists(atPath: $0) }) { return true }
        for index in 0..<_dyld_image_count() {
            guard let name = _dyld_get_image_name(index) else { continue }
            let lower = String(cString: name).lowercased()
            if injectedLibraries.contains(where: { lower.contains($0) }) { return true }
        }
        // A sandboxed app cannot write outside its container.
        let probe = "/private/ideck-sandbox-probe-\(getpid())"
        if fm.createFile(atPath: probe, contents: Data()) {
            try? fm.removeItem(atPath: probe)
            return true
        }
        return false
    }()

    /// Installed through TrollStore: its marker sits beside the app bundle.
    static let isTrollStore: Bool = {
        let parent = Bundle.main.bundleURL.deletingLastPathComponent()
        return FileManager.default.fileExists(atPath: parent.appendingPathComponent("_TrollStore").path)
    }()

    /// The entitlements come from the app's own signature, not a profile.
    static var signsItself: Bool { (isJailbroken || isTrollStore) && MemoryPlus.profileEntitlements == nil }

    /// JIT without StikDebug: a jailbreak that already lets this process execute
    /// generated code.
    static var providesJIT: Bool { isJailbroken && ideck_process_has_jit_permission() }

    static var summary: String {
        "jailbroken=\(isJailbroken ? 1 : 0) trollstore=\(isTrollStore ? 1 : 0) jit=\(providesJIT ? 1 : 0)"
    }

    /// Wine's JIT pool made in-process: RW memory and an executable alias of it above
    /// the executable window ([0x140000000,+128MB)) and below 0x180000000, where the
    /// runtime expects the RX pool. nil when the jailbreak does not allow it.
    static func allocatePool(poolSize requested: Int) -> (rx: UnsafeMutableRawPointer, rw: UnsafeMutableRawPointer, size: Int)? {
        let task = mach_task_self_
        let step = 16 << 20
        // The placeholder iDeck holds there since image load goes first, as for the
        // debugger's pool; otherwise no address above the window was ever free.
        let lowest = StikJITHelper.prepareForPoolWithoutDebugger()
        for size in stride(from: requested - requested % step, through: 128 << 20, by: -(32 << 20)) where size > 0 {
            var rw: vm_address_t = 0x70_0000_0000
            var kr = vm_allocate(task, &rw, vm_size_t(size), 0 /* VM_FLAGS_FIXED */)
            if kr != KERN_SUCCESS {
                rw = 0
                kr = vm_allocate(task, &rw, vm_size_t(size), VM_FLAGS_ANYWHERE)
            }
            guard kr == KERN_SUCCESS else { continue }
            var base: vm_address_t = lowest
            while base + vm_address_t(size) <= 0x1_8000_0000 {
                var rx = base
                var current: vm_prot_t = 0, maximum: vm_prot_t = 0
                kr = vm_remap(task, &rx, vm_size_t(size), 0, 0 /* VM_FLAGS_FIXED */, task, rw, 0,
                              &current, &maximum, VM_INHERIT_NONE)
                if kr == KERN_SUCCESS {
                    if vm_protect(task, rx, vm_size_t(size), 0, VM_PROT_READ | VM_PROT_EXECUTE) == KERN_SUCCESS {
                        AppLog.record(String(format: "[jailbreak] JIT pool made in-process: RX=0x%lx RW=0x%lx %d MB",
                                             Int(rx), Int(rw), size >> 20))
                        return (UnsafeMutableRawPointer(bitPattern: rx)!, UnsafeMutableRawPointer(bitPattern: rw)!, size)
                    }
                    vm_deallocate(task, rx, vm_size_t(size))
                    AppLog.record("[jailbreak] the executable alias was refused: this jailbreak does not allow JIT here")
                    vm_deallocate(task, rw, vm_size_t(size))
                    return nil
                }
                base += vm_address_t(step)
            }
            vm_deallocate(task, rw, vm_size_t(size))
        }
        AppLog.record("[jailbreak] no room for the JIT pool below 0x180000000")
        return nil
    }
}
