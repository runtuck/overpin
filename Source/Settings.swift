// Settings, the first-run welcome and the Screen Recording explainer: one ordinary window on a desktop Space
// (see Windows.swift), never over a full-screen app.

import AppKit
import ServiceManagement
import SwiftUI

enum Theme {
    static let accent = Color(red: 0x0F / 255, green: 0x9D / 255, blue: 0x8C / 255)
}

@MainActor @Observable
final class LoginItem {
    var enabled: Bool = false
    var needsApproval: Bool = false
    var error: String?

    func set(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            error = nil
        } catch {
            self.error = "macOS didn’t accept the change. You can add Overpin in System Settings › General › Login Items."
        }
        read()
    }

    func read() {
        let status = SMAppService.mainApp.status
        enabled = status == .enabled || status == .requiresApproval
        needsApproval = status == .requiresApproval
    }
}

@MainActor @Observable
final class SettingsState {
    enum Mode: Equatable { case settings, welcome, permission }
    var mode: Mode = .settings
    var screenGranted = false
    var axTrusted = false
    /// The Screen Recording prompt was shown (or Open System Settings clicked) in this window.
    var asked = false
    var pinHotkeyTaken = false
    var clickThroughHotkeyTaken = false

    func refresh() {
        screenGranted = ScreenPermission.granted
        axTrusted = AXRaise.trusted
    }
}

struct SettingsView: View {
    @Bindable var store: Store
    @Bindable var pins: PinManager
    @Bindable var updater: Updater
    @Bindable var login: LoginItem
    @Bindable var state: SettingsState
    let pick: (UInt32) -> Void
    let reopen: () -> Void

    var body: some View {
        Group {
            if state.mode == .settings { settings } else { welcome }
        }
        .tint(Theme.accent)
    }

    // MARK: Settings

    private var settings: some View {
        Form {
            header
            if let error = store.fileError {
                Section { Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.secondary) }
            }
            Section("New pins") {
                LabeledContent("Opacity") {
                    HStack {
                        Slider(value: Binding(get: { store.settings.defaultOpacity }, set: { store.settings.defaultOpacity = Opacity.clamp($0) }),
                               in: Opacity.min ... Opacity.max)
                            .frame(width: 180)
                            .accessibilityLabel("Default opacity")
                            .accessibilityValue("\(Opacity.percent(store.settings.defaultOpacity)) percent")
                        Text("\(Opacity.percent(store.settings.defaultOpacity))%").monospacedDigit().foregroundStyle(.secondary).frame(width: 40, alignment: .trailing)
                    }
                }
                Toggle("Show over full-screen apps", isOn: $store.file.app.showOverFullScreen)
                Text("Off: pins hide while a full-screen app is in front and come back when you leave it. Change one pin from its menu in the menu bar.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Section("Performance") {
                Picker("Frame rate", selection: $store.file.app.frameRate) {
                    ForEach(FrameRateMode.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                Text("Pins slow down by themselves in Low Power Mode, when your Mac runs hot, and when they’re mostly see-through. Hidden pins idle.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Section("Shortcuts") {
                Toggle(isOn: $store.file.app.pinHotkey) { ShortcutLabel(text: "Pin the front window", keys: Shortcuts.pinFront.label) }
                if state.pinHotkeyTaken && store.settings.pinHotkey {
                    Text("Another app already uses \(Shortcuts.pinFront.label).").font(.callout).foregroundStyle(.secondary)
                }
                Toggle(isOn: $store.file.app.clickThroughHotkey) { ShortcutLabel(text: "Turn off click-through on all pins", keys: Shortcuts.clickThroughOff.label) }
                Text(state.clickThroughHotkeyTaken && store.settings.clickThroughHotkey
                     ? "Another app already uses \(Shortcuts.clickThroughOff.label)."
                     : "Click-through pins let clicks pass to the window underneath, so you can’t hover them. \(Shortcuts.clickThroughOff.label) turns click-through off on all pins.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Section("Permissions") {
                LabeledContent("Screen Recording") {
                    HStack {
                        status(state.screenGranted, on: "On", off: "Off")
                        if !state.screenGranted { Button("Open System Settings") { ScreenPermission.openSettings() } }
                    }
                }
                LabeledContent("Accessibility (optional)") {
                    HStack {
                        status(state.axTrusted, on: "On", off: "Off")
                        if !state.axTrusted { Button("Allow…") { AXRaise.ask() } }
                    }
                }
                Text("Screen Recording lets a pin show a live copy of a window. Accessibility only lets a click on a pin raise that exact window; without it, the window’s app comes forward.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Section("General") {
                Toggle("Open Overpin at login", isOn: Binding(get: { login.enabled }, set: { login.set($0) }))
                if login.needsApproval {
                    Text("Allow Overpin in System Settings › General › Login Items.").font(.callout).foregroundStyle(.secondary)
                }
                if let e = login.error { Text(e).font(.callout).foregroundStyle(.secondary) }
                Toggle("Restore pins at launch", isOn: Binding(get: { store.settings.restorePins }, set: {
                    store.settings.restorePins = $0
                    pins.pinsChanged()
                }))
                Text("Remembers each pin’s app, window title, place and crop in Overpin’s settings file, and pins those windows again when Overpin opens. Never any picture.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Section("Updates") {
                Toggle("Check for updates automatically (once a day)", isOn: $updater.automatic)
                HStack {
                    updateStatus
                    Spacer()
                    if let v = updater.updateAvailable {
                        Button("What’s New") { updater.openReleasePage() }
                        Button("Update to \(v.description)") { updater.update() }.buttonStyle(.borderedProminent)
                    } else {
                        Button("Check for Updates") { updater.check(manual: true) }
                            .disabled(updater.state == .checking || updater.state == .downloading)
                    }
                }
            }
            Section {
                HStack {
                    Text("Overpin \(updater.current.description) · free and open source (MIT)").foregroundStyle(.secondary)
                    Spacer()
                    Link("GitHub", destination: URL(string: "https://github.com/runtuck/overpin")!).foregroundStyle(Theme.accent)
                }
                .font(.callout)
                Text("Frames stay in memory and are never recorded, saved or sent. The only network request is the update check, to GitHub.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .formStyle(.grouped)
        .toggleStyle(AccentSwitch())
        .frame(width: 520)
        .frame(minHeight: 560, idealHeight: 720)
    }

    private func status(_ on: Bool, on onText: String, off offText: String) -> some View {
        Label(on ? onText : offText, systemImage: on ? "checkmark.circle.fill" : "circle")
            .foregroundStyle(on ? Theme.accent : .secondary)
            .labelStyle(.titleAndIcon)
    }

    @ViewBuilder private var updateStatus: some View {
        switch updater.state {
        case .idle:
            if let last = updater.lastCheck {
                Text("Last checked \(last.formatted(.relative(presentation: .named)))").foregroundStyle(.secondary)
            } else {
                Text("Not checked yet").foregroundStyle(.secondary)
            }
        case .checking: HStack(spacing: 6) { ProgressView().controlSize(.small); Text("Checking…") }
        case .upToDate: Text("Overpin is up to date.").foregroundStyle(.secondary)
        case .available(let v): Text("Overpin \(v.description) is available.")
        case .downloading: HStack(spacing: 6) { ProgressView().controlSize(.small); Text("Updating…") }
        case .failed(let m): Text(m).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var header: some View {
        Section {
            HStack(spacing: 14) {
                AppIconView().frame(width: 52, height: 52)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Overpin").font(.title2.weight(.semibold))
                    Text("Keep any window on top.").foregroundStyle(.secondary)
                }
            }
            .padding(.vertical, 4)
        }
    }

    // MARK: Welcome and Screen Recording

    private var welcome: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                AppIconView().frame(width: 60, height: 60)
                VStack(alignment: .leading, spacing: 2) {
                    Text(state.mode == .welcome ? "Welcome to Overpin" : "Overpin needs Screen Recording").font(.title2.weight(.semibold))
                    Text(state.mode == .welcome ? "Keep any window on top, or float a live copy of part of one."
                                                : "To show a live copy of a window, Overpin has to see it.")
                        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            if state.mode == .welcome {
                WelcomeStep(symbol: "pin", text: store.settings.pinHotkey ? "Press \(Shortcuts.pinFront.label) to pin the window in front of you. It floats above everything, live." : "Choose Pin Front Window in the menu bar to pin the window in front of you. It floats above everything, live.")
                WelcomeStep(symbol: "cursorarrow.rays", text: "Hover a pin for opacity, crop and click-through (or hold Option and scroll to fade it). Click it to jump to the original.")
                WelcomeStep(symbol: "menubar.arrow.up.rectangle", text: "Everything else is in the pin icon in the menu bar.")
            }
            if state.screenGranted {
                picker
            } else {
                permission
            }
        }
        .padding(24)
        .frame(width: 480)
    }

    @ViewBuilder private var permission: some View {
        VStack(alignment: .leading, spacing: 10) {
            if state.asked {
                Label("Turn on Overpin in System Settings › Privacy & Security › Screen & System Audio Recording.", systemImage: "hand.raised")
                    .fixedSize(horizontal: false, vertical: true)
                Text("macOS may ask you to quit and reopen Overpin after that. Nothing is recorded: frames are shown and forgotten.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Spacer()
                    Button("Reopen Overpin") { reopen() }.buttonStyle(.borderless).accessibilityLabel("Reopen Overpin")
                    Button("Open System Settings") { ScreenPermission.openSettings() }.buttonStyle(.borderedProminent).keyboardShortcut(.defaultAction)
                        .accessibilityLabel("Open System Settings")
                }
            } else {
                Text("To pin a window, Overpin needs Screen Recording. Frames stay in memory and are never recorded, saved or sent.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                HStack {
                    // Works even if macOS stays silent (it only prompts once; after a "no" it says nothing).
                    Button("Open System Settings") { state.asked = true; ScreenPermission.openSettings() }
                        .accessibilityLabel("Open System Settings")
                    Spacer()
                    Button("Allow Screen Recording…") {
                        state.asked = true
                        if !ScreenPermission.request() { ScreenPermission.openSettings() }
                        state.refresh()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .keyboardShortcut(.defaultAction)
                    .accessibilityLabel("Allow Screen Recording")
                }
            }
        }
    }

    private var picker: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Pick a window to pin").font(.headline)
            if pins.pickList.isEmpty && !pins.pickListLoaded {
                HStack(spacing: 8) { ProgressView().controlSize(.small); Text("Looking for windows…").foregroundStyle(.secondary) }
                    .frame(maxWidth: .infinity, minHeight: 80, alignment: .leading)
            } else if pins.pickList.isEmpty {
                Text("No other windows are open. Open one, or press \(Shortcuts.pinFront.label) later to pin the window in front.")
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, minHeight: 80, alignment: .leading)
            } else {
                ScrollView {
                    VStack(spacing: 2) {
                        ForEach(pins.pickList, id: \.id) { w in
                            Button { pick(w.id) } label: {
                                HStack(spacing: 10) {
                                    Image(nsImage: AppIcons.icon(for: w, size: 20) ?? NSImage()).resizable().frame(width: 20, height: 20)
                                        .accessibilityHidden(true)
                                    Text(WindowFilter.label(w)).lineLimit(1).truncationMode(.tail)
                                    Spacer()
                                    Image(systemName: "pin").foregroundStyle(Theme.accent).accessibilityHidden(true)
                                }
                                .padding(.horizontal, 10).padding(.vertical, 6)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Pin \(WindowFilter.label(w))")
                        }
                    }
                }
                .frame(height: min(260, CGFloat(pins.pickList.count) * 32 + 8))
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.04)))
            }
            Text("Tip: \(Shortcuts.pinFront.label) pins the window in front of you, from anywhere.").font(.callout).foregroundStyle(.secondary)
        }
    }
}

/// A switch drawn in the accent color (renders the same in snapshots), read by VoiceOver as a real toggle.
struct AccentSwitch: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack {
            configuration.label
            Spacer()
            ZStack(alignment: configuration.isOn ? .trailing : .leading) {
                Capsule().fill(configuration.isOn ? Theme.accent : Color.primary.opacity(0.18)).frame(width: 38, height: 22)
                Circle().fill(.white).shadow(color: .black.opacity(0.25), radius: 1, y: 1).frame(width: 18, height: 18).padding(2)
            }
            .animation(NSWorkspace.shared.accessibilityDisplayShouldReduceMotion ? nil : .easeOut(duration: 0.15), value: configuration.isOn)
            .onTapGesture { configuration.isOn.toggle() }
        }
        .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label } }
    }
}

/// A setting's name with its shortcut set apart in a keycap, so the two never run together.
struct ShortcutLabel: View {
    let text: String
    let keys: String

    var body: some View {
        HStack(spacing: 8) {
            Text(text)
            Text(keys).font(.callout.monospaced()).padding(.horizontal, 6).padding(.vertical, 1)
                .background(RoundedRectangle(cornerRadius: 5).fill(Color.primary.opacity(0.08)))
                .accessibilityLabel(keys)
        }
    }
}

struct WelcomeStep: View {
    let symbol: String
    let text: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol).font(.system(size: 16)).foregroundStyle(Theme.accent).frame(width: 24).accessibilityHidden(true)
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
    }
}

struct AppIconView: View {
    var body: some View {
        Image(nsImage: NSApp.applicationIconImage ?? NSImage()).resizable().interpolation(.high).accessibilityHidden(true)
    }
}
