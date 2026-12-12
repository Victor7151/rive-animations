--!strict
-- What the room knows about each item: the measured numbers from the Blender
-- export (game/catalog_data.luau) plus the things a person chooses: its name,
-- category, what its parts are called, and what its glow part does at night.

local Measured = require('game/catalog_data')

export type Def = {
    id: string,
    name: string,
    category: string,
    kind: string,
    w: number,
    d: number,
    height: number,
    base: number,               -- the lowest point of the art, tiles above the floor
    frames: number,             -- views in the art: 4 rotations, 2 walls, or spin frames
    canvasW: number,            -- the art's canvas, px at stage scale
    canvasH: number,
    pivotX: number,
    pivotY: number,
    parts: { string },          -- the recolorable parts, in palette order
    partLabels: { string },     -- what the palette calls them
    defaults: { [string]: Color },
    glowOn: Color?,             -- the glow part's color when lit at night
    light: Light?,              -- the light it throws at night
    litShade: boolean?,         -- its shade (the accent layer) glows when lit
}

-- Where a light sits on the item (tiles: `out` from its back, `z` up) and
-- the size of the pool it throws on the floor and the halo round it (px at
-- stage scale). A radius of 0 leaves that one out.
export type Light = { out: number, z: number, pool: number, halo: number }

local Catalog = {}

type Extra = { name: string, category: string, labels: { [string]: string },
               glowOn: Color?, light: Light?, litShade: boolean? }

local EXTRA: { [string]: Extra } = {
    -- Living
    sofa = { name = "Sofa", category = "Living",
             labels = { body = "Frame", accent = "Cushions", detail = "Legs" } },
    armchair = { name = "Armchair", category = "Living",
                 labels = { body = "Frame", accent = "Cushions", detail = "Legs" } },
    coffee_table = { name = "Coffee table", category = "Living",
                     labels = { body = "Top", accent = "Shelf", detail = "Legs" } },
    tv_unit = { name = "TV unit", category = "Living",
                labels = { body = "Cabinet", accent = "TV", detail = "Doors" }, glowOn = 0xFFB8E4FF },
    floor_lamp = { name = "Floor lamp", category = "Living",
                   labels = { accent = "Shade", detail = "Stand" }, glowOn = 0xFFFFF4CF,
                   light = { out = 0, z = 1.55, pool = 210, halo = 150 }, litShade = true },
    bookshelf = { name = "Bookshelf", category = "Living",
                  labels = { body = "Shelf", accent = "Books", detail = "More books" } },
    -- Bedroom
    bed = { name = "Bed", category = "Bedroom",
            labels = { body = "Frame", accent = "Blanket", detail = "Sheets" } },
    wardrobe = { name = "Wardrobe", category = "Bedroom",
                 labels = { body = "Body", accent = "Doors", detail = "Handles" } },
    -- Kitchen
    fridge = { name = "Fridge", category = "Kitchen",
               labels = { body = "Body", accent = "Doors", detail = "Handles" } },
    -- Decor
    potted_plant = { name = "Potted plant", category = "Decor",
                     labels = { body = "Pot", accent = "Leaves", detail = "Soil" } },
    rug = { name = "Rug", category = "Decor",
            labels = { body = "Rug", accent = "Border", detail = "Pattern" } },
    ceiling_fan = { name = "Ceiling fan", category = "Decor",
                    labels = { body = "Body", accent = "Blades", detail = "Rod" }, glowOn = 0xFFFFF4CF,
                    light = { out = 0, z = 2.36, pool = 260, halo = 90 } },
    -- Wall
    window = { name = "Window", category = "Wall",
               labels = { body = "Frame", accent = "Curtains", detail = "Sill" }, glowOn = 0xFF1E2A4A },
    picture = { name = "Picture", category = "Wall",
                labels = { body = "Frame", accent = "Print", detail = "Shapes" } },
    wall_lamp = { name = "Wall lamp", category = "Wall",
                  labels = { accent = "Shade", detail = "Bracket" }, glowOn = 0xFFFFF4CF,
                  light = { out = 0.34, z = 1.95, pool = 0, halo = 120 }, litShade = true },
    ac_unit = { name = "Air conditioner", category = "Wall",
                labels = { body = "Casing", accent = "Louvre", detail = "Trim" } },
}

-- The catalog panel's tabs, and its order within them.
Catalog.TABS = { "Living", "Bedroom", "Kitchen", "Decor", "Wall" }
Catalog.ORDER = {
    "sofa", "armchair", "coffee_table", "tv_unit", "floor_lamp", "bookshelf",
    "bed", "wardrobe", "fridge", "potted_plant", "rug", "ceiling_fan",
    "window", "picture", "wall_lamp", "ac_unit",
}

local cache: { [string]: Def } = {}

function Catalog.get(id: string): Def?
    local hit = cache[id]
    if hit then return hit end
    local m = Measured[id]
    local x = EXTRA[id]
    if m == nil or x == nil then
        return nil
    end
    -- the glow part is lit, not painted: it is left out of the palette
    local parts: { string } = {}
    local labels: { string } = {}
    for _, p in m.parts do
        if p ~= "glow" then
            table.insert(parts, p)
            table.insert(labels, x.labels[p] or p)
        end
    end
    local def: Def = {
        id = id, name = x.name, category = x.category, kind = m.kind,
        w = m.w, d = m.d, height = m.height, base = m.base, frames = m.frames, canvasW = m.canvasW, canvasH = m.canvasH, pivotX = m.pivotX, pivotY = m.pivotY,
        parts = parts, partLabels = labels, defaults = m.defaults, glowOn = x.glowOn, light = x.light, litShade = x.litShade,
    }
    cache[id] = def
    return def
end

return Catalog
