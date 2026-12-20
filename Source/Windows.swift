// How Overpin's own windows behave with Spaces and full-screen apps, kept in one place so it can be checked.
//
// The rules:
// - Nothing Overpin opens on its own (Settings, the welcome window, the Screen Recording explainer, update messages)
//   ever appears over a full-screen app's Space. Those are ordinary windows on a desktop Space, and the welcome waits
//   until you leave full screen.
// - Pins float on every desktop Space. Over another app's full-screen Space they hide, unless you turn on
//   Show over full-screen apps for that pin (Visibility.shows in Core.swift decides; PinManager applies it).

import AppKit

@MainActor
enum WindowRules {
    /// Settings and the welcome window: ordinary managed windows on a desktop Space.
    static let settingsBehavior: NSWindow.CollectionBehavior = [.managed, .participatesInCycle, .fullScreenNone]
    static let settingsLevel: NSWindow.Level = .normal

    /// Flags that would put a window over, or onto, another app's full-screen Space.
    static let forbidden: NSWindow.CollectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .moveToActiveSpace]

    /// Pins sit above normal and floating windows.
    static let pinLevel = NSWindow.Level(rawValue: NSWindow.Level.floating.rawValue + 1)

    static func pinBehavior(showOverFullScreen: Bool) -> NSWindow.CollectionBehavior {
        var b: NSWindow.CollectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        if showOverFullScreen { b.insert(.fullScreenAuxiliary) } else { b.insert(.fullScreenNone) }
        return b
    }

    static func configureSettings(_ window: NSWindow) {
        window.level = settingsLevel
        window.collectionBehavior = settingsBehavior
        assert(window.collectionBehavior.intersection(forbidden).isEmpty)
    }

    /// The displays (top-left–origin bounds) that the app in front covers completely: a full-screen app in its own
    /// Space. Uses window bounds only, which need no permission. A real full-screen window covers the menu bar area
    /// too, so a window merely zoomed to fill the desktop does not count.
    static func fullScreenDisplays() -> [CGRect] {
        guard let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier != ProcessInfo.processInfo.processIdentifier,
              let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
        else { return [] }
        let pid = app.processIdentifier
        var count: UInt32 = 0
        var ids = [CGDirectDisplayID](repeating: 0, count: 16)
        guard CGGetActiveDisplayList(16, &ids, &count) == .success else { return [] }
        let displays = ids.prefix(Int(count)).map { CGDisplayBounds($0) }
        let rects: [CGRect] = list.compactMap { info in
            guard (info[kCGWindowOwnerPID as String] as? Int32) == pid, (info[kCGWindowLayer as String] as? Int) == 0,
                  let b = info[kCGWindowBounds as String] as? [String: Any] else { return nil }
            return CGRect(dictionaryRepresentation: b as CFDictionary)
        }
        return displays.filter { d in
            rects.contains { r in abs(r.minX - d.minX) < 1 && abs(r.minY - d.minY) < 1 && abs(r.width - d.width) < 1 && abs(r.height - d.height) < 1 }
        }
    }

    static func frontIsFullScreen() -> Bool { !fullScreenDisplays().isEmpty }
}
