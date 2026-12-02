# Shipwright

A native macOS ship editor for **FTL: Faster Than Light** (1.6+), built because Superluminal 2
doesn't work on Apple-Silicon Macs.

- **Design from scratch** — draw rooms, click walls for doors/airlocks, assign systems
  (incl. buyable ones), place weapon mounts, set loadout, crew, hull, reactor.
- **Tweak existing ships** — open any of the 28 player ships straight from your `ftl.dat`,
  with their original art.
- **Generated pixel-art hulls** in the style of FTL's own ships (hard edges, flat top-lit shading
  bands, 1-px outlines, bevelled plate seams), built around your exact room layout: 11 styles ×
  3 noses × 3 engines × 3 fins × 3 weapon pods, plus a **Customization** tab — pixel scale (1×/2×/3×),
  hull/accent/glow colours, stripes, panel lines, greebles, lit windows, weathering, fin emblems and
  a painted registration. Floor, cloak glow, shield bubble, wreckage and hangar thumbnail match.
- **Weapons drawn exactly where FTL draws them** (real game sprites on the canvas); pods/cradles are
  sized to each weapon; mount layout presets (top & bottom, all on top, underneath, wing tips,
  forward battery).
- **Crew stations** — pick where each starting crew member begins. FTL has no per-crew room
  setting; it seats crew in blueprint order at Piloting → Engines → Shields → Weapons → Sensors →
  Doors, so Shipwright orders the `<crewCount>` lines to land everyone where you chose
  (that seating order is our understanding of the game — confirm in the hangar).
- **Shaped rooms** — the Shape tool paints any tile shape (arches, L's, steps); it's kept as one room in
  the editor. FTL rooms must be rectangles, so it exports as the fewest rectangles joined by doors.
- **Hull shape** (Customization): rounded / sloped 45° / blocky contours, slope size, hull thickness,
  and *fill gaps* to plate over notches and openings.
- **Bring your own art** — import a PNG and drag it under the rooms.
- **Export a Slipstream `.ftl` mod** that replaces one hangar slot. A validator blocks exports
  that would break the game. Your game files are never touched.

## Install
Download `Shipwright-<version>.dmg`, open it and run **Install Shipwright**.

Shipwright isn't notarized by Apple, so macOS blocks the installer the first time:
1. Double-click **Install Shipwright**. macOS says it can't verify the app; click **Done**.
2. Open **System Settings → Privacy & Security**, scroll down to the message about
   "Install Shipwright", and click **Open Anyway**. Confirm with your password or Touch ID.

You only do this once: the Shipwright it installs opens normally, including after updates.

- **Not installed yet:** it copies Shipwright to Applications and opens it to the setup screen.
- **Already installed:** choose **Update** (keeps your settings: name, game and mods folders,
  Slipstream, hotkeys) or **Fresh install** (also erases those settings, so Shipwright starts at
  the setup screen again).

Either way your `.ftlship` files and exported mods are never touched. A running Shipwright is
asked to quit first; if it has unsaved work it'll ask you to save.

## Use
1. Install as above, or build it yourself: `packaging/build_app.sh --install` → `/Applications/Shipwright.app`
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
- Installer: `packaging/build_installer.sh [--release]` → `dist/Install Shipwright.app` and
  `dist/Shipwright-<version>.dmg` (`--release` = universal). Its source is `Installer/`; test it
  without touching /Applications via `INSTALLER_TARGET_DIR=<dir> INSTALLER_PREFS_DOMAIN=<test domain>
  INSTALLER_HEADLESS=fresh|update`, and render its screens with `INSTALLER_SNAPSHOT=<dir>`.
- Document/window debugging: `SHIPWRIGHT_DEBUG_LOG=<file>` logs every document's edited state and
  window changes; add `SHIPWRIGHT_DEBUG_OPEN=<.ftlship>` to script "new blank ship, then open a file"
  and `SHIPWRIGHT_DEBUG_INVISIBLE=1` to keep the windows transparent. Run it as a renamed copy
  (different bundle ID) so it can't touch the real app's settings.
- UI check without showing a window: `SHIPWRIGHT_SNAPSHOT=/tmp/shots .build/debug/Shipwright`
  renders the main screens off-screen to PNGs and exits.
- Hull previews: `SHIPWRIGHT_PREVIEW_DIR=/tmp/p swift test --filter testWritePreviews` (in ShipwrightCore).

Design notes: `docs/superpowers/specs/2026-11-29-shipwright-design.md`.
