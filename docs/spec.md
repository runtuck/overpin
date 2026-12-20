# Overpin spec (v1.0)

**One line:** keep any window on top, or float a live mini copy of part of a window, from the menu bar.

Free, open source (MIT), bundle id `io.github.runtuck.overpin`, accent `#0F9D8C`, macOS 14 or later, Apple silicon
and Intel. Working name was Pinboard (renamed: it collides with pinboard.in and others).

## How it works

ScreenCaptureKit captures one chosen window (a single-window `SCContentFilter`) into a borderless floating `NSPanel`
above normal and floating windows. The original window is untouched: Overpin never changes another app's window level
and never injects code.

## Features

- **Pin Front Window** (⌃⌥P): the front-most normal window of the front app.
- **Pick Window**: other apps' normal windows with icons and titles; excludes Overpin's own windows, tiny windows,
  off-screen windows and system furniture (Dock, Control Center, Spotlight…).
- **Crop** a region of a pin (stored in unit coordinates, applied as the stream's `sourceRect`) and reset it.
- **Hover toolbar** per pin: opacity 20 to 100%, click-through, crop, go to original, close. Corner grip resizes
  keeping the shape. Option-scroll changes opacity.
- **Click a pin**: activates the source app; with the optional Accessibility permission, raises (and un-minimizes)
  the exact window, matched by title and position.
- **⌃⌥⇧P** turns click-through off on all pins.
- **Up to 6 pins.**
- **Frame rate**: 30 (default), Balanced 15, Light 10; halved (at least 5) in Low Power Mode or when the Mac is hot;
  at most 10 when a pin is 35% opaque or less; 1 while hidden.
- **Source state**: minimized, other Space or app hidden: last frame with a Paused badge. Closed: the pin fades and
  closes. DRM content that captures black is explained on hover.
- **Menu bar**: pin icon (filled with pins up, dot for an update), active pins list (each with a submenu), Pin Front
  Window, Pick Window, Hide/Show All, Turn Off Click-Through (when any), Close All, Settings, Check for Updates, Quit.
- **Settings**: hotkeys on/off, default opacity, default show over full screen (off), frame rate, restore pins at
  launch (off), launch at login (SMAppService), automatic update check, permission status.
- **First run**: a small welcome on a normal desktop (waits if a full-screen app is in front) with one **Allow Screen Recording…**
  button; Screen Recording is asked in context with a one-line reason; denial path with **Open System Settings** and
  **Reopen Overpin**. Once allowed, the welcome lists windows to pin.
- **Signature moment**: the pin lifts off the window with a short spring and a soft accent glow. Reduce Motion turns
  it into a fade.
- **Accessibility**: VoiceOver labels on the pin, toolbar, crop overlay and Settings; announcements for menu bar
  messages; everything in the toolbar is also in each pin's menu.

## Full screen

- Settings, welcome, explainer and update windows never open over a full-screen app (ordinary managed windows; they
  wait for a desktop Space).
- Pins join every desktop Space and hide over another app's full-screen Space unless **Show over full-screen apps** is
  on for that pin (`Visibility.shows`).

## Privacy

Frames only in memory, nothing logged or saved. The only network call is the daily update check to GitHub. Window
titles are stored only when Restore pins at launch is on.

## Non-goals

Changing other apps' real window levels, web pages floating on their own, recording, an iPhone side, sharing into
Teams or Meet.
