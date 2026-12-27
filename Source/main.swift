// Overpin: keep any window on top, or float a live copy of part of one, from the menu bar.

import AppKit
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate {
    // OVERPIN_DATA_DIR keeps test runs away from your real settings.
    let store = Store(folder: ProcessInfo.processInfo.environment["OVERPIN_DATA_DIR"].map { URL(fileURLWithPath: $0, isDirectory: true) } ?? Store.defaultFolder)
    lazy var pins = PinManager(store: store)
    lazy var updater = Updater(store: store)
    let login = LoginItem()
    let settingsState = SettingsState()
    private var statusItem: NSStatusItem!
    private let menu = NSMenu()
    private let pickMenu = NSMenu()
    private var settingsWindow: NSWindow?
    private var hotkeys: Hotkeys!
    private var hotkeyWanted: (Bool, Bool)?
    private var signalSources: [DispatchSourceSignal] = []
    private var deferredWindow: [NSObjectProtocol] = []
    private var flashWork: DispatchWorkItem?
    private var flashText: String?
    private var windowTimer: Timer?
    private var lastUpdateState: Updater.State = .idle
    private var pickMenuOpen = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.autosaveName = "Overpin"
        statusItem.button?.imagePosition = .imageLeading
        statusItem.button?.setAccessibilityLabel("Overpin")
        menu.delegate = self
        menu.autoenablesItems = false
        pickMenu.delegate = self
        pickMenu.autoenablesItems = false
        statusItem.menu = menu

        pins.flash = { [weak self] text in self?.flash(text) }
        pins.needsPermission = { [weak self] in self?.askForPermission() }
        hotkeys = Hotkeys { [weak self] id in
            guard let self else { return }
            if id == Shortcuts.pinFront.id { self.pins.pinFrontWindow() }
            if id == Shortcuts.clickThroughOff.id { self.pins.clickThroughOffAll() }
        }
        _ = updater
        observe()

        for sig in [SIGTERM, SIGINT, SIGHUP] {
            signal(sig, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: sig, queue: .main)
            source.setEventHandler { NSApp.terminate(nil) }
            source.resume()
            signalSources.append(source)
        }

        if !store.settings.onboarded {
            showWhenNotFullScreen(.welcome)
        } else {
            pins.restoreSaved()
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        pins.pinsChanged()
        for p in pins.pins { p.stop() }
        store.save()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showWhenNotFullScreen(.settings)
        return false
    }

    /// Keeps shortcuts, the menu bar icon and update messages in step (Observation).
    private func observe() {
        withObservationTracking {
            _ = store.settings.pinHotkey
            _ = store.settings.clickThroughHotkey
            _ = store.settings.frameRate
            _ = pins.pins.count
            _ = pins.pickListLoaded
            _ = pins.pickList
            _ = updater.state
        } onChange: { [weak self] in
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.changed(); self?.observe() } }
        }
        changed()
    }

    private var lastFrameRate: FrameRateMode?

    private func changed() {
        let wanted = (store.settings.pinHotkey, store.settings.clickThroughHotkey)
        if hotkeyWanted == nil || hotkeyWanted! != wanted {
            hotkeyWanted = wanted
            settingsState.pinHotkeyTaken = !hotkeys.set(Shortcuts.pinFront, enabled: wanted.0)
            settingsState.clickThroughHotkeyTaken = !hotkeys.set(Shortcuts.clickThroughOff, enabled: wanted.1)
        }
        if lastFrameRate != store.settings.frameRate {
            lastFrameRate = store.settings.frameRate
            pins.refreshCaptures()
        }
        // A check you asked for from the menu answers in the menu bar, never with a window.
        if updater.lastWasManual && settingsWindow?.isVisible != true && updater.state != lastUpdateState {
            switch updater.state {
            case .upToDate: flash("Overpin is up to date")
            case .available(let v): flash("Overpin \(v.description) is available")
            case .failed: flash("Update check failed")
            default: break
            }
        }
        lastUpdateState = updater.state
        updateStatusItem()
        // The Pick Window list arrives a moment after the submenu opens: fill it in place.
        if pickMenuOpen { buildPickMenu() }
    }

    private func updateStatusItem() {
        let active = !pins.pins.isEmpty
        statusItem.button?.image = StatusIcon.image(active: active, dot: updater.updateAvailable != nil)
        statusItem.button?.title = flashText.map { " " + $0 } ?? ""
        var tip = active ? "Overpin: \(pins.pins.count) pin\(pins.pins.count == 1 ? "" : "s")" : "Overpin"
        if let v = updater.updateAvailable { tip += " · Overpin \(v.description) is available" }
        statusItem.button?.toolTip = tip
        statusItem.button?.setAccessibilityValue(active ? "\(pins.pins.count) pinned" : nil)
    }

    /// A few words next to the menu bar icon for a moment.
    func flash(_ text: String) {
        flashWork?.cancel()
        // Longer for messages that tell you how to undo something.
        let seconds: Double = text.contains("·") || text.count > 32 ? 4 : 2.5
        flashText = text
        updateStatusItem()
        NSAccessibility.post(element: statusItem.button as Any, notification: .announcementRequested,
                             userInfo: [.announcement: text, .priority: NSAccessibilityPriorityLevel.medium.rawValue])
        let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.flashText = nil; self?.updateStatusItem() } }
        flashWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds, execute: work)
    }

    // MARK: Menu

    // The window list (ScreenCaptureKit) is only read when you open Pick Window, never on every menu open.
    func menuWillOpen(_ menu: NSMenu) {
        if menu === pickMenu { pickMenuOpen = true }
    }

    func menuDidClose(_ menu: NSMenu) {
        if menu === pickMenu { pickMenuOpen = false }
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        if menu === pickMenu { pins.refreshPickList(); buildPickMenu(); return }
        guard menu === self.menu else { return }
        menu.removeAllItems()

        if let v = updater.updateAvailable {
            menu.addItem(item("Update to Overpin \(v.description)", symbol: "arrow.down.circle") { [weak self] in self?.updater.update() })
            menu.addItem(.separator())
        } else if updater.state == .downloading {
            let i = NSMenuItem(title: "Updating…", action: nil, keyEquivalent: "")
            i.isEnabled = false
            menu.addItem(i)
            menu.addItem(.separator())
        }

        if pins.pins.isEmpty {
            let none = NSMenuItem(title: "No pins yet", action: nil, keyEquivalent: "")
            none.isEnabled = false
            menu.addItem(none)
        } else {
            let header = NSMenuItem(title: "Pins", action: nil, keyEquivalent: "")
            header.isEnabled = false
            menu.addItem(header)
            for p in pins.pins { menu.addItem(pinItem(p)) }
        }
        menu.addItem(.separator())

        let pinFront = item("Pin Front Window", symbol: "pin") { [weak self] in self?.pins.pinFrontWindow() }
        if store.settings.pinHotkey {
            pinFront.keyEquivalent = "p"
            pinFront.keyEquivalentModifierMask = [.control, .option]
        }
        pinFront.isEnabled = PinLimits.canAdd(current: pins.pins.count)
        menu.addItem(pinFront)
        let pick = NSMenuItem(title: "Pick Window", action: nil, keyEquivalent: "")
        pick.image = symbol("macwindow.on.rectangle")
        pick.submenu = pickMenu
        pick.isEnabled = PinLimits.canAdd(current: pins.pins.count)
        menu.addItem(pick)
        if !PinLimits.canAdd(current: pins.pins.count) {
            let full = NSMenuItem(title: "Up to \(PinLimits.max) pins. Close one to pin another.", action: nil, keyEquivalent: "")
            full.isEnabled = false
            menu.addItem(full)
        }
        menu.addItem(.separator())

        let hide = item(pins.allHidden ? "Show All Pins" : "Hide All Pins", symbol: pins.allHidden ? "eye" : "eye.slash") { [weak self] in
            guard let self else { return }
            self.pins.setAllHidden(!self.pins.allHidden)
        }
        hide.isEnabled = !pins.pins.isEmpty
        menu.addItem(hide)
        if pins.anyClickThrough {
            let off = item("Turn Off Click-Through", symbol: "cursorarrow") { [weak self] in self?.pins.clickThroughOffAll() }
            if store.settings.clickThroughHotkey {
                off.keyEquivalent = "p"
                off.keyEquivalentModifierMask = [.control, .option, .shift]
            }
            menu.addItem(off)
        }
        let closeAll = item("Close All Pins", symbol: "xmark.circle") { [weak self] in self?.pins.closeAll() }
        closeAll.isEnabled = !pins.pins.isEmpty
        menu.addItem(closeAll)
        menu.addItem(.separator())

        let settings = item("Settings…", symbol: "gearshape") { [weak self] in self?.showWhenNotFullScreen(.settings) }
        settings.keyEquivalent = ","
        menu.addItem(settings)
        let check = item(updater.state == .checking ? "Checking for Updates…" : "Check for Updates…", symbol: "arrow.triangle.2.circlepath") { [weak self] in
            self?.updater.check(manual: true)
        }
        check.isEnabled = updater.state != .checking && updater.state != .downloading
        menu.addItem(check)
        let quit = item("Quit Overpin", symbol: nil) { NSApp.terminate(nil) }
        quit.keyEquivalent = "q"
        menu.addItem(quit)
    }

    private func pinItem(_ p: Pin) -> NSMenuItem {
        let title = WindowFilter.label(p.source, max: 44)
        let i = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        i.image = AppIcons.icon(for: p.source)
        var flags: [String] = []
        if p.state == .paused { flags.append("Paused") }
        if p.hiddenByUser { flags.append("Hidden") }
        if p.clickThrough { flags.append("Click-through") }
        if !flags.isEmpty {
            i.title = "\(title) (\(flags.joined(separator: ", ")))"
            i.toolTip = flags.joined(separator: " · ")
        }
        let sub = NSMenu()
        sub.autoenablesItems = false
        sub.addItem(item("Go to Original", symbol: "macwindow.and.cursorarrow") { p.goToOriginal() })
        sub.addItem(.separator())
        let ct = item("Click-Through", symbol: "cursorarrow.rays") { p.setClickThrough(!p.clickThrough) }
        ct.state = p.clickThrough ? .on : .off
        sub.addItem(ct)
        let fs = item("Show over Full-Screen Apps", symbol: "rectangle.inset.filled") { p.setShowOverFullScreen(!p.showOverFullScreen) }
        fs.state = p.showOverFullScreen ? .on : .off
        sub.addItem(fs)
        sub.addItem(item(p.hiddenByUser ? "Show Pin" : "Hide Pin", symbol: p.hiddenByUser ? "eye" : "eye.slash") { [weak self] in
            self?.pins.setHidden(p, !p.hiddenByUser)
        })
        let opacity = NSMenuItem(title: "Opacity", action: nil, keyEquivalent: "")
        opacity.image = symbol("circle.lefthalf.filled")
        let om = NSMenu()
        om.autoenablesItems = false
        for v in [100, 80, 60, 40, 20] {
            let o = item("\(v)%", symbol: nil) { p.setOpacity(Double(v) / 100) }
            o.state = Opacity.percent(p.opacity) == v ? .on : .off
            om.addItem(o)
        }
        om.addItem(.separator())
        let tip = NSMenuItem(title: "Tip: hold Option and scroll over a pin", action: nil, keyEquivalent: "")
        tip.isEnabled = false
        om.addItem(tip)
        opacity.submenu = om
        sub.addItem(opacity)
        sub.addItem(.separator())
        sub.addItem(item("Crop…", symbol: "crop") { [weak self] in
            self?.pins.setHidden(p, false)
            p.startCrop()
        })
        let reset = item("Show Whole Window", symbol: "arrow.up.left.and.arrow.down.right") { p.resetCrop() }
        reset.isEnabled = !p.crop.isFull
        sub.addItem(reset)
        sub.addItem(.separator())
        sub.addItem(item("Close Pin", symbol: "xmark") { [weak self] in self?.pins.close(p) })
        i.submenu = sub
        return i
    }

    private func buildPickMenu() {
        pickMenu.removeAllItems()
        guard ScreenPermission.granted else {
            pickMenu.addItem(item("Allow Screen Recording…", symbol: "hand.raised") { [weak self] in self?.askForPermission() })
            return
        }
        let list = pins.pickList
        if list.isEmpty {
            let none = NSMenuItem(title: pins.pickListLoaded ? "No windows to pin" : "Looking for windows…", action: nil, keyEquivalent: "")
            none.isEnabled = false
            pickMenu.addItem(none)
            return
        }
        let pinned = Set(pins.pins.map { $0.source.id })
        for w in list {
            let i = item(WindowFilter.label(w), symbol: nil) { [weak self] in self?.pins.pin(windowID: w.id) }
            i.image = AppIcons.icon(for: w)
            if pinned.contains(w.id) { i.state = .on; i.isEnabled = false }
            pickMenu.addItem(i)
        }
    }

    private func symbol(_ name: String) -> NSImage? {
        NSImage(systemSymbolName: name, accessibilityDescription: nil)
    }

    private func item(_ title: String, symbol name: String?, _ action: @escaping @MainActor () -> Void) -> NSMenuItem {
        let i = ClosureMenuItem(title: title, action: action)
        if let name { i.image = symbol(name) }
        return i
    }

    // MARK: Windows

    private func askForPermission() {
        settingsState.asked = false
        showWhenNotFullScreen(.permission)
        if WindowRules.frontIsFullScreen() { flash("Overpin needs Screen Recording. Leave full screen to allow it.") }
    }

    /// Overpin's own windows never open over a full-screen app: they wait until you're back on a desktop.
    private func showWhenNotFullScreen(_ mode: SettingsState.Mode) {
        if !WindowRules.frontIsFullScreen() { showWindow(mode); return }
        if mode == .settings { flash("Settings opens when you leave full screen") }
        if mode == .welcome { flash("Welcome opens when you leave full screen") }
        deferredMode = mode
        guard deferredWindow.isEmpty else { return }
        // Re-checked on a Space change or app switch, and once more a moment later (the front app can lag the switch).
        let nc = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didActivateApplicationNotification] {
            deferredWindow.append(nc.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.tryDeferred()
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in self?.tryDeferred() }
                }
            })
        }
    }

    private var deferredMode: SettingsState.Mode?

    private func tryDeferred() {
        guard let mode = deferredMode, !WindowRules.frontIsFullScreen() else { return }
        for token in deferredWindow { NSWorkspace.shared.notificationCenter.removeObserver(token) }
        deferredWindow = []
        deferredMode = nil
        showWindow(mode)
    }

    func showWindow(_ mode: SettingsState.Mode) {
        if mode == .welcome { store.settings.onboarded = true }
        settingsState.mode = mode
        settingsState.refresh()
        login.read()
        // A window left open on another desktop would be brought forward there, out of sight: open a fresh one here.
        // (Only reached when the front app is not full screen, so this never lands on a full-screen Space.)
        if let w = settingsWindow, !w.isOnActiveSpace {
            w.delegate = nil
            w.orderOut(nil)
            settingsWindow = nil
        }
        if settingsWindow == nil {
            let view = SettingsView(store: store, pins: pins, updater: updater, login: login, state: settingsState,
                                    pick: { [weak self] id in
                                        self?.pins.pin(windowID: id)
                                        self?.settingsWindow?.performClose(nil)
                                    },
                                    reopen: { [weak self] in self?.relaunch() })
            let host = NSHostingController(rootView: view)
            host.sizingOptions = .preferredContentSize
            let w = NSWindow(contentViewController: host)
            w.styleMask = [.titled, .closable, .miniaturizable]
            w.isReleasedWhenClosed = false
            w.delegate = self
            w.setFrameAutosaveName("OverpinSettings")
            // A normal window: never over a full-screen app, never on every Space.
            WindowRules.configureSettings(w)
            settingsWindow = w
        }
        settingsWindow?.title = switch mode {
        case .settings: "Overpin Settings"
        case .welcome: "Welcome to Overpin"
        case .permission: "Screen Recording"
        }
        if mode != .settings { pins.refreshPickList() }
        NSApp.setActivationPolicy(.regular)
        NSApp.activate()
        settingsWindow?.center()
        settingsWindow?.makeKeyAndOrderFront(nil)
        startWindowTimer()
    }

    /// While the window is open, permission changes made in System Settings show up within a second or two.
    private func startWindowTimer() {
        windowTimer?.invalidate()
        windowTimer = Timer.scheduledTimer(withTimeInterval: 1.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let was = self.settingsState.screenGranted
                self.settingsState.refresh()
                if self.settingsState.mode != .settings && self.settingsState.screenGranted && (!was || self.pins.pickList.isEmpty) {
                    self.pins.refreshPickList()
                }
            }
        }
    }

    func windowDidBecomeKey(_ notification: Notification) {
        settingsState.refresh()
        login.read()
    }

    func windowWillClose(_ notification: Notification) {
        windowTimer?.invalidate()
        windowTimer = nil
        settingsState.mode = .settings
        // Back to a menu bar–only app once the window closes.
        NSApp.setActivationPolicy(.accessory)
    }

    private func relaunch() {
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/bin/sh")
        task.arguments = ["-c", "i=0; while /bin/kill -0 \"$1\" 2>/dev/null && [ $i -lt 150 ]; do /bin/sleep 0.2; i=$((i+1)); done; /usr/bin/open \"$2\"",
                          "overpin-relaunch", String(ProcessInfo.processInfo.processIdentifier), Bundle.main.bundlePath]
        try? task.run()
        NSApp.terminate(nil)
    }
}

/// A menu item that runs a closure.
@MainActor
final class ClosureMenuItem: NSMenuItem {
    private let run: @MainActor () -> Void

    init(title: String, action: @escaping @MainActor () -> Void) {
        run = action
        super.init(title: title, action: #selector(fire), keyEquivalent: "")
        target = self
    }

    required init(coder: NSCoder) { fatalError() }

    @objc private func fire() { run() }
}

/// The menu bar icon: a pin, filled while pins are up, with a dot when an update is waiting.
enum StatusIcon {
    @MainActor static func image(active: Bool, dot: Bool) -> NSImage {
        let base = NSImage(systemSymbolName: active ? "pin.fill" : "pin", accessibilityDescription: "Overpin")?
            .withSymbolConfiguration(.init(pointSize: 14, weight: .medium)) ?? NSImage()
        guard dot else { base.isTemplate = true; return base }
        let size = NSSize(width: 20, height: 18)
        let img = NSImage(size: size, flipped: false) { _ in
            let b = base.size
            base.draw(in: NSRect(x: 0, y: (size.height - b.height) / 2, width: b.width, height: b.height))
            NSGraphicsContext.current?.compositingOperation = .clear
            NSBezierPath(ovalIn: NSRect(x: 12, y: 10, width: 8, height: 8)).fill()
            NSGraphicsContext.current?.compositingOperation = .sourceOver
            NSColor.black.setFill()
            NSBezierPath(ovalIn: NSRect(x: 13.5, y: 11.5, width: 5, height: 5)).fill()
            return true
        }
        img.isTemplate = true
        return img
    }
}

#if SNAPSHOT
MainActor.assumeIsolated { _ = NSApplication.shared; Snapshot.run() }
#else
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
#endif
