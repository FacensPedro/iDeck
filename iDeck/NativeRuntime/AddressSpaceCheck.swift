import Darwin
import Foundation

/// Whether iOS gives this process the extended address space Madeira's guest
/// window needs ([0x7000000000, 0x7400000000)). Without the extended
/// virtual addressing entitlement the process stops at 63 GB; games still
/// launch, as in Madeira, with the JIT pool's RW alias placed lower and a
/// smaller pool.
enum AddressSpaceCheck {
    static let guestWindow: vm_address_t = 0x70_0000_0000

    static let hasGuestWindow: Bool = {
        // 1. The kernel's own answer: the highest address this task may map. With
        //    extended virtual addressing it reaches past the guest window. This does
        //    not depend on what is mapped at 0x7000000000 (an early pool reservation
        //    made the probe below unreliable right after a reinstall).
        if let top = maxAddress, top >= guestWindow + 0x4_0000_0000 { return true }
        // 2. The profile iDeck was signed with authorizes it.
        if MemoryPlus.state(MemoryPlus.extendedAddressingKey, in: MemoryPlus.profileEntitlements) == .granted {
            return true
        }
        // 3. Probe: only "address out of range" proves the window is missing; a
        //    mapping already there (the pool or Wine) or another error is not one.
        var address = guestWindow
        let size = vm_size_t(vm_page_size)
        let result = vm_allocate(mach_task_self_, &address, size, VM_FLAGS_FIXED)
        if result == KERN_SUCCESS { vm_deallocate(mach_task_self_, address, size) }
        return result != KERN_INVALID_ADDRESS
    }()

    /// TASK_VM_INFO's max_address (nil when the kernel does not report it).
    static let maxAddress: vm_address_t? = {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let kr = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        guard kr == KERN_SUCCESS, info.max_address > 0 else { return nil }
        return vm_address_t(info.max_address)
    }()

    /// What each check found, for the log and the bug report.
    static var diagnostics: String {
        let top = maxAddress.map { String(format: "0x%llx", UInt64($0)) } ?? "unknown"
        let profile: String
        switch MemoryPlus.state(MemoryPlus.extendedAddressingKey, in: MemoryPlus.profileEntitlements) {
        case .granted: profile = "granted"
        case .missing: profile = "not in the signing profile"
        case .unknown: profile = "no profile"
        }
        let memory: String
        switch MemoryPlus.increasedLimit {
        case .granted: memory = "granted"
        case .missing: memory = "missing"
        case .unknown: memory = "unknown"
        }
        return "max address \(top), extended addressing \(profile), increased memory limit \(memory)"
    }

}

/// Memory+: the two memory capabilities Windows games need from iOS, and how a
/// sideloaded iDeck gets them. The IPA asks for both (iDeck.entitlements), but the
/// signature made at install time keeps an entitlement only when the App ID's
/// provisioning profile authorizes it. GetMoreRam adds "Increased Memory Limit" to an
/// App ID from the device, without Xcode; the app must then be installed again so it
/// is signed with the new profile.
enum MemoryPlus {
    static let increasedLimitKey = "com.apple.developer.kernel.increased-memory-limit"
    static let extendedAddressingKey = "com.apple.developer.kernel.extended-virtual-addressing"
    static let getMoreRamURL = URL(string: "https://github.com/hugeBlack/GetMoreRam")!

    enum State: Equatable { case granted, missing, unknown }

    /// The Entitlements dictionary of a provisioning profile: a CMS envelope around an
    /// XML property list, which is read between its first "<?xml" and "</plist>".
    static func entitlements(inProfile data: Data) -> [String: Any]? {
        guard let start = data.range(of: Data("<?xml".utf8)),
              let end = data.range(of: Data("</plist>".utf8), in: start.lowerBound..<data.endIndex),
              let plist = try? PropertyListSerialization.propertyList(
                from: data.subdata(in: start.lowerBound..<end.upperBound), options: [], format: nil) as? [String: Any]
        else { return nil }
        return plist["Entitlements"] as? [String: Any]
    }

    /// What the profile this copy of iDeck was signed with authorizes; nil when the
    /// bundle carries no profile (a simulator or an unsigned development build).
    static let profileEntitlements: [String: Any]? = {
        guard let url = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision"),
              let data = try? Data(contentsOf: url) else { return nil }
        return entitlements(inProfile: data)
    }()

    static func state(_ key: String, in entitlements: [String: Any]?) -> State {
        guard let entitlements else { return .unknown }
        return (entitlements[key] as? Bool) == true ? .granted : .missing
    }

    /// Increased Memory Limit, as the signing profile authorizes it. 3.3: on a jailbreak
    /// or a TrollStore install there is no profile and the app's own signature carries
    /// it: read from the running process (GetMoreRam is not needed there).
    static var increasedLimit: State {
        if JailbreakEnvironment.signsItself { return checkAppEntitlement(increasedLimitKey) ? .granted : .missing }
        return state(increasedLimitKey, in: profileEntitlements)
    }

    /// Extended Virtual Addressing, measured: iOS either maps the guest window or not.
    static var extendedAddressing: State { AddressSpaceCheck.hasGuestWindow ? .granted : .missing }

    /// The App ID to pick in GetMoreRam's "App IDs" list.
    static var appID: String { Bundle.main.bundleIdentifier ?? "" }

    static var ready: Bool { increasedLimit != .missing && extendedAddressing == .granted }

    /// GetMoreRam's own steps, with iDeck named as the app.
    static let getMoreRamSteps = [
        "Install GetMoreRam the way iDeck was installed (SideStore or AltStore).",
        "In GetMoreRam's settings, sign in with the Apple Account that signed iDeck.",
        "Open App IDs, tap Refresh and choose iDeck's App ID.",
        "Tap Add Increased Memory Limit.",
        "Install iDeck again from SideStore or AltStore, then open it and check this page.",
    ]
}
