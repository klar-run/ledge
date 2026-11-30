# Ledge

**The top of your Mac, put to work.**

Ledge turns the MacBook notch into a small, fast panel for developers: Claude, one-tap clipboard
dev tools, clipboard history, a focus timer, now playing, calendar, a file shelf, and quick notes.
It's closed until you need it, behind the camera where it can't get in the way.

- Website: https://ledge.klar.run
- Requires: Apple silicon Mac, macOS 14 or later. Works with or without a notch.
- License: MIT

## Shortcuts

| Keys | Does |
|---|---|
| `⌃⌥L` | Open or close the panel |
| `⌃⌥A` | Ask AI |
| `⌃⌥B` | Format the JSON on your clipboard, from any app |
| `⌃⌥P` | Start or pause the focus timer |
| `⌘1` `⌘2` `⌘3` · `Esc` | Switch tabs · close (while the panel is open) |

Every global shortcut can be re-recorded in **Settings › Shortcuts**. If one can't work because macOS or another
app already uses those keys, Settings tells you which and why. The defaults stay clear of macOS's input-source
switch (`⌃⌥Space`) and of the keys Rectangle uses.

## What's in the panel

| Module | What it does |
|---|---|
| **Ask AI** | Claude through your Claude Code login (no key), the Claude API, or Apple's on-device model. Quick actions on the clipboard: summarize, fix writing, translate, explain, draft a reply |
| **Dev Tools** | Format or minify JSON, Base64 encode/decode, URL encode/decode, decode a JWT, convert Unix timestamps ↔ ISO 8601, new UUID, SHA-256. The result goes back on the clipboard |
| **Clipboard** | Your last 15 text copies, in memory only. Password-manager entries are skipped |
| **Focus Timer** | Countdown with a live ring beside the camera and a chime when it ends |
| **Now Playing** | Music and Spotify, with a waveform beside the camera |
| **Up Next** | Today's events, with a heads-up 5 minutes before |
| **File Shelf** | Drag files onto the notch to keep them, drag them back out, or AirDrop them |
| **Quick Note** | A scratchpad one shortcut away |
| **System** | Battery, keep-awake, and a screen color picker that copies hex |

Turn modules on and off and reorder them in Settings, or pick a Set (Essentials, Developer, Creator, Focus,
Everything).

## Build

```sh
./scripts/build-app.sh && open build/Ledge.app
swift test                       # unit tests (Swift Testing)
```

Building needs Xcode (for the SwiftUI macros). The script uses it without changing `xcode-select`.

## Drive it from the shell

```sh
./scripts/ledge.sh notify "Deploy done" "api · 41s" checkmark.circle.fill
./scripts/ledge.sh toggle [home|ai|settings]
./scripts/ledge.sh ask "why do MacBooks have a notch?"
./scripts/ledge.sh timer 5          # a 5-second timer, to hear the alarm
./scripts/ledge.sh shortcut formatJSON
```

Handy at the end of a build or deploy script: `make deploy && ./scripts/ledge.sh notify "Deployed" "prod"`.

## Debugging

```sh
defaults write ee.qtech.ledge debugLog -bool true    # then relaunch
tail -f ~/Library/Logs/Ledge.log
./scripts/ledge.sh debug                             # appends a state snapshot, including shortcut status
```

[STUDY.md](STUDY.md) explains how it's built: the window, click-through, the notch shape, and the animation recipe.

Made by [Klar](https://klar.run).
