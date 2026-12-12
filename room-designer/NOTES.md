# Room Designer: notes

Decisions, Rive limitations met on the way, and the fallbacks chosen.

Published: https://room-designer-nea5ku.rive.to (Rive web page, workspace
Johnmark3D; free plan, so it expires 15 Dec 2026 and shows the Rive splash).
On the site: `/room` once PR #8 is merged. The hosted page keeps no state,
so save and share work only on the site.

## Pipeline (rendered, since the realism pass)

The furniture and the room shell are rendered in Blender (Cycles) and drawn
in Rive as image layers, one per recolorable part. The first version drew
flat three-tone vector art; it is kept in `blender/legacy/` (models,
`export_svg.py`'s manifest, and the vector item artboards) in case the
style is ever wanted back.

```
blender/items.py          models every item: objects by part (body, accent, detail, glow)
                          and surface (fabric, wood, paint, metal, ...); soft parts are
                          creased + subdivided, hard parts bevelled
blender/palette.py        default part colors
blender/render_items.py   renders each view as layers: art/render/<id>/r<k>_<part>.webp
                          and writes art/manifest.json (canvas, pivot, layers, scale)
blender/render_shell.py   renders the room: walls, floor_plain|planks|tiles, trim
tools/clean_alpha.py      zeroes the near-invisible alpha haze the shadow catchers leave
tools/preview_render.py   composites the layers with their colors (and --night)
tools/gen_catalog.py      writes game/catalog_data.luau from the manifest
items/<id>.rml            one Image per layer inside each view node of the Solo
game/layers.luau          draws an item or the shell, multiplying each layer by its color
```

Render everything (about 25 s a layer on this laptop's CPU):

```
"C:/Program Files/Blender Foundation/Blender 5.2/blender.exe" --background --factory-startup \
    --python blender/render_items.py -- sofa floor_lamp          # or no ids: all
"C:/Program Files/Blender Foundation/Blender 5.2/blender.exe" --background --factory-startup \
    --python blender/render_shell.py
python tools/clean_alpha.py
python tools/gen_catalog.py
```

`clean_alpha.py` matters: the shadow catcher leaves a 1 to 3 percent haze over
the whole image. Invisible on its own, but it stops at the image edge, so wall
items showed a faint rectangle on the wall and in their catalog card. Alpha
below 6/255 becomes 0. It writes to a temp file and renames, so a build that
runs at the same time never reads a half-written image.

### Recoloring rendered art
Every surface is rendered with a near-white albedo (texture only in its
brightness: wood grain, fabric weave, tile veins). Rive multiplies a layer by
its part's color (`renderer:setColorModulation` inside a draw visitor, keyed
by the `part` custom number on each Image), so a recolor keeps the rendered
light and texture. Layer order in a view: the base layer is the whole item
plus its contact shadow, tinted with the first part; each further part is
rendered with the rest of the item as a holdout and drawn over it; glow is
on top and skips the night tint. In RML the first child draws on top, so the
Images are listed glow first, base last.

### Lighting
One sun from the front left, high (toward (0.30, -0.55, 0.78)), 3.9 strength,
14 degree disc for soft shadows, plus a white sky at 0.19 for fill and
ambient occlusion. Calibrated on a test cube so a white top face renders
about 243, faces toward -Y about 218 and toward +X about 181 (Standard view
transform): the same light / mid / dark order as the old tones, so the
picked color reads true on top faces. Shadows land on a shadow catcher: the
floor for floor items and rugs, the wall for wall items. The catcher is dark
and matte so it does not bounce light onto the item's sides.

Lamp shades and bulbs cast no shadow (`NO_SHADOW` in render_items.py); the
pole, base and bracket still do. With the normal sun the floor lamp's shade
threw a dark blob that floated on the floor far from the lamp. A 60 degree
sun was tried first: it softened the blob into a grey cloud that reached up
the back wall in the room, and the wide shadow shrank the lamp in its
catalog card. A lit shade glows, so no shadow is closer to the real thing.
`SOFT_SUN` (a softer sun per item) is kept but empty.

### Image size
1.5 image pixels per stage unit (crisp at about 1.5x zoom), WebP quality 86
with alpha. A view is 20 to 60 KB.

### Why headless Blender and not the Blender MCP
No Blender MCP server was available in this session. Blender 5.2 LTS runs the
same `bpy` scripts headless, so the scene is code (`blender/items.py`) and
`blender/catalog.blend` is saved as the inspectable result.

### Projection
True isometric, camera rotation (60, 0, 45), orthographic, 100 px per tile.
The same formula is used by the exporter, the room shell and the room script:

```
stageX = 70.7107 * (x + y)
stageY = 35.3553 * (x - y) - 86.6025 * z
```

The camera looks from +X / -Y. The back walls are x = 0 (screen left) and
y = 6 (screen right). Rotation 0 faces -Y.

### Painter's algorithm, made exact (legacy vector export)
A plain depth sort of faces leaves slivers where bevelled faces interpenetrate.
The exporter sorts front to back and clips every face against the union of
what is already in front (shapely), then merges the visible pieces by
(part, tone). This yields 8 to 12 clean paths per rotation, with no overdraw.

Large faces (the bed blanket, the rug) made the sort pick the wrong winner, so
every face is first cut into 0.15-tile pieces on its own plane. The rug's
pattern sits 0.02 to 0.05 above the rug so it never ties with it.

### Floor, wall and ceiling items
- Floor items: 4 frames at 90 degrees, contact shadow ellipse.
- Wall items (AC, window, picture, wall lamp): origin on the wall face, 2
  frames, one per back wall. Frame 0 hangs on the right wall (y = 6), frame 1
  on the left wall (x = 0). Rotate moves the item to the other wall at the
  nearest free slot; dragging past the back corner does the same.
- Ceiling fan: 6 frames at 15 degrees. Rotate toggles it on and off, and the
  script cycles the frames while it spins (one quarter turn repeats).
- Rugs and wall items draw before standing items and never block them.

### Tones (legacy vector art; the shell's tone converters are now unused)
One base color per part. The face's normal picks its tone: top faces are
light, -Y faces are mid, +X faces are dark. Light and dark are the base moved
in HSL lightness (+0.12 / -0.13). In Rive this is a scripted data converter
(`game/tone.luau`), so recoloring a part writes one color and all three tones
follow. The room shell uses two extra shifts (soft -0.06, deep -0.22).

## Rive structure

- One shared `Item` view model (body, accent, detail, glow, rot) for every
  furniture artboard. Each placed item is a runtime instance with its own
  view model instance, created by `game/room.luau`.
- Rotation: a `Solo` with four groups, switched by a state machine on `rot`.
- `RoomShell`: floor, two walls, skirting, slab; three floor patterns in a
  Solo, picked by `pattern`.
- `Toolbar`: the floating rotate / paint / delete pill. The room script draws
  an instance over the selection and forwards the pointer to it; its buttons
  fire triggers on a `Toolbar` view model.
- `Room`: the screen. Layout markup for the top bar and panel; the playfield
  is a `ScriptedLayout` (`game/room.luau`) that gets the shell, the toolbar
  and every item artboard as inputs.
- UI to script: every control writes a property on the `Room` view model
  (addItem, paint, paintTarget, pattern, night, rotateSel, deleteSel); the
  script listens and writes back selName, part1..3, status and bg.

### Day and night
The script eases `night` 0..1. Everything is drawn with a color modulation
toward a blue tint. Shapes tagged with the custom property `emissive`
(the lamp bulb, the TV screen) are drawn through a visitor that resets the
modulation, so they stay lit. The glow color itself lerps to its lit value
(`glowOn` in `game/catalog.luau`); the TV flickers. The lamp adds a floor pool
and a halo with radial gradients in screen blend, clipped to the room.

### Depth sort
Isometric boxes on a grid do not sort by a single key. `game/grid.luau` sorts
by (x + w) - y, then repairs the order with a pairwise "behind" test that is
antisymmetric by construction. The fuzz test checks the order against the
pairwise test on thousands of random legal rooms.

### UI and responsive layout
- Tabs are as wide as their label plus an equal share of the spare width, so
  "Bedroom" fits in a narrow panel.
- The catalog panel is a second `ScriptedLayout` (`game/catalog_panel.luau`)
  that draws the tabs and a grid of live item previews from the same
  artboards, scrolls by drag or wheel, and writes `addItem` on click.
- Phone layout: the script measures the playfield and writes numbers that
  are bound to layout enums (flex direction, width/height scale type,
  display) and to the panel height. Below 760 px wide, or portrait, the body
  turns into a column and the panel becomes a bottom sheet; selecting an
  item swaps the catalog for the edit section.

### Design, undo, save
- `game/design.luau` encodes the room as JSON:
  `{v:1, wall, floor, pattern, items:[{id,x,y,r,c:{body,accent,detail}}]}`.
  Decode validates every field and drops bad items.
- The room script compares the encoding each frame while nothing is being
  dragged. A change pushes the previous one on the undo stack (60 steps) and
  writes `design`. Undo restores the previous encoding.
- `load`: the page writes a design string here; the script replaces the room
  with it and clears the undo stack. Only a valid design replaces the
  starter room.
- `exporting`: hides the top bar, the panel and the selection so the PNG is
  just the room.

### Web wrapper (`src/pages/RoomDesignerPage.jsx`, route `/room`)
- A `?d=` share link (base64url of the design) wins over localStorage, then is
  stripped from the address bar.
- Every change to `design` goes to localStorage (`room-designer.design.v1`).
- `share` copies the link (native share sheet on touch devices).
- `exportPng` sets `exporting`, waits three frames, calls `drawFrame()` and
  reads the canvas with `toDataURL` in the same task, then downloads
  `my-room.png`.
- Build: `npm run room:publish` (signed file into `public/`).

## Limitations and fallbacks

- `rive svg` drops `data-*` attributes. The part and tone survive in the shape
  name (`body_light`), which the binding pass reads.
- A view model instance only has the properties it lists. A property without
  a value in the instance is missing at runtime, so binds and listeners on it
  do nothing and nothing reports it. Every `Room` property has an explicit
  value in the default instance.
- `require` needs the module's path (`game/tones`) and the module asset needs
  `folderPath="game"`.
- Hosted Rive web pages (`--publish=web`) keep no state between visits, so
  save and share live in the site wrapper instead.
- Rendered art is fixed at four views (two for wall items, six spin frames
  for the fan), so an item can't turn to an angle that wasn't rendered.
- The items were converted from vector to image layers by a one-time scratch
  pass (`blender/legacy/items_vector/` keeps the vector artboards). Redoing an
  item's markup means starting from that vector file or writing it by hand as
  in "Adding an item"; re-running a pass on an already converted file would
  add duplicate assets.
- The shell's tone converters are left from the vector art and are unused.
- All art is procedural from Blender; `rive illustrate` was not used.
- Converters work on `DataValueColor`, not raw color numbers.
- The binding pass over the converted SVG markup was a one-time scratch edit
  per item, not a project script (the project rule is that markup is never
  generated by a script that is re-run).

## Tests

`rive . --test` runs `game/grid_test.luau` (footprint, collision, placement,
depth order, a 2800-step fuzz test, the tone math) and `game/design_test.luau`
(JSON round trip, validation, nulls, colors). 28/28 pass.

## Adding an item
1. `blender/items.py`: write a builder and add it to `CATALOG` (kind, size,
   frames). Give each object a part (body, accent, detail, glow) and a
   surface; `soft=True` for upholstery. Add its colors to
   `blender/palette.py`.
2. Render: `blender --background --factory-startup --python
   blender/render_items.py -- <id>` writes `art/render/<id>/` and the manifest
   entry. Then `python tools/clean_alpha.py <id>`. Check it with
   `python tools/preview_render.py build/x.png <id>` (and `--night`).
3. `items/<id>.rml`: an artboard the size of the manifest's canvas, bound to
   the `Item` view model, with a Solo of view nodes `r0..rN` (and the
   Rotation state machine the other items have). In each view node one
   `Image` per layer, listed glow first and base last, at scale 1/1.5 with
   origin 0,0, each with `<CustomPropertyNumber name="part">` (1 body,
   2 accent, 3 detail, 4 glow), plus an `ImageAsset` per file.
4. `python tools/gen_catalog.py` refreshes `game/catalog_data.luau`.
5. `game/catalog.luau`: add its name, tab, part labels (and light, and
   `litShade` for a lamp) to `EXTRA` and its place in `ORDER`.
6. `scene.rml`: add a `ScriptInputArtboard` for it to both the Playfield and
   the Catalog Cards, and the matching input in both scripts.
