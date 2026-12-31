# Keymaster

Runs [Kanata](https://github.com/jtroo/kanata) from your Mac's menu bar, and minds your keyboards.

[![Watch the film: one minute, with sound](media/film.jpg)](https://cdn.jsdelivr.net/gh/isthatcentered/keymaster@main/media/keymaster.mp4)

## Your keyboards

### Plug one in

Your configuration is already on it, over USB or Bluetooth.

![A keyboard is plugged into a MacBook, and a pop-up says Kanata is ready](media/plug-in.gif)

### Rest it on your MacBook

Turn the MacBook keyboard off, and nothing gets pressed underneath. **Option-click** the menu bar icon to do it at any time.

![A keyboard resting on a MacBook types stray letters, until the MacBook keyboard is switched off in the pop-up](media/rest-on-macbook.gif)

### Unplug it

The MacBook keyboard turns back on after 10 seconds, unless you click **Keep Off**. It also turns on when you quit Keymaster.

![The keyboard is unplugged, a countdown runs, and the MacBook keyboard turns back on](media/unplug.gif)

## Your configurations

### Turn Kanata on

It stays on after a restart, until you turn it off.

![Turn Kanata On is clicked in the menu, and a pop-up says Kanata is ready](media/turn-on.gif)

### Switch

Say, from gaming to work.

![Another configuration is chosen in the menu](media/switch-configuration.gif)

### Edit, then reload

Your changes apply right away.

![A line is added to a configuration, then Reload Configuration is clicked](media/reload.gif)

### Make a typo

Keymaster shows you where, and your previous configuration keeps running.

![A configuration with a typo is reloaded, and a message points at the typo](media/typo.gif)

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

## Credits

The film's music is "Loopster" by Kevin MacLeod ([incompetech.com](https://incompetech.com)), licensed under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). Its sound effects are by Joseph Sardin ([BigSoundBank.com](https://bigsoundbank.com)).
