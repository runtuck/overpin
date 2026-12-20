// A pin on screen: a borderless floating panel showing the live mirror, with a hover toolbar (opacity, click-through,
// crop, go to the original, close), a Paused badge, the crop overlay and a resize grip.

import AppKit

let accent = NSColor(srgbRed: 0x0F / 255, green: 0x9D / 255, blue: 0x8C / 255, alpha: 1)

/// What the view asks its pin to do.
@MainActor
protocol PinViewDelegate: AnyObject {
    func pinViewClicked()
    func pinViewSetOpacity(_ v: Double)
    func pinViewToggleClickThrough()
    func pinViewStartCrop()
    func pinViewGoToOriginal()
    func pinViewClose()
    func pinViewFinishCrop(_ crop: UnitRect?)   // nil: cancel
    func pinViewResetCrop()
    func pinViewResized(to size: CGSize)
    func pinViewScrolledOpacity(by delta: Double)
    func pinViewHoverChanged(_ on: Bool)
}

final class PinPanel: NSPanel {
    var allowsKey = false

    init(frame: NSRect) {
        super.init(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isFloatingPanel = true
        hidesOnDeactivate = false
        becomesKeyOnlyIfNeeded = true
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isReleasedWhenClosed = false
        animationBehavior = .none
        level = WindowRules.pinLevel
        setAccessibilityRole(.window)
        setAccessibilitySubrole(.floatingWindow)
    }

    // Only key while cropping (for Return and Esc); otherwise clicks never take focus from your app.
    override var canBecomeKey: Bool { allowsKey }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class PinView: NSView {
    weak var delegate: PinViewDelegate?

    let content = CALayer()
    private let glow = CALayer()
    private let toolbar = NSVisualEffectView()
    private let slider = NSSlider()
    private let percent = NSTextField(labelWithString: "100%")
    private let clickThroughButton = PinView.button("cursorarrow.rays", "Click-through: clicks pass to the window underneath", toggle: true)
    private let cropButton = PinView.button("crop", "Crop the pin")
    private let goButton = PinView.button("macwindow.and.cursorarrow", "Go to the original window")
    private let closeButton = PinView.button("xmark", "Close pin")
    private let badge = PinView.pill("Paused")
    private let hint = PinView.pill("Copy-protected video stays black here, as in any screen capture")
    private let clickBadge = PinView.pill("Click-through")
    private var hintShownOnce = false
    private var hintFlash = false
    private let grip = ResizeGrip()
    private let cropOverlay = CropOverlay()
    private var tracking: NSTrackingArea?
    private(set) var hovering = false
    private var downEvent: NSEvent?
    private var dragged = false
    private var lastBuffer: CVPixelBuffer?

    var paused = false { didSet { if paused != oldValue { updateBadges() } } }
    var looksBlack = false {
        didSet {
            guard looksBlack != oldValue else { return }
            if looksBlack && !hintShownOnce {
                // Said once, for a few seconds, then only on hover.
                hintShownOnce = true
                hintFlash = true
                NSAccessibility.post(element: self, notification: .announcementRequested,
                                     userInfo: [.announcement: "Copy-protected video stays black here, as in any screen capture", .priority: NSAccessibilityPriorityLevel.medium.rawValue])
                DispatchQueue.main.asyncAfter(deadline: .now() + 4) { [weak self] in self?.hintFlash = false; self?.updateBadges() }
            }
            updateBadges()
        }
    }
    /// The aspect ratio of the picture while cropping (the whole window), to map the drag onto what is drawn.
    var pictureAspect: CGFloat = 0 { didSet { cropOverlay.pictureAspect = pictureAspect } }
    var label = "" { didSet { setAccessibilityLabel("Pin of \(label)") } }

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.masksToBounds = false
        layer?.cornerRadius = 10
        layer?.cornerCurve = .continuous

        content.cornerRadius = 10
        content.cornerCurve = .continuous
        content.masksToBounds = true
        content.contentsGravity = .resizeAspect
        content.backgroundColor = NSColor(white: 0.08, alpha: 1).cgColor
        content.actions = ["contents": NSNull(), "bounds": NSNull(), "position": NSNull()]
        layer?.addSublayer(content)

        // The signature glow: a soft accent edge as the pin lifts off, then gone.
        glow.cornerRadius = 10
        glow.cornerCurve = .continuous
        glow.borderColor = accent.cgColor
        glow.borderWidth = 2
        glow.shadowColor = accent.cgColor
        glow.shadowRadius = 18
        glow.shadowOpacity = 0
        glow.shadowOffset = .zero
        glow.opacity = 0
        layer?.addSublayer(glow)

        // Always dark, with a solid backing, so it reads over any picture (Reduce Transparency makes it fully solid).
        toolbar.appearance = NSAppearance(named: .darkAqua)
        toolbar.material = .hudWindow
        toolbar.blendingMode = .withinWindow
        toolbar.state = .active
        toolbar.wantsLayer = true
        toolbar.layer?.cornerRadius = 9
        toolbar.layer?.masksToBounds = true
        applyToolbarBacking()
        toolbar.alphaValue = 0
        toolbar.isHidden = true
        toolbar.setAccessibilityElement(true)
        toolbar.setAccessibilityRole(.toolbar)
        toolbar.setAccessibilityLabel("Pin controls")

        slider.minValue = Opacity.min
        slider.maxValue = Opacity.max
        slider.doubleValue = 1
        slider.controlSize = .small
        slider.target = self
        slider.action = #selector(sliderMoved)
        slider.setAccessibilityLabel("Opacity")
        slider.toolTip = "Opacity (or hold Option and scroll over the pin)"
        percent.font = .monospacedDigitSystemFont(ofSize: 11, weight: .medium)
        percent.textColor = NSColor(white: 1, alpha: 0.8)
        percent.alignment = .right
        percent.setAccessibilityElement(false)

        clickThroughButton.target = self; clickThroughButton.action = #selector(toggleClickThrough)
        cropButton.target = self; cropButton.action = #selector(startCrop)
        goButton.target = self; goButton.action = #selector(goToOriginal)
        closeButton.target = self; closeButton.action = #selector(closePin)

        let stack = NSStackView(views: [slider, percent, clickThroughButton, cropButton, goButton, closeButton])
        stack.orientation = .horizontal
        stack.spacing = 4
        stack.edgeInsets = NSEdgeInsets(top: 3, left: 8, bottom: 3, right: 4)
        stack.translatesAutoresizingMaskIntoConstraints = false
        toolbar.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: toolbar.leadingAnchor), stack.trailingAnchor.constraint(equalTo: toolbar.trailingAnchor),
            stack.topAnchor.constraint(equalTo: toolbar.topAnchor), stack.bottomAnchor.constraint(equalTo: toolbar.bottomAnchor),
            slider.widthAnchor.constraint(equalToConstant: 64), percent.widthAnchor.constraint(equalToConstant: 34),
        ])
        addSubview(toolbar)

        badge.alphaValue = 0
        badge.toolTip = "Paused: the window is minimized, hidden or on another Space. The last frame stays until it’s back."
        badge.setAccessibilityHelp(badge.toolTip)
        hint.alphaValue = 0
        hint.toolTip = "Movies and shows with copy protection (DRM) appear black in every screen capture."
        clickBadge.alphaValue = 0
        clickBadge.setAccessibilityElement(false)
        addSubview(badge)
        addSubview(hint)
        addSubview(clickBadge)

        grip.alphaValue = 0
        grip.isHidden = true
        grip.onDrag = { [weak self] size in self?.delegate?.pinViewResized(to: size) }
        addSubview(grip)

        cropOverlay.isHidden = true
        cropOverlay.onDone = { [weak self] crop in self?.delegate?.pinViewFinishCrop(crop) }
        cropOverlay.onReset = { [weak self] in self?.delegate?.pinViewResetCrop() }
        addSubview(cropOverlay)

        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityHelp("Press to go to the original window. More actions are in the actions menu.")
        setAccessibilityCustomActions([
            NSAccessibilityCustomAction(name: "Crop") { [weak self] in self?.delegate?.pinViewStartCrop(); return true },
            NSAccessibilityCustomAction(name: "Toggle click-through") { [weak self] in self?.delegate?.pinViewToggleClickThrough(); return true },
            NSAccessibilityCustomAction(name: "Go to original window") { [weak self] in self?.delegate?.pinViewGoToOriginal(); return true },
            NSAccessibilityCustomAction(name: "More opaque") { [weak self] in self?.delegate?.pinViewScrolledOpacity(by: 0.1); return true },
            NSAccessibilityCustomAction(name: "More see-through") { [weak self] in self?.delegate?.pinViewScrolledOpacity(by: -0.1); return true },
            NSAccessibilityCustomAction(name: "Bigger") { [weak self] in self?.resizeBy(1.2); return true },
            NSAccessibilityCustomAction(name: "Smaller") { [weak self] in self?.resizeBy(1 / 1.2); return true },
            NSAccessibilityCustomAction(name: "Show whole window") { [weak self] in self?.delegate?.pinViewResetCrop(); return true },
            NSAccessibilityCustomAction(name: "Close pin") { [weak self] in self?.delegate?.pinViewClose(); return true },
        ])
    }

    required init?(coder: NSCoder) { fatalError() }

    private var displayOptionsObserver: NSObjectProtocol?

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard displayOptionsObserver == nil, window != nil else { return }
        displayOptionsObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.applyToolbarBacking() }
        }
    }

    /// Solid enough to read over any picture; fully solid with Reduce Transparency (re-read when it changes).
    private func applyToolbarBacking() {
        toolbar.layer?.backgroundColor = NSColor(white: 0, alpha: NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency ? 0.92 : 0.6).cgColor
    }

    private func resizeBy(_ k: CGFloat) {
        guard let w = window else { return }
        delegate?.pinViewResized(to: CGSize(width: w.frame.width * k, height: w.frame.height * k))
    }

    // MARK: Layout

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        content.frame = bounds
        glow.frame = bounds
        CATransaction.commit()
        // Narrow pins get a shorter toolbar: no slider under 250 points (Option-scroll still works), and only
        // Go and Close under 150 (crop and click-through are in the menu bar's pin menu).
        let compact = bounds.width < 250, tiny = bounds.width < 150
        slider.isHidden = compact
        percent.isHidden = compact
        clickThroughButton.isHidden = tiny
        cropButton.isHidden = tiny
        let tbSize = toolbar.fittingSize
        let tbWidth = min(tbSize.width, bounds.width - 12)
        toolbar.frame = NSRect(x: (bounds.width - tbWidth) / 2, y: bounds.height - tbSize.height - 6, width: tbWidth, height: tbSize.height)
        // Bottom-left, stacked: Click-through, then Paused above it; the DRM hint sits above both.
        var y: CGFloat = 8
        let c = clickBadge.fittingSize
        clickBadge.frame = NSRect(x: 8, y: y, width: c.width, height: c.height)
        if clickThrough { y += c.height + 6 }
        let b = badge.fittingSize
        badge.frame = NSRect(x: 8, y: y, width: b.width, height: b.height)
        if paused { y += b.height + 6 }
        let h = hint.fittingSize
        let hw = min(h.width, bounds.width - 48)   // clear of the grip
        hint.frame = NSRect(x: (bounds.width - hw) / 2, y: y, width: hw, height: h.height)
        grip.frame = NSRect(x: bounds.width - 20, y: 0, width: 20, height: 20)
        cropOverlay.frame = bounds
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let t = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self)
        addTrackingArea(t)
        tracking = t
    }

    // MARK: State from the pin

    func show(_ buffer: CVPixelBuffer) {
        lastBuffer = buffer
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        content.contents = CVPixelBufferGetIOSurface(buffer)?.takeUnretainedValue()
        CATransaction.commit()
    }

    /// For the snapshot build and the first frame of a restored pin.
    func show(image: CGImage) {
        content.contents = image
    }

    func setOpacity(_ v: Double) {
        slider.doubleValue = Opacity.clamp(v)
        percent.stringValue = "\(Opacity.percent(v))%"
        slider.setAccessibilityValueDescription("\(Opacity.percent(v)) percent")
    }

    private(set) var clickThrough = false

    func setClickThrough(_ on: Bool) {
        clickThrough = on
        clickThroughButton.contentTintColor = on ? accent : nil
        clickThroughButton.state = on ? .on : .off
        // A small, lasting reminder that clicks go through this pin.
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.2
            clickBadge.animator().alphaValue = on ? 0.85 : 0
        }
        clickBadge.isHidden = !on
        needsLayout = true
    }

    private var hintVisible: Bool { looksBlack && !paused && (hovering || hintFlash) }

    private func updateBadges() {
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.2
            badge.animator().alphaValue = paused ? 1 : 0
            hint.animator().alphaValue = hintVisible ? 1 : 0
        }
        badge.setAccessibilityElement(paused)
        hint.setAccessibilityElement(hintVisible)
        // Invisible pills must not take clicks meant for the pin.
        badge.isHidden = !paused
        hint.isHidden = !hintVisible
        needsLayout = true
    }

    /// Shows or hides the toolbar and grip (also for the snapshot build).
    func setHover(_ on: Bool, animated: Bool = true) {
        let now = on && cropOverlay.isHidden
        let changed = now != hovering
        hovering = now
        // Hidden controls are really hidden (never an invisible button that takes a click).
        if hovering { toolbar.isHidden = false; grip.isHidden = false }
        let show = hovering
        let apply = {
            self.toolbar.animator().alphaValue = show ? 1 : 0
            self.grip.animator().alphaValue = show ? 1 : 0
            self.hint.animator().alphaValue = self.hintVisible ? 1 : 0
        }
        if animated {
            NSAnimationContext.runAnimationGroup({ ctx in ctx.duration = 0.15; apply() },
                                                 completionHandler: { [weak self] in MainActor.assumeIsolated { self?.hideControlsIfIdle() } })
        } else {
            toolbar.alphaValue = show ? 1 : 0
            grip.alphaValue = show ? 1 : 0
            hint.alphaValue = hintVisible ? 1 : 0
            hideControlsIfIdle()
        }
        if changed { delegate?.pinViewHoverChanged(hovering) }
    }

    private func hideControlsIfIdle() {
        guard !hovering else { return }
        toolbar.isHidden = true
        grip.isHidden = true
    }

    /// Re-reads whether the pointer is over the pin (after a crop, click-through off, or a pin appearing under it).
    func recheckHover() {
        guard let w = window, !w.ignoresMouseEvents, w.isVisible else { setHover(false); return }
        let p = convert(w.mouseLocationOutsideOfEventStream, from: nil)
        setHover(bounds.contains(p))
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        let v = super.hitTest(point)
        if !hovering, let v, v !== self, v.isDescendant(of: toolbar) || v === grip { return self }
        return v
    }

    /// The lift-off: a soft accent glow that fades out.
    func glowOnce(reduceMotion: Bool) {
        let fade = CABasicAnimation(keyPath: "opacity")
        fade.fromValue = 1
        fade.toValue = 0
        fade.duration = reduceMotion ? 0.6 : 1.3
        fade.timingFunction = CAMediaTimingFunction(name: .easeIn)
        let shadow = CABasicAnimation(keyPath: "shadowOpacity")
        shadow.fromValue = 0.9
        shadow.toValue = 0
        shadow.duration = fade.duration
        glow.add(fade, forKey: "fade")
        glow.add(shadow, forKey: "shadow")
    }

    /// For the snapshot build: the glow held at its brightest.
    func holdGlow() {
        glow.opacity = 1
        glow.shadowOpacity = 0.9
    }

    // MARK: Crop

    func beginCrop(current: UnitRect) {
        setHover(false, animated: false)
        cropOverlay.isHidden = false
        cropOverlay.start(current: current)
        window?.makeFirstResponder(cropOverlay)
    }

    func endCrop() {
        cropOverlay.isHidden = true
        window?.makeFirstResponder(nil)
    }

    var isCropping: Bool { !cropOverlay.isHidden }

    #if SNAPSHOT
    func demoCrop(_ u: UnitRect) { cropOverlay.demoSelect(u) }
    #endif

    // MARK: Mouse

    override func mouseEntered(with event: NSEvent) {
        guard window?.ignoresMouseEvents != true else { return }
        setHover(true)
    }
    override func mouseExited(with event: NSEvent) { setHover(false) }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        downEvent = event
        dragged = false
    }

    override func mouseDragged(with event: NSEvent) {
        guard let down = downEvent, !dragged else { return }
        let a = down.locationInWindow, b = event.locationInWindow
        if hypot(a.x - b.x, a.y - b.y) > 3 {
            dragged = true
            window?.performDrag(with: down)
        }
    }

    override func mouseUp(with event: NSEvent) {
        defer { downEvent = nil }
        if !dragged && downEvent != nil { delegate?.pinViewClicked() }
    }

    override func scrollWheel(with event: NSEvent) {
        // Option-scroll changes opacity, like a knob.
        guard event.modifierFlags.contains(.option) else { return super.scrollWheel(with: event) }
        delegate?.pinViewScrolledOpacity(by: Double(event.scrollingDeltaY) * (event.hasPreciseScrollingDeltas ? 0.004 : 0.04))
    }

    override func accessibilityPerformPress() -> Bool {
        delegate?.pinViewClicked()
        return true
    }

    // MARK: Actions

    @objc private func sliderMoved() {
        percent.stringValue = "\(Opacity.percent(slider.doubleValue))%"
        delegate?.pinViewSetOpacity(slider.doubleValue)
    }
    @objc private func toggleClickThrough() { delegate?.pinViewToggleClickThrough() }
    @objc private func startCrop() { delegate?.pinViewStartCrop() }
    @objc private func goToOriginal() { delegate?.pinViewGoToOriginal() }
    @objc private func closePin() { delegate?.pinViewClose() }

    // MARK: Parts

    private static func button(_ symbol: String, _ label: String, toggle: Bool = false) -> NSButton {
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: label)?.withSymbolConfiguration(.init(pointSize: 12, weight: .semibold))
        let b = NSButton(image: image ?? NSImage(), target: nil, action: nil)
        if toggle { b.setButtonType(.pushOnPushOff) }   // VoiceOver reads it as a toggle with its state
        b.contentTintColor = toggle ? nil : NSColor(white: 1, alpha: 0.92)
        b.isBordered = false
        b.bezelStyle = .regularSquare
        b.toolTip = label
        b.setAccessibilityLabel(label)
        b.widthAnchor.constraint(equalToConstant: 24).isActive = true
        b.heightAnchor.constraint(equalToConstant: 22).isActive = true
        return b
    }

    private static func pill(_ text: String) -> NSTextField {
        let cell = PaddedCell(textCell: text)
        cell.font = .systemFont(ofSize: 11, weight: .semibold)
        cell.textColor = .white
        cell.alignment = .center
        cell.lineBreakMode = .byTruncatingTail
        cell.usesSingleLineMode = true
        cell.isBezeled = false
        cell.drawsBackground = false
        cell.isEditable = false
        cell.isSelectable = false
        let t = NSTextField(frame: .zero)
        t.cell = cell
        t.wantsLayer = true
        t.layer?.backgroundColor = NSColor(white: 0, alpha: 0.62).cgColor
        t.layer?.cornerRadius = 7
        return t
    }
}

/// A text cell with a little padding, for the badge and hint pills.
final class PaddedCell: NSTextFieldCell {
    override func cellSize(forBounds rect: NSRect) -> NSSize {
        let s = super.cellSize(forBounds: rect)
        return NSSize(width: s.width + 14, height: s.height + 6)
    }
    override func drawingRect(forBounds rect: NSRect) -> NSRect { rect.insetBy(dx: 7, dy: 3) }
}

/// The corner grip: drag to resize the pin (its shape is kept).
final class ResizeGrip: NSView {
    var onDrag: ((CGSize) -> Void)?
    private var start: (point: NSPoint, size: NSSize)?

    override func draw(_ dirtyRect: NSRect) {
        // White strokes over a dark halo, so the grip shows on light and dark pictures alike.
        for (color, width) in [(NSColor(white: 0, alpha: 0.55), CGFloat(3.5)), (NSColor(white: 1, alpha: 0.95), CGFloat(1.5))] {
            color.setStroke()
            for i in 0 ..< 3 {
                let p = NSBezierPath()
                let o = CGFloat(i) * 4 + 5
                p.move(to: NSPoint(x: bounds.maxX - o - 2, y: 4))
                p.line(to: NSPoint(x: bounds.maxX - 4, y: o + 2))
                p.lineWidth = width
                p.lineCapStyle = .round
                p.stroke()
            }
        }
    }

    override func resetCursorRects() {
        if #available(macOS 15.0, *) {
            addCursorRect(bounds, cursor: .frameResize(position: .bottomRight, directions: .all))
        } else {
            addCursorRect(bounds, cursor: .arrow)
        }
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        guard let w = window else { return }
        start = (NSEvent.mouseLocation, w.frame.size)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start else { return }
        let p = NSEvent.mouseLocation
        onDrag?(CGSize(width: start.size.width + (p.x - start.point.x), height: start.size.height - (p.y - start.point.y)))
    }

    override func mouseUp(with event: NSEvent) { start = nil }

    override func isAccessibilityElement() -> Bool { false }
}

/// Drawn over a pin while cropping: the whole window shows, you drag the part to keep. The selection is kept in
/// unit coordinates, so it stays put while the pin animates to the window's shape.
final class CropOverlay: NSView {
    var onDone: ((UnitRect?) -> Void)?
    var onReset: (() -> Void)?
    private(set) var selection: UnitRect? { didSet { doneButton.isEnabled = selection != nil } }
    private var dragStart: CGPoint?
    private let bar = NSStackView()
    private let doneButton = NSButton(title: "Crop", target: nil, action: nil)
    /// The aspect ratio of the picture under the overlay; the picture may be letterboxed inside the pin.
    var pictureAspect: CGFloat = 0 { didSet { needsDisplay = true } }
    private var picture: CGRect { pictureAspect > 0 ? PinGeometry.aspectFit(pictureAspect, in: bounds) : bounds }
    private let help = NSTextField(labelWithString: "Drag over the part to keep")

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    override init(frame: NSRect) {
        super.init(frame: frame)
        appearance = NSAppearance(named: .darkAqua)
        let reset = NSButton(title: "Show Whole Window", target: self, action: #selector(reset))
        let cancel = NSButton(title: "Cancel", target: self, action: #selector(cancel))
        doneButton.title = "Apply Crop"
        let done = doneButton
        done.target = self
        done.action = #selector(self.done)
        done.keyEquivalent = "\r"
        done.bezelColor = accent
        done.isEnabled = false
        cancel.keyEquivalent = "\u{1b}"
        for b in [reset, cancel, done] { b.controlSize = .small; b.bezelStyle = .push }
        help.font = .systemFont(ofSize: 11, weight: .semibold)
        help.textColor = .white
        bar.setViews([help, reset, cancel, done], in: .leading)
        bar.spacing = 6
        bar.edgeInsets = NSEdgeInsets(top: 4, left: 10, bottom: 4, right: 6)
        bar.wantsLayer = true
        bar.layer?.backgroundColor = NSColor(white: 0, alpha: 0.7).cgColor
        bar.layer?.cornerRadius = 9
        addSubview(bar)
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel("Crop. Drag over the part of the window to keep, then press Return. Escape cancels.")
    }

    required init?(coder: NSCoder) { fatalError() }

    func start(current: UnitRect) {
        selection = current.isFull ? nil : current
        needsDisplay = true
    }

    private func rect(_ u: UnitRect) -> CGRect {
        let p = picture
        return CGRect(x: p.minX + u.x * p.width, y: p.minY + u.y * p.height, width: u.width * p.width, height: u.height * p.height)
    }

    override func layout() {
        super.layout()
        let s = bar.fittingSize
        let w = min(s.width, bounds.width - 8)
        bar.frame = NSRect(x: (bounds.width - w) / 2, y: bounds.height - s.height - 8, width: w, height: s.height)
        help.isHidden = bounds.width < s.width + 8
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor(white: 0, alpha: selection == nil ? 0.25 : 0.5).setFill()
        let dim = NSBezierPath(rect: bounds)
        guard let selection else { dim.fill(); return }
        let r = rect(selection)
        dim.append(NSBezierPath(rect: r).reversed)
        dim.fill()
        accent.setStroke()
        let edge = NSBezierPath(rect: r.insetBy(dx: 1, dy: 1))
        edge.lineWidth = 2
        edge.stroke()
    }

    override func resetCursorRects() { addCursorRect(bounds, cursor: .crosshair) }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        dragStart = convert(event.locationInWindow, from: nil)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let a = dragStart else { return }
        let b = convert(event.locationInWindow, from: nil)
        if let u = Crop.unitRect(from: a, to: b, in: picture, minPoints: 4) { selection = u }
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) { dragStart = nil }

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 36, 76: if selection != nil { done() }
        case 53: cancel()
        default: super.keyDown(with: event)
        }
    }

    override func cancelOperation(_ sender: Any?) { cancel() }

    /// For the snapshot build.
    func demoSelect(_ u: UnitRect) { selection = u; needsDisplay = true }

    @objc private func done() { guard selection != nil else { return }; onDone?(selection) }
    @objc private func cancel() { onDone?(nil) }
    @objc private func reset() { onReset?() }
}
