// KeyBar.swift
// A floating row of keys a touch screen lacks, over the running game.

import SwiftUI

/// Alt+Tab, Alt+Enter, Win and Insert. Each button sends the keys to the game's window.
struct KeyBar: View {
    static let enabledKey = "keyBarEnabled"

    struct Key: Identifiable {
        let title: String
        let keys: [Int32]
        var id: String { title }
    }

    /// Windows virtual-key codes: Alt 0x12, Tab 0x09, Enter 0x0D, left Windows 0x5B, Insert 0x2D.
    static let keys = [
        Key(title: "Alt+Tab", keys: [0x12, 0x09]),
        Key(title: "Alt+Enter", keys: [0x12, 0x0D]),
        Key(title: "Win", keys: [0x5B]),
        Key(title: "Insert", keys: [0x2D]),
    ]

    var body: some View {
        HStack(spacing: 8) {
            ForEach(Self.keys) { key in
                Button {
                    key.keys.withUnsafeBufferPointer { _ = ideck_wineprocess_press_keys($0.baseAddress, Int32($0.count)) }
                } label: {
                    Text(key.title)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 10)
                        .frame(height: 30)
                        .background(Capsule().fill(Color.black.opacity(0.55)))
                        .overlay(Capsule().strokeBorder(Color.white.opacity(0.25), lineWidth: 1))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(key.title)
            }
        }
        .padding(.top, 8)
    }
}
