// Unit tests for Overpin's pure core: crop math, pin sizing and placement, the frame-rate policy, the full-screen
// visibility rule, window-list filtering, source state, the settings file and the update check. Run: ./build.sh test

import CoreGraphics
import CryptoKit
import Foundation

nonisolated(unsafe) var failures = 0
nonisolated(unsafe) var checks = 0

func check(_ condition: @autoclosure () -> Bool, _ message: String, line: Int = #line) {
    checks += 1
    if !condition() {
        failures += 1
        print("FAIL line \(line): \(message)")
    }
}

func near(_ a: CGFloat, _ b: CGFloat, _ eps: CGFloat = 0.001) -> Bool { abs(a - b) <= eps }
func near(_ a: Double, _ b: Double, _ eps: Double = 0.001) -> Bool { abs(a - b) <= eps }

// MARK: - Crop math

do {
    check(UnitRect.full.isFull && !UnitRect(x: 0.1, y: 0, width: 0.9, height: 1).isFull, "full crop")
    let c = UnitRect(x: -0.2, y: 0.9, width: 2, height: 0.5).clamped
    check(c.x == 0 && c.width == 1 && near(c.y, 0.5) && near(c.height, 0.5), "clamped inside the window: \(c)")
    let tiny = UnitRect(x: 0.5, y: 0.5, width: 0, height: 0.001).clamped
    check(near(tiny.width, UnitRect.minSide) && near(tiny.height, UnitRect.minSide), "minimum crop side")
    check(UnitRect(x: .nan, y: 0, width: 1, height: 1).clamped == .full, "non-finite crop falls back to full")
    check(UnitRect(x: 0.99, y: 0.99, width: 0.5, height: 0.5).clamped.x <= 0.5, "crop pushed back inside")

    // A drag across a view where the window is drawn at (100, 50) sized 400x300.
    let view = CGRect(x: 100, y: 50, width: 400, height: 300)
    let u = Crop.unitRect(from: CGPoint(x: 300, y: 200), to: CGPoint(x: 200, y: 125), in: view)!
    check(near(u.x, 0.25) && near(u.y, 0.25) && near(u.width, 0.25) && near(u.height, 0.25), "drag in any direction: \(u)")
    let edge = Crop.unitRect(from: CGPoint(x: 0, y: 0), to: CGPoint(x: 300, y: 200), in: view)!
    check(edge.x == 0 && edge.y == 0 && near(edge.width, 0.5) && near(edge.height, 0.5), "drag past the edge is cut at the window")
    check(Crop.unitRect(from: CGPoint(x: 200, y: 200), to: CGPoint(x: 205, y: 300), in: view) == nil, "too small a drag is ignored")
    check(Crop.unitRect(from: .zero, to: CGPoint(x: 10, y: 10), in: .zero) == nil, "empty view")
    check(Crop.unitRect(from: CGPoint(x: 600, y: 600), to: CGPoint(x: 700, y: 700), in: view) == nil, "drag outside the window")

    let window = CGSize(width: 1200, height: 800)
    check(Crop.sourceRect(.full, windowSize: window) == CGRect(x: 0, y: 0, width: 1200, height: 800), "full sourceRect")
    let r = Crop.sourceRect(UnitRect(x: 0.5, y: 0.25, width: 0.25, height: 0.5), windowSize: window)
    check(r == CGRect(x: 600, y: 200, width: 300, height: 400), "sourceRect in points: \(r)")
    let odd = Crop.sourceRect(UnitRect(x: 0.333, y: 0.333, width: 0.667, height: 0.667), windowSize: CGSize(width: 1001, height: 701))
    check(odd.maxX <= 1001 && odd.maxY <= 701 && odd.minX == floor(odd.minX), "sourceRect whole points inside the window: \(odd)")
    // A crop keeps its place when the window is resized.
    let crop = UnitRect(x: 0.5, y: 0.5, width: 0.5, height: 0.5)
    check(Crop.sourceRect(crop, windowSize: CGSize(width: 600, height: 400)) == CGRect(x: 300, y: 200, width: 300, height: 200), "crop follows a resize")
    check(near(Crop.aspect(.full, windowSize: window), 1.5) && near(Crop.aspect(UnitRect(x: 0, y: 0, width: 0.5, height: 1), windowSize: window), 0.75), "aspect")
}

// MARK: - Sizing and placement

do {
    let big = PinGeometry.fit(CGSize(width: 1920, height: 1080))
    check(big.width <= 480 && big.height <= 360 && near(big.width / big.height, 1920 / 1080, 0.01), "fit keeps aspect: \(big)")
    check(PinGeometry.fit(CGSize(width: 300, height: 200)) == CGSize(width: 300, height: 200), "never scaled up")
    let small = PinGeometry.fit(CGSize(width: 40, height: 30))
    check(small.width >= 120 || small.height >= 80, "tiny content grows to the minimum: \(small)")
    check(PinGeometry.fit(CGSize(width: 0, height: 100)) == PinGeometry.minSize, "zero size")
    check(PinGeometry.fit(CGSize(width: CGFloat.infinity, height: 100)) == PinGeometry.minSize, "infinite size")
    let tall = PinGeometry.fit(CGSize(width: 400, height: 2000))
    check(tall.height <= 360 && near(tall.width / tall.height, 0.2, 0.01), "tall window: \(tall)")

    let screen = CGSize(width: 1440, height: 900)
    let rs = PinGeometry.resize(CGSize(width: 800, height: 10), aspect: 16.0 / 9, screen: screen)
    check(near(rs.width / rs.height, 16.0 / 9, 0.02) && rs.width == 800, "resize keeps aspect: \(rs)")
    let huge = PinGeometry.resize(CGSize(width: 5000, height: 5000), aspect: 1, screen: screen)
    check(huge.height <= 900 && huge.width <= 1440, "resize never bigger than the screen: \(huge)")
    let tinyR = PinGeometry.resize(CGSize(width: 10, height: 10), aspect: 1, screen: screen)
    check(tinyR.width >= 120 && tinyR.height >= 80, "resize minimum: \(tinyR)")

    let visible = CGRect(x: 0, y: 0, width: 1440, height: 875)
    let p0 = PinGeometry.place(size: CGSize(width: 400, height: 225), index: 0, visible: visible)
    check(p0.maxX == 1440 - 24 && p0.maxY == 875 - 24, "first pin top-right: \(p0)")
    let p1 = PinGeometry.place(size: CGSize(width: 400, height: 225), index: 1, visible: visible)
    check(p1.minX == p0.minX - 32 && p1.minY == p0.minY - 32, "cascade: \(p1)")
    let second = CGRect(x: -1440, y: 100, width: 1440, height: 900)
    let p2 = PinGeometry.place(size: CGSize(width: 400, height: 225), index: 0, visible: second)
    check(second.contains(p2), "placed on a screen left of the main one: \(p2)")
    let off = PinGeometry.keepOnScreen(CGRect(x: 1400, y: -50, width: 300, height: 200), visible: visible)
    check(visible.contains(off) && off.size == CGSize(width: 300, height: 200), "kept on screen: \(off)")
    let bigger = PinGeometry.keepOnScreen(CGRect(x: 0, y: 0, width: 3000, height: 2000), visible: visible)
    check(visible.contains(bigger) && near(bigger.width / bigger.height, 1.5, 0.01), "bigger than the screen is shrunk, keeping its shape: \(bigger)")
    let tallR = PinGeometry.resize(CGSize(width: 1400, height: 100), aspect: 0.25, screen: screen)
    check(tallR.height <= 900 && near(tallR.width / tallR.height, 0.25, 0.02), "a tall picture keeps its shape at screen height: \(tallR)")
    let wideR = PinGeometry.resize(CGSize(width: 130, height: 10), aspect: 20, screen: screen)
    check(near(wideR.width / wideR.height, 20, 0.5) && wideR.width <= 1440, "a very wide picture keeps its shape: \(wideR)")
    let fitW = PinGeometry.aspectFit(2, in: CGRect(x: 0, y: 0, width: 400, height: 400))
    check(fitW == CGRect(x: 0, y: 100, width: 400, height: 200), "letterbox a wide picture: \(fitW)")
    let fitT = PinGeometry.aspectFit(0.5, in: CGRect(x: 0, y: 0, width: 400, height: 400))
    check(fitT == CGRect(x: 100, y: 0, width: 200, height: 400), "pillarbox a tall picture: \(fitT)")
    check(PinGeometry.aspectFit(0, in: visible) == visible, "no aspect: whole bounds")

    let px = PinGeometry.capturePixels(pinSize: CGSize(width: 400, height: 225), backingScale: 2, source: CGSize(width: 1200, height: 675), sourceScale: 2)
    check(px.width == 800 && px.height == 450, "capture at pin size on Retina: \(px)")
    let capped = PinGeometry.capturePixels(pinSize: CGSize(width: 1000, height: 600), backingScale: 2, source: CGSize(width: 500, height: 300), sourceScale: 1)
    check(capped.width <= 500 && capped.height <= 300, "never more pixels than the source: \(capped)")
    let odd = PinGeometry.capturePixels(pinSize: CGSize(width: 101, height: 51), backingScale: 1, source: CGSize(width: 2000, height: 2000), sourceScale: 1)
    check(odd.width % 2 == 0 && odd.height % 2 == 0 && odd.width >= 2, "even pixel sizes: \(odd)")
    check(PinGeometry.flip(CGRect(x: 10, y: 20, width: 100, height: 50), primaryHeight: 900) == CGRect(x: 10, y: 830, width: 100, height: 50), "flip to AppKit space")
}

// MARK: - Opacity and frame rate

do {
    check(Opacity.clamp(0.05) == 0.2 && Opacity.clamp(1.5) == 1 && Opacity.clamp(.nan) == 1 && Opacity.clamp(0.5) == 0.5, "opacity 20 to 100%")
    check(Opacity.percent(0.555) == 56 && Opacity.percent(0) == 20, "opacity percent")

    typealias I = FrameRatePolicy.Inputs
    check(FrameRateMode.smooth.fps == 30 && FrameRateMode.balanced.fps == 15 && FrameRateMode.light.fps == 10, "modes")
    check(FrameRatePolicy.fps(I(mode: .smooth)) == 30, "default 30")
    check(FrameRatePolicy.fps(I(mode: .smooth, lowPower: true)) == 15, "Low Power Mode halves")
    check(FrameRatePolicy.fps(I(mode: .light, lowPower: true)) == 5, "halved, at least 5")
    check(FrameRatePolicy.fps(I(mode: .smooth, thermalSerious: true)) == 15, "hot Mac halves")
    check(FrameRatePolicy.fps(I(mode: .smooth, opacity: 0.3)) == 10, "very transparent caps at 10")
    check(FrameRatePolicy.fps(I(mode: .smooth, opacity: 0.36)) == 30, "36% is not very transparent")
    check(FrameRatePolicy.fps(I(mode: .smooth, lowPower: true, opacity: 0.2)) == 10, "both")
    check(FrameRatePolicy.fps(I(mode: .light, opacity: 0.2)) == 10, "light stays 10")
    check(FrameRatePolicy.fps(I(mode: .smooth, hidden: true)) == 1, "hidden pin idles")
    check(near(FrameRatePolicy.interval(fps: 30), 1.0 / 30) && FrameRatePolicy.interval(fps: 0) == 1, "interval")
}

// MARK: - Full-screen visibility

do {
    let v = Visibility.shows
    check(v(false, false, false, false, false), "normal desktop: shown")
    check(!v(false, false, false, true, false), "full-screen app in front: hidden by default")
    check(v(false, false, true, true, false), "Show over full-screen apps: shown")
    check(!v(true, false, true, false, false), "hidden by you stays hidden")
    check(!v(false, true, true, true, false), "Hide All hides everything")
    check(v(true, true, false, true, true), "a pin being cropped stays up")
    let left = CGRect(x: 0, y: 0, width: 1440, height: 900), right = CGRect(x: 1440, y: 0, width: 1920, height: 1080)
    check(Visibility.onFullScreenDisplay(CGRect(x: 1600, y: 100, width: 400, height: 300), fullScreenDisplays: [right]), "pin on the full-screen display")
    check(!Visibility.onFullScreenDisplay(CGRect(x: 100, y: 100, width: 400, height: 300), fullScreenDisplays: [right]), "pin on the other display stays")
    check(!Visibility.onFullScreenDisplay(CGRect(x: 100, y: 100, width: 400, height: 300), fullScreenDisplays: []), "no full-screen app")
    check(Visibility.onFullScreenDisplay(CGRect(x: 100, y: 100, width: 400, height: 300), fullScreenDisplays: [left, right]), "both displays full screen")
    check(SourceWatch.missesToClose >= 2, "one missed window check never closes a pin")
}

// MARK: - Window list

do {
    func w(_ id: UInt32, pid: Int32 = 100, bundle: String? = "com.example.app", app: String = "Example", title: String = "Doc",
           frame: CGRect = CGRect(x: 0, y: 0, width: 800, height: 600), layer: Int = 0, on: Bool = true) -> WindowInfo {
        WindowInfo(id: id, pid: pid, bundleID: bundle, appName: app, title: title, frame: frame, layer: layer, onScreen: on)
    }
    let list = [
        w(1, app: "Safari", title: "Docs"),
        w(2, pid: 1, bundle: "io.github.runtuck.overpin", app: "Overpin", title: "Pin"),
        w(3, frame: CGRect(x: 0, y: 0, width: 40, height: 600)),
        w(4, title: "Menu", layer: 25),
        w(5, title: "Minimized", on: false),
        w(6, bundle: "com.apple.dock", app: "Dock", title: ""),
        w(7, app: "Notes", title: "Groceries"),
        w(8, app: "safari", title: "Apple"),
        w(9, app: "", title: ""),
    ]
    let picks = WindowFilter.pickable(list, ownBundleID: "io.github.runtuck.overpin", ownPID: 1)
    check(picks.map(\.id) == [7, 8, 1], "filtered and sorted by app then title: \(picks.map(\.id))")
    check(WindowFilter.pickable([w(10, pid: 1, bundle: nil)], ownBundleID: nil, ownPID: 1).isEmpty, "own windows excluded by pid")

    let frontToBack = [w(20, pid: 5, layer: 25), w(21, pid: 5, frame: CGRect(x: 0, y: 0, width: 30, height: 30)), w(22, pid: 5), w(23, pid: 6)]
    check(WindowFilter.frontWindow(frontToBack, frontPID: 5, ownPID: 1)?.id == 22, "front window of the front app")
    check(WindowFilter.frontWindow(frontToBack, frontPID: 1, ownPID: 1) == nil, "never our own")
    check(WindowFilter.frontWindow(frontToBack, frontPID: nil, ownPID: 1) == nil, "no front app")
    check(WindowFilter.frontWindow(frontToBack, frontPID: 9, ownPID: 1) == nil, "front app without windows")

    check(WindowFilter.label(w(1, app: "Safari", title: "Docs")) == "Safari: Docs", "label")
    check(WindowFilter.label(w(1, app: "Safari", title: "")) == "Safari", "label without title")
    check(WindowFilter.label(w(1, app: "", title: "Only title")) == "Only title", "label without app")
    let long = WindowFilter.label(w(1, app: "A", title: String(repeating: "x", count: 200)), max: 20)
    check(long.count == 23 && long.hasSuffix("…"), "long titles cut: \(long.count)")
    check(WindowFilter.label(w(1, app: "A", title: "line1\nline2")) == "A: line1 line2", "titles kept on one line")

    let saved = [w(30, bundle: "b", title: "One"), w(31, bundle: "b", title: "Two"), w(32, bundle: "c", title: "Solo")]
    check(WindowFilter.match(bundleID: "b", title: "Two", in: saved)?.id == 31, "restore by title")
    check(WindowFilter.match(bundleID: "b", title: "Three", in: saved) == nil, "ambiguous: not restored")
    check(WindowFilter.match(bundleID: "c", title: "Renamed", in: saved)?.id == 32, "only window of that app")
    check(WindowFilter.match(bundleID: "z", title: "One", in: saved) == nil, "app not running")
    let browser = [w(40, bundle: "web", title: "Build #482 · Dashboard"), w(41, bundle: "web", title: "Inbox (3)")]
    check(WindowFilter.match(bundleID: "web", title: "Build #482", in: browser)?.id == 40, "restore a window whose title grew")
    check(WindowFilter.match(bundleID: "web", title: "inbox (3) - mail", in: browser)?.id == 41, "restore a window whose title shrank, any case")
    check(WindowFilter.match(bundleID: "web", title: "b", in: browser) == nil, "too short to guess")
}

// MARK: - Source state and limits

do {
    check(SourceWatch.state(exists: true, onScreen: true) == .live, "live")
    check(SourceWatch.state(exists: true, onScreen: false) == .paused, "minimized or other Space: paused")
    check(SourceWatch.state(exists: false, onScreen: false) == .closed, "gone: closed")
    check(SourceWatch.looksBlank(Array(repeating: 0.0, count: 16)), "all black looks blank")
    check(!SourceWatch.looksBlank(Array(repeating: 0.0, count: 15) + [0.5]), "one bright sample: not blank")
    check(!SourceWatch.looksBlank([0, 0, 0]), "too few samples")
    check(SourceWatch.looksSetAside(was: CGSize(width: 600, height: 450), now: CGSize(width: 83, height: 100)), "Stage Manager thumbnail: set aside")
    check(!SourceWatch.looksSetAside(was: CGSize(width: 600, height: 450), now: CGSize(width: 500, height: 400)), "ordinary resize: not set aside")
    check(!SourceWatch.looksSetAside(was: CGSize(width: 200, height: 200), now: CGSize(width: 150, height: 150)), "small window shrinking a bit: not set aside")
    check(!SourceWatch.looksSetAside(was: CGSize(width: 600, height: 450), now: CGSize(width: 140, height: 900)), "tall narrow window: not set aside")
    check(PinLimits.canAdd(current: 5) && !PinLimits.canAdd(current: 6), "up to 6 pins")
}

// MARK: - Settings file

do {
    let defaults = AppSettings()
    check(defaults.autoCheckUpdates && !defaults.showOverFullScreen && !defaults.restorePins && defaults.frameRate == .smooth &&
          defaults.defaultOpacity == 1 && defaults.pinHotkey && defaults.clickThroughHotkey, "defaults")
    let old = try! JSONDecoder.overpin.decode(SettingsFile.self, from: Data(#"{"app":{"onboarded":true}}"#.utf8))
    check(old.app.onboarded && old.app.autoCheckUpdates, "missing keys use defaults")
    let odd = try! JSONDecoder.overpin.decode(SettingsFile.self, from: Data(#"{"app":{"frameRate":"warp","defaultOpacity":0.01,"pinHotkey":"yes"}}"#.utf8))
    check(odd.app.frameRate == .smooth && odd.app.defaultOpacity == 0.2 && odd.app.pinHotkey, "odd values fall back")
    let pin = SavedPin(bundleID: "com.apple.Safari", title: "Docs", frame: CGRect(x: 10, y: 20, width: 400, height: 300),
                       crop: UnitRect(x: 0.1, y: 0.1, width: 0.5, height: 0.5), opacity: 0.7, showOverFullScreen: true)
    var s = SettingsFile()
    s.app.restorePins = true
    s.app.savedPins = Array(repeating: pin, count: 8)
    let data = try! JSONEncoder.overpin.encode(s)
    let back = try! JSONDecoder.overpin.decode(SettingsFile.self, from: data)
    check(back.app.savedPins.count == 6 && back.app.savedPins[0] == pin, "round trip, at most 6 pins")
    let bad = Data(#"{"app":{"savedPins":[{"bundleID":"","title":"x","x":0,"y":0,"width":10,"height":10,"crop":{"x":0,"y":0,"width":1,"height":1},"opacity":1,"showOverFullScreen":false}]}}"#.utf8)
    check(try! JSONDecoder.overpin.decode(SettingsFile.self, from: bad).app.savedPins.isEmpty, "invalid saved pins dropped")
    check(SavedPin(bundleID: "a", title: String(repeating: "t", count: 1000), frame: CGRect(x: 0, y: 0, width: 100, height: 100),
                   crop: .full, opacity: 5, showOverFullScreen: false).title.count == 300, "long titles cut")

    // The store writes owner-only and reads its own file back.
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("overpin-test-\(UUID().uuidString)")
    MainActor.assumeIsolated {
        let store = Store(folder: folder)
        store.settings.frameRate = .light
        store.save()
        let perms = (try? FileManager.default.attributesOfItem(atPath: store.url.path)[.posixPermissions] as? Int) ?? 0
        check(perms == 0o600, "settings file is 0600: \(String(perms, radix: 8))")
        check(Store(folder: folder).settings.frameRate == .light, "reads back")
        try? Data("not json".utf8).write(to: store.url)
        let fresh = Store(folder: folder)
        check(fresh.fileError != nil && fresh.settings == AppSettings(), "unreadable file: fresh start with a message")
        let kept = (try? FileManager.default.contentsOfDirectory(atPath: folder.path))?.contains { $0.hasPrefix("settings-unreadable-") } ?? false
        check(kept, "unreadable file kept as a backup")
    }
    try? FileManager.default.removeItem(at: folder)
}

// MARK: - Update check

do {
    check(Version("1.2.3")! > Version("1.2.2")! && Version("v2.0.0")! > Version("1.9.9")! && Version("1.10.0")! > Version("1.9.0")!, "version order")
    check(Version("1.2") == nil && Version("1.2.3.4") == nil && Version("1.x.3") == nil && Version("1.2.-3") == nil, "bad versions")
    check(!(Version("1.0.0")! > Version("1.0.0")!), "same version is not newer")
    func release(tag: String, assets: [String], base: String = "https://github.com/runtuck/overpin/releases/download/", draft: Bool = false) -> Data {
        let list = assets.map { #"{"name":"\#($0)","browser_download_url":"\#(base)\#(tag)/\#($0)"}"# }.joined(separator: ",")
        return Data(#"{"tag_name":"\#(tag)","draft":\#(draft),"prerelease":false,"html_url":"https://github.com/runtuck/overpin/releases/tag/\#(tag)","assets":[\#(list)]}"#.utf8)
    }
    let names = ["Overpin-1.1.0.zip", "Overpin-1.1.0.zip.sha256", "Overpin-1.1.0.zip.sig"]
    check(ReleaseCheck.parse(release(tag: "v1.1.0", assets: names))?.version == Version("1.1.0"), "parse release")
    check(ReleaseCheck.parse(release(tag: "v1.1.0", assets: Array(names.prefix(2)))) == nil, "missing signature refused")
    check(ReleaseCheck.parse(release(tag: "v1.1.0", assets: names, base: "https://evil.example/")) == nil, "foreign download refused")
    check(ReleaseCheck.parse(release(tag: "v1.1.0", assets: names, draft: true)) == nil, "drafts ignored")
    check(ReleaseCheck.parse(release(tag: "v1.2.0", assets: names)) == nil, "assets must match the tag's version")
    check(ReleaseCheck.parse(Data("[]".utf8)) == nil && ReleaseCheck.parse(Data()) == nil, "junk JSON")
    check(ReleaseCheck.isAllowedRedirect(URL(string: "https://objects.githubusercontent.com/x")) &&
          !ReleaseCheck.isAllowedRedirect(URL(string: "http://github.com/x")) &&
          !ReleaseCheck.isAllowedRedirect(URL(string: "https://github.com.evil.example/x")) &&
          !ReleaseCheck.isAllowedRedirect(URL(string: "https://example.com/x")), "redirect hosts")
    let hash = String(repeating: "a", count: 64)
    check(ReleaseCheck.checksum(from: "\(hash)  Overpin-1.1.0.zip\n", fileName: "Overpin-1.1.0.zip") == hash, "checksum line")
    check(ReleaseCheck.checksum(from: "\(hash)  Other.zip", fileName: "Overpin-1.1.0.zip") == nil, "checksum name must match")
    check(ReleaseCheck.checksum(from: "abc  Overpin-1.1.0.zip", fileName: "Overpin-1.1.0.zip") == nil, "short hash refused")
    let key = Curve25519.Signing.PrivateKey()
    let sig = try! key.signature(for: ReleaseCheck.signedMessage(fileName: "Overpin-1.1.0.zip", sha256: hash)).base64EncodedString()
    let pub = key.publicKey.rawRepresentation.base64EncodedString()
    check(ReleaseCheck.verifySignature(sig, fileName: "Overpin-1.1.0.zip", sha256: hash, publicKey: pub), "signature ok")
    check(!ReleaseCheck.verifySignature(sig, fileName: "Overpin-1.1.1.zip", sha256: hash, publicKey: pub), "signature bound to name")
    check(!ReleaseCheck.verifySignature(sig, fileName: "Overpin-1.1.0.zip", sha256: String(repeating: "b", count: 64), publicKey: pub), "signature bound to hash")
    check(!ReleaseCheck.verifySignature(sig, fileName: "Overpin-1.1.0.zip", sha256: hash), "another key refused (the built-in one)")
    check(!ReleaseCheck.verifySignature("not base64!", fileName: "Overpin-1.1.0.zip", sha256: hash, publicKey: pub), "garbage signature")
    check(Data(base64Encoded: ReleaseCheck.publicKey)?.count == 32, "built-in public key is a 32-byte Ed25519 key")
    let now = Date()
    check(ReleaseCheck.isDue(lastCheck: nil, now: now) && !ReleaseCheck.isDue(lastCheck: now.addingTimeInterval(-60), now: now) &&
          ReleaseCheck.isDue(lastCheck: now.addingTimeInterval(-90_000), now: now) && ReleaseCheck.isDue(lastCheck: now.addingTimeInterval(9_999), now: now),
          "daily check (and a clock set back)")
}

print("\(checks - failures)/\(checks) checks passed")
exit(failures == 0 ? 0 : 1)
