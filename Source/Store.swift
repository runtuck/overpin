// Overpin's settings as one JSON file, ~/Library/Application Support/Overpin/settings.json (0600).
// No frames, ever: only preferences, and the pins to restore when you turn that on. Pure Foundation, unit tested.

import CoreGraphics
import Foundation
import Observation

/// A pin to bring back at launch (only saved while Restore pins at launch is on).
struct SavedPin: Codable, Equatable, Sendable {
    var bundleID: String
    var title: String
    var x: Double, y: Double, width: Double, height: Double
    var crop: UnitRect
    var opacity: Double
    var showOverFullScreen: Bool

    var frame: CGRect { CGRect(x: x, y: y, width: width, height: height) }

    init(bundleID: String, title: String, frame: CGRect, crop: UnitRect, opacity: Double, showOverFullScreen: Bool) {
        self.bundleID = bundleID
        self.title = String(title.prefix(300))
        x = frame.minX; y = frame.minY; width = frame.width; height = frame.height
        self.crop = crop.clamped
        self.opacity = Opacity.clamp(opacity)
        self.showOverFullScreen = showOverFullScreen
    }

    /// Sane values only: a hand-edited file can't make a huge, invisible or off-the-charts pin.
    var isValid: Bool {
        !bundleID.isEmpty && [x, y, width, height].allSatisfy(\.isFinite) && width >= 40 && height >= 40 && width <= 20_000 && height <= 20_000
    }
}

struct AppSettings: Codable, Equatable, Sendable {
    var onboarded = false
    var autoCheckUpdates = true
    var lastUpdateCheck: Date?
    var pinHotkey = true
    var clickThroughHotkey = true
    var defaultOpacity = 1.0
    var showOverFullScreen = false
    var frameRate = FrameRateMode.smooth
    var restorePins = false
    var savedPins: [SavedPin] = []

    init() {}

    // Missing or odd keys fall back to defaults, so older or hand-edited files still load.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        onboarded = (try? c.decodeIfPresent(Bool.self, forKey: .onboarded)) ?? false
        autoCheckUpdates = (try? c.decodeIfPresent(Bool.self, forKey: .autoCheckUpdates)) ?? true
        lastUpdateCheck = try? c.decodeIfPresent(Date.self, forKey: .lastUpdateCheck)
        pinHotkey = (try? c.decodeIfPresent(Bool.self, forKey: .pinHotkey)) ?? true
        clickThroughHotkey = (try? c.decodeIfPresent(Bool.self, forKey: .clickThroughHotkey)) ?? true
        defaultOpacity = Opacity.clamp((try? c.decodeIfPresent(Double.self, forKey: .defaultOpacity)) ?? 1)
        showOverFullScreen = (try? c.decodeIfPresent(Bool.self, forKey: .showOverFullScreen)) ?? false
        frameRate = (try? c.decodeIfPresent(FrameRateMode.self, forKey: .frameRate)) ?? .smooth
        restorePins = (try? c.decodeIfPresent(Bool.self, forKey: .restorePins)) ?? false
        let pins = (try? c.decodeIfPresent([SavedPin].self, forKey: .savedPins)) ?? []
        savedPins = Array(pins.filter(\.isValid).prefix(PinLimits.max))
    }
}

struct SettingsFile: Codable, Equatable, Sendable {
    var version = 1
    var app = AppSettings()

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        version = (try? c.decodeIfPresent(Int.self, forKey: .version)) ?? 1
        app = (try? c.decodeIfPresent(AppSettings.self, forKey: .app)) ?? AppSettings()
    }
}

@MainActor @Observable
final class Store {
    var file: SettingsFile { didSet { if file != oldValue { scheduleSave() } } }
    private(set) var fileError: String?
    @ObservationIgnored private var readOnly = false
    @ObservationIgnored let url: URL
    @ObservationIgnored private var pending: DispatchWorkItem?

    var settings: AppSettings {
        get { file.app }
        set { file.app = newValue }
    }

    static var defaultFolder: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Overpin", isDirectory: true)
    }

    init(folder: URL = Store.defaultFolder) {
        url = folder.appendingPathComponent("settings.json")
        let exists = FileManager.default.fileExists(atPath: url.path)
        // Never read a huge file into memory: anything this big isn't a settings file.
        let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
        let tooBig = size > 1_000_000
        if exists, !tooBig, (try? Data(contentsOf: url)) == nil {
            // Present but unreadable (permissions): never overwrite it, keep changes in memory only.
            file = SettingsFile()
            readOnly = true
            fileError = "Overpin can’t read its settings file, so changes won’t be saved this time."
        } else if exists, let data = tooBig ? Data() : try? Data(contentsOf: url) {
            if !tooBig, data.count < 1_000_000, let decoded = try? JSONDecoder.overpin.decode(SettingsFile.self, from: data) {
                file = decoded
            } else {
                // Keep the unreadable file for the user instead of overwriting it.
                let backup = folder.appendingPathComponent("settings-unreadable-\(Int(Date().timeIntervalSince1970)).json")
                try? FileManager.default.moveItem(at: url, to: backup)
                try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: backup.path)
                file = SettingsFile()
                fileError = "Your settings file couldn’t be read, so Overpin started fresh. The old file is \(backup.lastPathComponent)."
            }
        } else {
            file = SettingsFile()
        }
    }

    private func scheduleSave() {
        pending?.cancel()
        let work = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.save() } }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: work)
    }

    func save() {
        pending?.cancel()
        pending = nil
        guard !readOnly else { return }
        do {
            let folder = url.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
            let data = try JSONEncoder.overpin.encode(file)
            // Written owner-only from the start, then moved into place.
            let temp = folder.appendingPathComponent(".settings-\(UUID().uuidString).tmp")
            guard FileManager.default.createFile(atPath: temp.path, contents: data, attributes: [.posixPermissions: 0o600]) else {
                throw CocoaError(.fileWriteUnknown)
            }
            if rename(temp.path, url.path) != 0 {
                try? FileManager.default.removeItem(at: temp)
                throw CocoaError(.fileWriteUnknown)
            }
        } catch {
            fileError = "Overpin couldn’t save its settings: \(error.localizedDescription)"
        }
    }
}

extension JSONEncoder {
    static var overpin: JSONEncoder {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        e.dateEncodingStrategy = .iso8601
        return e
    }
}

extension JSONDecoder {
    static var overpin: JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }
}
