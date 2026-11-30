# Building a "Dynamic Island" for macOS — study notes

A native macOS (AppKit + SwiftUI) prototype that lives in the MacBook notch:

| State | Trigger | What you see |
|---|---|---|
| `closed` | default | black shape exactly the size of the camera notch, so it is invisible |
| `hover` | cursor touches the notch | grows a few points, with a trackpad haptic |
| `notification` | `scripts/ledge.sh notify …` or `scripts/ledge.sh demo` | drops down with an icon and message, then goes back up into the notch after 3.5 s (stays while hovered) |
| `drop` | drag files toward the notch | two drop targets: **Shelf** and **AirDrop** |
| `expanded` | click the island, `⌃⌥L`, or `⌃⌥A` (opens on AI) | a panel with tabs: Home grid, AI, Settings. Close with `Esc`, a click outside, or the shortcut again |

While closed, the island can show a **Live Activity** in the two ears beside the camera:
charging (4 s after you plug in) › AI thinking › focus timer › music waveform.

```bash
./scripts/build-app.sh && open build/Ledge.app
./scripts/ledge.sh notify "Deploy done" "api · 41s" checkmark.circle.fill
./scripts/ledge.sh toggle [home|ai|settings]
./scripts/ledge.sh ask "why do MacBooks have a notch?"
./scripts/ledge.sh timer       # start/pause the focus timer (timer 5: a 5-second one, to hear the alarm)
./scripts/ledge.sh shortcut formatJSON   # run what a global shortcut does
./scripts/ledge.sh quit
```

---

## 0. What's inside (v0.2)

| Module | How it works | Permission |
|---|---|---|
| **Ask AI** | 3 backends: **Claude Code** CLI (`claude -p --output-format stream-json`, uses your login, no key), **Claude API** (`claude-opus-5-5`, SSE streaming, low effort, server-side refusal fallback, key in Keychain), **On-device** (Apple `FoundationModels`, macOS 26+). Clipboard quick actions: Summarize, Fix writing, To English, Explain, Draft reply | none |
| **Now Playing** | Music and Spotify broadcast distributed notifications on every change, so reading needs no permission. Controls go through AppleScript. The private MediaRemote framework is locked down since macOS 15.4 | Automation, asked the first time you press a control |
| **Focus Timer** | end-date based countdown, ring, live countdown in the right ear, sound and notification when done | none |
| **Up Next** | EventKit, today's remaining events, heads-up 5 min before | Calendar, asked when you tap "Allow" |
| **Clipboard** | polls `changeCount`, keeps the last 15 text items **in memory only**, skips password-manager (concealed) types | none |
| **File Shelf** | drag files onto the notch, drag them back out, AirDrop with `NSSharingService(.sendViaAirDrop)` | none |
| **Quick Note** | scratchpad saved to UserDefaults | none |
| **System** | battery through IOKit power-source notifications, keep-awake through an `IOPMAssertion`, color picker through `NSColorSampler` (hex goes to the clipboard) | none |

**Settings tab**: turn modules on and off, reorder them, and apply 5 one-tap **Sets**
(Essentials, Developer, Creator, Focus, Everything). The Home grid packs modules into 2 columns:
full-width modules take a row of their own, half-width ones pair up, and a leftover half stretches across.
The panel height is *computed* from the rows (`IslandModel.bodyHeight`), so enabling a module makes the island grow with a spring.

### Hardware support (every Apple silicon Mac, macOS 14+)
Nothing assumes a notch shape. `CutoutInfo` comes from what macOS reports:
* **Notch** (14"/16" MacBook Pro 2021+, MacBook Air 2022+): `safeAreaInsets.top` + `auxiliaryTopLeft/RightArea`.
* **No notch** (M1 MacBook Air/Pro 13" 2020, external displays, lid closed): a *virtual island* with the menu bar's height,
  either always visible or "Hide until hover" (its hover zone stays at the top center).
* **Future cutouts**: whatever size macOS reports, clamped to a usable minimum, with the closed corner radius taken from its height.
* Display choice: Auto (the notched screen, otherwise the menu-bar screen) / Built-in / Main. It re-layouts on every display change.
* To test notchless on a notched Mac: `defaults write ee.qtech.ledge simulateNoNotch -bool true`, then relaunch.

### Drag detection
During a Finder drag, other apps don't receive regular mouse events. So after a global `leftMouseDown`,
the controller polls (only while the button is held) `NSPasteboard(name: .drag).changeCount` and the cursor position.
A new file drag near the top center switches to the `drop` state, and SwiftUI `.onDrop` takes the files.

### Look and feel (macOS 27 "Golden Gate" + touch MacBook Pro)
* **Liquid Glass** (`Settings › Appearance › Material`): the open island uses SwiftUI's `glassEffect` (macOS 26+),
  or a behind-window `NSVisualEffectView` on macOS 14/15. When **closed** it is always pure black, so it disappears into the camera notch.
  When open on a notched screen, a black band fades down from the camera into the glass, so the notch still blends in.
* **Clear ↔ Tinted slider**: mirrors the macOS 27 Liquid Glass slider. It controls how smoked the glass is, which keeps white text readable on bright wallpapers.
* **Colors**: `Palette` (in `Core/Palette.swift`) is the single source of color. *Vivid* gives each module its own gradient,
  and AI uses an "intelligence" spectrum. *System accent* repaints everything in your macOS accent color and updates live.
* **Glass depth without glass-on-glass**: cards use a faint fill, a radial tint of the module color and a light top edge (`CardSurface`),
  because Apple advises against stacking real glass on glass.
* **AI glow**: while a request runs, a rotating angular-gradient stroke runs along the island's edge.
* **Touch-ready** (the OLED MacBook Pro has a touch screen): pull the island down to open it (rubber-banded via `model.pull`),
  swipe up on the header to close it, tap it with no hover first (caught by the global mouse-down monitor), and hit areas are enlarged.
  Note: that MacBook has its own system Dynamic Island around a hole-punch camera. Ledge measures whatever cutout macOS reports,
  but it hasn't been tested on that hardware.

### Debugging
`defaults write ee.qtech.ledge debugLog -bool true`, relaunch, then `tail -f ~/Library/Logs/Ledge.log`
shows every state change and who requested it. `scripts/ledge.sh debug` appends a snapshot (state, tab, window visibility, key status).

## 1. Architecture

```
main.swift            NSApplication, .accessory policy (no Dock icon)
IslandController      AppKit: window placement, mouse pass-through, hotkeys, Esc, timers
   │ owns
   ├── IslandPanel    borderless, transparent NSPanel above the menu bar (never resized)
   └── IslandModel    ObservableObject: state + geometry per state + animation choice
          ▲ observed by
       IslandView     SwiftUI: NotchShape + content + transitions
NotchShape            the outline, with animatable corner radii
HotKey                Carbon RegisterEventHotKey (global shortcut, no permissions)
```

Rule of thumb: **AppKit decides *when*, SwiftUI decides *how it moves*.**

## 2. The window

`IslandPanel.swift`

* `styleMask: [.borderless, .nonactivatingPanel]`. A non-activating panel can become **key**
  (so it gets `Esc` and typing) without activating the app. The app you were in stays frontmost,
  the same way Spotlight behaves.
* `level = .mainMenu + 3` puts it above the menu bar. Override `constrainFrameRect` too, or AppKit
  pushes the window down below the menu bar.
* `collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary, .ignoresCycle]`
  keeps it on every desktop, beside full-screen apps, and out of the window cycle.
* `backgroundColor = .clear`, `isOpaque = false`, `hasShadow = false`. The shadow is drawn in
  SwiftUI, and only while open.
* `NSHostingView.sizingOptions = []` stops SwiftUI from resizing the window.

### Why the window never resizes
Animating `NSWindow.setFrame` frame by frame stutters and fights the window server.
Instead the window is a **fixed transparent canvas** (760×520) at the top center, and only the
SwiftUI shape inside it animates. That runs on Core Animation at 120 Hz on ProMotion screens.

## 3. Finding the notch

```swift
screen.safeAreaInsets.top                  // notch height (0 = no notch)
screen.auxiliaryTopLeftArea / RightArea    // menu bar space either side of it
notchWidth = frame.width - left.width - right.width
```
On displays without a notch, the code falls back to the menu bar height and 190 pt width, so the
island shows as a small black tab.

## 4. Click-through (the non-obvious part)

The canvas is 760×520, but clicks must only be caught where the island is drawn. Otherwise you
would block the menu bar and the windows under it.

`IslandController.updateMousePassThrough()`:
1. A **global** `mouseMoved` monitor (events going to other apps) and a **local** one (events
   coming to us). Mouse monitors need no Accessibility permission.
2. Work out the island's rectangle in screen coordinates for the current state.
3. `panel.ignoresMouseEvents = !rect.contains(mouse)`.
4. Hover enter and exit are decided here as well. SwiftUI's `onHover` can't fire while the window ignores the mouse.

The hover rectangle is larger than the closed one, which gives hysteresis for free: the island
doesn't flicker at the edge.

## 5. The shape

`NotchShape` draws concave **top shoulders** (curving outward, so it blends into the
menu bar like the hardware notch) and rounded **bottom corners**. Both radii are
`animatableData`, so the corners morph together with the size. Each state has its own radii:

| state | width × height | top r | bottom r |
|---|---|---|---|
| closed | notch | 6 | 10 |
| hover | notch + 28 × notch + 6 | 8 | 14 |
| notification | 420 × notch + 70 | 16 | 26 |
| expanded | 540 × notch + 300 | 18 | 30 |

## 6. The animation recipe (what makes it feel like Apple's)

1. **Different springs for opening and closing** (`IslandModel.set`):
   * open `spring(response: 0.42, dampingFraction: 0.72)`: a slight overshoot, the "bounce"
   * close `spring(response: 0.34, dampingFraction: 0.95)`: quicker, no bounce, so it feels pulled back in
2. **Content is laid out at its final size and revealed by the clip.** The content view gets a
   fixed `frame(final size)`, and `.clipShape(NotchShape)` on the growing container uncovers it.
   Nothing reflows or squeezes while it grows.
3. **Asymmetric content transition** (`AnyTransition.islandContent`):
   * insert: wait 0.09 s (let the shape lead), then blur 12→0, opacity 0→1, scale 0.9→1 from the top
   * remove: fade out in 0.12 s, so the content is gone *before* the shape shrinks
4. **Staggered rows**: each row animates opacity, offset and blur with `delay(0.08 + i × 0.035)`.
5. **Swapping content in place**: a new notification gets a new `.id`, so SwiftUI cross-fades the
   content while the shape stays put.
6. **Chaining**: choosing an item closes the panel, waits 380 ms, then drops a confirmation down.
   Each motion finishes before the next one starts.
7. **Haptics**: `NSHapticFeedbackManager…perform(.alignment)` on hover and open (Force Touch trackpads).

Tune these numbers first. The feel comes almost entirely from `response`, `dampingFraction` and the content delay.

## 7. Global shortcuts

Defaults: `⌃⌥L` panel, `⌃⌥A` Ask AI, `⌃⌥B` format JSON on the clipboard, `⌃⌥P` focus timer. All of them can be
re-recorded in Settings › Shortcuts (`Core/Shortcuts.swift`). The defaults avoid `⌃⌥Space`, which macOS uses for
"Select next input source", and the `⌃⌥` keys Rectangle ships with. At launch each one is registered, and Settings
flags any that another app holds (`eventHotKeyExistsErr`) or that an enabled macOS shortcut uses
(read from `com.apple.symbolichotkeys`).

`HotKey.swift` uses Carbon's `RegisterEventHotKey`. It is still the standard way to do this: it needs no
Accessibility permission and it **consumes** the key press. `NSEvent.addGlobalMonitorForEvents(.keyDown)`
needs Accessibility permission and can't consume the key. A popular alternative is the
[`KeyboardShortcuts`](https://github.com/sindresorhus/KeyboardShortcuts) package, which adds a recorder UI that lets users choose their own keys.

## 8. Keyboard focus

* Opening calls `panel.makeKeyAndOrderFront`. The panel is non-activating, so the other app stays active.
* `Esc` and `⌘1…⌘6` are handled in a local `keyDown` monitor.
* After closing, the panel gives focus back with `orderOut` + `orderFrontRegardless` (once the
  shape is hidden, so it can't flicker). Otherwise your next keystrokes would go to the island.

## 9. Pitfalls hit while building this

* **The SDK's `@State` is a macro**, and the Command Line Tools don't include the SwiftUI macro plugin.
  `scripts/build-app.sh` sets `DEVELOPER_DIR` to Xcode automatically (no `xcode-select` change needed).
* `screencapture -R` takes **points**, not pixels.
* A JXA `null` reaches Objective-C as `NSNull`. Use `$()` for nil.
* Global monitors don't see events going to your own windows. You need both a global and a local monitor.

## 10. Where to go next

* **Live-activity "compact" mode**: content in the two ears beside the camera (timer on the left,
  waveform on the right) while the island stays notch-height. Use the same model with a new state, a wider size and the same height.
* **Interruptible gestures**: drag down on the island to open, using `DragGesture` progress to drive the size.
* **Multiple displays**: one panel per `NSScreen`, or follow the screen under the cursor.
* **Launch at login**: `SMAppService.mainApp.register()`.
* **Real content**: Now Playing (the private `MediaRemote` framework, which most notch apps use), a
  file shelf (`onDrop`), clipboard history, calendar (`EventKit`).
* Open-source apps worth reading for comparison: *boring.notch*, *NotchDrop*, *DynamicNotchKit*.
