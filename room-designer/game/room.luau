--!strict
-- The playfield: the room, the furniture in it, and everything the pointer
-- does to them. The UI around it (top bar, catalog, palette) is markup; it
-- talks to this script through the Room view model.
--
-- Space
--   tile space    x, y on the floor in tiles, z up in tiles (game/grid.luau)
--   stage space   the isometric projection, 100 px a tile, floor corner
--                 (0, 0, 0) at the origin: the space the art was exported in
--   local space   this layout's box; the stage is scaled to fit it
--
-- Every item is an instance of its component artboard (items/*.rml), bound
-- to its own Item view model: the art's colors and rotation come from data
-- binding, this script only sets the values and decides where and in what
-- order each instance is drawn.

local Grid = require('game/grid')
local Catalog = require('game/catalog')
local Design = require('game/design')
local Layers = require('game/layers')

type Placed = Grid.Placed
type Def = Catalog.Def

-- the stage box the fit keeps in view, in stage px
local STAGE_X0, STAGE_Y0, STAGE_X1, STAGE_Y1 = -60, -540, 910, 280
local SHELL_X, SHELL_Y = 30, 500           -- the stage origin inside RoomShell
local DRAG_START = 6                       -- px before a press becomes a drag
local NIGHT_TINT = Color.rgb(112, 122, 178)
local DAY_BG = Color.rgb(246, 239, 228)
local NIGHT_BG = Color.rgb(38, 42, 66)
-- the tag the glow shapes carry (items/*.rml), looked up in init
local PART: PropertyKey? = nil       -- the `part` number each item layer carries

type Entry = {
    p: Placed,
    def: Def,
    vm: Data.Item,
    inst: Artboard<Data.Item>,
    -- the drawn position (tile space), eased toward p
    dx: number,
    dy: number,
    lift: number,      -- hover/drag lift, 0..1
    squash: number,    -- drop bounce timer, 1 -> 0
    spawn: number,     -- pop-in, 0 -> 1
    turn: number,      -- turn animation, 1 -> 0; the rotation flips at 0.5
    turnTo: number,
    shake: number,     -- refused rotation wiggle, 1 -> 0
    showRot: number,   -- the rotation (wall items: the wall) it is drawn at
    spinOn: boolean,   -- ceiling fan: switched on
    spin: number,      -- ceiling fan: blade speed, 0..1, eased
    spinT: number,     -- ceiling fan: the spin's phase, in frames
    colors: { [string]: Color },
}

type Puff = { x: number, y: number, vx: number, vy: number, life: number, size: number }

type Room = {
    -- inputs: the shell, the toolbar and one artboard per item
    shell: Input<Artboard<Data.Shell>>,
    toolbar: Input<Artboard<Data.Toolbar>>,
    sofa: Input<Artboard<Data.Item>>,
    floorLamp: Input<Artboard<Data.Item>>,
    tvUnit: Input<Artboard<Data.Item>>,
    armchair: Input<Artboard<Data.Item>>,
    bed: Input<Artboard<Data.Item>>,
    coffeeTable: Input<Artboard<Data.Item>>,
    fridge: Input<Artboard<Data.Item>>,
    bookshelf: Input<Artboard<Data.Item>>,
    wardrobe: Input<Artboard<Data.Item>>,
    pottedPlant: Input<Artboard<Data.Item>>,
    rug: Input<Artboard<Data.Item>>,
    acUnit: Input<Artboard<Data.Item>>,
    window: Input<Artboard<Data.Item>>,
    picture: Input<Artboard<Data.Item>>,
    wallLamp: Input<Artboard<Data.Item>>,
    ceilingFan: Input<Artboard<Data.Item>>,
    arts: { [string]: Artboard<Data.Item> },   -- the inputs by catalog id

    context: Context?,
    vm: ViewModel?,
    shellVm: Data.Shell?,
    shellInst: Artboard<Data.Shell>?,
    toolVm: Data.Toolbar?,
    toolInst: Artboard<Data.Toolbar>?,

    room: Grid.Room,
    entries: { Entry },
    nextUid: number,
    size: Vector,
    scale: number,
    ox: number,
    oy: number,
    time: number,
    night: number,           -- 0 day .. 1 night, eased
    puffs: { Puff },
    committed: string,       -- the design as last saved; a change pushes it on undo
    undoStack: { string },

    -- pointer
    pressed: Entry?,
    dragging: boolean,
    pressX: number,
    pressY: number,
    grabX: number,           -- tile space, pointer minus the item's corner
    grabY: number,
    pointerTX: number,       -- pointer on the floor, tile space
    pointerTY: number,
    ghostX: number,
    ghostY: number,
    ghostOk: boolean,
    ghostRot: number,        -- the rotation, or for a wall item the wall, it would land at
    hovered: Entry?,
    selected: Entry?,
    toolX: number,           -- the toolbar's top-left, local space
    toolY: number,
    toolDown: boolean,
}

-- ---- projection ----------------------------------------------------------

local function stageX(x: number, y: number): number
    return 70.7107 * (x + y)
end

local function stageY(x: number, y: number, z: number): number
    return 35.3553 * (x - y) - 86.6025 * z
end

-- local -> the floor (z = 0) in tile space
local function toFloor(self: Room, lx: number, ly: number): (number, number)
    local sx = (lx - self.ox) / self.scale
    local sy = (ly - self.oy) / self.scale
    local a = sx / 70.7107            -- x + y
    local b = sy / 35.3553            -- x - y
    return (a + b) / 2, (a - b) / 2
end

local function toLocal(self: Room, x: number, y: number, z: number): (number, number)
    return stageX(x, y) * self.scale + self.ox, stageY(x, y, z) * self.scale + self.oy
end

-- ---- view model helpers ---------------------------------------------------

local function setBool(self: Room, name: string, v: boolean)
    local vm = self.vm
    local p = if vm then vm:getBoolean(name) else nil
    if p and p.value ~= v then p.value = v end
end

local function setString(self: Room, name: string, v: string)
    local vm = self.vm
    local p = if vm then vm:getString(name) else nil
    if p and p.value ~= v then p.value = v end
end

local function setNumber(self: Room, name: string, v: number)
    local vm = self.vm
    local p = if vm then vm:getNumber(name) else nil
    if p and p.value ~= v then p.value = v end
end

local function setColor(self: Room, name: string, v: Color)
    local vm = self.vm
    local p = if vm then vm:getColor(name) else nil
    if p and p.value ~= v then p.value = v end
end

local function artboardFor(self: Room, id: string): Artboard<Data.Item>?
    return self.arts[id]
end

-- The view of the art a placed item shows. Wall items have two: 0 for the
-- right wall (wall 1, y = N), 1 for the left wall (wall 0, x = 0).
local function frameFor(kind: string, rot: number): number
    if kind == "wall" then
        return if rot == 1 then 0 else 1
    end
    return rot
end

-- The item's origin on the floor, in tile space: the centre of its footprint,
-- or for a wall item the foot of the wall under its middle.
local function anchor(kind: string, w: number, d: number, x: number, y: number,
                      rot: number): (number, number)
    if kind == "wall" then
        if rot == 1 then
            return x + w / 2, Grid.N
        end
        return 0, x + w / 2
    end
    local sw, sd = Grid.size(kind, w, d, rot)
    return x + sw / 2, y + sd / 2
end

-- ---- the room model -------------------------------------------------------

local function applyColors(e: Entry)
    local vm = e.vm
    local c = e.colors
    if c.body then vm.body.value = c.body end
    if c.accent then vm.accent.value = c.accent end
    if c.detail then vm.detail.value = c.detail end
    if c.glow then vm.glow.value = c.glow end
end

local function select(self: Room, e: Entry?)
    self.selected = e
    setBool(self, "hasSelection", e ~= nil)
    if e then
        setString(self, "selName", e.def.name)
        setNumber(self, "partCount", #e.def.parts)
        -- keep the paint target on a part this item has
        local vm = self.vm
        local target = if vm then vm:getNumber("paintTarget") else nil
        if target and (target.value >= 10 or target.value >= #e.def.parts) then
            target.value = 0
        end
        -- the part chips read these; an item with fewer parts blanks the rest
        for i = 1, 3 do
            setString(self, "part" .. i, e.def.partLabels[i] or "")
        end
    end
end

local function addEntry(self: Room, id: string, x: number, y: number, rot: number,
                        colors: { [string]: Color }?): Entry?
    local def = Catalog.get(id)
    local art = artboardFor(self, id)
    if def == nil or art == nil then
        return nil
    end
    self.nextUid += 1
    local p: Placed = { uid = self.nextUid, id = id, kind = def.kind, w = def.w, d = def.d,
                        x = x, y = y, rot = rot }
    local vm = Data.Item.new()
    vm.rot.value = frameFor(def.kind, rot)
    local inst = art:instance(vm)
    local e: Entry = {
        p = p, def = def, vm = vm, inst = inst,
        dx = x, dy = y, lift = 0, squash = 0, spawn = 0, turn = 0, turnTo = rot, shake = 0,
        showRot = rot, spinOn = true, spin = 1, spinT = 0,
        colors = {},
    }
    for part, c in def.defaults do
        e.colors[part] = c
    end
    if colors then
        for part, c in colors do
            e.colors[part] = c
        end
    end
    applyColors(e)
    inst:advance(0)
    table.insert(self.room.items, p)
    table.insert(self.entries, e)
    return e
end

local function removeEntry(self: Room, e: Entry)
    for i, o in self.entries do
        if o == e then
            table.remove(self.entries, i)
            break
        end
    end
    for i, o in self.room.items do
        if o.uid == e.p.uid then
            table.remove(self.room.items, i)
            break
        end
    end
    if self.selected == e then select(self, nil) end
    if self.hovered == e then self.hovered = nil end
end

local function addFromCatalog(self: Room, id: string)
    local def = Catalog.get(id)
    if def == nil then return end
    local x, y, r = Grid.findSpot(self.room, def.kind, def.w, def.d, 0)
    if x == nil then
        setString(self, "status", "No room left for the " .. string.lower(def.name))
        return
    end
    local e = addEntry(self, id, x, y, r, nil)
    if e then
        select(self, e)
        setString(self, "status", def.name .. " added")
    end
end

local function puffAt(self: Room, x: number, y: number)
    for i = 1, 14 do
        local a = math.random() * math.pi * 2
        local sp = 60 + math.random() * 120
        table.insert(self.puffs, {
            x = x, y = y, vx = math.cos(a) * sp, vy = math.sin(a) * sp * 0.55 - 40,
            life = 0.5 + math.random() * 0.3, size = 10 + math.random() * 14,
        })
    end
end

local function rotateSelected(self: Room)
    local e = self.selected
    if e == nil or e.turn > 0 then return end
    local p = e.p
    if p.kind == "ceiling" then
        -- a fan has nothing to turn: the button switches it on and off
        e.spinOn = not e.spinOn
        setString(self, "status", if e.spinOn then "Fan on" else "Fan off")
        return
    end
    if p.kind == "wall" then
        -- a wall item turns onto the other wall, as near its place as it fits
        local other = 1 - p.rot
        for off = 0, Grid.N do
            for _, sgn in { 1, -1 } do
                local nx = p.x + off * sgn
                if Grid.fits(self.room, p.kind, p.w, p.d, nx, 0, other, p.uid) then
                    p.x, p.rot = nx, other
                    e.dx, e.showRot = nx, other
                    e.vm.rot.value = frameFor(p.kind, other)
                    e.squash = 1
                    return
                end
            end
        end
        e.shake = 1
        setString(self, "status", "No space on the other wall")
        return
    end
    local nr = (p.rot + 1) % 4
    if Grid.fits(self.room, p.kind, p.w, p.d, p.x, p.y, nr, p.uid) then
        e.turn = 1
        e.turnTo = nr
        p.rot = nr          -- the model turns now; the art flips mid-animation
    else
        e.shake = 1
        setString(self, "status", "No space to turn the " .. string.lower(e.def.name))
    end
end

local function deleteSelected(self: Room)
    local e = self.selected
    if e == nil then return end
    local ax, ay = anchor(e.p.kind, e.p.w, e.p.d, e.p.x, e.p.y, e.p.rot)
    local lx, ly = toLocal(self, ax, ay, (e.def.base + e.def.height) / 2)
    puffAt(self, lx, ly)
    removeEntry(self, e)
end

local function paint(self: Room, c: Color)
    local vm = self.vm
    local target = if vm then vm:getNumber("paintTarget") else nil
    local t = if target then target.value else 0
    if t == 10 then
        setColor(self, "wallColor", c)
    elseif t == 11 then
        setColor(self, "floorColor", c)
    else
        local e = self.selected
        if e == nil then return end
        local part = e.def.parts[math.floor(t) + 1]
        if part then
            e.colors[part] = c
            applyColors(e)
            e.squash = 0.6
        end
    end
end

-- ---- the design: save, load, undo ------------------------------------------------

local function snapshot(self: Room): Design.Room
    local vm = self.vm
    local wc = if vm then vm:getColor("wallColor") else nil
    local fc = if vm then vm:getColor("floorColor") else nil
    local pt = if vm then vm:getNumber("pattern") else nil
    local items: { Design.Item } = {}
    for _, e in self.entries do
        local c: { [string]: string } = {}
        for _, part in e.def.parts do
            local col = e.colors[part]
            if col then c[part] = Design.hex(col) end
        end
        table.insert(items, { id = e.p.id, x = e.p.x, y = e.p.y, r = e.p.rot, c = c })
    end
    return {
        wall = if wc then Design.hex(wc.value) else "F1E8D8",
        floor = if fc then Design.hex(fc.value) else "C99A6B",
        pattern = if pt then pt.value else 1,
        items = items,
    }
end

local function clearAll(self: Room)
    select(self, nil)
    self.entries = {}
    self.room = Grid.newRoom()
    self.pressed = nil
    self.dragging = false
end

-- Replace the room with a design. Items that no longer fit are left out.
local function restore(self: Room, d: Design.Room)
    clearAll(self)
    for _, it in d.items do
        local def = Catalog.get(it.id)
        if def and Grid.fits(self.room, def.kind, def.w, def.d, it.x, it.y, it.r, -1) then
            local colors: { [string]: Color } = {}
            for part, hex in it.c do
                local c = Design.color(hex)
                if c then colors[part] = c end
            end
            local e = addEntry(self, it.id, it.x, it.y, it.r, colors)
            if e then e.spawn = 0.6 end
        end
    end
    local wc, fc = Design.color(d.wall), Design.color(d.floor)
    if wc then setColor(self, "wallColor", wc) end
    if fc then setColor(self, "floorColor", fc) end
    setNumber(self, "pattern", d.pattern)
end

local function undo(self: Room)
    local n = #self.undoStack
    if n == 0 then
        setString(self, "status", "Nothing to undo")
        return
    end
    local text = table.remove(self.undoStack, n) :: string
    local d = Design.decode(text)
    if d then
        restore(self, d)
        -- what is shown now is the saved state: no new undo step for it
        self.committed = Design.encode(snapshot(self))
        setString(self, "design", self.committed)
        setString(self, "status", "Undone")
    end
end

-- Called every frame: a design that differs from the last one is a change.
local function commit(self: Room)
    if self.dragging then return end
    local now = Design.encode(snapshot(self))
    if now ~= self.committed then
        if self.committed ~= "" then
            table.insert(self.undoStack, self.committed)
            if #self.undoStack > 60 then table.remove(self.undoStack, 1) end
        end
        self.committed = now
        setString(self, "design", now)
    end
end

-- ---- the UI around the playfield -------------------------------------------------

local TEAL = Color.rgb(47, 143, 138)
local CHIP = Color.rgb(243, 238, 230)
local CHIP_ON = Color.rgb(220, 239, 236)
local INK = Color.rgb(43, 47, 54)
local WHITE = Color.rgb(255, 255, 255)

local function syncUi(self: Room)
    local vm = self.vm
    local ctx = self.context
    if vm == nil or ctx == nil then return end
    local ab = ctx:artboard()
    local aw = if ab then ab.width else 1280
    local ah = if ab then ab.height else 800
    -- a phone: the panel becomes a sheet under the room
    local compact = aw < 760 or aw < ah * 0.9
    setNumber(self, "bodyDir", if compact then 0 else 2)
    setNumber(self, "panelWType", if compact then 1 else 0)
    setNumber(self, "panelHType", if compact then 0 else 1)
    setNumber(self, "panelH", math.floor(math.clamp(ah * 0.42, 250, 380)))
    setNumber(self, "titleDisplay", if aw < 520 then 1 else 0)
    -- an export shows the room alone: no bars, no panel, no selection
    local exp = vm:getBoolean("exporting")
    setNumber(self, "chromeDisplay", if exp and exp.value then 1 else 0)

    local targetP = vm:getNumber("paintTarget")
    local target = if targetP then targetP.value else 0
    local sel = self.selected
    local painting = target >= 10
    local editOpen = sel ~= nil or painting
    setNumber(self, "editDisplay", if editOpen then 0 else 1)
    setNumber(self, "catalogDisplay", if compact and editOpen then 1 else 0)
    setNumber(self, "actionDisplay", if sel then 0 else 1)
    if painting and sel == nil then
        setString(self, "selName", if target == 10 then "Wall color" else "Floor color")
    end
    local nParts = if sel then #sel.def.parts else 0
    for i = 1, 3 do
        setNumber(self, "chip" .. i .. "Display", if i <= nParts then 0 else 1)
        local on = sel ~= nil and target == i - 1
        setColor(self, "chip" .. i .. "Bg", if on then TEAL else CHIP)
        setColor(self, "chip" .. i .. "Fg", if on then WHITE else INK)
    end
    local pt = vm:getNumber("pattern")
    local pattern = if pt then pt.value else 1
    for i = 0, 2 do
        setColor(self, "pat" .. i .. "Bg", if pattern == i then CHIP_ON else CHIP)
    end
    local nightP = vm:getBoolean("night")
    setString(self, "nightLabel", if nightP and nightP.value then "Day" else "Night")
end

-- ---- hit testing ----------------------------------------------------------

-- An item's silhouette: the hull of its footprint box, from the floor to its
-- height, in local space.
local function hullOf(self: Room, e: Entry, x: number, y: number): { Vector }
    local p = e.p
    local h, b = e.def.height, e.def.base
    local pts: { { number } }
    if p.kind == "wall" then
        -- a panel on its wall
        local w = p.w
        if e.showRot == 1 then
            pts = { { x, Grid.N, b }, { x + w, Grid.N, b }, { x + w, Grid.N, h }, { x, Grid.N, h } }
        else
            pts = { { 0, x, b }, { 0, x + w, b }, { 0, x + w, h }, { 0, x, h } }
        end
    else
        local w, d = Grid.size(p.kind, p.w, p.d, p.rot)
        -- a fan's blades reach past its tile
        local m = if p.kind == "ceiling" then 0.36 else 0
        local x0, y0, x1, y1 = x - m, y - m, x + w + m, y + d + m
        -- for an axis box in this view the silhouette is a hexagon
        pts = {
            { x0, y0, b }, { x1, y0, b }, { x1, y1, b },
            { x1, y1, h }, { x0, y1, h }, { x0, y0, h },
        }
    end
    local out: { Vector } = {}
    for _, q in pts do
        local lx, ly = toLocal(self, q[1], q[2], q[3])
        table.insert(out, Vector.xy(lx, ly))
    end
    return out
end

local function inPolygon(pts: { Vector }, px: number, py: number): boolean
    local inside = false
    local j = #pts
    for i = 1, #pts do
        local a, b = pts[i], pts[j]
        if (a.y > py) ~= (b.y > py) and px < (b.x - a.x) * (py - a.y) / (b.y - a.y) + a.x then
            inside = not inside
        end
        j = i
    end
    return inside
end

local function itemAt(self: Room, lx: number, ly: number): Entry?
    -- front to back: standing and hanging things, then the walls, then rugs
    local order = Grid.depthOrder(self.room)
    for i = #order, 1, -1 do
        for _, e in self.entries do
            if e.p == order[i] and inPolygon(hullOf(self, e, e.p.x, e.p.y), lx, ly) then
                return e
            end
        end
    end
    for _, kind in { "wall", "rug" } do
        for i = #self.entries, 1, -1 do
            local e = self.entries[i]
            if e.p.kind == kind and inPolygon(hullOf(self, e, e.p.x, e.p.y), lx, ly) then
                return e
            end
        end
    end
    return nil
end

local TOOL_W, TOOL_H = 168, 56

local function overToolbar(self: Room, lx: number, ly: number): boolean
    return self.selected ~= nil and not self.dragging
        and lx >= self.toolX and lx <= self.toolX + TOOL_W
        and ly >= self.toolY and ly <= self.toolY + TOOL_H
end

-- ---- lifecycle ------------------------------------------------------------

local function init(self: Room, context: Context): boolean
    local vm = context:viewModel()
    if vm == nil then
        return true
    end
    self.context = context
    self.vm = vm
    self.arts = {
        sofa = self.sofa, floor_lamp = self.floorLamp, tv_unit = self.tvUnit,
        armchair = self.armchair, bed = self.bed, coffee_table = self.coffeeTable,
        fridge = self.fridge, bookshelf = self.bookshelf, wardrobe = self.wardrobe,
        potted_plant = self.pottedPlant, rug = self.rug, ac_unit = self.acUnit,
        window = self.window, picture = self.picture, wall_lamp = self.wallLamp,
        ceiling_fan = self.ceilingFan,
    }

    local shellVm = Data.Shell.new()
    self.shellVm = shellVm
    self.shellInst = self.shell:instance(shellVm)
    local toolVm = Data.Toolbar.new()
    self.toolVm = toolVm
    self.toolInst = self.toolbar:instance(toolVm)
    -- the part number each rendered layer carries (items/*.rml)
    PART = self.sofa:propertyKey("part")

    local function wake()
        local c = self.context
        if c then c:markNeedsUpdate() end
    end

    -- the toolbar's buttons
    toolVm.rotate:addListener(function() rotateSelected(self); wake() end)
    toolVm.remove:addListener(function() deleteSelected(self); wake() end)
    toolVm.paint:addListener(function()
        local open = vm:getBoolean("paletteOpen")
        if open then open.value = true end
        local sel = self.selected
        local target = vm:getNumber("paintTarget")
        if sel and target then
            local label = sel.def.partLabels[math.floor(target.value) + 1] or "part"
            setString(self, "status", "Pick a color for the " .. string.lower(label))
        end
        wake()
    end)

    -- the UI around the playfield
    local add = vm:getString("addItem")
    if add then
        add:addListener(function()
            if add.value ~= "" then
                addFromCatalog(self, add.value)
                add.value = ""
            end
            wake()
        end)
    end
    local rot = vm:getTrigger("rotateSel")
    if rot then rot:addListener(function() rotateSelected(self); wake() end) end
    local del = vm:getTrigger("deleteSel")
    if del then del:addListener(function() deleteSelected(self); wake() end) end
    local swatch = vm:getColor("paint")
    if swatch then
        swatch:addListener(function()
            -- a swatch writes its color here; clear it so the same swatch
            -- clicked again is a change again
            if Color.alpha(swatch.value) ~= 0 then
                paint(self, swatch.value)
                swatch.value = 0x00000000
            end
            wake()
        end)
    end

    local undoT = vm:getTrigger("undo")
    if undoT then undoT:addListener(function() undo(self); wake() end) end
    local clearT = vm:getTrigger("clear")
    if clearT then
        clearT:addListener(function()
            for _, e in self.entries do
                local ax, ay = anchor(e.p.kind, e.p.w, e.p.d, e.p.x, e.p.y, e.p.rot)
                local lx, ly = toLocal(self, ax, ay, 0.4)
                puffAt(self, lx, ly)
            end
            clearAll(self)
            setString(self, "status", "Room cleared. Undo brings it back.")
            wake()
        end)
    end
    local target = vm:getNumber("paintTarget")
    if target then
        target:addListener(function()
            -- painting the walls or floor puts down whatever was selected
            if target.value >= 10 and self.selected then select(self, nil) end
            wake()
        end)
    end
    -- a design handed in by the page (saved, or from a share link)
    local load = vm:getString("load")
    local function loadDesign(): boolean
        if load == nil or load.value == "" then return false end
        local d = Design.decode(load.value)
        load.value = ""
        if d == nil then
            setString(self, "status", "That design link is broken")
            return false
        end
        restore(self, d)
        self.undoStack = {}
        self.committed = Design.encode(snapshot(self))
        setString(self, "design", self.committed)
        return true
    end
    if load then load:addListener(function() loadDesign(); wake() end) end
    if loadDesign() then return true end

    -- a starter room
    -- a starter room: the TV against the right wall facing out, the sofa
    -- facing it, the lamp in the back corner
    addEntry(self, "rug", 1, 2, 0, nil)
    addEntry(self, "tv_unit", 2, 5, 0, nil)
    addEntry(self, "sofa", 1, 1, 2, nil)
    addEntry(self, "floor_lamp", 0, 5, 0, nil)
    addEntry(self, "potted_plant", 5, 5, 0, nil)
    addEntry(self, "window", 2, 0, 0, nil)
    addEntry(self, "picture", 3, 0, 1, nil)
    return true
end

local function resize(self: Room, size: Vector, scale: number)
    self.size = size
    local w = STAGE_X1 - STAGE_X0
    local h = STAGE_Y1 - STAGE_Y0
    local s = math.min(size.x / w, size.y / h)
    self.scale = if s > 0 then s else 1
    self.ox = (size.x - w * self.scale) / 2 - STAGE_X0 * self.scale
    self.oy = (size.y - h * self.scale) / 2 - STAGE_Y0 * self.scale
end

local function easeTo(cur: number, want: number, rate: number, dt: number): number
    return cur + (want - cur) * math.min(1, dt * rate)
end

local function advance(self: Room, seconds: number): boolean
    local dt = math.min(seconds, 1 / 30)
    self.time += dt
    local vm = self.vm
    if vm == nil then
        return true
    end

    -- day and night
    local nightP = vm:getBoolean("night")
    local want = if nightP and nightP.value then 1 else 0
    self.night = easeTo(self.night, want, 3.2, dt)
    setColor(self, "bg", Color.lerp(DAY_BG, NIGHT_BG, self.night))
    setNumber(self, "nightT", math.floor(self.night * 100 + 0.5) / 100)

    -- the shell follows the room colors
    local sv = self.shellVm
    if sv then
        local wc = vm:getColor("wallColor")
        local fc = vm:getColor("floorColor")
        local pt = vm:getNumber("pattern")
        if wc and sv.wall.value ~= wc.value then sv.wall.value = wc.value end
        if fc and sv.floor.value ~= fc.value then sv.floor.value = fc.value end
        if pt and sv.pattern.value ~= pt.value then sv.pattern.value = pt.value end
    end
    local si = self.shellInst
    if si then si:advance(dt) end

    for _, e in self.entries do
        local p = e.p
        local dragged = self.dragging and self.pressed == e
        if not dragged then e.showRot = p.rot end
        if p.kind == "wall" then
            -- wall items slide along their wall; dx is the place along it
            local along = if dragged then self.ghostX else p.x
            e.dx = easeTo(e.dx, along, 18, dt)
            e.dy = 0
        elseif dragged then
            e.dx = easeTo(e.dx, self.pointerTX - self.grabX, 30, dt)
            e.dy = easeTo(e.dy, self.pointerTY - self.grabY, 30, dt)
        else
            e.dx = easeTo(e.dx, p.x, 16, dt)
            e.dy = easeTo(e.dy, p.y, 16, dt)
        end
        local liftWant = if dragged then 1 elseif self.hovered == e then 0.35 else 0
        e.lift = easeTo(e.lift, liftWant, 14, dt)
        e.spawn = math.min(1, e.spawn + dt * 3.5)
        e.squash = math.max(0, e.squash - dt * 2.6)
        e.shake = math.max(0, e.shake - dt * 3)
        if e.turn > 0 then
            local before = e.turn
            e.turn = math.max(0, e.turn - dt * 4.5)
            if before > 0.5 and e.turn <= 0.5 then
                e.vm.rot.value = frameFor(p.kind, e.turnTo)
            end
            if e.turn == 0 then e.squash = 0.7 end
        end
        -- a ceiling fan spins up and down; its frames are 15 degrees apart
        if p.kind == "ceiling" and e.def.frames > 1 then
            e.spin = easeTo(e.spin, if e.spinOn then 1 else 0, 1.8, dt)
            e.spinT = (e.spinT + dt * 26 * e.spin) % e.def.frames
            local f = math.floor(e.spinT)
            if e.vm.rot.value ~= f then e.vm.rot.value = f end
        end
        -- glow: the lamp's bulb and the TV's screen light up at night
        local glowDay = e.def.defaults.glow
        local glowNight = e.def.glowOn
        if glowDay and glowNight then
            local flicker = if e.p.id == "tv_unit"
                then 0.88 + 0.12 * math.sin(self.time * 23) * math.sin(self.time * 7.3)
                else 1
            local base = e.colors.glow or glowDay
            local lit = Color.lerp(base, glowNight, self.night * flicker)
            if e.vm.glow.value ~= lit then e.vm.glow.value = lit end
        end
        e.inst:advance(dt)
    end

    -- puffs
    local keep: { Puff } = {}
    for _, f in self.puffs do
        f.life -= dt
        if f.life > 0 then
            f.x += f.vx * dt
            f.y += f.vy * dt
            f.vx *= 1 - 3 * dt
            f.vy *= 1 - 3 * dt
            table.insert(keep, f)
        end
    end
    self.puffs = keep

    local ti = self.toolInst
    if ti then ti:advance(dt) end
    commit(self)
    syncUi(self)
    return true
end

-- ---- drawing --------------------------------------------------------------

local function modulation(self: Room): Color
    return Color.lerp(Color.rgb(255, 255, 255), NIGHT_TINT, self.night)
end

-- Draw one item instance with its origin at tile (x, y) at rotation `rot`,
-- lifted by its `lift` and tinted `tint`; the glow layer skips the night tint.
local function drawItem(self: Room, renderer: Renderer, e: Entry, x: number, y: number,
                        rot: number, tint: Color, opacity: number)
    local ax, ay = anchor(e.p.kind, e.p.w, e.p.d, x, y, rot)
    local lx, ly = toLocal(self, ax, ay, e.lift * 0.35)
    local s = self.scale
    -- squash on landing, narrow mid-turn, wiggle when a turn is refused
    local sq = math.sin(e.squash * math.pi * 2.5) * e.squash * 0.12
    local turnSx = if e.turn > 0 then math.abs(e.turn - 0.5) * 2 * 0.8 + 0.2 else 1
    local pop = 1 - (1 - e.spawn) ^ 3
    local sx = s * (1 + sq) * turnSx * pop
    local sy = s * (1 - sq) * pop
    local wig = math.sin(e.shake * math.pi * 6) * e.shake * 6
    renderer:save()
    renderer:transform(Mat2D.withTranslation(lx + wig, ly))
    renderer:transform(Mat2D.withScale(sx, sy))
    renderer:transform(Mat2D.withTranslation(-e.def.pivotX, -e.def.pivotY))
    if opacity < 1 then renderer:modulateOpacity(opacity) end
    Layers.draw(e.inst, e.vm, renderer, PART, tint, if e.def.litShade then self.night else 0)
    renderer:restore()
end

local function polygon(self: Room, pts: { { number } }): Path
    local path = Path.new()
    for i, q in pts do
        local x, y = toLocal(self, q[1], q[2], q[3])
        if i == 1 then path:moveTo(Vector.xy(x, y)) else path:lineTo(Vector.xy(x, y)) end
    end
    path:close()
    return path
end

local function floorDiamond(self: Room, x: number, y: number, w: number, d: number): Path
    return polygon(self, { { x, y, 0 }, { x + w, y, 0 }, { x + w, y + d, 0 }, { x, y + d, 0 } })
end

-- A panel on a wall: `along` the wall from its start, `w` wide, z0..z1 high.
local function wallRect(self: Room, wall: number, along: number, w: number,
                        z0: number, z1: number): Path
    if wall == 1 then
        return polygon(self, { { along, Grid.N, z0 }, { along + w, Grid.N, z0 },
                               { along + w, Grid.N, z1 }, { along, Grid.N, z1 } })
    end
    return polygon(self, { { 0, along, z0 }, { 0, along + w, z0 },
                           { 0, along + w, z1 }, { 0, along, z1 } })
end

-- Where an item stands, as a shape: its floor diamond, or its panel on the wall.
local function footprintPath(self: Room, e: Entry, x: number, y: number, rot: number,
                             pad: number): Path
    local p = e.p
    if p.kind == "wall" then
        return wallRect(self, rot, x - pad, p.w + pad * 2, e.def.base - pad, e.def.height + pad)
    end
    local w, d = Grid.size(p.kind, p.w, p.d, rot)
    return floorDiamond(self, x - pad, y - pad, w + pad * 2, d + pad * 2)
end

-- The room's inside as the camera sees it: the floor and both back walls.
local WALL_H = 3
local function roomSilhouette(self: Room): Path
    local N = Grid.N
    return polygon(self, { { 0, 0, 0 }, { 0, 0, WALL_H }, { 0, N, WALL_H }, { N, N, WALL_H },
                           { N, N, 0 }, { N, 0, 0 } })
end

local function oval(cx: number, cy: number, rx: number, ry: number): Path
    local k = 0.5523
    local path = Path.new()
    path:moveTo(Vector.xy(cx - rx, cy))
    path:cubicTo(Vector.xy(cx - rx, cy - ry * k), Vector.xy(cx - rx * k, cy - ry), Vector.xy(cx, cy - ry))
    path:cubicTo(Vector.xy(cx + rx * k, cy - ry), Vector.xy(cx + rx, cy - ry * k), Vector.xy(cx + rx, cy))
    path:cubicTo(Vector.xy(cx + rx, cy + ry * k), Vector.xy(cx + rx * k, cy + ry), Vector.xy(cx, cy + ry))
    path:cubicTo(Vector.xy(cx - rx * k, cy + ry), Vector.xy(cx - rx, cy + ry * k), Vector.xy(cx - rx, cy))
    path:close()
    return path
end

-- At night every light throws a warm pool on the floor and a halo round
-- itself, both clipped to the room.
local function drawLights(self: Room, renderer: Renderer)
    if self.night < 0.02 then return end
    local floor = floorDiamond(self, 0, 0, Grid.N, Grid.N)
    local inside = roomSilhouette(self)
    for _, e in self.entries do
        local light = e.def.light
        if light then
            local ax, ay = anchor(e.p.kind, e.p.w, e.p.d, e.dx, e.dy, e.showRot)
            if e.p.kind == "wall" then
                -- out from the wall it hangs on
                if e.showRot == 1 then ay -= light.out else ax += light.out end
            end
            local lift = e.lift * 0.35
            if light.pool > 0 then
                local fx, fy = toLocal(self, ax, ay, 0)
                local r = light.pool * self.scale
                renderer:save()
                renderer:clipPath(floor)
                renderer:drawPath(oval(fx, fy, r, r * 0.5), Paint.with({
                    blendMode = 'screen',
                    gradient = Gradient.radial(Vector.xy(fx, fy), r, {
                        { position = 0, color = Color.rgba(255, 214, 140, math.floor(120 * self.night)) },
                        { position = 1, color = Color.rgba(255, 214, 140, 0) },
                    }),
                }))
                renderer:restore()
            end
            if light.halo > 0 then
                local hx, hy = toLocal(self, ax, ay, light.z + lift)
                local hr = light.halo * self.scale
                renderer:save()
                renderer:clipPath(inside)
                renderer:drawPath(oval(hx, hy, hr, hr), Paint.with({
                    blendMode = 'screen',
                    gradient = Gradient.radial(Vector.xy(hx, hy), hr, {
                        { position = 0, color = Color.rgba(255, 226, 160, math.floor(150 * self.night)) },
                        { position = 1, color = Color.rgba(255, 226, 160, 0) },
                    }),
                }))
                renderer:restore()
            end
        end
    end
end

local GOOD_FILL = Color.rgba(96, 200, 120, 110)
local GOOD_EDGE = Color.rgba(70, 170, 95, 230)
local BAD_FILL = Color.rgba(230, 90, 80, 110)
local BAD_EDGE = Color.rgba(210, 60, 55, 230)

local function draw(self: Room, renderer: Renderer)
    local tint = modulation(self)
    local dragged: Entry? = if self.dragging then self.pressed else nil
    local vm = self.vm
    local exp = if vm then vm:getBoolean("exporting") else nil
    local exporting = exp ~= nil and exp.value

    -- the room
    local si = self.shellInst
    if si then
        renderer:save()
        renderer:transform(Mat2D.withTranslation(self.ox, self.oy))
        renderer:transform(Mat2D.withScale(self.scale, self.scale))
        renderer:transform(Mat2D.withTranslation(-SHELL_X, -SHELL_Y))
        local sv = self.shellVm
        if sv then Layers.drawShell(si, sv, renderer, PART, tint) else si:draw(renderer) end
        renderer:restore()
    end

    -- the selection outline goes under what it outlines
    local sel = if exporting then nil else self.selected
    local function outline(e: Entry)
        local path = footprintPath(self, e, e.dx, e.dy, e.showRot, 0.06)
        local pulse = 0.65 + 0.35 * math.sin(self.time * 5)
        renderer:drawPath(path, Paint.with({ color = Color.rgba(255, 255, 255, math.floor(70 * pulse)) }))
        renderer:drawPath(path, Paint.with({ style = 'stroke', thickness = 3, join = 'round',
            color = Color.rgba(47, 143, 138, math.floor(255 * pulse)) }))
    end
    local flatSel = sel ~= nil and sel ~= dragged and (sel.p.kind == "wall" or sel.p.kind == "rug")
    if flatSel and sel then outline(sel) end

    -- things on the walls, then rugs: everything standing is in front of them
    for _, kind in { "wall", "rug" } do
        for _, e in self.entries do
            if e.p.kind == kind and e ~= dragged then
                drawItem(self, renderer, e, e.dx, e.dy, e.showRot, tint, 1)
            end
        end
    end

    -- the grid and the landing spot while dragging
    if dragged then
        local e = dragged :: Entry
        if e.p.kind ~= "wall" then
            local grid = Path.new()
            for i = 0, Grid.N do
                local ax, ay = toLocal(self, i, 0, 0)
                local bx, by = toLocal(self, i, Grid.N, 0)
                grid:moveTo(Vector.xy(ax, ay)); grid:lineTo(Vector.xy(bx, by))
                local cx, cy = toLocal(self, 0, i, 0)
                local dx, dy = toLocal(self, Grid.N, i, 0)
                grid:moveTo(Vector.xy(cx, cy)); grid:lineTo(Vector.xy(dx, dy))
            end
            renderer:drawPath(grid, Paint.with({ style = 'stroke', thickness = 1.2,
                color = Color.rgba(255, 255, 255, 110) }))
        end
        local spot = footprintPath(self, e, self.ghostX, self.ghostY, self.ghostRot, 0)
        local ok = self.ghostOk
        renderer:drawPath(spot, Paint.with({ color = if ok then GOOD_FILL else BAD_FILL }))
        renderer:drawPath(spot, Paint.with({ style = 'stroke', thickness = 2.5,
            color = if ok then GOOD_EDGE else BAD_EDGE }))
    end

    -- a standing thing's outline, on the floor under it
    if sel and sel ~= dragged and not flatSel then outline(sel) end

    drawLights(self, renderer)

    -- standing and hanging things, back to front
    for _, p in Grid.depthOrder(self.room) do
        for _, e in self.entries do
            if e.p == p and e ~= dragged then
                drawItem(self, renderer, e, e.dx, e.dy, e.showRot, tint, 1)
            end
        end
    end
    -- a dragged item draws last, above everything it passes over, with a
    -- ghost where it would land, tinted by whether it may
    if dragged then
        local e = dragged :: Entry
        local ghostTint = if self.ghostOk then Color.rgb(150, 235, 165) else Color.rgb(245, 140, 130)
        local savedLift = e.lift
        e.lift = 0
        drawItem(self, renderer, e, self.ghostX, self.ghostY, self.ghostRot, ghostTint, 0.45)
        e.lift = savedLift
        drawItem(self, renderer, e, e.dx, e.dy, e.showRot, tint, 1)
    end

    -- puffs from deleted things
    for _, f in self.puffs do
        local r = f.size * (1.4 - f.life) * self.scale * 1.4
        renderer:drawPath(oval(f.x, f.y, r, r),
            Paint.with({ color = Color.rgba(255, 255, 255, math.floor(200 * math.min(1, f.life * 2))) }))
    end

    -- the floating toolbar over the selection
    local ti = self.toolInst
    if sel and ti and not self.dragging then
        local ax, ay = anchor(sel.p.kind, sel.p.w, sel.p.d, sel.dx, sel.dy, sel.showRot)
        local tx, ty = toLocal(self, ax, ay, sel.def.height + 0.25)
        self.toolX = tx - TOOL_W / 2
        self.toolY = math.max(8, ty - TOOL_H - 10)
        renderer:save()
        renderer:transform(Mat2D.withTranslation(self.toolX, self.toolY))
        ti:draw(renderer)
        renderer:restore()
    end
end

-- ---- pointer --------------------------------------------------------------

local function inside(self: Room, v: Vector): boolean
    return v.x >= 0 and v.y >= 0 and v.x <= self.size.x and v.y <= self.size.y
end

-- A point on the back walls under the pointer: which wall, and how far along
-- it. Left of the back corner is wall 0 (x = 0), right of it wall 1 (y = N).
local function toWall(self: Room, lx: number): (number, number)
    local t = (lx - self.ox) / self.scale / 70.7107     -- x + y
    if t >= Grid.N then
        return 1, t - Grid.N
    end
    return 0, t
end

local function pointerDown(self: Room, event: PointerEvent)
    local pos = event.position
    if not inside(self, pos) then return end
    if overToolbar(self, pos.x, pos.y) then
        local ti = self.toolInst
        if ti then
            ti:pointerDown(PointerEvent.new(event.id, Vector.xy(pos.x - self.toolX, pos.y - self.toolY)))
            self.toolDown = true
        end
        event:hit()
        return
    end
    local e = itemAt(self, pos.x, pos.y)
    self.pressed = e
    self.dragging = false
    self.pressX, self.pressY = pos.x, pos.y
    if e then
        if e.p.kind == "wall" then
            local _, along = toWall(self, pos.x)
            self.grabX, self.grabY = along - e.p.x, 0
        else
            local tx, ty = toFloor(self, pos.x, pos.y)
            self.grabX, self.grabY = tx - e.p.x, ty - e.p.y
            self.pointerTX, self.pointerTY = tx, ty
        end
        self.ghostX, self.ghostY, self.ghostRot, self.ghostOk = e.p.x, e.p.y, e.p.rot, true
    end
    event:hit()
end

local function pointerMove(self: Room, event: PointerEvent)
    local pos = event.position
    if self.toolDown then
        local ti = self.toolInst
        if ti then ti:pointerMove(PointerEvent.new(event.id, Vector.xy(pos.x - self.toolX, pos.y - self.toolY))) end
        event:hit()
        return
    end
    local e = self.pressed
    if e then
        if not self.dragging and math.abs(pos.x - self.pressX) + math.abs(pos.y - self.pressY) > DRAG_START then
            self.dragging = true
            self.hovered = nil
        end
        if self.dragging then
            local p = e.p
            if p.kind == "wall" then
                local wall, along = toWall(self, pos.x)
                local gx = math.clamp(math.floor(along - self.grabX + 0.5), 0, Grid.N - p.w)
                if wall ~= self.ghostRot then
                    -- it jumps to the other wall: show that wall's view
                    e.showRot = wall
                    e.dx = gx
                    e.vm.rot.value = frameFor(p.kind, wall)
                end
                self.ghostX, self.ghostY, self.ghostRot = gx, 0, wall
                self.ghostOk = Grid.fits(self.room, p.kind, p.w, p.d, gx, 0, wall, p.uid)
            else
                local tx, ty = toFloor(self, pos.x, pos.y)
                self.pointerTX, self.pointerTY = tx, ty
                local w, d = Grid.size(p.kind, p.w, p.d, p.rot)
                -- keep the ghost in the room so it always shows where it would go
                local gx = math.clamp(math.floor(tx - self.grabX + 0.5), 0, Grid.N - w)
                local gy = math.clamp(math.floor(ty - self.grabY + 0.5), 0, Grid.N - d)
                self.ghostX, self.ghostY, self.ghostRot = gx, gy, p.rot
                self.ghostOk = Grid.fits(self.room, p.kind, p.w, p.d, gx, gy, p.rot, p.uid)
            end
        end
        event:hit()
        return
    end
    if inside(self, pos) then
        self.hovered = if overToolbar(self, pos.x, pos.y) then nil else itemAt(self, pos.x, pos.y)
    end
end

local function pointerUp(self: Room, event: PointerEvent)
    local pos = event.position
    if self.toolDown then
        local ti = self.toolInst
        if ti then ti:pointerUp(PointerEvent.new(event.id, Vector.xy(pos.x - self.toolX, pos.y - self.toolY))) end
        self.toolDown = false
        event:hit()
        return
    end
    local e = self.pressed
    if e and self.dragging then
        local p = e.p
        if self.ghostOk then
            p.x, p.y, p.rot = self.ghostX, self.ghostY, self.ghostRot
            e.squash = 1
            setString(self, "status", "")
        else
            -- an invalid drop goes back where it came from
            setString(self, "status", "That spot is taken")
            if p.kind == "wall" then
                e.showRot = p.rot
                e.dx = p.x
            end
        end
        e.vm.rot.value = frameFor(p.kind, p.rot)
        select(self, e)
        event:hit()
    elseif e then
        select(self, e)
        event:hit()
    elseif inside(self, pos) then
        select(self, nil)
        local vm = self.vm
        local target = if vm then vm:getNumber("paintTarget") else nil
        if target and target.value >= 10 then target.value = 0 end
    end
    self.pressed = nil
    self.dragging = false
end

local function pointerExit(self: Room, event: PointerEvent)
    self.hovered = nil
end

return function(context: Context): Layout<Room>
    return {
        shell = late(), toolbar = late(),
        sofa = late(), floorLamp = late(), tvUnit = late(), armchair = late(), bed = late(),
        coffeeTable = late(), fridge = late(), bookshelf = late(), wardrobe = late(),
        pottedPlant = late(), rug = late(), acUnit = late(), window = late(), picture = late(),
        wallLamp = late(), ceilingFan = late(),
        arts = {},
        context = nil, vm = nil, shellVm = nil, shellInst = nil, toolVm = nil, toolInst = nil,
        room = Grid.newRoom(),
        entries = {},
        nextUid = 0,
        size = Vector.xy(1, 1),
        scale = 1, ox = 0, oy = 0, time = 0, night = 0,
        puffs = {},
        committed = "", undoStack = {},
        pressed = nil, dragging = false, pressX = 0, pressY = 0, grabX = 0, grabY = 0,
        pointerTX = 0, pointerTY = 0, ghostX = 0, ghostY = 0, ghostOk = true, ghostRot = 0,
        hovered = nil, selected = nil, toolX = 0, toolY = 0, toolDown = false,
        init = init, resize = resize, advance = advance, draw = draw,
        pointerDown = pointerDown, pointerMove = pointerMove, pointerUp = pointerUp,
        pointerExit = pointerExit,
    }
end
