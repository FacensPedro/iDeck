// SPDX-License-Identifier: GPL-3.0-only
// Controllers (physical and on-screen) and a physical mouse for the Wine Linux engine.

import Foundation
import GameController
import CoreGraphics

@MainActor
final class WineLinuxInput {
    private struct Pad: Equatable {
        var buttons: UInt16 = 0
        var lt: UInt8 = 0, rt: UInt8 = 0
        var lx: Int16 = 0, ly: Int16 = 0, rx: Int16 = 0, ry: Int16 = 0
        var connected = false
    }

    private let core: WineLinuxCore
    private let desktop: CGSize
    private var pointer: CGPoint
    private var touchPad = Pad()
    private var sent = [Pad](repeating: Pad(), count: 4)
    private var timer: Timer?
    private var observer: NSObjectProtocol?

    init(core: WineLinuxCore, desktop: CGSize) {
        self.core = core
        self.desktop = desktop
        pointer = CGPoint(x: desktop.width / 2, y: desktop.height / 2)
    }

    func start() {
        VirtualPadState.shared.sink = { [weak self] buttons, lx, ly, rx, ry, lt, rt in
            MainActor.assumeIsolated {
                self?.touchPad = Pad(buttons: buttons, lt: lt, rt: rt, lx: lx, ly: ly, rx: rx, ry: ry, connected: true)
                self?.send()
            }
        }
        let timer = Timer(timeInterval: 1.0 / 120, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.send() }
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        observer = NotificationCenter.default.addObserver(forName: .GCMouseDidConnect, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.attachMice() }
        }
        attachMice()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        VirtualPadState.shared.sink = nil
        if let observer { NotificationCenter.default.removeObserver(observer) }
        for mouse in GCMouse.mice() {
            mouse.mouseInput?.mouseMovedHandler = nil
            mouse.mouseInput?.leftButton.pressedChangedHandler = nil
            mouse.mouseInput?.rightButton?.pressedChangedHandler = nil
            mouse.mouseInput?.middleButton?.pressedChangedHandler = nil
            mouse.mouseInput?.scroll.valueChangedHandler = nil
        }
    }

    /// Physical controllers fill the four XInput slots; the on-screen one joins the first.
    private func send() {
        var pads = GCController.controllers().compactMap(\.extendedGamepad).prefix(4).map(Self.read)
        while pads.count < 4 { pads.append(Pad()) }
        if touchPad.connected {
            var first = pads[0]
            first.connected = true
            first.buttons |= touchPad.buttons
            first.lt = max(first.lt, touchPad.lt)
            first.rt = max(first.rt, touchPad.rt)
            if touchPad.lx != 0 || touchPad.ly != 0 { first.lx = touchPad.lx; first.ly = touchPad.ly }
            if touchPad.rx != 0 || touchPad.ry != 0 { first.rx = touchPad.rx; first.ry = touchPad.ry }
            pads[0] = first
        }
        for (slot, pad) in pads.enumerated() where pad != sent[slot] {
            sent[slot] = pad
            core.hostState(Int32(slot), pad.connected ? 1 : 0, pad.buttons, pad.lt, pad.rt, pad.lx, pad.ly, pad.rx, pad.ry)
        }
    }

    private static func read(_ gamepad: GCExtendedGamepad) -> Pad {
        var pad = Pad()
        pad.connected = true
        let buttons: [(GCControllerButtonInput?, UInt16)] = [
            (gamepad.dpad.up, 0x0001), (gamepad.dpad.down, 0x0002), (gamepad.dpad.left, 0x0004), (gamepad.dpad.right, 0x0008),
            (gamepad.buttonMenu, 0x0010), (gamepad.buttonOptions, 0x0020),
            (gamepad.leftThumbstickButton, 0x0040), (gamepad.rightThumbstickButton, 0x0080),
            (gamepad.leftShoulder, 0x0100), (gamepad.rightShoulder, 0x0200), (gamepad.buttonHome, 0x0400),
            (gamepad.buttonA, 0x1000), (gamepad.buttonB, 0x2000), (gamepad.buttonX, 0x4000), (gamepad.buttonY, 0x8000)
        ]
        for (button, bit) in buttons where button?.isPressed == true { pad.buttons |= bit }
        func axis(_ value: Float) -> Int16 { Int16(max(-32767, min(32767, (value * 32767).rounded()))) }
        pad.lt = UInt8((gamepad.leftTrigger.value * 255).rounded())
        pad.rt = UInt8((gamepad.rightTrigger.value * 255).rounded())
        pad.lx = axis(gamepad.leftThumbstick.xAxis.value)
        pad.ly = axis(gamepad.leftThumbstick.yAxis.value)
        pad.rx = axis(gamepad.rightThumbstick.xAxis.value)
        pad.ry = axis(gamepad.rightThumbstick.yAxis.value)
        return pad
    }

    // MARK: - Mouse (Windows MOUSEEVENTF flags, as Madeira's SessionInput)

    private func attachMice() {
        for mouse in GCMouse.mice() {
            mouse.handlerQueue = .main
            guard let input = mouse.mouseInput else { continue }
            input.mouseMovedHandler = { [weak self] _, x, y in
                MainActor.assumeIsolated { self?.move(CGFloat(x), CGFloat(-y)) }
            }
            input.leftButton.pressedChangedHandler = { [weak self] _, _, down in
                MainActor.assumeIsolated { self?.mouse(down ? 0x0002 : 0x0004, 0) }
            }
            input.rightButton?.pressedChangedHandler = { [weak self] _, _, down in
                MainActor.assumeIsolated { self?.mouse(down ? 0x0008 : 0x0010, 0) }
            }
            input.middleButton?.pressedChangedHandler = { [weak self] _, _, down in
                MainActor.assumeIsolated { self?.mouse(down ? 0x0020 : 0x0040, 0) }
            }
            input.scroll.valueChangedHandler = { [weak self] _, _, y in
                guard y != 0 else { return }
                MainActor.assumeIsolated { self?.mouse(0x0800, UInt32(bitPattern: y > 0 ? 120 : -120)) }
            }
        }
    }

    private func move(_ dx: CGFloat, _ dy: CGFloat) {
        pointer.x = min(max(pointer.x + dx, 0), desktop.width - 1)
        pointer.y = min(max(pointer.y + dy, 0), desktop.height - 1)
        mouse(0x0001, 0)
    }

    private func mouse(_ flags: UInt32, _ data: UInt32) {
        core.pointer(Double(pointer.x), Double(pointer.y), flags, data)
    }
}
