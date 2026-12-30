// SPDX-License-Identifier: GPL-3.0-only
// The Wine Linux game screen: the engine's Metal layer, touch as mouse, keyboard and the
// on-screen controller. From Madeira's ObeliskLinuxDisplay.swift (Wine Linux engine by @twentyrru).

import SwiftUI
import UIKit
import QuartzCore

struct WineLinuxGameView: View {
    @ObservedObject private var session = WineLinuxSession.shared
    @State private var keyboard = false
    @State private var controller = true

    var body: some View {
        ZStack(alignment: .top) {
            Color.black.ignoresSafeArea()
            WineLinuxSurface(keyboard: keyboard).ignoresSafeArea()
            if controller && session.running { VirtualXboxControllerOverlay().ignoresSafeArea() }
            VStack(spacing: 6) {
                Menu {
                    Button(keyboard ? tr("Hide keyboard") : tr("Keyboard"), systemImage: "keyboard") { keyboard.toggle() }
                    Button(controller ? tr("Hide controller") : tr("Show controller"), systemImage: "gamecontroller") {
                        controller.toggle()
                        VirtualPadState.shared.reset()
                    }
                    if session.running {
                        Button(tr("Quit game"), systemImage: "xmark.circle", role: .destructive) { session.requestStop() }
                    } else {
                        Button(tr("Back to library"), systemImage: "chevron.left") { session.closeScreen() }
                    }
                } label: {
                    Image(systemName: "line.3.horizontal.circle.fill")
                        .font(.title2).foregroundStyle(.white.opacity(0.7)).padding(8)
                }
                if !session.status.isEmpty {
                    Text(session.status)
                        .font(.caption).foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                        .padding(8)
                        .background(.black.opacity(0.6), in: RoundedRectangle(cornerRadius: 8))
                        .allowsHitTesting(false)
                }
            }
        }
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
        .preferredColorScheme(.dark)
    }
}

private struct WineLinuxSurface: UIViewRepresentable {
    let keyboard: Bool
    func makeUIView(context: Context) -> WineLinuxSurfaceView { WineLinuxSurfaceView(frame: .zero) }
    func updateUIView(_ view: WineLinuxSurfaceView, context: Context) {
        view.showsKeyboard = keyboard
        view.setNeedsLayout()
    }
    static func dismantleUIView(_ view: WineLinuxSurfaceView, coordinator: ()) { view.releaseAllInput() }
}

private final class WineLinuxSurfaceView: UIView, UIKeyInput {
    private var session: WineLinuxSession { WineLinuxSession.shared }
    private var activeTouch: UITouch?
    private var lastPoint = CGPoint.zero
    private var scrolling = false
    private var heldKeys = Set<Int>()
    private weak var desktopLayer: CAMetalLayer?
    private var loading: Timer?
    /// The software keyboard is replaced by an empty view while hidden, so the view stays
    /// first responder and a physical keyboard keeps working.
    private let noKeyboard = UIView()
    var showsKeyboard = false {
        didSet { if oldValue != showsKeyboard { reloadInputViews() } }
    }
    override var inputView: UIView? { showsKeyboard ? nil : noKeyboard }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        isMultipleTouchEnabled = true
        let scroll = UIPanGestureRecognizer(target: self, action: #selector(scroll(_:)))
        scroll.minimumNumberOfTouches = 2
        scroll.maximumNumberOfTouches = 2
        scroll.allowedTouchTypes = [NSNumber(value: UITouch.TouchType.direct.rawValue)]
        addGestureRecognizer(scroll)
        NotificationCenter.default.addObserver(self, selector: #selector(releaseAllInput),
                                               name: UIApplication.willResignActiveNotification, object: nil)
    }
    required init?(coder: NSCoder) { nil }
    deinit { NotificationCenter.default.removeObserver(self) }

    /// The picture keeps the desktop's shape inside the screen.
    private var desktopRect: CGRect {
        let guest = session.desktopSize
        let scale = min(bounds.width / guest.width, bounds.height / guest.height)
        let size = CGSize(width: guest.width * scale, height: guest.height * scale)
        return CGRect(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2,
                      width: size.width, height: size.height)
    }
    private func map(_ point: CGPoint) -> CGPoint {
        let rect = desktopRect, guest = session.desktopSize
        guard rect.width > 0, rect.height > 0 else { return .zero }
        return CGPoint(x: min(max((point.x - rect.minX) * guest.width / rect.width, 0), guest.width - 1),
                       y: min(max((point.y - rect.minY) * guest.height / rect.height, 0), guest.height - 1))
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard let pointer = session.core?.layer() else { return }
        let desktop = Unmanaged<CAMetalLayer>.fromOpaque(pointer).takeUnretainedValue()
        desktopLayer = desktop
        if desktop.superlayer !== layer { layer.addSublayer(desktop) }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        desktop.frame = desktopRect
        desktop.contentsScale = window?.screen.scale ?? 2
        CATransaction.commit()
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        loading?.invalidate()
        loading = nil
        if window == nil {
            releaseAllInput()
            if let desktop = desktopLayer, desktop.superlayer === layer { desktop.removeFromSuperlayer() }
            return
        }
        becomeFirstResponder()
        // The engine's thermal state, and its layer once the window server has one.
        loading = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.session.core?.setThermal(Int32(ProcessInfo.processInfo.thermalState.rawValue))
                if self?.desktopLayer == nil { self?.setNeedsLayout() }
            }
        }
        setNeedsLayout()
    }

    // A physical mouse is read by WineLinuxInput: its pointer touches are ignored here.
    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard activeTouch == nil, let touch = touches.first, touch.type != .indirectPointer,
              desktopRect.contains(touch.location(in: self)) else { return }
        activeTouch = touch
        lastPoint = map(touch.location(in: self))
        session.core?.touch(0, Double(lastPoint.x), Double(lastPoint.y))
    }
    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = activeTouch, touches.contains(touch) else { return }
        lastPoint = map(touch.location(in: self))
        session.core?.touch(1, Double(lastPoint.x), Double(lastPoint.y))
    }
    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let touch = activeTouch, touches.contains(touch) else { return }
        lastPoint = map(touch.location(in: self))
        releasePointer()
    }
    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        if let touch = activeTouch, touches.contains(touch) { releasePointer() }
    }
    private func releasePointer() {
        if activeTouch != nil { session.core?.touch(2, Double(lastPoint.x), Double(lastPoint.y)) }
        activeTouch = nil
    }
    @objc func releaseAllInput() {
        releasePointer()
        if scrolling { session.core?.scroll(2, 0, 0, 0, 0) }
        scrolling = false
        heldKeys.removeAll()
        session.core?.releaseKeys()
    }
    @objc private func scroll(_ gesture: UIPanGestureRecognizer) {
        let point = gesture.location(in: self)
        let delta = gesture.translation(in: self)
        switch gesture.state {
        case .began:
            releasePointer()
            guard desktopRect.contains(point) else { return }
            scrolling = true
            let start = map(point)
            session.core?.scroll(0, Double(start.x), Double(start.y), Double(delta.x), Double(delta.y))
        case .changed:
            if scrolling { session.core?.scroll(1, 0, 0, Double(delta.x), Double(delta.y)) }
        case .ended, .cancelled, .failed:
            if scrolling { session.core?.scroll(2, 0, 0, 0, 0) }
            scrolling = false
        default: break
        }
        gesture.setTranslation(.zero, in: self)
    }

    override var canBecomeFirstResponder: Bool { true }
    var hasText: Bool { true }
    var autocorrectionType: UITextAutocorrectionType { get { .no } set {} }
    var autocapitalizationType: UITextAutocapitalizationType { get { .none } set {} }
    var spellCheckingType: UITextSpellCheckingType { get { .no } set {} }
    var smartQuotesType: UITextSmartQuotesType { get { .no } set {} }
    var smartDashesType: UITextSmartDashesType { get { .no } set {} }
    var keyboardType: UIKeyboardType { get { .asciiCapable } set {} }
    func insertText(_ text: String) {
        for character in text {
            guard let key = WineLinuxKeyMap.key(for: character) else { continue }
            String(character).withCString { session.core?.typeText(key.code, key.shift ? 1 : 0, $0) }
        }
    }
    func deleteBackward() { session.core?.typeText(0x33, 0, nil) }

    override func pressesBegan(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        var unhandled = Set<UIPress>()
        for press in presses {
            guard let key = press.key, let code = WineLinuxKeyMap.key(forHIDUsage: key.keyCode.rawValue) else { unhandled.insert(press); continue }
            if heldKeys.insert(key.keyCode.rawValue).inserted {
                session.core?.key(code, 1, modifiers(key.modifierFlags))
            }
        }
        if !unhandled.isEmpty { super.pressesBegan(unhandled, with: event) }
    }
    override func pressesEnded(_ presses: Set<UIPress>, with event: UIPressesEvent?) {
        for press in presses {
            guard let key = press.key, let code = WineLinuxKeyMap.key(forHIDUsage: key.keyCode.rawValue) else { continue }
            if heldKeys.remove(key.keyCode.rawValue) != nil { session.core?.key(code, 0, modifiers(key.modifierFlags)) }
        }
    }
    override func pressesCancelled(_ presses: Set<UIPress>, with event: UIPressesEvent?) { releaseAllInput() }
    private func modifiers(_ flags: UIKeyModifierFlags) -> UInt32 {
        var result: UInt32 = 0
        if flags.contains(.shift) { result |= 2 }
        if flags.contains(.control) { result |= 4 }
        if flags.contains(.alternate) { result |= 8 }
        if flags.contains(.command) { result |= 16 }
        return result
    }
}

// Key mapping adapted from ObeliskHello/Madeira HardwareInput.swift (GPL-3.0-or-later),
// originally adapted from Madeira revision 8b52c181. WSD expects Mac kVK codes.
enum WineLinuxKeyMap {
    private static let letters: [UInt32] = [
        0x00, 0x0B, 0x08, 0x02, 0x0E, 0x03, 0x05, 0x04, 0x22, 0x26, 0x28, 0x25, 0x2E,
        0x2D, 0x1F, 0x23, 0x0C, 0x0F, 0x01, 0x11, 0x20, 0x09, 0x0D, 0x07, 0x10, 0x06,
    ]
    private static let digits: [UInt32] = [0x12, 0x13, 0x14, 0x15, 0x17, 0x16, 0x1A, 0x1C, 0x19, 0x1D]
    private static let functionKeys: [UInt32] = [0x7A, 0x78, 0x63, 0x76, 0x60, 0x61, 0x62, 0x64, 0x65, 0x6D, 0x67, 0x6F]
    private static let modifiers: [UInt32] = [0x3B, 0x38, 0x3A, 0x37, 0x3E, 0x3C, 0x3D, 0x36]

    static func key(forHIDUsage usage: Int) -> UInt32? {
        switch usage {
        case 0x04...0x1D: return letters[usage - 0x04]
        case 0x1E...0x27: return digits[usage - 0x1E]
        case 0x28: return 0x24 // Return
        case 0x29: return 0x35 // Escape
        case 0x2A: return 0x33 // Backspace
        case 0x2B: return 0x30 // Tab
        case 0x2C: return 0x31 // Space
        case 0x2D: return 0x1B // -
        case 0x2E: return 0x18 // =
        case 0x2F: return 0x21 // [
        case 0x30: return 0x1E // ]
        case 0x31, 0x32: return 0x2A // Backslash
        case 0x33: return 0x29 // ;
        case 0x34: return 0x27 // '
        case 0x35: return 0x32 // Grave
        case 0x36: return 0x2B // ,
        case 0x37: return 0x2F // .
        case 0x38: return 0x2C // /
        case 0x39: return 0x39 // Caps Lock
        case 0x3A...0x45: return functionKeys[usage - 0x3A]
        case 0x46: return 0x69 // Print Screen / F13
        case 0x47: return 0x6B // Scroll Lock / F14
        case 0x48: return 0x71 // Pause / F15
        case 0x49: return 0x72 // Insert / Help
        case 0x4A: return 0x73 // Home
        case 0x4B: return 0x74 // Page Up
        case 0x4C: return 0x75 // Forward Delete
        case 0x4D: return 0x77 // End
        case 0x4E: return 0x79 // Page Down
        case 0x4F: return 0x7C // Right
        case 0x50: return 0x7B // Left
        case 0x51: return 0x7D // Down
        case 0x52: return 0x7E // Up
        case 0x53: return 0x47 // Keypad Clear
        case 0x54: return 0x4B // Keypad divide
        case 0x55: return 0x43 // Keypad multiply
        case 0x56: return 0x4E // Keypad subtract
        case 0x57: return 0x45 // Keypad add
        case 0x58: return 0x4C // Keypad Enter
        case 0x59...0x5F: return UInt32(0x53 + usage - 0x59)
        case 0x60...0x61: return UInt32(0x5B + usage - 0x60)
        case 0x62: return 0x52 // Keypad 0
        case 0x63: return 0x41 // Keypad decimal
        case 0x64: return 0x0A // ISO Section
        case 0x67: return 0x51 // Keypad equals
        case 0x68: return 0x69 // F13
        case 0x69: return 0x6B // F14
        case 0x6A: return 0x71 // F15
        case 0x6B: return 0x6A // F16
        case 0x6C: return 0x40 // F17
        case 0x6D: return 0x4F // F18
        case 0x6E: return 0x50 // F19
        case 0x6F: return 0x5A // F20
        case 0xE0...0xE7: return modifiers[usage - 0xE0]
        default: return nil
        }
    }

    // Adaptation de PasteText.key(for:) de Madeira pour le clavier logiciel.
    static func key(for ch: Character) -> (code: UInt32, shift: Bool)? {
        if ch == "\r\n" { return (0x24, false) }
        guard let a = ch.asciiValue else { return nil }
        switch a {
        case 10, 13: return (0x24, false)
        case 9: return (0x30, false)
        case 32: return (0x31, false)
        case 65...90: return (letters[Int(a - 65)], true)
        case 97...122: return (letters[Int(a - 97)], false)
        case 48...57: return (digits[Int((a - 48 + 9) % 10)], false)
        default: break
        }
        let plain = "-=[]\\;',./`"
        let shifted = "_+{}|:\"<>?~"
        let keys: [UInt32] = [0x1B, 0x18, 0x21, 0x1E, 0x2A, 0x29, 0x27, 0x2B, 0x2F, 0x2C, 0x32]
        if let i = Array(plain).firstIndex(of: ch) { return (keys[i], false) }
        if let i = Array(shifted).firstIndex(of: ch) { return (keys[i], true) }
        if let i = Array("!@#$%^&*()").firstIndex(of: ch) { return (digits[i], true) }
        return nil
    }
}

