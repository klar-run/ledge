# Ledge: Brand

## Name

**Ledge**: a narrow shelf at the top of a wall, where you set down the things you'll want again
in a moment. The notch is the ledge at the top of your screen. The name says where the app lives and
what it's for, in one short word anyone can read and spell.

- Domain: **ledge.klar.run**
- Repository: `klar-run/ledge`
- Homebrew: `brew install --cask klar-run/tap/ledge` (no formula or cask named `ledge` in Homebrew core,
  checked 2026-11-30)
- Bundle ID: `ee.qtech.ledge`

Checked against notch apps before choosing (November 2026). Taken: NotchNook, Alcove, Halo, Perch (two apps),
Isle, Droppy, boring.notch, NotchDrop, NotchNest, NotchFlow, MediaMate, TopNotch, and many more `Notch-` names.
No Mac app called Ledge turned up.

> Check trademarks before a paid release.

**Tagline:** *The top of your Mac, put to work.*
**Short:** *Your notch, for developers.*

## Voice

Same voice as the other Klar apps.

| Do | Don't |
|---|---|
| Name the keys: "⌃⌥B formats the JSON on your clipboard" | "Supercharge your workflow" |
| Say where it lives: "beside the camera", "in the notch" | "Dynamic Island" (Apple's name) |
| Say what it can't do: "Calendar asks for access the first time" | Hide permissions or trade-offs |
| Short sentences, sentence case | Exclamation marks, ALL CAPS, emoji |

## Visual identity

The mark is the island's own outline: the notch shape with concave top shoulders, drawn in black, with a
thin spectrum edge, the same glow that runs around the island while AI works. Closed, Ledge is invisible.
The only color comes from what's happening in it.

| Token | Value | Use |
|---|---|---|
| Night | `#0B0D13` | Dark base (shared with Klar) |
| Ink | `#000000` | The island itself: it has to match the camera notch |
| Paper | `#F7F8FB` | Light base |
| Spectrum | `#B36BFF` → `#FF5FB0` → `#FF9A4D` → `#4DC9FF` | The mark's edge, AI, the brand accent |
| Ledge Violet | `#B36BFF` | Links and primary actions on the web |
| Dev Teal | `#34E3C4` → `#4C8DFF` | Dev Tools |
| Module hues | `Palette` in `Core/Palette.swift` | One gradient per module, never for decoration elsewhere |

**Typography:** SF Pro Rounded for numbers in the island (time, battery, timer), SF Pro for everything else,
SF Mono for tool output. On the web, the Klar sites' type.
