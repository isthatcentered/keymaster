# Kover

A macOS menu bar app that turns the MacBook's built-in keyboard off, so you can rest an external keyboard on top of it. Kanata keeps working on every other keyboard, and your `kanata.kbd` is not touched.

- **Click** the icon for the menu, **Option-click** it to toggle.
- Quitting Kover (or a crash) turns the built-in keyboard back on.
- When you connect a keyboard that Kanata has not picked up, Kover restarts Kanata, whether the built-in keyboard is on or off. This works for any USB or Bluetooth keyboard.

## How it works

Kanata runs as root and holds every keyboard exclusively. To take the built-in one, a small root helper stops Kanata, seizes the built-in keyboard, and starts Kanata again.

The app talks to the helper over a socket owned by launchd, which starts one helper per connection. The built-in keyboard stays off for as long as that connection is open, so there is no other state to keep in sync.

| File | Role |
|---|---|
| `Sources/KoverHelper/main.swift` | Root helper: seizes the keyboard, restarts Kanata |
| `Sources/KoverApp/main.swift` | Menu bar app |
| `Sources/KoverApp/Helper.swift` | Connection to the helper |
| `Sources/KoverApp/KeyboardWatcher.swift` | Knows which keyboards Kanata has picked up |
| `Sources/KoverApp/KanataIndicator.swift` | "Kanata is starting… / ready" message at the bottom of the screen |

## Install

```bash
./scripts/build-app.sh --install
sudo ./scripts/install-helper.sh
open /Applications/Kover.app
```

Then add `/Library/PrivilegedHelperTools/dev.kover.kanata-helper` to both **Input Monitoring** and **Accessibility** in **System Settings → Privacy & Security** (press ⌘⇧G in the file picker to paste the path). The app itself needs no permissions.

If you change the helper and reinstall it, remove and re-add it in both lists. Rebuilding only the app does not affect them.

## Check

```bash
./scripts/check.sh   # turns the built-in keyboard off for a few seconds, twice
```

## Uninstall the helper

```bash
sudo ./scripts/uninstall-helper.sh
```
