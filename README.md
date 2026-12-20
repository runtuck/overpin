# Overpin

**Keep any window on top.** Watching a deploy, a video call, a game score or a timer while you work in something else? macOS has no "always on top". Overpin pins a live copy of any window above everything else, from the menu bar. Crop it to just the part you care about, make it see-through, or let clicks pass right through it.

Free, open source, no account. Nothing about your windows leaves your Mac: the only network call is a daily update check to GitHub.

![A pinned, cropped deploy dashboard floating over a document window](docs/screenshot-hero.png)

## Download

Get the latest `Overpin-x.y.z.zip` from [Releases](https://github.com/runtuck/overpin/releases). It is a universal app for Apple silicon and Intel Macs and needs **macOS 14 Sonoma or later**.

To check the download, compare its checksum with the `.sha256` file on the release page:

```sh
shasum -a 256 ~/Downloads/Overpin-*.zip
```

## Install

1. Unzip it and drag **Overpin.app** into your **Applications** folder.
2. Open it. The first time, macOS says it "can't be verified". That is expected: Overpin is free and is not notarized by Apple. Click **Done**.
3. Open **System Settings > Privacy & Security**, scroll down to the message about Overpin, and click **Open Anyway**. Confirm with your password or Touch ID, then click **Open**.

You only do this once per download. Prefer Terminal? This removes the download quarantine flag instead:

```sh
xattr -dr com.apple.quarantine /Applications/Overpin.app
```

## Screen Recording permission

A pin is a live copy of a window, so Overpin needs **Screen Recording**. It asks the first time you pin something, never before.

1. Click **Allow Screen Recording…** in the welcome window (or press **⌃⌥P**). macOS shows its prompt.
2. Turn on **Overpin** in **System Settings > Privacy & Security > Screen & System Audio Recording**.
3. If macOS asks, click **Quit & Reopen**.

If you said no earlier, the welcome window's **Open System Settings** button takes you straight there. Once it is allowed, the welcome window lists your windows: pick one to pin it.

**The reminder:** on recent macOS versions, macOS asks from time to time (about once a month) whether Overpin may keep recording your screen. That prompt comes from macOS, not from Overpin. Click **Allow** to keep pinning.

Every release is signed with the same certificate, so macOS keeps the permission when you update.

**Accessibility (optional):** when you click a pin, Overpin brings the window's app forward. With Accessibility turned on (Settings > Permissions > **Allow…**), it also raises that exact window, even if it was minimized. Everything else works without it.

## Using it

Click the pin icon in the menu bar.

- **Pin Front Window (⌃⌥P):** pins the window you're working in. It lifts off with a little spring and floats in the top-right corner of its screen.
- **Pick Window:** a list of your open windows, with app icons and titles. Pick one to pin it.
- **Move** a pin by dragging it. **Resize** it from the grip in its bottom-right corner (its shape is kept).
- **Click** a pin to jump to the original window.

Hover a pin for its toolbar:

| Control | What it does |
|---|---|
| Opacity slider | 20 to 100%. Option-scroll over a pin does the same. |
| Click-through | Clicks pass through the pin to the window underneath. Press **⌃⌥⇧P** (or use the menu) to turn it off again. |
| Crop | Shows the whole window: drag over the part to keep, then click **Apply Crop** or press Return (Esc cancels, **Show Whole Window** resets). |
| Go to original | Brings the original window forward. |
| Close | Closes the pin. The original window is never touched. |

Each pin also has its own submenu in the menu bar: Go to Original, Click-Through, Show over Full-Screen Apps, Hide Pin, Opacity, Crop, Show Whole Window and Close Pin. **Hide All Pins**, **Close All Pins** and **Turn Off Click-Through** are in the main menu. You can have up to 6 pins.

### What a pin shows

- **Live:** up to 30 frames a second (Settings > Frame rate: Smooth 30, Balanced 15 or Light 10).
- **Paused:** when the original window is minimized, on another Space, or its app is hidden, the pin keeps the last frame with a **Paused** badge and goes live again when the window is back.
- **Closed:** when the original window closes, its pin fades away.
- **Black:** apps that play protected video (DRM, for example some streaming services) show black in any screen capture, Overpin included. Hover the pin and it says so.

Pins slow down by themselves in Low Power Mode, when your Mac runs hot, and when they're mostly see-through. Hidden pins idle.

### Full-screen apps

By default pins step aside while a full-screen app is in front, and come back when you leave it. Turn on **Show over Full-Screen Apps** for one pin (its submenu), or for all new pins in Settings.

Overpin's own windows (Settings, the welcome, the Screen Recording explainer) never open over a full-screen app; they wait until you're back on a desktop. Update messages appear in the menu bar, never in a window.

## Settings

**Settings…** in the menu (or open Overpin again while it's running):

- **New pins:** default opacity, and Show over full-screen apps (off).
- **Performance:** frame rate.
- **Shortcuts:** turn ⌃⌥P and ⌃⌥⇧P on or off.
- **Permissions:** Screen Recording and Accessibility status, with buttons to fix them.
- **General:** Open Overpin at login, and **Restore pins at launch** (off). When on, Overpin remembers each pin's app, window title, place, size, crop and opacity, and pins those windows again the next time it opens.
- **Updates:** check automatically (once a day), Check for Updates, Update.

## Updates

Overpin checks GitHub for a newer release once a day. When one is out, the menu bar icon gets a dot and the menu shows **Update to Overpin x.y.z**: one click and it installs and reopens. **Check for Updates…** is in the menu and in Settings; a check you start from the menu answers in the menu bar.

Updating downloads the release zip from GitHub and only installs it if it matches the release's SHA-256 checksum **and** that checksum carries the maintainer's Ed25519 signature (the public key is built into Overpin), so a file swapped on GitHub by someone else is refused. It then checks the bundle id, version, hardened runtime and that the new app is signed with the same certificate, swaps it in and reopens. If any check fails nothing is changed. Switch off **Check for updates automatically** in Settings to stop the daily check.

## Uninstall

1. Choose **Quit Overpin** from its menu. Your pins go away; the original windows are untouched.
2. If you turned on **Open Overpin at login**, turn it off first (or remove Overpin in **System Settings > General > Login Items**).
3. Drag Overpin.app from Applications to the Trash.
4. Optional: delete its settings, and remove it from the Screen Recording and Accessibility lists:

```sh
rm -r ~/Library/Application\ Support/Overpin
tccutil reset ScreenCapture io.github.runtuck.overpin
tccutil reset Accessibility io.github.runtuck.overpin
```

(Or remove Overpin with the **−** button in **System Settings > Privacy & Security > Screen & System Audio Recording** and **Accessibility**.)

## Privacy

- **Frames stay in memory.** Each frame is shown in its pin and replaced by the next. Overpin never records, saves, logs or sends any picture of your screen.
- **The update check is the only network access.** Once a day, starting a few minutes after you first open Overpin (or when you click **Check for Updates**), Overpin asks `api.github.com` for the latest release of `runtuck/overpin`. No cookies, no identifiers, nothing about you or your windows is sent beyond the request itself. Updates are only downloaded when you click **Update**.
- No account, no analytics, no telemetry.
- Window titles are only read to label menus. They are saved only if you turn on **Restore pins at launch**, in `~/Library/Application Support/Overpin/settings.json`, readable only by you.
- Overpin never changes other apps' windows: it shows a copy. The original stays exactly where it was.
- Built with the hardened runtime and no entitlements.

## Limitations

- A pin is a copy you look at, not the real window: to type into the window, click the pin to jump to it.
- Protected (DRM) video shows black, in Overpin and in every other screen capture.
- Windows on another Space or minimized can't be captured live by macOS; the pin shows the last frame, Paused.
- Overpin can't make another app's real window float (macOS doesn't allow that without injecting code into it, which Overpin never does).
- No recording, no sharing into Zoom, Teams or Meet, no web pages floating on their own.

## Build from source

You need Xcode 16 or later (or its Command Line Tools). From the repository root:

```sh
./build.sh                    # build for this Mac: build/Overpin.app
./build.sh test               # run the unit tests
./build.sh release            # universal build: dist/Overpin-<version>.zip, .sha256 and .sig
./build.sh snapshot           # render the real views with demo data to docs/snapshots (offscreen)
```

The app is a small Swift 6 program with no dependencies:

- `Source/Core.swift`: crop math, pin sizing and placement, the frame-rate policy, the full-screen rule, window-list filtering (unit tested in `Tests/main.swift`)
- `Source/Capture.swift`: one ScreenCaptureKit stream per pin
- `Source/Pins.swift`, `Source/PinView.swift`: pins, the hover toolbar, crop, the manager
- `Source/Sources.swift`: window lists, the Screen Recording permission and the optional Accessibility raise
- `Source/Settings.swift`, `Source/main.swift`, `Source/Windows.swift`, `Source/Hotkey.swift`: Settings, the welcome, the menu bar, window rules and shortcuts
- `Source/Store.swift`: the settings file
- `Source/Updater.swift`, `Source/ReleaseCheck.swift`: the update check and in-place update

Releases are built on the maintainer's Mac with `./build.sh release` (signed with a self-signed certificate and the hardened runtime, plus an update signature made by `tools/sign_release.swift`) and uploaded by hand. The GitHub workflow (`.github/workflows/release.yml`) only runs the tests and checks the published zip against its checksum; it never uploads anything.

## License

MIT. See [LICENSE](LICENSE).
