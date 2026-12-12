--!strict
-- The catalog: a row of tabs (Living, Bedroom, Kitchen, Decor, Wall) and a
-- grid of cards, each a live preview of the item's own artboard. A click on
-- a card writes the item's id to the Room view model's `addItem`, which the
-- playfield (game/room.luau) picks up and places.
--
-- The grid fits as many columns as the width allows and scrolls when the
-- tab holds more rows than fit (drag or wheel).

local Catalog = require('game/catalog')
local Layers = require('game/layers')

type Def = Catalog.Def

local TAB_H = 34
local GAP = 8
local CARD_MIN = 92        -- the narrowest a card may get before a column drops
local LABEL_H = 22

local TEAL = Color.rgb(47, 143, 138)
local TAB_BG = Color.rgb(243, 238, 230)
local CARD_BG = Color.rgb(247, 243, 236)
local CARD_HOVER = Color.rgb(233, 244, 242)
local INK = Color.rgb(43, 47, 54)
local WHITE = Color.rgb(255, 255, 255)

type Card = { id: string, def: Def, inst: Artboard<Data.Item>, vm: Data.Item, label: Text }

type Panel = {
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

    vm: ViewModel?,
    partKey: PropertyKey?,      -- the `part` number on each rendered layer
    tabs: { { name: string, label: Text, cards: { Card } } },
    tab: number,
    size: Vector,
    scroll: number,
    hoverTab: number,
    hoverCard: Card?,
    pressX: number,
    pressY: number,
    pressScroll: number,
    pressed: boolean,
    dragged: boolean,
    flash: number,
    flashCard: Card?,
}

-- ---- geometry ----------------------------------------------------------------

-- Draw a label centred on x, its top at y.
local function drawCentred(renderer: Renderer, t: Text, x: number, y: number, color: Color)
    local mn, mx = t:bounds()
    renderer:save()
    renderer:transform(Mat2D.withTranslation(x - (mn.x + mx.x) / 2, y - mn.y))
    t:draw(renderer, Paint.with({ color = color }))
    renderer:restore()
end

local function roundRect(x: number, y: number, w: number, h: number, r: number): Path
    local k = 0.5523 * r
    local p = Path.new()
    p:moveTo(Vector.xy(x + r, y))
    p:lineTo(Vector.xy(x + w - r, y))
    p:cubicTo(Vector.xy(x + w - r + k, y), Vector.xy(x + w, y + r - k), Vector.xy(x + w, y + r))
    p:lineTo(Vector.xy(x + w, y + h - r))
    p:cubicTo(Vector.xy(x + w, y + h - r + k), Vector.xy(x + w - r + k, y + h), Vector.xy(x + w - r, y + h))
    p:lineTo(Vector.xy(x + r, y + h))
    p:cubicTo(Vector.xy(x + r - k, y + h), Vector.xy(x, y + h - r + k), Vector.xy(x, y + h - r))
    p:lineTo(Vector.xy(x, y + r))
    p:cubicTo(Vector.xy(x, y + r - k), Vector.xy(x + r - k, y), Vector.xy(x + r, y))
    p:close()
    return p
end

type Grid = { cols: number, cw: number, ch: number, top: number, rows: number, height: number }

local function grid(self: Panel): Grid
    local w = self.size.x
    local cols = math.max(2, math.floor((w + GAP) / (CARD_MIN + GAP)))
    local cw = (w - (cols - 1) * GAP) / cols
    local ch = math.floor(cw * 0.8) + LABEL_H
    local n = #self.tabs[self.tab].cards
    local rows = math.ceil(n / cols)
    local top = TAB_H + 12
    return { cols = cols, cw = cw, ch = ch, top = top, rows = rows,
             height = rows * ch + math.max(0, rows - 1) * GAP }
end

local function maxScroll(self: Panel): number
    local g = grid(self)
    return math.max(0, g.height - (self.size.y - g.top))
end

-- Tab widths: each label's own width, plus an equal share of what is left, so
-- a long label like "Bedroom" never spills out of its pill.
local function tabLayout(self: Panel): ({ number }, { number })
    local n = #self.tabs
    local widths: { number } = {}
    local total = 0
    for i, tab in self.tabs do
        local mn, mx = tab.label:bounds()
        widths[i] = mx.x - mn.x
        total += widths[i]
    end
    local extra = math.max(0, (self.size.x - GAP * (n - 1) - total) / n)
    local xs: { number } = {}
    local x = 0
    for i = 1, n do
        xs[i] = x
        widths[i] += extra
        x += widths[i] + GAP
    end
    return xs, widths
end

local function tabAt(self: Panel, x: number, y: number): number
    if y < 0 or y > TAB_H then return 0 end
    local xs, ws = tabLayout(self)
    for i = 1, #xs do
        if x >= xs[i] and x <= xs[i] + ws[i] then return i end
    end
    return 0
end

local function cardAt(self: Panel, x: number, y: number): Card?
    local g = grid(self)
    if y < g.top then return nil end
    local cy = y - g.top + self.scroll
    local col = math.floor(x / (g.cw + GAP))
    local row = math.floor(cy / (g.ch + GAP))
    if col < 0 or col >= g.cols or row < 0 then return nil end
    -- in the gutter between cards is no card
    if x - col * (g.cw + GAP) > g.cw or cy - row * (g.ch + GAP) > g.ch then return nil end
    return self.tabs[self.tab].cards[row * g.cols + col + 1]
end

-- ---- lifecycle -----------------------------------------------------------------

local function init(self: Panel, context: Context): boolean
    self.vm = context:viewModel()
    self.partKey = self.sofa:propertyKey("part")
    local font = context:font('Montserrat')
    local bold = if font then font:withOptions({ wght = 650 }) else nil
    local arts: { [string]: Artboard<Data.Item> } = {
        sofa = self.sofa, floor_lamp = self.floorLamp, tv_unit = self.tvUnit,
        armchair = self.armchair, bed = self.bed, coffee_table = self.coffeeTable,
        fridge = self.fridge, bookshelf = self.bookshelf, wardrobe = self.wardrobe,
        potted_plant = self.pottedPlant, rug = self.rug, ac_unit = self.acUnit,
        window = self.window, picture = self.picture, wall_lamp = self.wallLamp,
        ceiling_fan = self.ceilingFan,
    }
    local function label(s: string, size: number): Text
        local t = Text.new()
        if bold then
            t:append(s, { font = bold, size = size })
        end
        t.origin = 'top'
        return t
    end
    self.tabs = {}
    for _, name in Catalog.TABS do
        local cards: { Card } = {}
        table.insert(self.tabs, { name = name, label = label(name, 12), cards = cards })
    end
    for _, id in Catalog.ORDER do
        local def = Catalog.get(id)
        local art = arts[id]
        if def and art then
            local vm = Data.Item.new()
            for part, c in def.defaults do
                if part == "body" then vm.body.value = c
                elseif part == "accent" then vm.accent.value = c
                elseif part == "detail" then vm.detail.value = c
                elseif part == "glow" then vm.glow.value = c end
            end
            vm.rot.value = 0
            local inst = art:instance(vm)
            inst:advance(0)
            for _, tab in self.tabs do
                if tab.name == def.category then
                    table.insert(tab.cards, { id = id, def = def, inst = inst, vm = vm, label = label(def.name, 11) })
                end
            end
        end
    end
    return true
end

local function resize(self: Panel, size: Vector, scale: number)
    self.size = size
    self.scroll = math.clamp(self.scroll, 0, maxScroll(self))
end

local function advance(self: Panel, seconds: number): boolean
    self.flash = math.max(0, self.flash - seconds * 3)
    return true
end

local function draw(self: Panel, renderer: Renderer)
    local w = self.size.x
    if w <= 0 or #self.tabs == 0 then return end

    -- tabs
    local xs, ws = tabLayout(self)
    for i, tab in self.tabs do
        local x, tw = xs[i], ws[i]
        local active = i == self.tab
        local bg = if active then TEAL elseif i == self.hoverTab then CARD_HOVER else TAB_BG
        renderer:drawPath(roundRect(x, 0, tw, TAB_H, 12), Paint.with({ color = bg }))
        drawCentred(renderer, tab.label, x + tw / 2, TAB_H / 2 - 7, if active then WHITE else INK)
    end

    -- cards, clipped to the panel below the tabs
    local g = grid(self)
    renderer:save()
    renderer:clipPath(roundRect(0, g.top, w, math.max(0, self.size.y - g.top), 1))
    for i, card in self.tabs[self.tab].cards do
        local col = (i - 1) % g.cols
        local row = math.floor((i - 1) / g.cols)
        local x = col * (g.cw + GAP)
        local y = g.top + row * (g.ch + GAP) - self.scroll
        local hot = self.hoverCard == card
        renderer:drawPath(roundRect(x, y, g.cw, g.ch, 14),
            Paint.with({ color = if hot then CARD_HOVER else CARD_BG }))
        if self.flashCard == card and self.flash > 0 then
            renderer:drawPath(roundRect(x, y, g.cw, g.ch, 14), Paint.with({
                style = 'stroke', thickness = 2.5,
                color = Color.rgba(47, 143, 138, math.floor(255 * self.flash)) }))
        end
        -- the preview, fitted into the card above its name
        local def = card.def
        local bx, by = x + 8, y + 6
        local bw, bh = g.cw - 16, g.ch - LABEL_H - 8
        local s = math.min(bw / def.canvasW, bh / def.canvasH, 0.62)
        local lift = if hot then -3 else 0
        renderer:save()
        renderer:transform(Mat2D.withTranslation(bx + (bw - def.canvasW * s) / 2,
                                                  by + (bh - def.canvasH * s) / 2 + lift))
        renderer:transform(Mat2D.withScale(s, s))
        Layers.draw(card.inst, card.vm, renderer, self.partKey, WHITE)
        renderer:restore()
        drawCentred(renderer, card.label, x + g.cw / 2, y + g.ch - LABEL_H + 2, INK)
    end
    renderer:restore()

    -- a scroll hint when there is more below
    local ms = maxScroll(self)
    if ms > 0 then
        local trackH = self.size.y - g.top
        local barH = math.max(24, trackH * trackH / (trackH + ms))
        local barY = g.top + (trackH - barH) * (self.scroll / ms)
        renderer:drawPath(roundRect(w - 4, barY, 3, barH, 1.5),
            Paint.with({ color = Color.rgba(43, 47, 54, 60) }))
    end
end

-- ---- pointer ---------------------------------------------------------------------

local function inside(self: Panel, v: Vector): boolean
    return v.x >= 0 and v.y >= 0 and v.x <= self.size.x and v.y <= self.size.y
end

local function pointerDown(self: Panel, event: PointerEvent)
    local pos = event.position
    if not inside(self, pos) then return end
    self.pressed = true
    self.dragged = false
    self.pressX, self.pressY, self.pressScroll = pos.x, pos.y, self.scroll
    event:hit()
end

local function pointerMove(self: Panel, event: PointerEvent)
    local pos = event.position
    if self.pressed then
        if not self.dragged and math.abs(pos.y - self.pressY) > 6 and self.pressY > TAB_H then
            self.dragged = true
            self.hoverCard = nil
        end
        if self.dragged then
            self.scroll = math.clamp(self.pressScroll - (pos.y - self.pressY), 0, maxScroll(self))
        end
        event:hit()
        return
    end
    if inside(self, pos) then
        self.hoverTab = tabAt(self, pos.x, pos.y)
        self.hoverCard = cardAt(self, pos.x, pos.y)
    else
        self.hoverTab = 0
        self.hoverCard = nil
    end
end

local function pointerUp(self: Panel, event: PointerEvent)
    local pos = event.position
    if not self.pressed then return end
    self.pressed = false
    if self.dragged or not inside(self, pos) then return end
    local t = tabAt(self, pos.x, pos.y)
    if t > 0 then
        self.tab = t
        self.scroll = 0
        self.hoverCard = nil
    else
        local card = cardAt(self, pos.x, pos.y)
        local vm = self.vm
        local add = if vm then vm:getString("addItem") else nil
        if card and add then
            add.value = card.id
            self.flash = 1
            self.flashCard = card
        end
    end
    event:hit()
end

local function pointerExit(self: Panel, event: PointerEvent)
    self.hoverTab = 0
    self.hoverCard = nil
end

local function pointerScroll(self: Panel, event: ScrollEvent)
    -- a negative y reveals what is below
    self.scroll = math.clamp(self.scroll - event.delta.y, 0, maxScroll(self))
end

return function(context: Context): Layout<Panel>
    return {
        sofa = late(), floorLamp = late(), tvUnit = late(), armchair = late(), bed = late(),
        coffeeTable = late(), fridge = late(), bookshelf = late(), wardrobe = late(),
        pottedPlant = late(), rug = late(), acUnit = late(), window = late(), picture = late(),
        wallLamp = late(), ceilingFan = late(),
        vm = nil, partKey = nil, tabs = {}, tab = 1, size = Vector.xy(0, 0), scroll = 0,
        hoverTab = 0, hoverCard = nil, pressX = 0, pressY = 0, pressScroll = 0,
        pressed = false, dragged = false, flash = 0, flashCard = nil,
        init = init, resize = resize, advance = advance, draw = draw,
        pointerDown = pointerDown, pointerMove = pointerMove, pointerUp = pointerUp,
        pointerExit = pointerExit, pointerScroll = pointerScroll,
    }
end
