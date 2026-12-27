# Changelog

## 1.0.1

Fixes from the first live test.

- A pin now shows **Paused** with its last frame when the original window is minimized, its app is hidden, it is on another Space or Stage Manager sets it aside. Before, the pin closed as if the window were gone. With Stage Manager on, this also closed the first pin when you opened a second window in the same app.
- With Stage Manager, a pin no longer takes the odd shape of the side-strip thumbnail while its window is set aside.
- The welcome and Screen Recording windows now open on the desktop you are on, so **Pin Front Window** from the menu always shows them when Screen Recording is not allowed yet.
- Clearer VoiceOver names for the buttons in the welcome and Screen Recording windows.

## 1.0.0

First release.

- Pin any window on top: **Pin Front Window** (⌃⌥P) or **Pick Window** from the menu bar. Each pin is a live ScreenCaptureKit copy in a floating panel; the original window is never touched.
- Hover toolbar: opacity 20 to 100% (also Option-scroll), click-through, crop, go to the original, close. Resize from the corner grip, keeping the shape.
- Crop a pin to any part of its window, and go back to the whole window any time.
- Click-through pins let clicks pass to the window underneath; ⌃⌥⇧P turns click-through off on every pin.
- Up to 6 pins, each with its own menu: Click-Through, Show over Full-Screen Apps, Hide Pin, Opacity, Crop, Close.
- Paused badge with the last frame while the original is minimized or on another Space; the pin fades away when the original closes. Protected (DRM) video that shows black is explained.
- Frame rate 30, 15 or 10 fps, lowered automatically in Low Power Mode, when the Mac runs hot and for very see-through pins.
- Pins hide over full-screen apps unless you turn on Show over full-screen apps. Overpin's own windows never open over a full-screen app.
- Optional: restore pins at launch, open at login, Accessibility to raise the exact window.
- One-click updates from the menu and Settings, verified against a checksum and the maintainer's signature.
- VoiceOver labels throughout, and Reduce Motion turns the lift-off into a fade.
