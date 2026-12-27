// Finding windows to pin, watching them, the Screen Recording permission and the optional Accessibility raise.
//
// - Window lists come from ScreenCaptureKit (needs Screen Recording) and the window server (bounds and on-screen
//   state, which need no permission). Titles are only read to label menus; nothing is stored unless you turn on
//   Restore pins at launch.
// - Accessibility is optional and only used to raise the exact window when you click a pin.

import AppKit
@preconcurrency import ScreenCaptureKit

enum Sources {
    /// Every window the window server reports, front to back. Titles may be empty without Screen Recording.
    static func frontToBack(onScreenOnly: Bool = true) -> [WindowInfo] {
        let options: CGWindowListOption = onScreenOnly ? [.optionOnScreenOnly, .excludeDesktopElements] : [.excludeDesktopElements]
        guard let list = CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]] else { return [] }
        return list.compactMap(info)
    }

    /// The window server's current view of one window: nil when it no longer exists.
    /// Reads the full list: `.optionIncludingWindow` on its own returns nothing for a window that is off screen
    /// (minimized, app hidden, another Space, Stage Manager set aside), which would close the pin instead of pausing it.
    static func current(_ id: CGWindowID) -> WindowInfo? {
        guard let list = CGWindowListCopyWindowInfo([.optionAll], kCGNullWindowID) as? [[String: Any]] else { return nil }
        return list.lazy.compactMap(info).first { $0.id == id }
    }

    private static func info(_ d: [String: Any]) -> WindowInfo? {
        guard let id = d[kCGWindowNumber as String] as? UInt32, let pid = d[kCGWindowOwnerPID as String] as? Int32,
              let b = d[kCGWindowBounds as String] as? [String: Any], let frame = CGRect(dictionaryRepresentation: b as CFDictionary)
        else { return nil }
        let app = NSRunningApplication(processIdentifier: pid)
        return WindowInfo(id: id, pid: pid, bundleID: app?.bundleIdentifier,
                          appName: (d[kCGWindowOwnerName as String] as? String) ?? app?.localizedName ?? "",
                          title: (d[kCGWindowName as String] as? String) ?? "", frame: frame,
                          layer: (d[kCGWindowLayer as String] as? Int) ?? 0, onScreen: (d[kCGWindowIsOnscreen as String] as? Bool) ?? false)
    }

    /// ScreenCaptureKit's windows, as WindowInfo plus the SCWindow needed to capture each one.
    static func shareable() async throws -> [(info: WindowInfo, window: SCWindow)] {
        let content = try await SCShareableContent.excludingDesktopWindows(true, onScreenWindowsOnly: false)
        return content.windows.compactMap { w in
            guard let app = w.owningApplication else { return nil }
            return (WindowInfo(id: w.windowID, pid: app.processID, bundleID: app.bundleIdentifier, appName: app.applicationName,
                               title: w.title ?? "", frame: w.frame, layer: w.windowLayer, onScreen: w.isOnScreen), w)
        }
    }

    /// The backing scale of the screen a window (top-left–origin bounds) is mostly on.
    @MainActor static func scale(for frame: CGRect) -> CGFloat {
        let primary = NSScreen.screens.first?.frame.height ?? 0
        let r = PinGeometry.flip(frame, primaryHeight: primary)
        let best = NSScreen.screens.max { a, b in area(a.frame.intersection(r)) < area(b.frame.intersection(r)) }
        return best?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
    }

    private static func area(_ r: CGRect) -> CGFloat { r.isNull ? 0 : r.width * r.height }
}

@MainActor
enum AppIcons {
    #if SNAPSHOT
    static var demo: ((WindowInfo) -> NSImage?)?
    #endif

    /// A window's app icon, 16 points (or `size`) for menus and the picker.
    static func icon(for w: WindowInfo, size: CGFloat = 16) -> NSImage? {
        #if SNAPSHOT
        if let demo, let i = demo(w) { return i }
        #endif
        guard let icon = NSRunningApplication(processIdentifier: w.pid)?.icon?.copy() as? NSImage else { return nil }
        icon.size = NSSize(width: size, height: size)
        return icon
    }
}

@MainActor
enum ScreenPermission {
    /// Checks without asking.
    static var granted: Bool { CGPreflightScreenCaptureAccess() }

    /// Shows macOS's own prompt (only the first time; after a "no" macOS stays silent and returns false).
    @discardableResult
    static func request() -> Bool { CGRequestScreenCaptureAccess() }

    static func openSettings() {
        let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!
        NSWorkspace.shared.open(url)
    }
}

@MainActor
enum AXRaise {
    /// Optional: lets a click on a pin raise the exact window instead of only bringing its app forward.
    static var trusted: Bool { AXIsProcessTrusted() }

    /// Shows macOS's own Accessibility prompt. Only from the button in Settings.
    static func ask() {
        let key = "AXTrustedCheckOptionPrompt" as CFString
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    static func openSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }

    /// Brings the window's app forward, and with Accessibility also raises (and un-minimizes) that exact window,
    /// found by its title and position.
    static func goTo(_ w: WindowInfo) {
        guard let app = NSRunningApplication(processIdentifier: w.pid) else { return }
        app.unhide()
        // Overpin is an accessory app and a pin never activates it, so hand activation over explicitly; macOS 14's
        // cooperative activation may ignore a bare activate() from an app that isn't active.
        NSApp.yieldActivation(to: app)
        app.activate(from: NSRunningApplication.current, options: [])
        app.activate()
        guard trusted else { return }
        let axApp = AXUIElementCreateApplication(w.pid)
        // A busy app must never stall the menu bar: give up on it after a quarter of a second.
        AXUIElementSetMessagingTimeout(axApp, 0.25)
        AXUIElementSetAttributeValue(axApp, kAXFrontmostAttribute as CFString, kCFBooleanTrue)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(axApp, kAXWindowsAttribute as CFString, &value) == .success,
              let windows = value as? [AXUIElement] else { return }
        let scored = windows.prefix(50).map { ($0, score($0, w)) }
        guard let (target, best) = scored.min(by: { $0.1 < $1.1 }), best < 5_200 else { return } // same title, or (without one) within 200 points
        AXUIElementSetAttributeValue(target, kAXMinimizedAttribute as CFString, kCFBooleanFalse)
        AXUIElementSetAttributeValue(target, kAXMainAttribute as CFString, kCFBooleanTrue)
        AXUIElementPerformAction(target, kAXRaiseAction as CFString)
    }

    /// Lower is a better match: same title first, then nearest position and size.
    private static func score(_ el: AXUIElement, _ w: WindowInfo) -> CGFloat {
        var t: CFTypeRef?, p: CFTypeRef?, s: CFTypeRef?
        AXUIElementCopyAttributeValue(el, kAXTitleAttribute as CFString, &t)
        AXUIElementCopyAttributeValue(el, kAXPositionAttribute as CFString, &p)
        AXUIElementCopyAttributeValue(el, kAXSizeAttribute as CFString, &s)
        var point = CGPoint.zero, size = CGSize.zero
        if let p, CFGetTypeID(p) == AXValueGetTypeID() { AXValueGetValue(p as! AXValue, .cgPoint, &point) }
        if let s, CFGetTypeID(s) == AXValueGetTypeID() { AXValueGetValue(s as! AXValue, .cgSize, &size) }
        let distance = abs(point.x - w.frame.minX) + abs(point.y - w.frame.minY) + abs(size.width - w.frame.width) + abs(size.height - w.frame.height)
        let titleMatches = !w.title.isEmpty && (t as? String) == w.title
        return (titleMatches ? 0 : 5_000) + min(distance, 4_999)
    }
}
