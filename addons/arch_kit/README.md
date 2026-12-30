![LevelCraft](screenshots/cover_banner.png)

# LevelCraft Lite (Godot 4)

3D architectural level blockout plugin for Godot 4 by [Tamil Brothers](https://tamilbrothers.dev/levelcraft/).

## Install
1. Download `LevelCraft_Lite_v1.0.0.zip` from [tamilbrothers.dev/levelcraft](https://tamilbrothers.dev/levelcraft/) (or clone this repo).
2. Copy `addons/arch_kit` into your Godot project's `addons/` folder.
3. Go to **Project → Project Settings → Plugins** and enable **LevelCraft Lite**.
4. Open any 3D scene — the viewport toolbar appears automatically.

## How to Use
- **Draw a Room (`2`):** Click points on the floor to place walls, click the first point (or press `Enter`) to close the room.
- **Add Interior Walls (`3`):** Click inside an existing room to draw mitered partition walls. Right-click or press `Enter` to finish.
- **Place Interactable Doors (`4`):** Click or drag on any wall face to cut a floor-snapped doorway with a ready-to-use **Swing or Slide** door. Works out of the box with **`E` key prompt**, **Mouse Click**, **Auto-Proximity** (walk near to open & auto-close), or 1-line script calls (`door.interact()`, `open()`, `close()`, `toggle()`, `locked = true`).
- **Edit in 3D (`1`):** Select any room, door, staircase, or slab and drag the orange handles or 3D arrows to resize. Use `editor_preview_open` on any door to check swing clearance in the editor. Hold `B + Scroll` on a room to bevel corners. Everything supports `Ctrl + Z`.
- **Quick Spawn (`Alt + Q`):** Opens the radial pie menu at your cursor to draw rooms/walls, place interactable doors, or spawn straight stairs, trim, or pillars.
- **Dock & Hide HUD:** Drag the `⋮⋮` handle to snap the toolbar to Top, Bottom, Left, or Right. Click `⇅` to flip horizontal/vertical, `Min` for icon-only, or `×` to hide.

## Shortcuts
| Key | Action |
| :--- | :--- |
| `Alt + Q` | Open radial spawn menu |
| `1` | Select & edit gizmos |
| `2` | Draw room |
| `3` | Draw interior wall |
| `4` | Place interactable door on wall |
| `B + Scroll` | Bevel room corners |
| `Ctrl + Z` | Undo / Redo |

## Free Lite vs Pro
Need **Smart Windows, Arches, Circles & Clearcoat Glass**, **1-click Bake to Static Mesh**, 3D curved/spiral stairs, multi-story auto-stairwells, auto-fitting roofs, 3D curved pipes, live image material editor, or 1-click Low Poly?
**LevelCraft Pro (Coming Soon)** at **[tamilbrothers.dev/levelcraft](https://tamilbrothers.dev/levelcraft/)**.

## License
MIT — see [LICENSE](LICENSE).
