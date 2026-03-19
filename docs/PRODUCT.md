# ScreenLog Product Plan

## Product Goal

Build a recorder that behaves like a serious utility instead of a compromised subscription toy:

- lives only in the menu bar
- records immediately from hotkeys
- supports full screen, window, app, and arbitrary area capture
- handles automation triggers without needing a full scripting setup
- keeps output local and predictable

## Implemented In This Pass

### Core app shell

- Native macOS menu bar app
- Hidden from Dock and App Switcher
- Dedicated settings window

### Capture system

- ScreenCaptureKit-based recording
- MP4 output
- Full display capture
- Single window capture
- Application-scoped capture on a selected display
- Rectangle capture on a selected display

### Fast control

- Global hotkey registration through Carbon hotkeys
- Toggle/start/stop/show-settings shortcut configuration

### Recording options

- Cursor on/off
- Mouse click highlighting
- System audio on/off
- Microphone on/off
- FPS cap
- Output folder selection

### Automation

- Watch for a matching window by bundle ID
- Optional title substring filter
- Start current target or capture the matched window
- Optional auto-stop when the trigger window disappears

## Next Steps

### Phase 2: Reliability and UX polish

- Add a lightweight recording HUD or menu bar timer
- Improve region-selection visuals and multi-display coordinate handling
- Add profile presets for different targets and output settings
- Add post-record reveal/open behavior options
- Add better conflict validation for shortcut registration

### Phase 3: Better automation

- Multiple automation rules instead of one
- Delay/debounce controls before recording starts
- Stop conditions for app terminate, timeout, idle window, and manual override
- Launch-at-login support

### Phase 4: Pro workflow additions

- File naming templates
- Recording history
- Optional HEVC output
- Per-profile audio settings
- Scripting hooks or Shortcuts/App Intents support

## Architecture Summary

- `AppModel`: app state, persistence, menu/settings coordination, automation loop
- `ScreenRecorder`: ScreenCaptureKit session and recording lifecycle
- `HotKeyCenter`: Carbon hotkey registration
- `AreaSelectionService`: temporary overlay for arbitrary rectangle selection
- `SettingsWindowCoordinator`: AppKit-hosted SwiftUI settings window

