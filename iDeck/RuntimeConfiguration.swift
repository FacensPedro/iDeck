import Foundation
import CoreGraphics

enum RuntimeConfiguration {
    static func fittedSize(content: CGSize, available: CGSize) -> CGSize {
        guard content.width > 0, content.height > 0, available.width > 0, available.height > 0,
              content.width.isFinite, content.height.isFinite,
              available.width.isFinite, available.height.isFinite else { return .zero }
        let scale = min(available.width / content.width, available.height / content.height)
        return CGSize(width: content.width * scale, height: content.height * scale)
    }

    enum SurfaceMode: String, CaseIterable {
        case fit, fill, stretch, aspect

        init(saved: String) {
            self = Self(rawValue: saved) ?? .fit
        }
    }

    // Match Madeira's GameSurfaceLayout. The same geometric mapping is
    // used by the host Metal layer, the Win32 compositor and touch input.
    /// Height of the black bar above every game (performance figures, X, settings).
    static let topBarHeight: CGFloat = 60

    static func surfaceRect(guest: CGSize, drawable: CGSize = .zero,
                            bounds: CGRect, mode: SurfaceMode) -> CGRect {
        guard guest.width.isFinite, guest.height.isFinite,
              guest.width > 0, guest.height > 0,
              bounds.width.isFinite, bounds.height.isFinite,
              bounds.width > 0, bounds.height > 0 else { return bounds }
        // 3.2: every game keeps a black bar at the top for the performance figures and
        // the close/settings buttons (44 pt buttons + 8 pt above and below). The picture
        // is laid out below it in every mode, so it never covers them.
        let bar = topBarHeight
        let bounds = bounds.height > bar * 3
            ? CGRect(x: bounds.minX, y: bounds.minY + bar, width: bounds.width, height: bounds.height - bar)
            : bounds
        if mode == .stretch { return bounds }
        let useDrawable = mode == .aspect && drawable.width.isFinite &&
            drawable.height.isFinite && drawable.width > 0 && drawable.height > 0
        let shape = useDrawable ? drawable : guest
        // 3.1: no bars at the sides, in every game (Fit, the default, and Aspect).
        // The picture spans the screen's whole width; a picture shorter than the
        // screen leaves its spare height only at the top (the strip the performance
        // figures use), and one taller than the screen is fitted to its height.
        // Fill still crops, Stretch still fills both ways.
        if mode != .fill {
            let height = min(bounds.width * shape.height / shape.width, bounds.height)
            return CGRect(x: bounds.minX, y: bounds.maxY - height, width: bounds.width, height: height)
        }
        let sx = bounds.width / shape.width
        let sy = bounds.height / shape.height
        let scale = mode == .fill ? max(sx, sy) : min(sx, sy)
        let width = shape.width * scale
        let height = shape.height * scale
        return CGRect(x: bounds.minX + (bounds.width - width) / 2,
                      y: bounds.minY + (bounds.height - height) / 2,
                      width: width, height: height)
    }

    static func guestPoint(_ point: CGPoint, guest: CGSize, drawable: CGSize = .zero,
                           bounds: CGRect, mode: SurfaceMode) -> CGPoint? {
        guard guest.width.isFinite, guest.height.isFinite,
              guest.width > 0, guest.height > 0 else { return nil }
        let rect = surfaceRect(guest: guest, drawable: drawable, bounds: bounds, mode: mode)
        guard rect.width.isFinite, rect.height.isFinite,
              rect.width > 0, rect.height > 0 else { return nil }
        let x = (point.x - rect.minX) * guest.width / rect.width
        let y = (point.y - rect.minY) * guest.height / rect.height
        guard x.isFinite, y.isFinite else { return nil }
        return CGPoint(x: min(max(0, x), guest.width - 1),
                       y: min(max(0, y), guest.height - 1))
    }

    /// A window point on the presented picture to the same relative place in
    /// the game window's client area (guest monitor pixels).
    static func clientPoint(_ point: CGPoint, client: CGRect, guest: CGSize, drawable: CGSize = .zero,
                            bounds: CGRect, mode: SurfaceMode) -> CGPoint? {
        guard client.width > 0, client.height > 0, client.width.isFinite, client.height.isFinite else { return nil }
        let rect = surfaceRect(guest: guest, drawable: drawable, bounds: bounds, mode: mode)
        guard rect.width.isFinite, rect.height.isFinite, rect.width > 0, rect.height > 0 else { return nil }
        let u = min(max(0, (point.x - rect.minX) / rect.width), 1)
        let v = min(max(0, (point.y - rect.minY) / rect.height), 1)
        let x = client.minX + u * client.width
        let y = client.minY + v * client.height
        guard x.isFinite, y.isFinite else { return nil }
        return CGPoint(x: min(x, client.maxX - 1), y: min(y, client.maxY - 1))
    }

    struct Settings: Equatable {
        let resolutionWidth: Int
        let resolutionHeight: Int
        let framesPerSecond: Int
        let graphicsAPI: String
        let metalFXEnabled: Bool
        let avxEnabled: Bool
    }

    static func settings(for profile: WindowsGameProfile) -> Settings {
        let dimensions = profile.resolution.split(separator: "x")
        let width = dimensions.count == 2 ? Int(dimensions[0]) : nil
        let height = dimensions.count == 2 ? Int(dimensions[1]) : nil
        let fps = Int(profile.fpsLimit)
        return Settings(
            resolutionWidth: min(max(width ?? 1280, 320), 7680),
            resolutionHeight: min(max(height ?? 720, 240), 4320),
            framesPerSecond: min(max(fps ?? 30, 15), 240),
            graphicsAPI: ["Automatic", "DXMT", "D3D12"].contains(profile.graphicsAPI) ? profile.graphicsAPI : "Automatic",
            metalFXEnabled: profile.metalFXEnabled,
            avxEnabled: profile.avxEnabled
        )
    }
}
