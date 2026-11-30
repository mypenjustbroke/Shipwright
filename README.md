# Shipwright

A native macOS ship editor for **FTL: Faster Than Light** (1.6+), built because Superluminal 2
doesn't work on Apple-Silicon Macs.

- **Design from scratch** — draw rooms, click walls for doors/airlocks, assign systems
  (incl. buyable ones), place weapon mounts, set loadout, crew, hull, reactor.
- **Tweak existing ships** — open any of the 28 player ships straight from your `ftl.dat`,
  with their original art.
- **Generated hull art** — the hull is built around your exact room layout from a fixed kit:
  4 styles × 3 noses × 3 engines × 3 fins × 2 weapon pods = **216 looks**. Floor, cloak glow,
  shield bubble, wreckage pieces and hangar thumbnail are generated to match.
- **Bring your own art** — import a PNG and drag it under the rooms.
- **Export a Slipstream `.ftl` mod** that replaces one hangar slot. A validator blocks exports
  that would break the game. Your game files are never touched.

## Use
1. `packaging/build_app.sh --install` → `/Applications/Shipwright.app`
2. ⌘N → *Starter Layout*, *Empty Grid* or *Open Game Ship*.
3. Tools (toolbar): **Select** (move/resize rooms, pick mounts), **Rooms** (drag to draw),
   **Doors** (click a wall), **Mounts** (click to add), **Move Art** (imported images).
   ⌫ deletes the selection. ⌘S saves a `.ftlship` project.
4. ⌘E exports a `.ftl`; set Slipstream's `mods/` folder in Settings (⌘,) to use ⇧⌘E.
5. In Slipstream Mod Manager: tick the mod → **Patch** → play.

## Develop
- `ShipwrightCore/` — all logic, headless: `cd ShipwrightCore && swift test`
  (tests read your real `ftl.dat` if FTL is installed via Steam; they import + re-export every
  player ship).
- `App/` — SwiftUI shell, built with SwiftPM (`swift build`); no Xcode project.
- UI check without showing a window: `SHIPWRIGHT_SNAPSHOT=/tmp/shots .build/debug/Shipwright`
  renders the main screens off-screen to PNGs and exits.
- Hull previews: `SHIPWRIGHT_PREVIEW_DIR=/tmp/p swift test --filter testWritePreviews` (in ShipwrightCore).

Design notes: `docs/superpowers/specs/2026-11-29-shipwright-design.md`.
