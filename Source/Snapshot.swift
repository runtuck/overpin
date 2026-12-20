// Snapshot builds only (./build.sh snapshot): renders the real views with demo data to PNGs, offscreen, for the
// README screenshots and the release video. Never part of a release build, and never touches ScreenCaptureKit.

#if SNAPSHOT
import AppKit
import SwiftUI

/// Drawn stand-ins for other apps' windows (made-up apps, made-up data). No real window is ever captured.
enum DemoArt {
    enum Kind: String, CaseIterable { case dashboard, call, stream, notes, timer }

    static func c(_ hex: UInt32, _ a: CGFloat = 1) -> NSColor {
        NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: a)
    }

    static func text(_ s: String, _ p: NSPoint, _ size: CGFloat, _ color: NSColor, weight: NSFont.Weight = .semibold, mono: Bool = false) {
        let font = mono ? NSFont.monospacedSystemFont(ofSize: size, weight: weight) : NSFont.systemFont(ofSize: size, weight: weight)
        (s as NSString).draw(at: p, withAttributes: [.font: font, .foregroundColor: color])
    }

    static func rr(_ r: NSRect, _ radius: CGFloat, _ color: NSColor) {
        color.setFill(); NSBezierPath(roundedRect: r, xRadius: radius, yRadius: radius).fill()
    }

    /// Top-left–origin drawing of a window's content (no title bar), `progress` 0...1 animates live values.
    static func image(_ kind: Kind, size: NSSize, progress: CGFloat = 0.78) -> NSImage {
        NSImage(size: size, flipped: true) { r in
            switch kind {
            case .dashboard: dashboard(r, progress)
            case .call: call(r)
            case .stream: stream(r, progress)
            case .notes: notes(r)
            case .timer: timer(r, progress)
            }
            return true
        }
    }

    static func dashboard(_ r: NSRect, _ p: CGFloat) {
        c(0x0F1417).setFill(); r.fill()
        rr(NSRect(x: 0, y: 0, width: r.width, height: 56), 0, c(0x161D21))
        text("Buildboard", NSPoint(x: 24, y: 16), 20, .white, weight: .bold)
        text("main  ·  #482", NSPoint(x: 160, y: 19), 16, c(0x8FA3AD))
        rr(NSRect(x: r.width - 150, y: 14, width: 126, height: 28), 14, c(0x0F9D8C, 0.25))
        text("● Deploying", NSPoint(x: r.width - 138, y: 19), 15, c(0x2FD8C2))
        // progress
        text("Deploy to production", NSPoint(x: 24, y: 84), 18, .white)
        text("\(Int(p * 100))%", NSPoint(x: r.width - 76, y: 84), 18, c(0x2FD8C2), mono: true)
        rr(NSRect(x: 24, y: 118, width: r.width - 48, height: 14), 7, c(0x22303A))
        rr(NSRect(x: 24, y: 118, width: (r.width - 48) * p, height: 14), 7, c(0x0F9D8C))
        // stage chips
        let stages = ["Build", "Test", "Migrate", "Roll out", "Verify"]
        for (i, s) in stages.enumerated() {
            let done = CGFloat(i) / CGFloat(stages.count) < p - 0.1
            let x = 24 + CGFloat(i) * ((r.width - 48) / 5)
            rr(NSRect(x: x, y: 152, width: (r.width - 48) / 5 - 10, height: 36), 10, done ? c(0x0F9D8C, 0.22) : c(0x1A2329))
            text((done ? "✓ " : "") + s, NSPoint(x: x + 12, y: 161), 14, done ? c(0x2FD8C2) : c(0x8FA3AD))
        }
        // chart
        let chart = NSRect(x: 24, y: 214, width: r.width - 48, height: r.height - 330)
        rr(chart, 12, c(0x141B1F))
        text("Requests / s", NSPoint(x: chart.minX + 16, y: chart.minY + 12), 13, c(0x8FA3AD))
        let path = NSBezierPath()
        for i in 0 ... 40 {
            let t = CGFloat(i) / 40
            let y = chart.maxY - 24 - (chart.height - 60) * (0.45 + 0.25 * sin(t * 9 + p * 6) * cos(t * 3) + 0.15 * t)
            let pt = NSPoint(x: chart.minX + 16 + (chart.width - 32) * t, y: y)
            i == 0 ? path.move(to: pt) : path.line(to: pt)
        }
        path.lineWidth = 3; c(0x2FD8C2).setStroke(); path.stroke()
        // log
        let logs = ["12:41:07  rollout  web-3 healthy", "12:41:09  rollout  web-4 healthy", "12:41:12  migrate  0042_orders done", "12:41:15  verify   smoke tests 18/24"]
        for (i, l) in logs.enumerated() { text(l, NSPoint(x: 28, y: r.height - 104 + CGFloat(i) * 22), 13, c(0x8FA3AD), weight: .regular, mono: true) }
    }

    static func call(_ r: NSRect) {
        c(0x15171A).setFill(); r.fill()
        let colors: [(UInt32, UInt32)] = [(0x3E5A73, 0xC98F6B), (0x6B4E3E, 0x8A5A3C), (0x40624A, 0xE0B48C), (0x5A4A73, 0xB07A5A)]
        let names = ["Avery", "Sam", "Jordan", "You"]
        let gw = (r.width - 36) / 2, gh = (r.height - 36 - 50) / 2
        for i in 0 ..< 4 {
            let tile = NSRect(x: 12 + CGFloat(i % 2) * (gw + 12), y: 12 + CGFloat(i / 2) * (gh + 12), width: gw, height: gh)
            NSGraphicsContext.saveGraphicsState()
            NSBezierPath(roundedRect: tile, xRadius: 14, yRadius: 14).addClip()
            NSGradient(colors: [c(colors[i].0), c(colors[i].0).blended(withFraction: 0.5, of: .black)!])!.draw(in: tile, angle: 90)
            let cx = tile.midX, base = tile.maxY
            c(0x2A2E35).setFill(); NSBezierPath(ovalIn: NSRect(x: cx - gw * 0.28, y: base - gh * 0.32, width: gw * 0.56, height: gh * 0.6)).fill()
            c(colors[i].1).setFill(); NSBezierPath(ovalIn: NSRect(x: cx - gh * 0.17, y: base - gh * 0.72, width: gh * 0.34, height: gh * 0.42)).fill()
            NSGraphicsContext.restoreGraphicsState()
            rr(NSRect(x: tile.minX + 10, y: tile.maxY - 34, width: CGFloat(names[i].count) * 9 + 20, height: 24), 8, c(0x000000, 0.55))
            text(names[i], NSPoint(x: tile.minX + 20, y: tile.maxY - 30), 13, .white)
            if i == 1 { let ring = NSBezierPath(roundedRect: tile.insetBy(dx: 1.5, dy: 1.5), xRadius: 13, yRadius: 13); ring.lineWidth = 3; c(0x2FD8C2).setStroke(); ring.stroke() }
        }
        for (i, col) in [0x2A2E35, 0x2A2E35, 0xE5484D].enumerated() {
            rr(NSRect(x: r.midX - 78 + CGFloat(i) * 56, y: r.height - 46, width: 44, height: 36), 18, c(UInt32(col)))
        }
    }

    static func stream(_ r: NSRect, _ p: CGFloat) {
        NSGradient(colors: [c(0x2F7D3A), c(0x1E5A28)])!.draw(in: r, angle: 90)
        c(0xFFFFFF, 0.35).setStroke()
        let field = NSBezierPath(rect: r.insetBy(dx: 30, dy: 30)); field.lineWidth = 3; field.stroke()
        let mid = NSBezierPath(); mid.move(to: NSPoint(x: r.midX, y: 30)); mid.line(to: NSPoint(x: r.midX, y: r.height - 30)); mid.lineWidth = 3; mid.stroke()
        let circle = NSBezierPath(ovalIn: NSRect(x: r.midX - 60, y: r.midY - 60, width: 120, height: 120)); circle.lineWidth = 3; circle.stroke()
        // players
        for i in 0 ..< 9 {
            let x = r.width * (0.15 + 0.08 * CGFloat(i)) + sin(CGFloat(i) + p * 8) * 20
            let y = r.height * (0.25 + 0.06 * CGFloat(i % 5)) + cos(CGFloat(i) * 2 + p * 6) * 30
            c(i % 2 == 0 ? 0xF2F2F2 : 0x1A3A8C).setFill(); NSBezierPath(ovalIn: NSRect(x: x, y: y, width: 16, height: 16)).fill()
        }
        c(0xFFFFFF).setFill(); NSBezierPath(ovalIn: NSRect(x: r.width * (0.4 + 0.2 * p), y: r.height * 0.55, width: 10, height: 10)).fill()
        // scoreboard
        rr(NSRect(x: 20, y: 18, width: 300, height: 40), 8, c(0x0B0D10, 0.85))
        text("NORTH  2 – 1  HARBOR", NSPoint(x: 34, y: 27), 17, .white, weight: .heavy)
        rr(NSRect(x: 326, y: 18, width: 74, height: 40), 8, c(0x0F9D8C))
        text("78:12", NSPoint(x: 338, y: 27), 17, .white, weight: .bold, mono: true)
        rr(NSRect(x: r.width - 86, y: 18, width: 66, height: 30), 6, c(0xE5484D))
        text("LIVE", NSPoint(x: r.width - 70, y: 23), 15, .white, weight: .heavy)
    }

    static func notes(_ r: NSRect) {
        c(0xFBFAF7).setFill(); r.fill()
        c(0xF1EEE8).setFill(); NSRect(x: 0, y: 0, width: 220, height: r.height).fill()
        for (i, t) in ["Launch notes", "Q1 plan", "Interview prep", "Groceries", "Ideas"].enumerated() {
            if i == 0 { rr(NSRect(x: 10, y: 20 + CGFloat(i) * 40, width: 200, height: 32), 8, c(0x0F9D8C, 0.16)) }
            text(t, NSPoint(x: 24, y: 27 + CGFloat(i) * 40), 15, c(0x2A2A2A), weight: i == 0 ? .semibold : .regular)
        }
        text("Launch notes", NSPoint(x: 260, y: 30), 30, c(0x1A1A1A), weight: .bold)
        let lines: [CGFloat] = [0.9, 0.82, 0.95, 0.6, 0, 0.88, 0.7, 0.92, 0.5, 0, 0.86, 0.78, 0.66]
        for (i, w) in lines.enumerated() where w > 0 {
            rr(NSRect(x: 260, y: 96 + CGFloat(i) * 30, width: (r.width - 300) * w, height: 12), 6, c(0xD9D5CC))
        }
    }

    static func timer(_ r: NSRect, _ p: CGFloat) {
        c(0x101214).setFill(); r.fill()
        let secs = Int(1500 * (1 - p))
        text(String(format: "%02d:%02d", secs / 60, secs % 60), NSPoint(x: r.midX - 130, y: r.midY - 60), 96, .white, weight: .bold, mono: true)
        text("Focus · round 2 of 4", NSPoint(x: r.midX - 90, y: r.midY + 50), 18, c(0x8FA3AD))
    }

    static func appIcon(_ kind: Kind, size: CGFloat) -> NSImage {
        let (color, glyph): (UInt32, String) = switch kind {
        case .dashboard: (0x1F6FEB, "chart.xyaxis.line")
        case .call: (0x2FA84F, "video.fill")
        case .stream: (0xE5484D, "play.tv.fill")
        case .notes: (0xE8A33D, "note.text")
        case .timer: (0x6E56CF, "timer")
        }
        return NSImage(size: NSSize(width: size, height: size), flipped: false) { r in
            rr(r.insetBy(dx: size * 0.06, dy: size * 0.06), size * 0.22, c(color))
            if let s = NSImage(systemSymbolName: glyph, accessibilityDescription: nil)?.withSymbolConfiguration(.init(pointSize: size * 0.5, weight: .bold)) {
                let tinted = NSImage(size: s.size, flipped: false) { rr in s.draw(in: rr); NSColor.white.set(); rr.fill(using: .sourceAtop); return true }
                tinted.draw(in: NSRect(x: (size - s.size.width) / 2, y: (size - s.size.height) / 2, width: s.size.width, height: s.size.height))
            }
            return true
        }
    }

    static let windows: [(Kind, String, String)] = [
        (.dashboard, "Buildboard", "main · Deploy #482"),
        (.call, "Huddle", "Weekly sync"),
        (.stream, "Streamline", "North vs Harbor · Live"),
        (.notes, "Quillpad", "Launch notes"),
        (.timer, "Focusly", "Focus timer"),
    ]

    static func info(_ i: Int) -> WindowInfo {
        let w = windows[i]
        return WindowInfo(id: UInt32(100 + i), pid: Int32(-10 - i), bundleID: "demo.\(w.0.rawValue)", appName: w.1, title: w.2,
                          frame: CGRect(x: 0, y: 0, width: 1200, height: 760), layer: 0, onScreen: true)
    }
}

@MainActor
enum Snapshot {
    static var out = URL(fileURLWithPath: "docs/snapshots")

    static func run() {
        NSApp.setActivationPolicy(.prohibited)
        out = URL(fileURLWithPath: ProcessInfo.processInfo.environment["OVERPIN_SNAPSHOT_DIR"] ?? "docs/snapshots", isDirectory: true)
        try? FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        if let icon = NSImage(contentsOfFile: "Source/icon.png") { NSApp.applicationIconImage = icon }
        AppIcons.demo = { w in
            guard let i = DemoArt.windows.firstIndex(where: { $0.1 == w.appName }) else { return nil }
            return DemoArt.appIcon(DemoArt.windows[i].0, size: 64)
        }
        let scale = CGFloat(Double(ProcessInfo.processInfo.environment["OVERPIN_SNAPSHOT_SCALE"] ?? "2") ?? 2)

        for k in DemoArt.Kind.allCases {
            write(DemoArt.image(k, size: NSSize(width: 1200, height: 760)), to: out.appendingPathComponent("window-\(k.rawValue).png"))
            write(DemoArt.appIcon(k, size: 256), to: out.appendingPathComponent("icon-\(k.rawValue).png"))
        }
        for (name, active, dot) in [("status-icon", false, false), ("status-icon-active", true, false), ("status-icon-update", true, true)] {
            write(StatusIcon.image(active: active, dot: dot), scale: 6, to: out.appendingPathComponent("\(name).png"))
        }

        // Pins: the real PinView with a drawn frame.
        let dash = DemoArt.image(.dashboard, size: NSSize(width: 1200, height: 760))
        let dashCrop = crop(dash, UnitRect(x: 0, y: 0.08, width: 1, height: 0.2))
        pin("pin", image: DemoArt.image(.call, size: NSSize(width: 960, height: 600)), size: NSSize(width: 400, height: 250), scale: scale)
        pin("pin-hover", image: DemoArt.image(.call, size: NSSize(width: 960, height: 600)), size: NSSize(width: 400, height: 250), scale: scale) { $0.setHover(true, animated: false) }
        pin("pin-hover-60", image: DemoArt.image(.call, size: NSSize(width: 960, height: 600)), size: NSSize(width: 400, height: 250), scale: scale) {
            $0.setOpacity(0.6); $0.setHover(true, animated: false)
        }
        pin("pin-clickthrough", image: DemoArt.image(.stream, size: NSSize(width: 960, height: 600)), size: NSSize(width: 400, height: 250), scale: scale) {
            $0.setClickThrough(true); $0.setHover(true, animated: false)
        }
        pin("pin-paused", image: DemoArt.image(.stream, size: NSSize(width: 960, height: 600)), size: NSSize(width: 400, height: 250), scale: scale) { $0.paused = true }
        pin("pin-black", image: blackImage(NSSize(width: 960, height: 540)), size: NSSize(width: 400, height: 225), scale: scale) {
            $0.looksBlack = true; $0.setHover(true, animated: false)
        }
        pin("pin-glow", image: dash, size: NSSize(width: 470, height: 298), scale: scale) { $0.holdGlow() }
        pin("pin-crop", image: dash, size: NSSize(width: 560, height: 355), scale: scale) {
            $0.beginCrop(current: .full)
            $0.demoCrop(UnitRect(x: 0, y: 0.08, width: 1, height: 0.2))
        }
        pin("pin-cropped", image: dashCrop, size: NSSize(width: 480, height: 115), scale: scale)
        pin("pin-timer", image: DemoArt.image(.timer, size: NSSize(width: 600, height: 300)), size: NSSize(width: 280, height: 140), scale: scale)

        // Windows: Settings, welcome, the Screen Recording explainer and the picker.
        let tmp = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("overpin-snapshot-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: tmp) }
        let store = Store(folder: tmp)
        store.settings.onboarded = true
        store.settings.lastUpdateCheck = Date().addingTimeInterval(-3600)
        let pins = PinManager(store: store)
        pins.demoPickList((0 ..< DemoArt.windows.count).map(DemoArt.info))
        let updater = Updater(store: store)
        let login = LoginItem()
        func settingsWindow(_ name: String, _ configure: (SettingsState) -> Void, updater u: Updater = updater, height: CGFloat? = nil) {
            for dark in [false, true] {
                let s = SettingsState()
                configure(s)
                let view = SettingsView(store: store, pins: pins, updater: u, login: login, state: s, pick: { _ in }, reopen: {})
                    .frame(height: height)
                    .background(Color(nsColor: .windowBackgroundColor))
                render(view, width: s.mode == .settings ? 520 : 480, dark: dark, scale: scale, to: out.appendingPathComponent("\(name)\(dark ? "-dark" : "").png"))
            }
        }
        settingsWindow("settings", { $0.screenGranted = true; $0.axTrusted = false }, height: 1260)
        let upd = Updater(store: store)
        upd.demo(.available(Version("1.1.0")!))
        settingsWindow("settings-update", { $0.screenGranted = true }, updater: upd, height: 1260)
        settingsWindow("welcome", { $0.mode = .welcome; $0.screenGranted = false })
        settingsWindow("permission", { $0.mode = .permission; $0.screenGranted = false })
        settingsWindow("permission-asked", { $0.mode = .permission; $0.screenGranted = false; $0.asked = true })
        settingsWindow("welcome-picker", { $0.mode = .welcome; $0.screenGranted = true })

        // The menu bar menu, drawn like the real one with its real items.
        for dark in [false, true] {
            render(MenuMock(pinsOpen: false), width: 300, dark: dark, scale: scale, to: out.appendingPathComponent("menu\(dark ? "-dark" : "").png"))
            render(MenuMock(pinsOpen: true), width: 560, dark: dark, scale: scale, to: out.appendingPathComponent("menu-pin\(dark ? "-dark" : "").png"))
        }

        hero(scale: scale)
        print("snapshots in \(out.path)")
        if let v = ProcessInfo.processInfo.environment["OVERPIN_VIDEO_DIR"] { videoFrames(to: URL(fileURLWithPath: v, isDirectory: true)) }
    }

    /// Assets for the release video: live-looking window frames, and the real pin chrome (toolbar, badges, crop
    /// overlay) rendered over a transparent frame at 4x, to lay over those frames.
    static func videoFrames(to dir: URL) {
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let saved = out
        out = dir
        defer { out = saved }
        let size = NSSize(width: 1200, height: 760)
        for (i, p) in stride(from: 0.50, through: 1.0001, by: 0.02).enumerated() {
            write(DemoArt.image(.dashboard, size: size, progress: CGFloat(p)), scale: 2, to: dir.appendingPathComponent(String(format: "dash-%02d.png", i)))
        }
        for i in 0 ..< 16 {
            write(DemoArt.image(.stream, size: NSSize(width: 960, height: 600), progress: CGFloat(i) / 16), scale: 2, to: dir.appendingPathComponent(String(format: "stream-%02d.png", i)))
        }
        for i in 0 ..< 10 {
            write(DemoArt.image(.timer, size: NSSize(width: 600, height: 300), progress: 0.3 + CGFloat(i) * 0.0007), scale: 2, to: dir.appendingPathComponent(String(format: "timer-%02d.png", i)))
        }
        write(DemoArt.image(.call, size: NSSize(width: 960, height: 600)), scale: 2, to: dir.appendingPathComponent("call.png"))
        write(DemoArt.image(.notes, size: NSSize(width: 1500, height: 900)), scale: 2, to: dir.appendingPathComponent("notes.png"))
        for k in DemoArt.Kind.allCases { write(DemoArt.appIcon(k, size: 256), to: dir.appendingPathComponent("icon-\(k.rawValue).png")) }

        let clear = NSImage(size: NSSize(width: 10, height: 10), flipped: false) { _ in true }
        func chrome(_ name: String, _ sz: NSSize, _ configure: @escaping (PinView) -> Void) {
            pin(name, image: clear, size: sz, scale: 4, transparent: true, configure: configure)
        }
        let wide = NSSize(width: 400, height: 250), dash = NSSize(width: 470, height: 298), strip = NSSize(width: 480, height: 115)
        chrome("chrome-wide-hover", wide) { $0.setHover(true, animated: false) }
        chrome("chrome-wide-hover-40", wide) { $0.setOpacity(0.4); $0.setHover(true, animated: false) }
        chrome("chrome-wide-clickthrough", wide) { $0.setClickThrough(true); $0.setHover(true, animated: false) }
        chrome("chrome-wide-paused", wide) { $0.paused = true }
        chrome("chrome-dash-hover", dash) { $0.setHover(true, animated: false) }
        chrome("chrome-dash-crop", dash) { $0.beginCrop(current: .full) }
        chrome("chrome-dash-crop-sel", dash) { $0.beginCrop(current: .full); $0.demoCrop(UnitRect(x: 0, y: 0.08, width: 1, height: 0.2)) }
        chrome("chrome-strip-hover", strip) { $0.setHover(true, animated: false) }
        chrome("chrome-strip-hover-40", strip) { $0.setOpacity(0.4); $0.setHover(true, animated: false) }
        chrome("chrome-strip-clickthrough", strip) { $0.setClickThrough(true); $0.setHover(true, animated: false) }
        for dark in [true] {
            render(MenuMock(pinsOpen: false), width: 300, dark: dark, scale: 4, to: dir.appendingPathComponent("menu.png"))
            render(MenuMock(pinsOpen: true), width: 560, dark: dark, scale: 4, to: dir.appendingPathComponent("menu-pin.png"))
            render(PickMock(), width: 620, dark: dark, scale: 4, to: dir.appendingPathComponent("menu-pick.png"))
        }
        write(StatusIcon.image(active: false, dot: false), scale: 8, to: dir.appendingPathComponent("status.png"))
        write(StatusIcon.image(active: true, dot: false), scale: 8, to: dir.appendingPathComponent("status-active.png"))
        print("video frames in \(dir.path)")
    }

    static func crop(_ image: NSImage, _ u: UnitRect) -> NSImage {
        let s = image.size
        let src = NSRect(x: u.x * s.width, y: (1 - u.y - u.height) * s.height, width: u.width * s.width, height: u.height * s.height)
        return NSImage(size: src.size, flipped: false) { r in image.draw(in: r, from: src, operation: .copy, fraction: 1); return true }
    }

    static func blackImage(_ size: NSSize) -> NSImage {
        NSImage(size: size, flipped: false) { r in NSColor.black.setFill(); r.fill(); return true }
    }

    /// Renders a real PinView (layers included) with `image` as its frame.
    static func pin(_ name: String, image: NSImage, size: NSSize, scale: CGFloat, transparent: Bool = false, configure: ((PinView) -> Void)? = nil) {
        let pad: CGFloat = transparent ? 0 : 40
        let window = NSWindow(contentRect: NSRect(x: -20000, y: -20000, width: size.width + pad * 2, height: size.height + pad * 2),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.isOpaque = false
        window.backgroundColor = .clear
        window.appearance = NSAppearance(named: .darkAqua)
        let container = NSView(frame: NSRect(origin: .zero, size: window.frame.size))
        container.wantsLayer = true
        window.contentView = container
        let view = PinView(frame: NSRect(x: pad, y: pad, width: size.width, height: size.height))
        view.label = "Demo"
        view.setOpacity(1)
        container.addSubview(view)
        if let cg = image.cgImage(forProposedRect: nil, context: nil, hints: nil) { view.show(image: cg) }
        if transparent { view.content.backgroundColor = NSColor.clear.cgColor }
        configure?(view)
        // A soft drop shadow like the panel's.
        container.layer?.shadowOpacity = 0
        view.layer?.shadowColor = NSColor.black.cgColor
        view.layer?.shadowOpacity = transparent ? 0 : 0.45
        view.layer?.shadowRadius = 16
        view.layer?.shadowOffset = CGSize(width: 0, height: -8)
        if !transparent { view.layer?.opacity = Float(min(1, max(0.2, slider(view)))) }
        container.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.25))
        container.layoutSubtreeIfNeeded()
        container.displayIfNeeded()
        renderLayer(container, scale: scale, to: out.appendingPathComponent("\(name).png"))
    }

    /// The opacity the toolbar slider shows, so a "60%" render really is 60% opaque.
    private static func slider(_ v: PinView) -> Double {
        func find(_ view: NSView) -> NSSlider? {
            if let s = view as? NSSlider { return s }
            for sub in view.subviews { if let s = find(sub) { return s } }
            return nil
        }
        return find(v)?.doubleValue ?? 1
    }

    static func renderLayer(_ view: NSView, scale: CGFloat, to url: URL) {
        guard let layer = view.layer else { return }
        let w = Int(view.bounds.width * scale), h = Int(view.bounds.height * scale)
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return }
        ctx.scaleBy(x: scale, y: scale)
        // Subviews drawn by AppKit (buttons, labels, the slider) get their layers' contents from display().
        view.layer?.setNeedsDisplay()
        view.displayIfNeeded()
        layer.render(in: ctx)
        guard let img = ctx.makeImage() else { return }
        let rep = NSBitmapImageRep(cgImage: img)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }

    /// The README's first picture: a desktop with a document window and two pins floating over it.
    static func hero(scale: CGFloat) {
        let size = NSSize(width: 1280, height: 800)
        let desk = NSImage(size: size, flipped: true) { r in
            NSGradient(colors: [DemoArt.c(0x12403C), DemoArt.c(0x061312)])!.draw(in: r, angle: -70)
            let win = NSRect(x: 70, y: 70, width: 900, height: 640)
            NSGraphicsContext.saveGraphicsState()
            let shadow = NSShadow(); shadow.shadowBlurRadius = 40; shadow.shadowColor = .black.withAlphaComponent(0.5); shadow.shadowOffset = NSSize(width: 0, height: -14); shadow.set()
            DemoArt.rr(win, 12, DemoArt.c(0xFBFAF7))
            NSGraphicsContext.restoreGraphicsState()
            NSGraphicsContext.saveGraphicsState()
            NSBezierPath(roundedRect: win, xRadius: 12, yRadius: 12).addClip()
            DemoArt.image(.notes, size: NSSize(width: win.width, height: win.height - 36)).draw(in: NSRect(x: win.minX, y: win.minY + 36, width: win.width, height: win.height - 36))
            DemoArt.c(0xEDEAE4).setFill(); NSRect(x: win.minX, y: win.minY, width: win.width, height: 36).fill()
            for (i, col) in [0xFF5F57, 0xFEBC2E, 0x28C840].enumerated() { DemoArt.c(UInt32(col)).setFill(); NSBezierPath(ovalIn: NSRect(x: win.minX + 16 + CGFloat(i) * 22, y: win.minY + 12, width: 13, height: 13)).fill() }
            NSGraphicsContext.restoreGraphicsState()
            return true
        }
        write(desk, to: out.appendingPathComponent("desktop.png"))
    }

    static func render<V: View>(_ view: V, width: CGFloat, dark: Bool, scale: CGFloat = 2, to url: URL) {
        let host = NSHostingView(rootView: view.environment(\.colorScheme, dark ? .dark : .light).environment(\.controlActiveState, .key))
        host.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        let size = host.fittingSize
        let window = NSWindow(contentRect: NSRect(x: -20000, y: -20000, width: width, height: size.height),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = host.appearance
        window.isOpaque = false
        window.backgroundColor = .clear
        window.contentView = host
        host.frame = NSRect(x: 0, y: 0, width: width, height: max(size.height, 1))
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.3))
        host.layoutSubtreeIfNeeded()
        let bounds = host.bounds
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(bounds.width * scale), pixelsHigh: Int(bounds.height * scale),
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
        rep.size = bounds.size
        host.cacheDisplay(in: bounds, to: rep)
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }

    static func write(_ image: NSImage, scale: CGFloat = 1, to url: URL) {
        let size = NSSize(width: image.size.width * scale, height: image.size.height * scale)
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width), pixelsHigh: Int(size.height),
                                         bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                         colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        image.draw(in: NSRect(origin: .zero, size: size))
        NSGraphicsContext.restoreGraphicsState()
        try? rep.representation(using: .png, properties: [:])?.write(to: url)
    }
}

/// The menu with its Pick Window submenu open.
struct PickMock: View {
    var body: some View {
        HStack(alignment: .top, spacing: 2) {
            MenuMock(pinsOpen: false).fixedSize()
            VStack(alignment: .leading, spacing: 0) {
                ForEach(0 ..< DemoArt.windows.count, id: \.self) { i in
                    HStack(spacing: 8) {
                        Image(nsImage: DemoArt.appIcon(DemoArt.windows[i].0, size: 32)).resizable().frame(width: 16, height: 16)
                        Text(WindowFilter.label(DemoArt.info(i))).lineLimit(1)
                        Spacer(minLength: 8)
                    }
                    .font(.system(size: 13))
                    .foregroundStyle(i == 0 ? Color.white : Color.primary)
                    .padding(.horizontal, 9).padding(.vertical, 3.5)
                    .background(RoundedRectangle(cornerRadius: 5).fill(i == 0 ? Theme.accent : .clear))
                    .padding(.horizontal, 5)
                }
            }
            .padding(.vertical, 5)
            .frame(width: 290)
            .background(RoundedRectangle(cornerRadius: 10).fill(Color(nsColor: .windowBackgroundColor)))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.primary.opacity(0.15), lineWidth: 0.5))
            .shadow(color: .black.opacity(0.25), radius: 14, y: 6)
            .padding(.top, 140)
            .padding(.trailing, 16)
        }
    }
}

/// A drawing of Overpin's menu bar menu with its real items, for docs and the video (NSMenu can't render offscreen).
struct MenuMock: View {
    let pinsOpen: Bool

    struct Row: Identifiable {
        let id = UUID()
        var title: String
        var icon: NSImage? = nil
        var symbol: String? = nil
        var key: String = ""
        var sub = false
        var check = false
        var dim = false
        var highlight = false
        var divider = false
    }

    var rows: [Row] {
        [
            Row(title: "Pins", dim: true),
            Row(title: "Huddle: Weekly sync", icon: DemoArt.appIcon(.call, size: 32), sub: true, highlight: pinsOpen),
            Row(title: "Buildboard: main · Deploy #482", icon: DemoArt.appIcon(.dashboard, size: 32), sub: true),
            Row(title: "", divider: true),
            Row(title: "Pin Front Window", symbol: "pin", key: "⌃⌥P"),
            Row(title: "Pick Window", symbol: "macwindow.on.rectangle", sub: true),
            Row(title: "", divider: true),
            Row(title: "Hide All Pins", symbol: "eye.slash"),
            Row(title: "Close All Pins", symbol: "xmark.circle"),
            Row(title: "", divider: true),
            Row(title: "Settings…", symbol: "gearshape", key: "⌘,"),
            Row(title: "Check for Updates…", symbol: "arrow.triangle.2.circlepath"),
            Row(title: "Quit Overpin", key: "⌘Q"),
        ]
    }

    var pinRows: [Row] {
        [
            Row(title: "Go to Original", symbol: "macwindow.and.cursorarrow"),
            Row(title: "", divider: true),
            Row(title: "Click-Through", symbol: "cursorarrow.rays"),
            Row(title: "Show over Full-Screen Apps", symbol: "rectangle.inset.filled"),
            Row(title: "Hide Pin", symbol: "eye.slash"),
            Row(title: "Opacity", symbol: "circle.lefthalf.filled", sub: true),
            Row(title: "", divider: true),
            Row(title: "Crop…", symbol: "crop"),
            Row(title: "Show Whole Window", symbol: "arrow.up.left.and.arrow.down.right", dim: true),
            Row(title: "", divider: true),
            Row(title: "Close Pin", symbol: "xmark"),
        ]
    }

    var body: some View {
        HStack(alignment: .top, spacing: 2) {
            list(rows).frame(width: 268)
            if pinsOpen { list(pinRows).frame(width: 250).padding(.top, 30) }
        }
        .padding(16)
    }

    private func list(_ rows: [Row]) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(rows) { r in
                if r.divider {
                    Divider().padding(.vertical, 5).padding(.horizontal, 10)
                } else {
                    HStack(spacing: 8) {
                        Group {
                            if let i = r.icon { Image(nsImage: i).resizable().frame(width: 16, height: 16) }
                            else if let s = r.symbol { Image(systemName: s).frame(width: 16) }
                            else { Color.clear.frame(width: 16, height: 16) }
                        }
                        Text(r.title).lineLimit(1)
                        Spacer(minLength: 12)
                        if !r.key.isEmpty { Text(r.key).foregroundStyle(r.highlight ? Color.white.opacity(0.8) : .secondary) }
                        if r.sub { Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold)) }
                    }
                    .font(.system(size: 13))
                    .foregroundStyle(r.highlight ? Color.white : (r.dim ? Color.secondary : Color.primary))
                    .padding(.horizontal, 9).padding(.vertical, 3.5)
                    .background(RoundedRectangle(cornerRadius: 5).fill(r.highlight ? Theme.accent : .clear))
                    .padding(.horizontal, 5)
                }
            }
        }
        .padding(.vertical, 5)
        .background(RoundedRectangle(cornerRadius: 10).fill(.regularMaterial))
        .background(RoundedRectangle(cornerRadius: 10).fill(Color(nsColor: .windowBackgroundColor).opacity(0.9)))
        .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.primary.opacity(0.15), lineWidth: 0.5))
        .shadow(color: .black.opacity(0.25), radius: 14, y: 6)
    }
}
#endif
