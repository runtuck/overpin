// Pins and the manager that owns them: pinning a window, the lift-off, crop, opacity, click-through, watching the
// source window (Paused, closed), the full-screen rule, frame rates, Hide All and restore at launch.

import AppKit
@preconcurrency import ScreenCaptureKit

@MainActor
final class Pin: PinViewDelegate {
    let id = UUID()
    private(set) var source: WindowInfo
    private let scWindow: SCWindow
    private(set) var crop: UnitRect
    private(set) var opacity: Double
    private(set) var clickThrough = false
    var showOverFullScreen: Bool
    var hiddenByUser = false
    private(set) var state: SourceState = .live
    private var blankStatus = false
    let panel: PinPanel
    let view: PinView
    private var capture: PinCapture?
    private weak var manager: PinManager?
    private(set) var cropping = false
    private var cropBefore: UnitRect?
    private var frameBeforeCrop: NSRect?
    private var clickThroughBeforeCrop = false
    private var hasShown = false
    private var placement: NSRect
    private var liftFrom: NSRect?
    private var moveObserver: NSObjectProtocol?

    var label: String { WindowFilter.label(source) }
    var windowSize: CGSize { source.frame.size }
    var aspect: CGFloat { cropping ? Crop.aspect(.full, windowSize: windowSize) : Crop.aspect(crop, windowSize: windowSize) }

    init(manager: PinManager, source: WindowInfo, window: SCWindow, crop: UnitRect, opacity: Double, showOverFullScreen: Bool, frame: NSRect?) {
        self.manager = manager
        self.source = source
        self.scWindow = window
        self.crop = crop.clamped
        self.opacity = Opacity.clamp(opacity)
        self.showOverFullScreen = showOverFullScreen

        let visible = Pin.screen(for: source.frame)?.visibleFrame ?? NSScreen.main?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let size = PinGeometry.fit(Crop.sourceRect(crop, windowSize: source.frame.size).size)
        placement = frame.map { PinGeometry.keepOnScreen($0, visible: Pin.visibleFrame(containing: $0) ?? visible) }
            ?? PinGeometry.place(size: size, index: manager.pins.count, visible: visible)
        if frame == nil { liftFrom = PinGeometry.flip(source.frame, primaryHeight: NSScreen.screens.first?.frame.height ?? 0) }

        panel = PinPanel(frame: placement)
        view = PinView(frame: NSRect(origin: .zero, size: placement.size))
        view.autoresizingMask = [.width, .height]
        panel.contentView = view
        view.delegate = self
        view.label = label
        view.setOpacity(self.opacity)
        view.setClickThrough(false)
        panel.alphaValue = 0
        panel.collectionBehavior = WindowRules.pinBehavior(showOverFullScreen: showOverFullScreen)
        panel.setAccessibilityLabel("Overpin: \(label)")
        moveObserver = NotificationCenter.default.addObserver(forName: NSWindow.didMoveNotification, object: panel, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.manager?.pinsChanged() }
        }
    }

    // MARK: Capture

    func start() async throws {
        let cap = PinCapture(window: scWindow, settings: captureSettings(size: placement.size))
        cap.onFrame = { [weak self] buffer in self?.frame(buffer) }
        cap.onBlankStatus = { [weak self] blank in self?.blankStatus = blank; self?.updatePaused() }
        cap.onLooksBlack = { [weak self] black in self?.view.looksBlack = black }
        cap.onStopped = { [weak self] in self?.streamStopped() }
        capture = cap
        try await cap.start()
        // If no frame comes (a minimized window), show the pin anyway after a moment, Paused.
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.5) { [weak self] in
            guard let self, !self.hasShown, self.capture != nil else { return }
            self.state = .paused
            self.updatePaused()
            self.appear()
        }
    }

    private func frame(_ buffer: CVPixelBuffer) {
        view.show(buffer)
        if !hasShown { appear() }
    }

    private func appear() {
        guard !hasShown else { return }
        hasShown = true
        manager?.applyVisibility(self)
        guard panel.isVisible else { return }
        let reduce = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
        if let from = liftFrom, !reduce, from.width > 20, from.height > 20 {
            // The signature moment: the pin lifts off the window with a short spring and a soft accent glow.
            panel.setFrame(from, display: true)
            panel.alphaValue = 1
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.55
                ctx.timingFunction = CAMediaTimingFunction(controlPoints: 0.34, 1.45, 0.55, 1)
                panel.animator().setFrame(placement, display: true)
                panel.animator().alphaValue = opacity
            }
        } else {
            panel.setFrame(placement, display: true)
            NSAnimationContext.runAnimationGroup { ctx in
                ctx.duration = 0.25
                panel.animator().alphaValue = opacity
            }
        }
        view.glowOnce(reduceMotion: reduce)
        liftFrom = nil
    }

    func captureSettings(size: CGSize? = nil) -> CaptureSettings {
        let shownCrop = cropping ? UnitRect.full : crop
        let src = Crop.sourceRect(shownCrop, windowSize: windowSize).size
        let pinSize = size ?? panel.frame.size
        let backing = panel.screen?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
        let pixels = PinGeometry.capturePixels(pinSize: pinSize, backingScale: backing, source: src, sourceScale: Sources.scale(for: source.frame))
        let info = ProcessInfo.processInfo
        let fps = FrameRatePolicy.fps(.init(mode: manager?.store.settings.frameRate ?? .smooth, lowPower: info.isLowPowerModeEnabled,
                                            opacity: opacity, thermalSerious: info.thermalState == .serious || info.thermalState == .critical,
                                            hidden: hasShown && !panel.isVisible))
        return CaptureSettings(crop: shownCrop, windowSize: windowSize, pixels: pixels, fps: fps)
    }

    func refreshCapture() { capture?.update(captureSettings()) }

    private func streamStopped() {
        capture = nil
        // The stream ends when its window closes; the watcher confirms and closes the pin. If the window is still
        // there (macOS stopped the stream), keep the last frame, Paused.
        if Sources.current(source.id) == nil { manager?.close(self) } else { state = .paused; updatePaused() }
    }

    /// Called about once a second by the manager.
    func watch() {
        let now = Sources.current(source.id)
        let newState = SourceWatch.state(exists: now != nil, onScreen: now?.onScreen ?? false)
        if newState == .closed { manager?.close(self); return }
        if let now {
            let resized = abs(now.frame.width - source.frame.width) > 0.5 || abs(now.frame.height - source.frame.height) > 0.5
            let title = now.title.isEmpty ? source.title : now.title
            source.frame = now.frame
            source.onScreen = now.onScreen
            source.title = title
            if resized && hasShown && !cropping {
                // Keep the pin's width, follow the window's new shape.
                let a = aspect
                let size = PinGeometry.resize(CGSize(width: panel.frame.width, height: panel.frame.width / a), aspect: a, screen: visibleSize)
                setSize(size)
            } else if resized {
                refreshCapture()
            }
            view.label = label
        }
        if newState != state { state = newState; updatePaused() }
    }

    private func updatePaused() {
        view.paused = state == .paused || blankStatus
        view.setAccessibilityValue(view.paused ? "Paused" : nil)
    }

    // MARK: Changes

    func setOpacity(_ v: Double) {
        opacity = Opacity.clamp(v)
        view.setOpacity(opacity)
        if hasShown { panel.alphaValue = opacity }
        refreshCapture()
        manager?.pinsChanged()
    }

    func setClickThrough(_ on: Bool) {
        clickThrough = on
        panel.ignoresMouseEvents = on
        view.setClickThrough(on)
        if on { view.setHover(false) }
        manager?.pinsChanged()
    }

    func setShowOverFullScreen(_ on: Bool) {
        showOverFullScreen = on
        panel.collectionBehavior = WindowRules.pinBehavior(showOverFullScreen: on)
        manager?.applyVisibility(self)
        manager?.pinsChanged()
    }

    private var visibleSize: CGSize { (panel.screen ?? NSScreen.main)?.visibleFrame.size ?? CGSize(width: 1440, height: 900) }

    /// Resizes keeping the top-left corner, on screen.
    private func setSize(_ size: CGSize, animate: Bool = false) {
        let f = panel.frame
        var r = NSRect(x: f.minX, y: f.maxY - size.height, width: size.width, height: size.height)
        if let visible = (panel.screen ?? NSScreen.main)?.visibleFrame { r = PinGeometry.keepOnScreen(r, visible: visible) }
        panel.setFrame(r, display: true, animate: animate && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        refreshCapture()
        manager?.pinsChanged()
    }

    func startCrop() {
        guard !cropping else { return }
        cropping = true
        cropBefore = crop
        frameBeforeCrop = panel.frame
        clickThroughBeforeCrop = clickThrough
        panel.ignoresMouseEvents = false
        let box = CGSize(width: max(panel.frame.width, 560), height: max(panel.frame.height, 420))
        setSize(PinGeometry.fit(windowSize, in: box), animate: true)
        panel.allowsKey = true
        manager?.applyVisibility(self)
        panel.makeKey()
        view.beginCrop(current: crop)
    }

    func finishCrop(_ new: UnitRect?) {
        guard cropping else { return }
        cropping = false
        view.endCrop()
        panel.allowsKey = false
        panel.resignKey()
        panel.ignoresMouseEvents = clickThroughBeforeCrop
        if let new, new != cropBefore {
            crop = new.clamped
            setSize(PinGeometry.fit(Crop.sourceRect(crop, windowSize: windowSize).size), animate: true)
        } else if let before = frameBeforeCrop {
            panel.setFrame(before, display: true, animate: !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
            refreshCapture()
        }
        manager?.applyVisibility(self)
        manager?.pinsChanged()
    }

    func resetCrop() {
        if cropping { finishCrop(.full); return }
        guard !crop.isFull else { return }
        crop = .full
        setSize(PinGeometry.fit(windowSize), animate: true)
    }

    func goToOriginal() {
        AXRaise.goTo(Sources.current(source.id).map { var w = $0; if w.title.isEmpty { w.title = source.title }; return w } ?? source)
    }

    func stop() {
        capture?.stop()
        capture = nil
        if let moveObserver { NotificationCenter.default.removeObserver(moveObserver) }
        moveObserver = nil
    }

    func savedPin() -> SavedPin? {
        guard let bundle = source.bundleID else { return nil }
        return SavedPin(bundleID: bundle, title: source.title, frame: cropping ? (frameBeforeCrop ?? panel.frame) : panel.frame,
                        crop: cropping ? (cropBefore ?? crop) : crop, opacity: opacity, showOverFullScreen: showOverFullScreen)
    }

    // MARK: PinViewDelegate

    func pinViewClicked() { goToOriginal() }
    func pinViewSetOpacity(_ v: Double) { setOpacity(v) }
    func pinViewScrolledOpacity(by delta: Double) { setOpacity(opacity + delta) }
    func pinViewToggleClickThrough() {
        setClickThrough(!clickThrough)
        if clickThrough { manager?.flash?("Click-through on · \(Shortcuts.clickThroughOff.label) turns it off") }
    }
    func pinViewStartCrop() { startCrop() }
    func pinViewGoToOriginal() { goToOriginal() }
    func pinViewClose() { manager?.close(self) }
    func pinViewFinishCrop(_ crop: UnitRect?) { finishCrop(crop) }
    func pinViewResetCrop() { resetCrop() }
    func pinViewResized(to size: CGSize) { setSize(PinGeometry.resize(size, aspect: aspect, screen: visibleSize)) }

    // MARK: Screens

    static func screen(for cgFrame: CGRect) -> NSScreen? {
        let r = PinGeometry.flip(cgFrame, primaryHeight: NSScreen.screens.first?.frame.height ?? 0)
        return NSScreen.screens.first { $0.frame.contains(NSPoint(x: r.midX, y: r.midY)) } ?? NSScreen.main
    }

    static func visibleFrame(containing r: NSRect) -> NSRect? {
        NSScreen.screens.first { $0.frame.contains(NSPoint(x: r.midX, y: r.midY)) }?.visibleFrame
    }
}

@MainActor @Observable
final class PinManager {
    private(set) var pins: [Pin] = []
    private(set) var allHidden = false
    /// Windows for Pick Window, refreshed when the menu opens.
    private(set) var pickList: [WindowInfo] = []
    @ObservationIgnored private var pickWindows: [UInt32: SCWindow] = [:]
    @ObservationIgnored let store: Store
    /// A short message in the menu bar (never a window, so nothing covers a full-screen app).
    @ObservationIgnored var flash: ((String) -> Void)?
    /// Screen Recording is missing: explain it (on a normal desktop).
    @ObservationIgnored var needsPermission: (() -> Void)?
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var frontFullScreen = false
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored private var pinning = false

    init(store: Store) {
        self.store = store
        let ws = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.activeSpaceDidChangeNotification, NSWorkspace.didActivateApplicationNotification] {
            observers.append(ws.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refreshVisibility() }
            })
        }
        for name in [Notification.Name.NSProcessInfoPowerStateDidChange, ProcessInfo.thermalStateDidChangeNotification] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refreshCaptures() }
            })
        }
        observers.append(NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.keepPinsOnScreen() }
        })
    }

    var anyClickThrough: Bool { pins.contains { $0.clickThrough } }

    // MARK: Pinning

    func pinFrontWindow() {
        guard ScreenPermission.granted else { needsPermission?(); return }
        let front = WindowFilter.frontWindow(Sources.frontToBack(), frontPID: NSWorkspace.shared.frontmostApplication?.processIdentifier,
                                             ownPID: ProcessInfo.processInfo.processIdentifier)
        guard let front else { flash?("No window to pin in front"); return }
        pin(windowID: front.id)
    }

    func pin(windowID: UInt32) {
        guard ScreenPermission.granted else { needsPermission?(); return }
        if let existing = pins.first(where: { $0.source.id == windowID }) {
            existing.view.glowOnce(reduceMotion: true)
            flash?("Already pinned")
            return
        }
        guard PinLimits.canAdd(current: pins.count) else { flash?("Up to \(PinLimits.max) pins: close one first"); return }
        guard !pinning else { return }
        pinning = true
        Task {
            defer { pinning = false }
            do {
                let all = try await Sources.shareable()
                guard let match = all.first(where: { $0.info.id == windowID }) else { flash?("That window can’t be pinned"); return }
                await add(info: match.info, window: match.window, crop: .full, opacity: store.settings.defaultOpacity,
                          showOverFullScreen: store.settings.showOverFullScreen, frame: nil)
            } catch {
                ScreenPermission.granted ? flash?("Couldn’t pin that window") : needsPermission?()
            }
        }
    }

    private func add(info: WindowInfo, window: SCWindow, crop: UnitRect, opacity: Double, showOverFullScreen: Bool, frame: NSRect?) async {
        guard PinLimits.canAdd(current: pins.count), !pins.contains(where: { $0.source.id == info.id }) else { return }
        let pin = Pin(manager: self, source: info, window: window, crop: crop, opacity: opacity, showOverFullScreen: showOverFullScreen, frame: frame)
        pins.append(pin)
        startTimer()
        do {
            try await pin.start()
            pinsChanged()
        } catch {
            pin.stop()
            pins.removeAll { $0 === pin }
            flash?("Couldn’t capture that window")
        }
    }

    /// Fetches the windows for Pick Window (other apps' normal windows; never Overpin's own).
    func refreshPickList() {
        guard ScreenPermission.granted else { pickList = []; return }
        Task {
            guard let all = try? await Sources.shareable() else { return }
            let pickable = WindowFilter.pickable(all.map(\.info), ownBundleID: Bundle.main.bundleIdentifier, ownPID: ProcessInfo.processInfo.processIdentifier)
            pickWindows = Dictionary(all.map { ($0.info.id, $0.window) }, uniquingKeysWith: { a, _ in a })
            pickList = pickable
        }
    }

    // MARK: Closing, hiding

    func close(_ pin: Pin, animated: Bool = true) {
        guard pins.contains(where: { $0 === pin }) else { return }
        pins.removeAll { $0 === pin }
        pin.stop()
        if animated && pin.panel.isVisible {
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = 0.25
                pin.panel.animator().alphaValue = 0
            }, completionHandler: { MainActor.assumeIsolated { pin.panel.orderOut(nil) } })
        } else {
            pin.panel.orderOut(nil)
        }
        if pins.isEmpty { stopTimer() }
        pinsChanged()
    }

    func closeAll() {
        for p in pins { close(p) }
        allHidden = false
    }

    func setAllHidden(_ hidden: Bool) {
        allHidden = hidden
        refreshVisibility()
    }

    func setHidden(_ pin: Pin, _ hidden: Bool) {
        pin.hiddenByUser = hidden
        applyVisibility(pin)
    }

    func clickThroughOffAll() {
        let had = anyClickThrough
        for p in pins where p.clickThrough { p.setClickThrough(false) }
        flash?(had ? "Click-through off" : "No pins are click-through")
    }

    // MARK: Visibility and capture

    func refreshVisibility() {
        frontFullScreen = WindowRules.frontIsFullScreen()
        for p in pins { applyVisibility(p) }
    }

    func applyVisibility(_ pin: Pin) {
        let show = Visibility.shows(hiddenByUser: pin.hiddenByUser, allHidden: allHidden, showOverFullScreen: pin.showOverFullScreen,
                                    frontIsFullScreen: frontFullScreen, cropping: pin.cropping)
        let was = pin.panel.isVisible
        if show && !was {
            pin.panel.orderFrontRegardless()
        } else if !show && was {
            pin.panel.orderOut(nil)
        }
        if show != was { pin.refreshCapture() }
    }

    func refreshCaptures() { for p in pins { p.refreshCapture() } }

    private func keepPinsOnScreen() {
        for p in pins {
            let f = p.panel.frame
            if let v = Pin.visibleFrame(containing: f) ?? NSScreen.main?.visibleFrame {
                let r = PinGeometry.keepOnScreen(f, visible: v)
                if r != f { p.panel.setFrame(r, display: true) }
            }
        }
    }

    private func startTimer() {
        guard timer == nil else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                for p in self.pins { p.watch() }
                // Catches full-screen changes that send no notification (a window zoomed to full screen).
                let fs = WindowRules.frontIsFullScreen()
                if fs != self.frontFullScreen { self.refreshVisibility() }
            }
        }
        timer?.tolerance = 0.3
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    // MARK: Saving and restoring

    /// Saves the pins for next launch, only while Restore pins at launch is on.
    func pinsChanged() {
        guard store.settings.restorePins else {
            if !store.settings.savedPins.isEmpty { store.settings.savedPins = [] }
            return
        }
        let saved = pins.compactMap { $0.savedPin() }
        if saved != store.settings.savedPins { store.settings.savedPins = saved }
    }

    func restoreSaved() {
        let saved = store.settings.savedPins
        guard store.settings.restorePins, !saved.isEmpty, ScreenPermission.granted else { return }
        Task {
            guard let all = try? await Sources.shareable() else { return }
            let candidates = all.filter { $0.info.layer == 0 }
            var used = Set<UInt32>()
            for s in saved {
                let pool = candidates.filter { !used.contains($0.info.id) }
                guard let info = WindowFilter.match(bundleID: s.bundleID, title: s.title, in: pool.map(\.info)),
                      let w = pool.first(where: { $0.info.id == info.id })?.window else { continue }
                used.insert(info.id)
                await add(info: info, window: w, crop: s.crop, opacity: s.opacity, showOverFullScreen: s.showOverFullScreen, frame: s.frame)
            }
            // Keep pins whose windows weren't found, for the next launch.
            let missing = saved.filter { s in !pins.contains { $0.source.bundleID == s.bundleID && $0.source.title == s.title } }
            store.settings.savedPins = Array((pins.compactMap { $0.savedPin() } + missing).prefix(PinLimits.max))
        }
    }

    func window(for id: UInt32) -> SCWindow? { pickWindows[id] }

    #if SNAPSHOT
    func demoPickList(_ list: [WindowInfo]) { pickList = list }
    #endif
}
