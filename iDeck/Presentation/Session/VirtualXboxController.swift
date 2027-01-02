// VirtualXboxController.swift
// 3.3: an on-screen controller over the running Windows game. It feeds the native
// touch gamepad (DirectInputBridge.mm), which games read as an XInput pad in the
// first free slot (and as the HID pad when that output is on).
// Windows games (Steam, GOG, Epic, EA app, .exe) and console games share it.

import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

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

/// What the on-screen controller holds; every change goes to the native pad at once.
@MainActor
final class VirtualPadState: ObservableObject {
    /// One per overlay; the window container asks it which touches are on a control.
    static let shared = VirtualPadState()
    /// Not published: a press must not redraw every control. Each control draws its own
    /// pressed look from its finger.
    private(set) var buttons: UInt16 = 0
    private let haptic = UIImpactFeedbackGenerator(style: .light)
    /// Each control's frame in the pad's own coordinate space, which starts at the corner of
    /// the container that holds the pad. A touch elsewhere goes to the game.
    var regions: [String: CGRect] = [:]
    static let space = "ideck-virtual-pad"

    func contains(padPoint point: CGPoint) -> Bool {
        regions.values.contains { $0.insetBy(dx: -6, dy: -6).contains(point) }
    }
    private var left = CGPoint.zero, right = CGPoint.zero
    private var leftTrigger: UInt8 = 0, rightTrigger: UInt8 = 0

    /// A game reads the pad once per frame, so a tap shorter than a frame would never be seen:
    /// every press is held at least this long before it is let go.
    static let minimumHold: TimeInterval = 0.2
    private var pressedAt: [String: Date] = [:]
    private var pendingRelease: [String: Task<Void, Never>] = [:]

    private func press(_ key: String) {
        pendingRelease.removeValue(forKey: key)?.cancel()
        pressedAt[key] = Date()
        haptic.impactOccurred()
    }

    private func release(_ key: String, _ apply: @escaping @MainActor () -> Void) {
        let held = pressedAt[key].map { Date().timeIntervalSince($0) } ?? Self.minimumHold
        let remaining = Self.minimumHold - held
        guard remaining > 0 else { apply(); return }
        pendingRelease[key]?.cancel()
        pendingRelease[key] = Task { @MainActor in
            try? await Task.sleep(nanoseconds: UInt64(remaining * 1_000_000_000))
            if !Task.isCancelled { apply() }
        }
    }

    func set(_ bit: UInt16, _ down: Bool) {
        let key = "button-\(bit)"
        if down {
            // Also called for every move of a finger that stays down: only a new press counts.
            guard buttons & bit == 0 || pendingRelease[key] != nil else { return }
            press(key)
            apply(buttons | bit)
        } else if buttons & bit != 0 {
            release(key) { [weak self] in
                guard let self else { return }
                self.pendingRelease[key] = nil
                self.apply(self.buttons & ~bit)
            }
        }
    }

    private func apply(_ new: UInt16) {
        guard new != buttons else { return }
        buttons = new
        publish()
    }

    func setTrigger(left isLeft: Bool, _ down: Bool) {
        let key = isLeft ? "lt" : "rt"
        if down {
            guard (isLeft ? leftTrigger : rightTrigger) == 0 || pendingRelease[key] != nil else { return }
            press(key)
            if isLeft { leftTrigger = 255 } else { rightTrigger = 255 }
            publish()
        } else {
            release(key) { [weak self] in
                guard let self else { return }
                self.pendingRelease[key] = nil
                if isLeft { self.leftTrigger = 0 } else { self.rightTrigger = 0 }
                self.publish()
            }
        }
    }

    /// x and y from -1 to 1, y up.
    func setStick(left isLeft: Bool, _ point: CGPoint) {
        if isLeft { left = point } else { right = point }
        publish()
    }

    func reset() {
        pendingRelease.values.forEach { $0.cancel() }
        pendingRelease = [:]; pressedAt = [:]
        buttons = 0; left = .zero; right = .zero; leftTrigger = 0; rightTrigger = 0
        publish()
    }

    private func axis(_ v: CGFloat) -> Int16 { Int16(max(-32767, min(32767, (v * 32767).rounded()))) }

    /// A receiver that wants the same pad state.
    var sink: ((UInt16, Int16, Int16, Int16, Int16, UInt8, UInt8) -> Void)?

    private func publish() {
        ideck_touch_gamepad_set_state(buttons, axis(left.x), axis(left.y), axis(right.x), axis(right.y),
                                      leftTrigger, rightTrigger)
        sink?(buttons, axis(left.x), axis(left.y), axis(right.x), axis(right.y), leftTrigger, rightTrigger)
    }
}

/// Mounts the controller in the window above the game's Metal layer. Touches that
/// miss a control fall through to the game (touch mouse, window buttons).
struct VirtualXboxControllerOverlay: UIViewRepresentable {
    final class PassThrough: UIView {
        // SwiftUI's hosting view answers every touch inside it, so the controls'
        // reported frames decide: only touches on a control stay here.
        override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
            // The pad fills this view, so the touch is already in the pad's coordinates.
            let onControl = MainActor.assumeIsolated { VirtualPadState.shared.contains(padPoint: point) }
            return onControl ? super.hitTest(point, with: event) : nil
        }
    }

    final class Mount: UIView {
        let container = PassThrough()
        let host = UIHostingController(rootView: VirtualXboxPad())
        /// Pads on screen. SwiftUI may make the next one before it takes the last one down,
        /// and that late take-down must not switch the new pad off.
        static var live = 0
        override init(frame: CGRect) {
            super.init(frame: frame)
            isUserInteractionEnabled = false
            host.view.backgroundColor = .clear
            container.backgroundColor = .clear
            NotificationCenter.default.addObserver(self, selector: #selector(resume),
                                                   name: UIApplication.didBecomeActiveNotification, object: nil)
        }
        /// The window's own recognisers (iOS watching for its swipes near the edges,
        /// where the pad sits) may hold a touch back before the controls see it.
        private func releaseHeldTouches(in window: UIWindow) {
            for recognizer in window.gestureRecognizers ?? [] {
                recognizer.delaysTouchesBegan = false
                recognizer.delaysTouchesEnded = false
            }
        }
        /// Back from another app or from the lock screen: nothing is held any more, the
        /// native pad is on, and the controls are above the game again.
        @objc private func resume() {
            VirtualPadState.shared.reset()
            ideck_touch_gamepad_set_enabled(1)
            window?.bringSubviewToFront(container)
            if let window { releaseHeldTouches(in: window) }
            setNeedsLayout()
            SteamLog.event("[pad] on-screen controller resumed: \(VirtualPadState.shared.regions.count) controls")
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
            releaseHeldTouches(in: window)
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
        Mount.live += 1
        ideck_touch_gamepad_set_enabled(1)
        return Mount()
    }

    func updateUIView(_ view: Mount, context: Context) {
        ideck_touch_gamepad_set_enabled(1)
        view.setNeedsLayout()
        if let window = view.window { window.bringSubviewToFront(view.container) }
    }

    static func dismantleUIView(_ view: Mount, coordinator: ()) {
        view.container.removeFromSuperview()
        Mount.live -= 1
        if Mount.live <= 0 {
            Mount.live = 0
            ideck_touch_gamepad_set_enabled(0)
        }
    }
}

/// Where each control of the on-screen controller sits and how big it is, kept between
/// games. "Edit Controls" in the in-game menu turns on `editing`: controls are dragged and
/// resized instead of pressed. 3.4.
@MainActor
final class VirtualPadLayout: ObservableObject {
    static let shared = VirtualPadLayout()
    struct Item: Codable, Equatable { var dx: Double = 0, dy: Double = 0, scale: Double = 1 }
    /// Names for the editing bar, in the order they appear in the layout.
    static let titles: [String: String] = [
        "lt": "LT", "lb": "LB", "rt": "RT", "rb": "RB", "dpad": "D-pad", "lstick": "Left stick",
        "face": "A B X Y", "rstick": "Right stick", "view": "Switch window", "guide": "Close the game", "menu": "Settings"]
    private static let key = "virtualPadLayout.v1", opacityKey = "virtualPadOpacity"

    @Published private(set) var items: [String: Item] = [:]
    @Published var opacity: Double = 1 { didSet { UserDefaults.standard.set(opacity, forKey: Self.opacityKey) } }
    @Published var editing = false {
        didSet { if editing { VirtualPadState.shared.reset() } else { selected = nil } }
    }
    @Published var selected: String?

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.key),
           let saved = try? JSONDecoder().decode([String: Item].self, from: data) { items = saved }
        let stored = UserDefaults.standard.object(forKey: Self.opacityKey) as? Double
        opacity = min(1, max(0.2, stored ?? 1))
    }

    func item(_ key: String) -> Item { items[key] ?? Item() }
    func scale(_ key: String) -> CGFloat { CGFloat(item(key).scale) }

    func move(_ key: String, to offset: CGSize) {
        var current = item(key)
        current.dx = Double(offset.width); current.dy = Double(offset.height)
        items[key] = current
        save()
    }

    func setScale(_ key: String, _ value: Double) {
        var current = item(key)
        current.scale = min(1.8, max(0.6, value))
        items[key] = current
        save()
    }

    func reset() {
        items = [:]
        opacity = 1
        save()
    }

    /// The layout as text, for sharing it through the clipboard.
    private struct Shared: Codable {
        var iDeckPadLayout = 1
        var opacity: Double
        var items: [String: Item]
    }

    var sharedText: String {
        (try? JSONEncoder().encode(Shared(opacity: opacity, items: items)))
            .flatMap { String(data: $0, encoding: .utf8) } ?? ""
    }

    /// Takes a shared layout. False when the text is not one.
    func apply(sharedText: String) -> Bool {
        guard sharedText.utf8.count < 10_000,
              let layout = try? JSONDecoder().decode(Shared.self, from: Data(sharedText.utf8)),
              layout.iDeckPadLayout == 1 else { return false }
        items = layout.items.filter { Self.titles[$0.key] != nil }.mapValues { item in
            Item(dx: min(3000, max(-3000, item.dx)), dy: min(3000, max(-3000, item.dy)),
                 scale: min(1.8, max(0.6, item.scale)))
        }
        opacity = min(1, max(0.2, layout.opacity))
        save()
        return true
    }

    private func save() {
        if let data = try? JSONEncoder().encode(items) { UserDefaults.standard.set(data, forKey: Self.key) }
    }
}

/// Puts one control where the layout says; while editing, a finger drags it and a tap selects it.
private struct PadLayoutItem: ViewModifier {
    let key: String
    @ObservedObject private var layout = VirtualPadLayout.shared
    @GestureState private var drag = CGSize.zero

    func body(content: Content) -> some View {
        let item = layout.item(key)
        let selected = layout.selected == key
        content
            .allowsHitTesting(!layout.editing)
            .overlay {
                if layout.editing {
                    RoundedRectangle(cornerRadius: 10)
                        .strokeBorder(selected ? Color.yellow : Color.white.opacity(0.75),
                                      style: StrokeStyle(lineWidth: selected ? 3 : 1.5, dash: [6, 4]))
                        .background(Color.white.opacity(0.001))
                        .contentShape(Rectangle())
                        .onTapGesture { layout.selected = key }
                        .gesture(DragGesture(minimumDistance: 2)
                            .updating($drag) { value, state, _ in state = value.translation }
                            .onChanged { _ in if layout.selected != key { layout.selected = key } }
                            .onEnded { value in
                                layout.move(key, to: CGSize(width: item.dx + value.translation.width,
                                                            height: item.dy + value.translation.height))
                            })
                }
            }
            .offset(x: item.dx + drag.width, y: item.dy + drag.height)
    }
}

private extension View {
    func padItem(_ key: String) -> some View { modifier(PadLayoutItem(key: key)) }
}

/// The bar shown while the layout is being edited.
private struct PadEditBar: View {
    @ObservedObject var layout = VirtualPadLayout.shared

    var body: some View {
        VStack(spacing: 8) {
            Text(layout.selected.flatMap { VirtualPadLayout.titles[$0] }.map { tr($0) }
                 ?? tr("Drag a control to move it; tap one to resize it."))
                .font(.subheadline.weight(.semibold))
            HStack(spacing: 10) {
                Image(systemName: "arrow.up.left.and.arrow.down.right")
                Slider(value: Binding(
                    get: { layout.selected.map { layout.item($0).scale } ?? 1 },
                    set: { value in if let key = layout.selected { layout.setScale(key, value) } }),
                       in: 0.6...1.8)
                    .disabled(layout.selected == nil)
            }
            HStack(spacing: 10) {
                Image(systemName: "circle.lefthalf.filled")
                Slider(value: $layout.opacity, in: 0.2...1)
            }
            HStack {
                Button(tr("Reset")) { layout.reset() }
                Spacer()
                Button(tr("Copy layout")) { UIPasteboard.general.string = layout.sharedText }
                Spacer()
                Button(tr("Paste layout")) {
                    layout.selected = nil
                    _ = layout.apply(sharedText: UIPasteboard.general.string ?? "")
                }
                Spacer()
                Button(tr("Done")) { layout.editing = false }.fontWeight(.semibold)
            }
        }
        .font(.footnote)
        .foregroundStyle(.white)
        .tint(.white)
        .padding(14)
        .frame(width: 330)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(Color.black.opacity(0.78)))
        .padRegion("edit-bar")
        .onDisappear { VirtualPadState.shared.regions["edit-bar"] = nil }
    }
}

/// The controller's layout: shoulders and triggers on top, D-pad and left stick on
/// the left, A B X Y and the right stick on the right, View / Guide / Menu between.
struct VirtualXboxPad: View {
    private let pad = VirtualPadState.shared
    @ObservedObject private var layout = VirtualPadLayout.shared

    var body: some View {
        GeometryReader { geo in
            let unit = min(max(min(geo.size.width, geo.size.height) / 7.5, 40), 64)
            ZStack {
              ZStack {
                // Shoulders and triggers, below the 60 pt top bar.
                VStack {
                    HStack {
                        VStack(spacing: 8) {
                            TriggerButton(title: "LT", pad: pad, left: true, unit: unit * layout.scale("lt")).padItem("lt")
                            PadButton(title: "LB", bit: VirtualXboxController.leftShoulder, pad: pad, width: unit * 1.6 * layout.scale("lb"), height: unit * 0.7 * layout.scale("lb")).padItem("lb")
                        }
                        Spacer()
                        VStack(spacing: 8) {
                            TriggerButton(title: "RT", pad: pad, left: false, unit: unit * layout.scale("rt")).padItem("rt")
                            PadButton(title: "RB", bit: VirtualXboxController.rightShoulder, pad: pad, width: unit * 1.6 * layout.scale("rb"), height: unit * 0.7 * layout.scale("rb")).padItem("rb")
                        }
                    }
                    Spacer()
                }
                .padding(.top, RuntimeConfiguration.topBarHeight + 8)

                // Left side: D-pad above the left stick.
                VStack(alignment: .leading, spacing: unit * 0.4) {
                    Spacer()
                    DPad(pad: pad, unit: unit * layout.scale("dpad")).padItem("dpad")
                    Stick(pad: pad, left: true, unit: unit * layout.scale("lstick")).padItem("lstick")
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                // Right side: A B X Y above the right stick.
                VStack(alignment: .trailing, spacing: unit * 0.4) {
                    Spacer()
                    FaceButtons(pad: pad, unit: unit * layout.scale("face")).padItem("face")
                    Stick(pad: pad, left: false, unit: unit * layout.scale("rstick")).padItem("rstick")
                }
                .frame(maxWidth: .infinity, alignment: .trailing)

                // View, Guide, Menu.
                VStack {
                    Spacer()
                    HStack(spacing: unit * 0.5) {
                        PadActionButton(symbol: "rectangle.on.rectangle", label: "Switch window", width: unit * 0.8 * layout.scale("view"), height: unit * 0.6 * layout.scale("view")) {
                            let keys: [Int32] = [0x12, 0x09]   // Alt+Tab
                            keys.withUnsafeBufferPointer { _ = ideck_wineprocess_press_keys($0.baseAddress, Int32($0.count)) }
                        }.padItem("view")
                        PadActionButton(symbol: "house.fill", label: "Close the game", width: unit * 0.8 * layout.scale("guide"), height: unit * 0.8 * layout.scale("guide")) {
                            VirtualPadActions.shared.close?()
                        }.padItem("guide")
                        PadActionButton(symbol: "line.3.horizontal", label: "Settings", width: unit * 0.8 * layout.scale("menu"), height: unit * 0.6 * layout.scale("menu")) {
                            VirtualPadActions.shared.menu?()
                        }.padItem("menu")
                    }
                    .padding(.bottom, 4)
                }
              }
              .opacity(layout.opacity)
              if layout.editing {
                  VStack { PadEditBar().padding(.top, RuntimeConfiguration.topBarHeight + 8); Spacer() }
              }
            }
            .padding(.horizontal, 18)
            .padding(.bottom, 14)
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .coordinateSpace(name: VirtualPadState.space)
        // The controls' frames are kept: they are reported only when they change, so a pad
        // that came back after another screen covered it would let every touch through.
        .onDisappear { pad.reset(); layout.editing = false }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(tr("Virtual controller") + " (Xbox)")
    }
}

private extension View {
    /// Reports this control's frame (pad coordinates) for the touch pass-through.
    func padRegion(_ name: String) -> some View {
        onGeometryChange(for: CGRect.self) { $0.frame(in: .named(VirtualPadState.space)) } action: { frame in
            VirtualPadState.shared.regions[name] = frame
        }
    }
}

/// Dark base under every control so it reads on a bright game picture.
private let padBackdrop = Color.black.opacity(0.45)
private let padFill = Color.white.opacity(0.14)
private let padPressed = Color.white.opacity(0.42)
private let padStroke = Color.white.opacity(0.35)

/// What the three buttons under the pad do in iDeck itself (the game screen sets them).
@MainActor
final class VirtualPadActions {
    static let shared = VirtualPadActions()
    var close: (() -> Void)?
    var menu: (() -> Void)?
}

/// A button that does something in iDeck when it is tapped, instead of being held for the game.
private struct PadActionButton: View {
    let symbol: String
    let label: String
    let width: CGFloat
    let height: CGFloat
    let action: () -> Void
    @GestureState private var down = false

    var body: some View {
        ZStack {
            Capsule().fill(padBackdrop)
            Capsule().fill(down ? padPressed : padFill)
            Capsule().strokeBorder(padStroke, lineWidth: 1.5)
            Image(systemName: symbol)
                .font(.system(size: min(width, height) * 0.42, weight: .semibold))
                .foregroundColor(.white)
        }
        .frame(width: width, height: height)
        .contentShape(Capsule())
        .padRegion("action-\(symbol)")
        .gesture(DragGesture(minimumDistance: 0)
            .updating($down) { _, state, _ in state = true }
            .onEnded { value in
                let inside = CGRect(x: 0, y: 0, width: width, height: height).insetBy(dx: -10, dy: -10).contains(value.location)
                guard inside else { return }
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                action()
            })
        .accessibilityLabel(tr(label))
        .accessibilityAddTraits(.isButton)
    }
}

/// Reports a finger on a control the moment it lands: where it is, then nil when it
/// lifts or the touch is cancelled. A recogniser gets the touch without waiting
/// for SwiftUI's or the system's other gestures.
private struct PadTouch: UIViewRepresentable {
    let change: @MainActor (CGPoint?) -> Void

    final class Recognizer: UIGestureRecognizer {
        var change: (@MainActor (CGPoint?) -> Void)?
        private var finger: UITouch?

        override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
            guard finger == nil, let touch = touches.first else { return }
            finger = touch
            state = .began
            change?(touch.location(in: view))
        }
        override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
            guard let finger, touches.contains(finger) else { return }
            state = .changed
            change?(finger.location(in: view))
        }
        override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent) { lift(touches, .ended) }
        override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent) { lift(touches, .cancelled) }
        private func lift(_ touches: Set<UITouch>, _ end: UIGestureRecognizer.State) {
            guard let finger, touches.contains(finger) else { return }
            self.finger = nil
            state = end
            change?(nil)
        }
        override func reset() {
            super.reset()
            if finger != nil { finger = nil; change?(nil) }
        }
        override func canBePrevented(by preventingGestureRecognizer: UIGestureRecognizer) -> Bool { false }
        override func canPrevent(_ preventedGestureRecognizer: UIGestureRecognizer) -> Bool { false }
    }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        view.isMultipleTouchEnabled = true
        let recognizer = Recognizer(target: nil, action: nil)
        recognizer.cancelsTouchesInView = false
        recognizer.delaysTouchesBegan = false
        recognizer.delaysTouchesEnded = false
        recognizer.change = change
        view.addGestureRecognizer(recognizer)
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        (view.gestureRecognizers?.first as? Recognizer)?.change = change
    }
}

/// A held button: down while a finger is on it.
private struct PadButton: View {
    var title: String? = nil
    var symbol: String? = nil
    var fallback: String? = nil
    var tint: Color? = nil
    let bit: UInt16
    let pad: VirtualPadState
    var width: CGFloat
    var height: CGFloat
    @State private var down = false

    var body: some View {
        let pressed = down
        ZStack {
            Capsule().fill(padBackdrop)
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
        .overlay(PadTouch { point in
            down = point != nil
            pad.set(bit, point != nil)
        })
        .accessibilityLabel(title ?? symbol ?? "")
    }
}

private struct TriggerButton: View {
    let title: String
    let pad: VirtualPadState
    let left: Bool
    let unit: CGFloat
    @State private var down = false

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10).fill(padBackdrop)
            RoundedRectangle(cornerRadius: 10).fill(down ? padPressed : padFill)
            RoundedRectangle(cornerRadius: 10).strokeBorder(padStroke, lineWidth: 1.5)
            Text(title).font(.system(size: unit * 0.3, weight: .bold)).foregroundColor(.white)
        }
        .frame(width: unit * 1.6, height: unit * 0.7)
        .contentShape(Rectangle())
        .padRegion(left ? "lt" : "rt")
        .overlay(PadTouch { point in
            down = point != nil
            pad.setTrigger(left: left, point != nil)
        })
        .accessibilityLabel(title)
    }
}

private struct FaceButtons: View {
    let pad: VirtualPadState
    let unit: CGFloat

    var body: some View {
        let size = unit * 0.95
        VStack(spacing: unit * 0.05) {
            PadButton(title: "Y", tint: Color(red: 1.0, green: 0.82, blue: 0.2), bit: VirtualXboxController.y, pad: pad, width: size, height: size)
            HStack(spacing: size * 0.9) {
                PadButton(title: "X", tint: Color(red: 0.25, green: 0.55, blue: 1.0), bit: VirtualXboxController.x, pad: pad, width: size, height: size)
                PadButton(title: "B", tint: Color(red: 1.0, green: 0.3, blue: 0.3), bit: VirtualXboxController.b, pad: pad, width: size, height: size)
            }
            PadButton(title: "A", tint: Color(red: 0.35, green: 0.85, blue: 0.35), bit: VirtualXboxController.a, pad: pad, width: size, height: size)
        }
        .padding(unit * 0.3)
    }
}

/// One arrow of the D-pad: its own rounded base, lit while held.
private struct DPadArrow: View {
    let symbol: String
    let size: CGFloat
    let lit: Bool

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.28, style: .continuous).fill(padBackdrop)
            RoundedRectangle(cornerRadius: size * 0.28, style: .continuous).fill(lit ? padPressed : padFill)
            RoundedRectangle(cornerRadius: size * 0.28, style: .continuous).strokeBorder(padStroke, lineWidth: 1.5)
            Image(systemName: symbol)
                .font(.system(size: size * 0.4))
                .foregroundColor(.white.opacity(0.85))
        }
        .frame(width: size, height: size)
    }
}

/// One touch area for the D-pad: the finger's direction from the centre presses one
/// or two arrows (diagonals), as sliding a thumb over a real pad does.
private struct DPad: View {
    let pad: VirtualPadState
    let unit: CGFloat
    @State private var held: UInt16 = 0

    var body: some View {
        let size = unit * 2.6
        let key = size * 0.36, reach = size * 0.32
        ZStack {
            // Each arrow has its own base, as every other control does.
            DPadArrow(symbol: "arrowtriangle.up.fill", size: key, lit: held & VirtualXboxController.dpadUp != 0)
                .offset(y: -reach)
            DPadArrow(symbol: "arrowtriangle.down.fill", size: key, lit: held & VirtualXboxController.dpadDown != 0)
                .offset(y: reach)
            DPadArrow(symbol: "arrowtriangle.left.fill", size: key, lit: held & VirtualXboxController.dpadLeft != 0)
                .offset(x: -reach)
            DPadArrow(symbol: "arrowtriangle.right.fill", size: key, lit: held & VirtualXboxController.dpadRight != 0)
                .offset(x: reach)
        }
        .frame(width: size, height: size)
        .contentShape(Rectangle())
        .padRegion("dpad")
        .overlay(PadTouch { point in
                guard let point else { apply(0); return }
                let dx = point.x - size / 2, dy = point.y - size / 2
                var bits: UInt16 = 0
                let dead = size * 0.12
                if dx < -dead { bits |= VirtualXboxController.dpadLeft }
                if dx > dead { bits |= VirtualXboxController.dpadRight }
                if dy < -dead { bits |= VirtualXboxController.dpadUp }
                if dy > dead { bits |= VirtualXboxController.dpadDown }
                apply(bits)
        })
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

/// A stick. A quick tap on it, without pushing it, clicks it (L3 / R3), so there is no
/// separate button for that.
private struct Stick: View {
    let pad: VirtualPadState
    let left: Bool
    let unit: CGFloat
    @State private var knob = CGSize.zero
    @State private var touchStart: Date?
    @State private var travel: CGFloat = 0

    var body: some View {
        let size = unit * 2.2, radius = size / 2
        ZStack {
            Circle().fill(padBackdrop)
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
                if touchStart == nil { touchStart = Date() }
                travel = max(travel, min(length, limit) / limit)
                pad.setStick(left: left, CGPoint(x: dx / limit, y: -dy / limit))
            }
            .onEnded { _ in
                knob = .zero
                pad.setStick(left: left, .zero)
                let quick = touchStart.map { Date().timeIntervalSince($0) < 0.3 } ?? false
                if quick && travel < 0.3 { click() }
                touchStart = nil
                travel = 0
            })
        .accessibilityLabel(left ? tr("Left stick") : tr("Right stick"))
    }

    private func click() {
        let bit = left ? VirtualXboxController.leftThumb : VirtualXboxController.rightThumb
        pad.set(bit, true)
        Task { @MainActor [pad] in
            try? await Task.sleep(nanoseconds: 120_000_000)
            pad.set(bit, false)
        }
    }
}
