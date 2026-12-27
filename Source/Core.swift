// Overpin's pure core: crop math, pin sizing and placement, the frame-rate policy, the full-screen visibility rule and
// window-list filtering. Foundation and CoreGraphics only, so all of it is unit tested (Tests/main.swift).

import CoreGraphics
import Foundation

// MARK: - Crop

/// A crop of a window, in unit coordinates: (0, 0) is the window's top-left corner, (1, 1) its bottom-right.
/// Stored in unit space so it keeps its place when the source window is resized.
struct UnitRect: Codable, Equatable, Sendable {
    var x: Double, y: Double, width: Double, height: Double

    static let full = UnitRect(x: 0, y: 0, width: 1, height: 1)
    /// The smallest crop, as a share of the window's width or height.
    static let minSide = 0.04

    var isFull: Bool { abs(x) < 1e-6 && abs(y) < 1e-6 && abs(width - 1) < 1e-6 && abs(height - 1) < 1e-6 }

    /// Kept inside the window and at least `minSide` on each side. Non-finite values fall back to the full window.
    var clamped: UnitRect {
        guard [x, y, width, height].allSatisfy(\.isFinite) else { return .full }
        let w = min(1, max(Self.minSide, width)), h = min(1, max(Self.minSide, height))
        return UnitRect(x: min(max(0, x), 1 - w), y: min(max(0, y), 1 - h), width: w, height: h)
    }
}

enum Crop {
    /// The crop of `window` (size in points) a drag from `a` to `b` describes, both in the same view coordinates
    /// (`view` is where the whole window is drawn, top-left origin). Nil for a drag too small to mean anything.
    static func unitRect(from a: CGPoint, to b: CGPoint, in view: CGRect, minPoints: CGFloat = 12) -> UnitRect? {
        guard view.width > 0, view.height > 0 else { return nil }
        let r = CGRect(x: min(a.x, b.x), y: min(a.y, b.y), width: abs(a.x - b.x), height: abs(a.y - b.y)).intersection(view)
        guard !r.isNull, r.width >= minPoints, r.height >= minPoints else { return nil }
        return UnitRect(x: Double((r.minX - view.minX) / view.width), y: Double((r.minY - view.minY) / view.height),
                        width: Double(r.width / view.width), height: Double(r.height / view.height)).clamped
    }

    /// The part of a window of `size` (points) a crop covers: ScreenCaptureKit's sourceRect (top-left origin, points).
    static func sourceRect(_ crop: UnitRect, windowSize size: CGSize) -> CGRect {
        let c = crop.clamped
        let r = CGRect(x: c.x * size.width, y: c.y * size.height, width: c.width * size.width, height: c.height * size.height)
        // Whole points, never outside the window.
        let x = floor(r.minX), y = floor(r.minY)
        return CGRect(x: x, y: y, width: max(1, min(size.width - x, ceil(r.maxX) - x)), height: max(1, min(size.height - y, ceil(r.maxY) - y)))
    }

    /// The aspect ratio (width / height) of what a pin shows.
    static func aspect(_ crop: UnitRect, windowSize size: CGSize) -> CGFloat {
        let r = sourceRect(crop, windowSize: size)
        return r.height > 0 ? r.width / r.height : 1
    }
}

// MARK: - Sizing and placement

enum PinGeometry {
    static let defaultMax = CGSize(width: 480, height: 360)
    static let minSize = CGSize(width: 120, height: 80)
    /// Gap between a new pin and the screen edge, and between cascaded pins.
    static let margin: CGFloat = 24
    static let cascade: CGFloat = 32

    /// `content` scaled to fit inside `box`, keeping its aspect ratio, never scaled up, never under `minSize`
    /// on both sides (very thin content may go under on one side to keep its shape).
    static func fit(_ content: CGSize, in box: CGSize = defaultMax) -> CGSize {
        guard content.width > 0, content.height > 0, content.width.isFinite, content.height.isFinite else { return minSize }
        var s = min(1, box.width / content.width, box.height / content.height)
        // Grow a tiny result until one side reaches the minimum.
        if content.width * s < minSize.width && content.height * s < minSize.height {
            s = min(minSize.width / content.width, minSize.height / content.height)
        }
        return CGSize(width: (content.width * s).rounded(), height: (content.height * s).rounded())
    }

    /// A new size for a pin resized to `proposed`, keeping `aspect` (width / height), between the minimum and the screen.
    static func resize(_ proposed: CGSize, aspect: CGFloat, screen: CGSize) -> CGSize {
        guard aspect > 0, aspect.isFinite else { return proposed }
        // The shape always wins: a very wide or tall picture may go under the minimum on its short side.
        var w = max(minSize.width, min(proposed.width, screen.width))
        var h = w / aspect
        if h < minSize.height { h = minSize.height; w = h * aspect }
        if w > screen.width { w = screen.width; h = w / aspect }
        if h > screen.height { h = screen.height; w = h * aspect }
        return CGSize(width: w.rounded(), height: h.rounded())
    }

    /// Where a new pin goes: the top-right corner of the visible screen area, stepped down-left for each pin already
    /// there (`index`), and always fully on screen. Screen coordinates with a bottom-left origin, like NSScreen.
    static func place(size: CGSize, index: Int, visible: CGRect) -> CGRect {
        let step = CGFloat(max(0, index % 6)) * cascade
        let origin = CGPoint(x: visible.maxX - margin - size.width - step, y: visible.maxY - margin - size.height - step)
        return keepOnScreen(CGRect(origin: origin, size: size), visible: visible)
    }

    /// Moves a frame so it is fully inside `visible`. A frame bigger than the screen is scaled down, keeping its shape.
    static func keepOnScreen(_ frame: CGRect, visible: CGRect) -> CGRect {
        let s = min(1, frame.width > 0 ? visible.width / frame.width : 1, frame.height > 0 ? visible.height / frame.height : 1)
        let w = s < 1 ? (frame.width * s).rounded(.down) : frame.width, h = s < 1 ? (frame.height * s).rounded(.down) : frame.height
        let x = min(max(frame.minX, visible.minX), visible.maxX - w)
        let y = min(max(frame.minY, visible.minY), visible.maxY - h)
        return CGRect(x: x, y: y, width: w, height: h)
    }

    /// Pixel size to capture for a pin: the pin's size on its screen, never more than the source shows, and at least 2.
    static func capturePixels(pinSize: CGSize, backingScale: CGFloat, source: CGSize, sourceScale: CGFloat) -> (width: Int, height: Int) {
        let wantW = pinSize.width * backingScale, wantH = pinSize.height * backingScale
        let maxW = source.width * sourceScale, maxH = source.height * sourceScale
        let s = min(1, maxW > 0 ? maxW / max(1, wantW) : 1, maxH > 0 ? maxH / max(1, wantH) : 1)
        func even(_ v: CGFloat) -> Int { max(2, Int((v * s).rounded()) & ~1) }
        return (even(wantW), even(wantH))
    }

    /// Where a picture of `aspect` (width / height) is drawn inside `bounds` when scaled to fit, centred (letterboxed).
    static func aspectFit(_ aspect: CGFloat, in bounds: CGRect) -> CGRect {
        guard aspect > 0, aspect.isFinite, bounds.width > 0, bounds.height > 0 else { return bounds }
        if bounds.width / bounds.height > aspect {
            let w = bounds.height * aspect
            return CGRect(x: bounds.minX + (bounds.width - w) / 2, y: bounds.minY, width: w, height: bounds.height)
        }
        let h = bounds.width / aspect
        return CGRect(x: bounds.minX, y: bounds.minY + (bounds.height - h) / 2, width: bounds.width, height: h)
    }

    /// Converts a top-left–origin rectangle (CoreGraphics window bounds) into AppKit's bottom-left screen space,
    /// given the height of the primary display.
    static func flip(_ r: CGRect, primaryHeight: CGFloat) -> CGRect {
        CGRect(x: r.minX, y: primaryHeight - r.maxY, width: r.width, height: r.height)
    }
}

// MARK: - Opacity

enum Opacity {
    static let min = 0.2, max = 1.0

    static func clamp(_ v: Double) -> Double { v.isFinite ? Swift.min(max, Swift.max(min, v)) : 1 }

    /// The percentage shown in the toolbar.
    static func percent(_ v: Double) -> Int { Int((clamp(v) * 100).rounded()) }
}

// MARK: - Frame rate

enum FrameRateMode: String, Codable, CaseIterable, Sendable {
    case smooth, balanced, light

    var fps: Int {
        switch self { case .smooth: 30; case .balanced: 15; case .light: 10 }
    }

    var label: String {
        switch self { case .smooth: "Smooth (30 fps)"; case .balanced: "Balanced (15 fps)"; case .light: "Light (10 fps)" }
    }
}

enum FrameRatePolicy {
    struct Inputs: Equatable, Sendable {
        var mode: FrameRateMode
        var lowPower = false
        var opacity = 1.0
        var thermalSerious = false
        var hidden = false
    }

    /// A pin's capture rate. Low Power Mode and a hot Mac halve it (at least 5), a mostly see-through pin
    /// (35% or less) needs no more than 10, a hidden pin runs at 1 so it resumes instantly without using power.
    static func fps(_ i: Inputs) -> Int {
        if i.hidden { return 1 }
        var f = i.mode.fps
        if i.lowPower || i.thermalSerious { f = max(5, f / 2) }
        if Opacity.clamp(i.opacity) <= 0.35 { f = min(f, 10) }
        return f
    }

    /// ScreenCaptureKit's minimumFrameInterval for a rate.
    static func interval(fps: Int) -> Double { 1 / Double(max(1, fps)) }
}

// MARK: - Full-screen visibility

enum Visibility {
    /// Whether a pin is on screen. Hidden pins (Hide All, or one you hid) stay hidden. Over another app's full-screen
    /// Space a pin hides unless you turned on Show over full-screen apps for it. While you crop a pin it stays up.
    static func shows(hiddenByUser: Bool, allHidden: Bool, showOverFullScreen: Bool, frontIsFullScreen: Bool, cropping: Bool = false) -> Bool {
        if cropping { return true }
        if hiddenByUser || allHidden { return false }
        if frontIsFullScreen && !showOverFullScreen { return false }
        return true
    }

    /// Whether a pin (top-left–origin screen rectangle) sits on one of the displays a full-screen app covers.
    /// The rule is per display: a full-screen app on one display leaves pins on the others alone.
    static func onFullScreenDisplay(_ pin: CGRect, fullScreenDisplays: [CGRect]) -> Bool {
        let c = CGPoint(x: pin.midX, y: pin.midY)
        return fullScreenDisplays.contains { $0.contains(c) }
    }
}

// MARK: - Window list

/// What Overpin knows about another app's window, from ScreenCaptureKit or the window server.
struct WindowInfo: Equatable, Sendable {
    var id: UInt32
    var pid: Int32
    var bundleID: String?
    var appName: String
    var title: String
    var frame: CGRect      // top-left origin, points
    var layer: Int
    var onScreen: Bool
}

enum WindowFilter {
    static let minSide: CGFloat = 60

    /// Windows worth offering in Pick Window: other apps' normal windows (layer 0), on screen, not tiny, not
    /// system furniture. Sorted by app, then title.
    static func pickable(_ windows: [WindowInfo], ownBundleID: String?, ownPID: Int32) -> [WindowInfo] {
        windows.filter { w in
            w.pid != ownPID && (ownBundleID == nil || w.bundleID != ownBundleID) && w.layer == 0 && w.onScreen &&
                w.frame.width >= minSide && w.frame.height >= minSide && !systemOwners.contains(w.bundleID ?? "") &&
                !(w.title.isEmpty && w.appName.isEmpty)
        }
        .sorted { ($0.appName.localizedLowercase, $0.title.localizedLowercase, $0.id) < ($1.appName.localizedLowercase, $1.title.localizedLowercase, $1.id) }
    }

    static let systemOwners: Set<String> = ["com.apple.dock", "com.apple.WindowManager", "com.apple.controlcenter",
                                             "com.apple.notificationcenterui", "com.apple.Spotlight", "com.apple.screencaptureui"]

    /// The window "Pin Front Window" means: the front-most normal window of the front app, from a front-to-back list.
    static func frontWindow(_ frontToBack: [WindowInfo], frontPID: Int32?, ownPID: Int32) -> WindowInfo? {
        guard let frontPID, frontPID != ownPID else { return nil }
        return frontToBack.first { $0.pid == frontPID && $0.layer == 0 && $0.frame.width >= minSide && $0.frame.height >= minSide }
    }

    /// A short label for a menu: "Safari: Apple Developer", titles cut to `max` characters.
    static func label(_ w: WindowInfo, max: Int = 60) -> String {
        let title = w.title.trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: .newlines).joined(separator: " ")
        let t = title.count > max ? String(title.prefix(max - 1)) + "…" : title
        if t.isEmpty { return w.appName }
        if w.appName.isEmpty { return t }
        return "\(w.appName): \(t)"
    }

    /// Finds a saved pin's window again at launch: same app, then exact title, then the one window whose title
    /// contains the saved one (or the other way round, ignoring case), then the only window of that app.
    static func match(bundleID: String, title: String, in windows: [WindowInfo]) -> WindowInfo? {
        let same = windows.filter { $0.bundleID == bundleID }
        if let exact = same.first(where: { $0.title == title }) { return exact }
        let t = title.lowercased()
        if t.count >= 3 {
            let near = same.filter { w in
                let o = w.title.lowercased()
                return o.count >= 3 && (o.contains(t) || t.contains(o))
            }
            if near.count == 1 { return near[0] }
        }
        return same.count == 1 ? same[0] : nil
    }
}

// MARK: - Source state

enum SourceState: Equatable, Sendable {
    case live
    /// Minimized, on another Space, or its app is hidden: the pin keeps the last frame with a Paused badge.
    case paused
    /// The window is gone: the pin fades out and closes.
    case closed
}

enum SourceWatch {
    /// From the window server's view of a pin's window (nil when it no longer exists).
    static func state(exists: Bool, onScreen: Bool) -> SourceState {
        guard exists else { return .closed }
        return onScreen ? .live : .paused
    }

    /// True when sampled pixel brightness (0...1) says the capture is all black, which is what macOS gives for
    /// DRM-protected video. Needs a few samples, all very dark.
    /// A pin closes only when its window is missing on two checks in a row (one failed window-list read is not enough).
    static let missesToClose = 2

    /// Stage Manager reports a set-aside window at its thumbnail's size in the side strip (about 80 x 100 points),
    /// in a different shape. Real windows are almost never that small, so a window that suddenly shrinks below
    /// `thumbnailSide` on both sides from at least twice that is treated as set aside: the pin keeps its shape and
    /// shows Paused instead of taking the thumbnail's shape.
    static let thumbnailSide: CGFloat = 160

    static func looksSetAside(was: CGSize, now: CGSize) -> Bool {
        now.width < thumbnailSide && now.height < thumbnailSide
            && was.width >= thumbnailSide * 2 && was.height >= thumbnailSide
    }

    static func looksBlank(_ samples: [Double]) -> Bool {
        samples.count >= 8 && samples.allSatisfy { $0 < 0.03 }
    }
}

// MARK: - Limits

enum PinLimits {
    static let max = 6

    static func canAdd(current: Int) -> Bool { current < max }
}
