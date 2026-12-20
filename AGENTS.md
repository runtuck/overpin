# AGENTS.md

Notes for AI coding agents (and humans) working on Overpin. Start with `README.md` and `docs/spec.md`.

- Stack: Swift 6 + AppKit/SwiftUI + ScreenCaptureKit, macOS 14+, no Xcode project and no dependencies. `./build.sh` (build), `./build.sh test`, `./build.sh release`, `./build.sh snapshot`.
- Keep decisions pure and tested: crop math, sizing, placement, frame rates, the full-screen rule and window filtering live in `Source/Core.swift` and are tested in `Tests/main.swift`. The app code only gathers facts and acts.
- Frames never leave memory: never write, log or send a frame, and never log window titles. Titles are saved only for Restore pins at launch.
- Never call ScreenCaptureKit (`SCShareableContent`, `SCStream`) unless `ScreenPermission.granted` is true or the user just asked to pin: that call is what makes macOS show its prompt.
- Overpin never changes other apps' windows (no window levels, no injection). Accessibility is optional and only raises the clicked pin's window.
- The update check in `Source/Updater.swift` is the only network code.
- No window may open over a full-screen app's Space: see `Source/Windows.swift`. Pins hide over full screen unless Show over full-screen apps is on.
- Release zips are signed (Ed25519) by `tools/sign_release.swift`; the private key lives at `~/.config/runtuck/overpin-signing.key`. The code-signing identity lives in `~/.config/runtuck/overpin-codesign` (made by `tools/make_codesign_identity.sh`); a stable certificate keeps the Screen Recording permission across updates. Never commit either.
- `-D SNAPSHOT` builds render the real views with demo data (`Source/Snapshot.swift`) and never touch ScreenCaptureKit. Never ship them.
- Testing the real app on screen shows the Screen Recording prompt: ask the Mac's owner first.
- Version lives in `build.sh` (`VERSION`, `BUILD`) and `CHANGELOG.md`.
