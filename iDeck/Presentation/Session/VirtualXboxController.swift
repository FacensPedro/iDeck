// VirtualXboxController.swift
// 3.3: an on-screen controller over the running Windows game. It feeds the native
// touch gamepad (DirectInputBridge.mm), which games read as an XInput pad in the
// first free slot (and as the HID pad when that output is on).
// Windows games (Steam, GOG, Epic, EA app, .exe) and Xbox games show an Xbox
// controller; PlayStation games their own: a DualShock with analog sticks (PS1), a
// DualShock 2 (PS2) and a DualShock 3 (PS3). The buttons are the same XInput pad
// underneath, which the emulators map to the PlayStation buttons (ConsoleLaunch).

import SwiftUI
import UIKit

enum VirtualXboxController {
    /// Settings › Controls and the in-game settings sheet.
    static let enabledKey = "virtualXboxController"

    // XInput button bits (XINPUT_GAMEPAD_*).
    static let dpadUp: UInt16 = 0x0001, dpadDown: UInt16 = 0x0002
    static let dpadLeft: UInt16 = 0x0004, dpadRight: UInt16 = 0x0008
    static let start: UInt16 = 0x0010, back: UInt16 = 0x0020
    static let leftThumb: UInt16 = 0x0040, rightThumb: UInt16 = 0x0080
    static let leftShoulder: UInt16 = 0x0100, rightShoulder: UInt16 = 0x0200
    static let guide: UInt16 = 0x0400
    static let a: UInt16 = 0x1000, b: UInt16 = 0x2000, x: UInt16 = 0x4000, y: UInt16 = 0x8000
}

/// Which controller is drawn.
enum VirtualPadStyle: String {
    case xbox, dualShock1, dualShock2, dualShock3

    var isPlayStation: Bool { self != .xbox }
    var name: String {
        switch self {
        case .xbox: return "Xbox"
        case .dualShock1: return "DualShock"
        case .dualShock2: return "DualShock 2"
        case .dualShock3: return "DualShock 3"
        }
    }

    /// The style the next session starts with: set by a console game right before its
    /// launch; every other launch gets the Xbox controller.
    @MainActor static var pending: VirtualPadStyle?

    @MainActor static var current: VirtualPadStyle {
        get { VirtualPadState.shared.style }
        set { pending = newValue }
    }

    /// Applies the pending style as a session starts, and the Xbox one otherwise.
    nonisolated static func install() {
        SessionLifecycle.shared.observe { previous, next in
            guard next == .launching, previous != .launching else { return }
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    VirtualPadState.shared.style = pending ?? .xbox
                    pending = nil
                }
            }
        }
    }
}

/// What the on-screen controller holds; every change goes to the native pad at once.
@MainActor
final class VirtualPadState: ObservableObject {
    /// One per overlay; the window container asks it which touches are on a control.
    static let shared = VirtualPadState()
    @Published private(set) var buttons: UInt16 = 0
    /// The controller drawn (VirtualPadStyle.install sets it as a session starts).
    @Published var style: VirtualPadStyle = .xbox
    /// Each control's frame in window coordinates. A touch elsewhere goes to the game.
    var regions: [String: CGRect] = [:]

    func contains(windowPoint point: CGPoint) -> Bool {
        regions.values.contains { $0.insetBy(dx: -6, dy: -6).contains(point) }
    }
    private var left = CGPoint.zero, right = CGPoint.zero
    private var leftTrigger: UInt8 = 0, rightTrigger: UInt8 = 0

    func set(_ bit: UInt16, _ down: Bool) {
        let new = down ? buttons | bit : buttons & ~bit
        guard new != buttons else { return }
        buttons = new
        if down { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
        publish()
    }

    func setTrigger(left isLeft: Bool, _ down: Bool) {
        if isLeft { leftTrigger = down ? 255 : 0 } else { rightTrigger = down ? 255 : 0 }
        if down { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
        publish()
    }

    /// x and y from -1 to 1, y up.
    func setStick(left isLeft: Bool, _ point: CGPoint) {
        if isLeft { left = point } else { right = point }
        publish()
    }

    func reset() {
        buttons = 0; left = .zero; right = .zero; leftTrigger = 0; rightTrigger = 0
        publish()
    }

    private func axis(_ v: CGFloat) -> Int16 { Int16(max(-32767, min(32767, (v * 32767).rounded()))) }

    private func publish() {
        ideck_touch_gamepad_set_state(buttons, axis(left.x), axis(left.y), axis(right.x), axis(right.y),
                                      leftTrigger, rightTrigger)
    }
}

/// Mounts the controller in the window above the game's Metal layer. Touches that
/// miss a control fall through to the game (touch mouse, window buttons).
struct VirtualXboxControllerOverlay: UIViewRepresentable {
    final class PassThrough: UIView {
        // SwiftUI's hosting view answers every touch inside it, so the controls'
        // reported frames decide: only touches on a control stay here.
        override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
            let inWindow = window.map { convert(point, to: $0) } ?? point
            let onControl = MainActor.assumeIsolated { VirtualPadState.shared.contains(windowPoint: inWindow) }
            return onControl ? super.hitTest(point, with: event) : nil
        }
    }

    final class Mount: UIView {
        let container = PassThrough()
        let host = UIHostingController(rootView: VirtualXboxPad())
        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            host.view.backgroundColor = .clear
            container.backgroundColor = .clear
        }
        required init?(coder: NSCoder) { nil }
        override func didMoveToWindow() {
            super.didMoveToWindow()
            container.removeFromSuperview()
            guard let window else { return }
            if host.view.superview !== container {
                container.addSubview(host.view)
            }
            window.addSubview(container)
            window.bringSubviewToFront(container)
            setNeedsLayout()
        }
        override func layoutSubviews() {
            super.layoutSubviews()
            guard let window else { return }
            container.frame = convert(bounds, to: window)
            host.view.frame = container.bounds
        }
        override func removeFromSuperview() {
            container.removeFromSuperview()
            super.removeFromSuperview()
        }
    }

    func makeUIView(context: Context) -> Mount {
        ideck_touch_gamepad_set_enabled(1)
        return Mount()
    }

    func updateUIView(_ view: Mount, context: Context) {
        view.setNeedsLayout()
        if let window = view.window { window.bringSubviewToFront(view.container) }
    }

    static func dismantleUIView(_ view: Mount, coordinator: ()) {
        view.container.removeFromSuperview()
        ideck_touch_gamepad_set_enabled(0)
    }
}

/// The controller's layout: shoulders and triggers on top, D-pad and left stick on
/// the left, A B X Y and the right stick on the right, View / Guide / Menu between.
struct VirtualXboxPad: View {
    @ObservedObject private var pad = VirtualPadState.shared

    var body: some View {
        GeometryReader { geo in
            let unit = min(max(min(geo.size.width, geo.size.height) / 7.5, 40), 64)
            let ps = pad.style.isPlayStation
            ZStack {
                // Shoulders and triggers, below the 60 pt top bar.
                VStack {
                    HStack {
                        VStack(spacing: 8) {
                            TriggerButton(title: ps ? "L2" : "LT", pad: pad, left: true, unit: unit)
                            PadButton(title: ps ? "L1" : "LB", bit: VirtualXboxController.leftShoulder, pad: pad, width: unit * 1.6, height: unit * 0.7)
                        }
                        Spacer()
                        VStack(spacing: 8) {
                            TriggerButton(title: ps ? "R2" : "RT", pad: pad, left: false, unit: unit)
                            PadButton(title: ps ? "R1" : "RB", bit: VirtualXboxController.rightShoulder, pad: pad, width: unit * 1.6, height: unit * 0.7)
                        }
                    }
                    Spacer()
                }
                .padding(.top, RuntimeConfiguration.topBarHeight + 8)

                // Left side: D-pad above the left stick.
                VStack(alignment: .leading, spacing: unit * 0.4) {
                    Spacer()
                    DPad(pad: pad, unit: unit)
                    HStack(alignment: .bottom, spacing: 10) {
                        Stick(pad: pad, left: true, unit: unit)
                        PadButton(title: "L3", bit: VirtualXboxController.leftThumb, pad: pad, width: unit * 0.7, height: unit * 0.7)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                // Right side: A B X Y above the right stick.
                VStack(alignment: .trailing, spacing: unit * 0.4) {
                    Spacer()
                    FaceButtons(pad: pad, unit: unit, playStation: ps)
                    HStack(alignment: .bottom, spacing: 10) {
                        PadButton(title: "R3", bit: VirtualXboxController.rightThumb, pad: pad, width: unit * 0.7, height: unit * 0.7)
                        Stick(pad: pad, left: false, unit: unit)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .trailing)

                // Xbox: View, Guide, Menu. PlayStation: SELECT, ANALOG (DualShock and
                // DualShock 2) or the PS button (DualShock 3), START.
                VStack {
                    Spacer()
                    HStack(spacing: unit * 0.5) {
                        if ps {
                            PadButton(title: "SELECT", bit: VirtualXboxController.back, pad: pad, width: unit * 1.1, height: unit * 0.5)
                            if pad.style == .dualShock3 {
                                PadButton(symbol: "playstation.logo", fallback: "circle.circle", bit: VirtualXboxController.guide, pad: pad, width: unit * 0.8, height: unit * 0.8)
                            } else {
                                PadButton(title: "ANALOG", tint: Color(red: 1.0, green: 0.35, blue: 0.3), bit: VirtualXboxController.guide, pad: pad, width: unit * 1.1, height: unit * 0.5)
                            }
                            PadButton(title: "START", bit: VirtualXboxController.start, pad: pad, width: unit * 1.1, height: unit * 0.5)
                        } else {
                            PadButton(symbol: "rectangle.on.rectangle", bit: VirtualXboxController.back, pad: pad, width: unit * 0.8, height: unit * 0.6)
                            PadButton(symbol: "xbox.logo", fallback: "circle.circle", bit: VirtualXboxController.guide, pad: pad, width: unit * 0.8, height: unit * 0.8)
                            PadButton(symbol: "line.3.horizontal", bit: VirtualXboxController.start, pad: pad, width: unit * 0.8, height: unit * 0.6)
                        }
                    }
                    .padding(.bottom, 4)
                }
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 14)
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .onDisappear { pad.reset(); pad.regions = [:] }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(tr("Virtual controller") + " (" + pad.style.name + ")")
    }
}

private extension View {
    /// Reports this control's frame (window coordinates) for the touch pass-through.
    func padRegion(_ name: String) -> some View {
        onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { frame in
            VirtualPadState.shared.regions[name] = frame
        }
    }
}

private let padFill = Color.white.opacity(0.14)
private let padPressed = Color.white.opacity(0.42)
private let padStroke = Color.white.opacity(0.35)

/// A held button: down while a finger is on it.
private struct PadButton: View {
    var title: String? = nil
    var symbol: String? = nil
    var fallback: String? = nil
    var tint: Color? = nil
    let bit: UInt16
    @ObservedObject var pad: VirtualPadState
    var width: CGFloat
    var height: CGFloat
    @GestureState private var down = false

    var body: some View {
        let pressed = pad.buttons & bit != 0
        ZStack {
            Capsule().fill(pressed ? padPressed : padFill)
            Capsule().strokeBorder(tint ?? padStroke, lineWidth: 1.5)
            if let title {
                Text(title)
                    .font(.system(size: min(width, height) * (title.count > 3 ? 0.3 : 0.42), weight: .bold))
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
                    .foregroundColor(tint ?? .white)
            } else if let symbol {
                Image(systemName: UIImage(systemName: symbol) != nil ? symbol : (fallback ?? "circle"))
                    .font(.system(size: min(width, height) * 0.42, weight: .semibold))
                    .foregroundColor(tint ?? .white)
            }
        }
        .frame(width: width, height: height)
        .contentShape(Capsule())
        .padRegion("button-\(bit)")
        .gesture(DragGesture(minimumDistance: 0)
            .updating($down) { _, state, _ in state = true })
        .onChange(of: down) { _, isDown in pad.set(bit, isDown) }
        .accessibilityLabel(title ?? symbol ?? "")
    }
}

private struct TriggerButton: View {
    let title: String
    @ObservedObject var pad: VirtualPadState
    let left: Bool
    let unit: CGFloat
    @GestureState private var down = false

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10).fill(down ? padPressed : padFill)
            RoundedRectangle(cornerRadius: 10).strokeBorder(padStroke, lineWidth: 1.5)
            Text(title).font(.system(size: unit * 0.3, weight: .bold)).foregroundColor(.white)
        }
        .frame(width: unit * 1.6, height: unit * 0.7)
        .contentShape(Rectangle())
        .padRegion(left ? "lt" : "rt")
        .gesture(DragGesture(minimumDistance: 0).updating($down) { _, state, _ in state = true })
        .onChange(of: down) { _, isDown in pad.setTrigger(left: left, isDown) }
        .accessibilityLabel(title)
    }
}

private struct FaceButtons: View {
    @ObservedObject var pad: VirtualPadState
    let unit: CGFloat
    var playStation = false

    var body: some View {
        let size = unit * 0.95
        if playStation {
            // △ ○ ✕ □ in the PlayStation colours, on the Y B A X positions.
            VStack(spacing: unit * 0.05) {
                PadButton(symbol: "triangle", tint: Color(red: 0.25, green: 0.85, blue: 0.65), bit: VirtualXboxController.y, pad: pad, width: size, height: size)
                HStack(spacing: size * 0.9) {
                    PadButton(symbol: "square", tint: Color(red: 0.95, green: 0.5, blue: 0.8), bit: VirtualXboxController.x, pad: pad, width: size, height: size)
                    PadButton(symbol: "circle", tint: Color(red: 1.0, green: 0.35, blue: 0.35), bit: VirtualXboxController.b, pad: pad, width: size, height: size)
                }
                PadButton(symbol: "xmark", tint: Color(red: 0.45, green: 0.65, blue: 1.0), bit: VirtualXboxController.a, pad: pad, width: size, height: size)
            }
        } else {
            VStack(spacing: unit * 0.05) {
                PadButton(title: "Y", tint: Color(red: 1.0, green: 0.82, blue: 0.2), bit: VirtualXboxController.y, pad: pad, width: size, height: size)
                HStack(spacing: size * 0.9) {
                    PadButton(title: "X", tint: Color(red: 0.25, green: 0.55, blue: 1.0), bit: VirtualXboxController.x, pad: pad, width: size, height: size)
                    PadButton(title: "B", tint: Color(red: 1.0, green: 0.3, blue: 0.3), bit: VirtualXboxController.b, pad: pad, width: size, height: size)
                }
                PadButton(title: "A", tint: Color(red: 0.35, green: 0.85, blue: 0.35), bit: VirtualXboxController.a, pad: pad, width: size, height: size)
            }
        }
    }
}

/// One touch area for the D-pad: the finger's direction from the centre presses one
/// or two arrows (diagonals), as sliding a thumb over a real pad does.
private struct DPad: View {
    @ObservedObject var pad: VirtualPadState
    let unit: CGFloat
    @State private var held: UInt16 = 0

    var body: some View {
        let size = unit * 2.6
        ZStack {
            Image(systemName: "dpad.fill")
                .resizable()
                .scaledToFit()
                .foregroundColor(padFill)
            Image(systemName: "dpad")
                .resizable()
                .scaledToFit()
                .foregroundColor(padStroke)
        }
        .frame(width: size, height: size)
        .contentShape(Rectangle())
        .padRegion("dpad")
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { value in
                let dx = value.location.x - size / 2, dy = value.location.y - size / 2
                var bits: UInt16 = 0
                let dead = size * 0.12
                if dx < -dead { bits |= VirtualXboxController.dpadLeft }
                if dx > dead { bits |= VirtualXboxController.dpadRight }
                if dy < -dead { bits |= VirtualXboxController.dpadUp }
                if dy > dead { bits |= VirtualXboxController.dpadDown }
                apply(bits)
            }
            .onEnded { _ in apply(0) })
        .accessibilityLabel(tr("D-pad"))
    }

    private func apply(_ bits: UInt16) {
        guard bits != held else { return }
        let all = VirtualXboxController.dpadUp | VirtualXboxController.dpadDown
            | VirtualXboxController.dpadLeft | VirtualXboxController.dpadRight
        for bit in [VirtualXboxController.dpadUp, VirtualXboxController.dpadDown,
                    VirtualXboxController.dpadLeft, VirtualXboxController.dpadRight] where all & bit != 0 {
            pad.set(bit, bits & bit != 0)
        }
        held = bits
    }
}

private struct Stick: View {
    @ObservedObject var pad: VirtualPadState
    let left: Bool
    let unit: CGFloat
    @State private var knob = CGSize.zero

    var body: some View {
        let size = unit * 2.2, radius = size / 2
        ZStack {
            Circle().fill(padFill)
            Circle().strokeBorder(padStroke, lineWidth: 1.5)
            Circle().fill(Color.white.opacity(0.35))
                .frame(width: size * 0.45, height: size * 0.45)
                .offset(knob)
        }
        .frame(width: size, height: size)
        .contentShape(Circle())
        .padRegion(left ? "left-stick" : "right-stick")
        .gesture(DragGesture(minimumDistance: 0)
            .onChanged { value in
                var dx = value.location.x - radius, dy = value.location.y - radius
                let length = (dx * dx + dy * dy).squareRoot()
                let limit = radius * 0.75
                if length > limit { dx *= limit / length; dy *= limit / length }
                knob = CGSize(width: dx, height: dy)
                pad.setStick(left: left, CGPoint(x: dx / limit, y: -dy / limit))
            }
            .onEnded { _ in
                knob = .zero
                pad.setStick(left: left, .zero)
            })
        .accessibilityLabel(left ? tr("Left stick") : tr("Right stick"))
    }
}
