// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright 2026 Jfishin, 125hz
// Madeira Converter Exception: see LICENSE-EXCEPTION.md
//
// Derived from Jfishin's Madeira Steam client, used in Madeira with the
// author's permission (see docs/STEAM_SIGNIN.md, "Provenance").

import Foundation
#if canImport(UIKit)
import UIKit
#endif

/// Cross-platform device name — `Host.current()` doesn't exist on iOS.
enum SteamDevice {
    private static let identityKey = "ideck.steam.machineIdentity"

    /// Stable, installation-local machine identity. Steam receives this as the
    /// client machine name so relaunching iDeck does not look like a new machine.
    static var machineName: String {
        let defaults = UserDefaults.standard
        let identity: String
        if let saved = defaults.string(forKey: identityKey),
           UUID(uuidString: saved) != nil {
            identity = saved
        } else {
            identity = UUID().uuidString.lowercased()
            defaults.set(identity, forKey: identityKey)
        }
        return "iDeck-" + identity
    }

    static var name: String {
        #if canImport(UIKit)
        return UIDevice.current.name
        #else
        return Host.current().localizedName ?? "iDeck"
        #endif
    }
}
