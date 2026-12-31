# Keymaster

A macOS menu bar app that is in charge of [Kanata](https://github.com/jtroo/kanata):

- Turns Kanata on and off. It stays that way after a restart.
- Chooses the configuration Kanata uses. A configuration with a mistake is refused, with Kanata's explanation, and the current one keeps running.
- Reloads the configuration after you edit it.
- Restarts Kanata when you connect a keyboard it has not picked up, over USB or Bluetooth.
- Turns the MacBook's built-in keyboard off, so you can rest an external keyboard on top of it. **Option-click** the icon to toggle this. Quitting Keymaster turns it back on.

A small pop-up at the bottom of the screen shows when Kanata is starting and when it is ready. It also appears when you:

- **Connect a keyboard**, with a switch to turn the built-in one off.
- **Disconnect the last one** while the built-in one is off. The built-in keyboard turns on after 10 seconds, unless you click **Keep Off**.

## How it works

Keymaster decides, and launchd runs Kanata. So Kanata starts at boot, restarts after a crash, and keeps running when Keymaster is not.

Kanata needs root, and so does taking the built-in keyboard away from it. A small root helper does both. The app talks to it over a socket owned by launchd, which starts one helper per request. For the built-in keyboard, the request lasts as long as the keyboard is off, so there is no other state to keep in sync.

| File | Role |
|---|---|
| `Sources/Helper/main.swift` | Root helper: controls the Kanata service, seizes the built-in keyboard |
| `Sources/App/main.swift` | Menu bar app |
| `Sources/App/Kanata.swift` | Reads Kanata's status and configuration |
| `Sources/App/HelperConnection.swift` | One request to the helper |
| `Sources/App/MenuBarIcons.swift` | Draws the logo for the menu bar |
| `Sources/App/KeyboardWatcher.swift` | Knows which keyboards are connected and which Kanata has picked up |
| `Sources/App/Popup.swift` | Pop-up at the bottom of the screen |

Kanata's service is `/Library/LaunchDaemons/dev.keymaster.kanata.plist`, and its log is `/var/log/keymaster-kanata.log`.

## Install

Kanata and its Karabiner driver must already work: see [Kanata's macOS guide](https://github.com/jtroo/kanata/blob/main/docs/setup-macos.md).

```bash
git clone https://github.com/isthatcentered/keymaster.git
cd keymaster
./scripts/build-app.sh --install
sudo ./scripts/install-helper.sh
open /Applications/Keymaster.app
```

An existing `dev.kanata.kanata` service is replaced, and its configuration carries over. Otherwise, choose a configuration from the menu to turn Kanata on.

Then add `/Library/PrivilegedHelperTools/dev.keymaster.helper` to both **Input Monitoring** and **Accessibility** in **System Settings → Privacy & Security** (press ⌘⇧G in the file picker to paste the path). Only turning the built-in keyboard off needs this. The app itself needs no permissions.

If you change the helper and reinstall it, remove and re-add it in both lists. Rebuilding only the app does not affect them.

## Check

```bash
./scripts/check.sh   # turns Kanata and the built-in keyboard off for a few seconds
```

## Uninstall

```bash
sudo ./scripts/uninstall-helper.sh   # also restores the Kanata service it replaced
```
