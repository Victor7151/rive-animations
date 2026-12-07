--!strict
-- Armory: the KV-7 Tempest inspect and loadout screen.
--
-- Draws the weapon (rifle.glb, built by tools/build_rifle.py) in a GPU canvas
-- with armory.wgsl, and owns the loadout: which part sits in each slot, the
-- finish, the stats they add up to, rarity and power. Everything else on the
-- screen is markup bound to the `Loadout` view model.
--
--   in  (written by listeners or a host):
--       sight, barrel, mag, stock (0..2), skin (0..3)
--       hover    0 none, or slot * 10 + option + 1 while an option is hovered:
--                the stat bars preview what that option would change
--       focus    0 whole weapon, 1..4 frame a slot (the script also sets it)
--       inspect  0 loadout, 1 full-screen inspect (panel slides away)
--       equip    trigger
--   out: s1..s6 eased stat values 0..100, p1..p6 preview values, n1..n6
--        the smaller of the two (for the delta bars), val1..val6, up1..up6,
--        down1..down6 (texts), powerText, rarity (0..3), rarityText, ammoText,
--        aPanel (eased 1 - inspect), toast (0..1), equipped (trigger)
--
-- Pointer: drag to orbit, wheel to zoom, over the weapon only. Parts dissolve
-- in and out as they change; the camera frames the slot being changed.

local GLTF = require('gltf')

type Mesh = { vbuf: GPUBuffer, ibuf: GPUBuffer, count: number }

type Stats = { number } -- damage, range, stability, handling, mobility, fire rate

type Viewer = {
    context: Context?,
    vm: ViewModel?,
    canvas: GPUCanvas?,
    depth: GPUTexture?,
    depthView: GPUTextureView?,
    pipelines: { [string]: GPUPipeline },
    groups: { [string]: GPUBindGroup },
    ubo: GPUBuffer?,
    paletteBuf: GPUBuffer?,
    mesh: Mesh?,
    model: GLTF.Model?,
    nodeOf: { [string]: number },
    fitted: { number }, -- per node, 0..1
    data: buffer,
    paletteData: buffer,
    width: number,
    height: number,
    pxW: number,
    pxH: number,
    time: number,
    -- loadout
    pick: { number }, -- sight, barrel, mag, stock
    skin: number,
    shown: { number }, -- eased stat values
    power: number,
    -- look
    colors: { number }, -- eased skin and rarity colours, flattened
    scan: number, -- skin scan position, < -5 off
    flash: number,
    toast: number,
    aPanel: number,
    -- camera
    yaw: number,
    pitch: number,
    yawVel: number,
    zoom: number,
    camTarget: Vector,
    camDist: number,
    focus: number,
    focusSeen: number,
    focusTimer: number,
    idle: number,
    dragging: boolean,
    last: Vector,
}

local UBO_SIZE = 208
local PALETTE = 16
local DEPTH: 'depth32float' = 'depth32float'

local MATERIALS: { [string]: number } = {
    Body = 0, Polymer = 1, Metal = 2, Accent = 3, Glow = 4, Lens = 5, Rubber = 6,
}

local LAYOUT: { VertexBufferLayout } = {
    {
        stride = GLTF.STRIDE,
        attributes = {
            { format = 'float32x3', slot = 0, offset = 0 },
            { format = 'float32x3', slot = 1, offset = 12 },
            { format = 'uint8x4', slot = 2, offset = 24 },
            { format = 'float32x4', slot = 3, offset = 28 },
            { format = 'float32', slot = 4, offset = 44 },
            { format = 'float32x2', slot = 5, offset = 48 },
        },
    },
}

local PREMULT: BlendState = {
    srcColor = 'one', dstColor = 'one-minus-src-alpha', colorOp = 'add',
    srcAlpha = 'zero', dstAlpha = 'one', alphaOp = 'add',
}

-- ------------------------------------------------------------------ the data
local BASE: Stats = { 58, 52, 48, 62, 60, 66 }

type Slot = {
    key: string,
    node: string,
    names: { string },
    mods: { Stats },
    slide: Vector, -- where a part comes from as it is fitted
    target: Vector, -- camera focus point
    dist: number,
}

local SLOTS: { Slot } = {
    {
        key = 'sight', node = 'Sight', names = { 'IRON SIGHTS', 'REFLEX', '6X SCOPE' },
        mods = { { 0, 0, 0, 0, 0, 0 }, { 0, 6, 4, -3, 0, 0 }, { 0, 22, 6, -12, -6, 0 } },
        slide = Vector.xyz(0, 0.16, 0), target = Vector.xyz(0.12, 0.13, 0), dist = 1.7,
    },
    {
        key = 'barrel', node = 'Barrel', names = { 'FLASH HIDER', 'SUPPRESSOR', 'COMPENSATOR' },
        mods = { { 0, 0, 0, 0, 0, 0 }, { -4, 8, 6, 0, -4, 0 }, { 4, 0, 14, -5, 0, 0 } },
        slide = Vector.xyz(0.22, 0, 0), target = Vector.xyz(0.72, 0.05, 0), dist = 1.7,
    },
    {
        key = 'mag', node = 'Mag', names = { 'STANDARD 30', 'EXTENDED 45', 'DRUM 75' },
        mods = { { 0, 0, 0, 0, 0, 0 }, { 0, 0, 2, -6, -4, 4 }, { 0, 0, 4, -14, -10, 10 } },
        slide = Vector.xyz(0, -0.2, 0), target = Vector.xyz(0.13, -0.1, 0), dist = 1.8,
    },
    {
        key = 'stock', node = 'Stock', names = { 'FIXED', 'SKELETON', 'HEAVY BRACE' },
        mods = { { 0, 0, 0, 0, 0, 0 }, { 0, 0, -8, 8, 10, 0 }, { 0, 0, 16, -6, -8, 0 } },
        slide = Vector.xyz(-0.22, 0, 0), target = Vector.xyz(-0.3, 0.02, 0), dist = 1.7,
    },
}
local AMMO = { 30, 45, 75 }

-- Finishes: body rgb + metallic, camo tone + amount, accent + veins, glow + intensity.
local SKINS: { { number } } = {
    { 0.30, 0.34, 0.40, 0.45, 0.30, 0.34, 0.40, 0.0, 0.90, 0.38, 0.16, 0.0, 0.25, 0.85, 1.00, 2.2 }, -- Gunmetal
    { 0.60, 0.49, 0.34, 0.15, 0.40, 0.31, 0.20, 1.0, 0.30, 0.33, 0.20, 0.0, 1.00, 0.66, 0.25, 2.0 }, -- Dune
    { 0.80, 0.85, 0.90, 0.10, 0.52, 0.60, 0.70, 1.0, 0.15, 0.62, 0.95, 0.0, 0.55, 0.90, 1.00, 2.4 }, -- Glacier
    { 0.07, 0.065, 0.065, 0.45, 0.07, 0.065, 0.065, 0.0, 1.00, 0.42, 0.08, 1.0, 1.00, 0.45, 0.08, 3.0 }, -- Ember
}
local RARITY_COLORS: { { number } } = {
    { 0.62, 0.67, 0.72 }, { 0.22, 0.55, 1.0 }, { 0.68, 0.36, 1.0 }, { 1.0, 0.72, 0.18 },
}
local RARITY_NAMES = { 'COMMON', 'RARE', 'EPIC', 'LEGENDARY' }
local STAT_RANGE = 100

-- Overview framing.
local HOME_TARGET = Vector.xyz(0.2, -0.02, 0)
local HOME_DIST = 3.7
local HOME_YAW = 0.42
local HOME_PITCH = 0.14
local FOV = math.rad(26)
local FOCUS_HOLD = 3.5

-- ------------------------------------------------------------------ helpers
local function fail(message: string)
    print('armory ERROR: ' .. message)
end

local function vmNum(self: Viewer, name: string, default: number): number
    local vm = self.vm
    if vm == nil then
        return default
    end
    local p = vm:getNumber(name)
    return if p == nil then default else p.value
end

local function setNum(self: Viewer, name: string, v: number)
    local vm = self.vm
    if vm == nil then
        return
    end
    local p = vm:getNumber(name)
    if p ~= nil and p.value ~= v then
        p.value = v
    end
end

local function setStr(self: Viewer, name: string, v: string)
    local vm = self.vm
    if vm == nil then
        return
    end
    local p = vm:getString(name)
    if p ~= nil and p.value ~= v then
        p.value = v
    end
end

local function approach(v: number, target: number, rate: number, dt: number): number
    return v + (target - v) * (1 - math.exp(-rate * dt))
end

local function statsFor(pick: { number }): Stats
    local s = table.clone(BASE)
    for j, slot in SLOTS do
        local m = slot.mods[pick[j] + 1]
        for k = 1, 6 do
            s[k] += m[k]
        end
    end
    for k = 1, 6 do
        s[k] = math.clamp(s[k], 0, STAT_RANGE)
    end
    return s
end

local function rarityOf(pick: { number }, skin: number): number
    local score = skin
    for j = 1, #SLOTS do
        score += pick[j]
    end
    return if score >= 9 then 3 elseif score >= 6 then 2 elseif score >= 3 then 1 else 0
end

local function powerOf(stats: Stats, pick: { number }, skin: number): number
    local sum = 0
    for k = 1, 6 do
        sum += stats[k]
    end
    local score = skin
    for j = 1, #SLOTS do
        score += pick[j]
    end
    return math.floor(sum / 6 * 9 + score * 14 + 0.5)
end

-- ------------------------------------------------------------------ setup
local function loadModel(self: Viewer, context: Context): boolean
    local blob = context:blob('rifle')
    if blob == nil then
        fail('missing blob "rifle"')
        return false
    end
    local model, err = GLTF.load(blob.data, nil, nil, MATERIALS)
    if model == nil then
        fail('rifle.glb import failed: ' .. tostring(err))
        return false
    end
    if model.nodeCount > PALETTE then
        fail('rifle.glb has ' .. tostring(model.nodeCount) .. ' nodes, the shader holds ' .. tostring(PALETTE))
        return false
    end
    for i, name in model.names do
        self.nodeOf[name] = i
        self.fitted[i] = 0
    end
    for _, slot in SLOTS do
        for k = 0, 2 do
            if self.nodeOf[slot.node .. '_' .. k] == nil then
                fail('rifle.glb has no node ' .. slot.node .. '_' .. k)
                return false
            end
        end
    end
    self.model = model
    self.mesh = {
        vbuf = GPUBuffer.new({ size = buffer.len(model.vertices), usage = 'vertex', data = model.vertices, immutable = true, label = 'rifle vertices' }),
        ibuf = GPUBuffer.new({ size = buffer.len(model.indices), usage = 'index', data = model.indices, immutable = true, label = 'rifle indices' }),
        count = model.indexCount,
    }
    return true
end

local function writeStats(self: Viewer, hover: number)
    local cur = statsFor(self.pick)
    local prev = cur
    if hover > 0 then
        local j = hover // 10
        local k = hover % 10 - 1
        if j >= 1 and j <= #SLOTS and k >= 0 and k <= 2 then
            local alt = table.clone(self.pick)
            alt[j] = k
            prev = statsFor(alt)
        end
    end
    for k = 1, 6 do
        local c, p = cur[k], prev[k]
        setNum(self, 'p' .. k, p)
        setNum(self, 'n' .. k, math.min(self.shown[k], p))
        setStr(self, 'val' .. k, tostring(math.floor(if hover > 0 then p else c)))
        setStr(self, 'up' .. k, if p > c then '+' .. tostring(p - c) else '')
        setStr(self, 'down' .. k, if p < c then '-' .. tostring(c - p) else '')
    end
end

local function init(self: Viewer, context: Context): boolean
    self.context = context
    self.vm = context:viewModel()
    local vm = self.vm
    if vm ~= nil then
        local eq = vm:getTrigger('equip')
        if eq ~= nil then
            eq:addListener(function()
                self.flash = 1
                self.toast = 1
                local out = vm:getTrigger('equipped')
                if out ~= nil then
                    out:fire()
                end
                context:markNeedsUpdate()
            end)
        end
        local rv = vm:getTrigger('resetView')
        if rv ~= nil then
            rv:addListener(function()
                self.zoom = 1
                self.yawVel = 0
                self.yaw = HOME_YAW
                self.pitch = HOME_PITCH
                self.focus = 0
                self.focusSeen = 0
                self.focusTimer = 0
                setNum(self, 'focus', 0)
                self.idle = 10
                context:markNeedsUpdate()
            end)
        end
    end
    for j, slot in SLOTS do
        self.pick[j] = math.clamp(math.floor(vmNum(self, slot.key, 0)), 0, 2)
    end
    self.skin = math.clamp(math.floor(vmNum(self, 'skin', 0)), 0, 3)
    local s = SKINS[self.skin + 1]
    for k = 1, 16 do
        self.colors[k] = s[k]
    end
    local rc = RARITY_COLORS[rarityOf(self.pick, self.skin) + 1]
    self.colors[17], self.colors[18], self.colors[19] = rc[1], rc[2], rc[3]
    local st = statsFor(self.pick)
    for k = 1, 6 do
        self.shown[k] = st[k]
    end
    self.power = powerOf(st, self.pick, self.skin)

    local shader = context:shader('armory')
    if shader == nil then
        fail('shader "armory" not found or failed to compile')
        return true
    end
    if not loadModel(self, context) then
        return true
    end
    -- Parts already chosen start fitted.
    local model = self.model
    if model ~= nil then
        self.fitted[self.nodeOf.Receiver or 1] = 1
        for j, slot in SLOTS do
            self.fitted[self.nodeOf[slot.node .. '_' .. self.pick[j]]] = 1
        end
    end
    local probe = context:gpuCanvas({ width = 4, height = 4 })
    local ok, err = pcall(function()
        local function make(name: string, vs: string, fs: string, blend: BlendState?,
            layout: { VertexBufferLayout }?, compare: CompareFunction, write: boolean)
            self.pipelines[name] = GPUPipeline.new({
                vertex = { module = shader, entryPoint = vs },
                fragment = { module = shader, entryPoint = fs },
                vertexLayout = layout or {},
                colorTargets = { { format = probe.format, blend = blend } },
                depthStencil = { format = DEPTH, compare = compare, write = write },
                cullMode = 'none',
            })
        end
        make('back', 'vs_main', 'fs_back', nil, nil, 'always', false)
        make('mesh', 'vs_mesh', 'fs_mesh', nil, LAYOUT, 'less', true)
        make('front', 'vs_main', 'fs_front', PREMULT, nil, 'always', false)
    end)
    if not ok then
        fail('pipeline: ' .. tostring(err))
        return true
    end
    local ubo = GPUBuffer.new({ size = UBO_SIZE, usage = 'uniform', label = 'armory uniforms' })
    local pal = GPUBuffer.new({ size = PALETTE * 64, usage = 'uniform', label = 'rifle palette' })
    self.ubo = ubo
    self.paletteBuf = pal
    for _, name in { 'back', 'front' } do
        self.groups[name] = GPUBindGroup.new({
            layout = self.pipelines[name]:getBindGroupLayout(0),
            ubos = { { slot = 0, buffer = ubo } },
        })
    end
    self.groups.mesh = GPUBindGroup.new({
        layout = self.pipelines.mesh:getBindGroupLayout(0),
        ubos = { { slot = 0, buffer = ubo }, { slot = 1, buffer = pal } },
    })
    return true
end

local function ensureTargets(self: Viewer)
    local context = self.context
    if context == nil or self.pxW < 1 or self.pxH < 1 then
        return
    end
    local canvas = self.canvas
    if canvas == nil then
        canvas = context:gpuCanvas({ width = self.pxW, height = self.pxH })
        self.canvas = canvas
    elseif canvas.width ~= self.pxW or canvas.height ~= self.pxH then
        canvas:resize(self.pxW, self.pxH)
    elseif self.depth ~= nil then
        return
    end
    local depth = GPUTexture.new({ width = self.pxW, height = self.pxH, format = DEPTH, renderTarget = true, label = 'armory depth' })
    self.depth = depth
    self.depthView = depth:view()
end

local function resize(self: Viewer, size: Vector, scale: number)
    self.width = size.x
    self.height = size.y
    self.pxW = math.max(1, math.floor(size.x * scale + 0.5))
    self.pxH = math.max(1, math.floor(size.y * scale + 0.5))
    ensureTargets(self)
end

-- ------------------------------------------------------------------ advance
local function advance(self: Viewer, seconds: number): boolean
    local dt = math.min(seconds, 0.1)
    self.time += dt

    -- Read the loadout the UI (or a host) asks for.
    local changedSlot = 0
    for j, slot in SLOTS do
        local v = math.clamp(math.floor(vmNum(self, slot.key, self.pick[j]) + 0.5), 0, 2)
        if v ~= self.pick[j] then
            self.pick[j] = v
            changedSlot = j
        end
    end
    local skin = math.clamp(math.floor(vmNum(self, 'skin', self.skin) + 0.5), 0, 3)
    if skin ~= self.skin then
        self.skin = skin
        self.scan = 1.05
    end
    local inspect = vmNum(self, 'inspect', 0) > 0.5

    -- Focus: the UI may ask for a slot; a change frames its slot for a while.
    local f = math.floor(vmNum(self, 'focus', 0) + 0.5)
    if f ~= self.focusSeen then
        self.focusSeen = f
        self.focus = f
        self.focusTimer = if f > 0 then FOCUS_HOLD * 1.6 else 0
        self.idle = 0
    end
    if changedSlot > 0 then
        self.focus = changedSlot
        self.focusTimer = FOCUS_HOLD
        self.focusSeen = changedSlot
        setNum(self, 'focus', changedSlot)
        self.idle = 0
    end
    if self.focus > 0 and not self.dragging then
        self.focusTimer -= dt
        if self.focusTimer <= 0 then
            self.focus = 0
            self.focusSeen = 0
            setNum(self, 'focus', 0)
        end
    end

    -- Parts dissolve in and out.
    local model = self.model
    if model ~= nil then
        for j, slot in SLOTS do
            for k = 0, 2 do
                local node = self.nodeOf[slot.node .. '_' .. k]
                local want = if k == self.pick[j] then 1 else 0
                local cur = self.fitted[node]
                if cur < want then
                    self.fitted[node] = math.min(want, cur + dt * 2.0)
                elseif cur > want then
                    self.fitted[node] = math.max(want, cur - dt * 3.0)
                end
            end
        end
    end

    -- Colours ease to the finish and the rarity.
    local target = SKINS[self.skin + 1]
    for k = 1, 16 do
        self.colors[k] = approach(self.colors[k], target[k], 5, dt)
    end
    local rarity = rarityOf(self.pick, self.skin)
    local rc = RARITY_COLORS[rarity + 1]
    for k = 1, 3 do
        self.colors[16 + k] = approach(self.colors[16 + k], rc[k], 4, dt)
    end
    if self.scan > -5 then
        self.scan -= dt * 2.2
        if self.scan < -0.6 then
            self.scan = -10
        end
    end
    self.flash = math.max(0, self.flash - dt * 1.4)
    self.toast = math.max(0, self.toast - dt * 0.45)
    self.aPanel = approach(self.aPanel, if inspect then 0 else 1, 7, dt)
    if math.abs(self.aPanel - (if inspect then 0 else 1)) < 0.005 then
        self.aPanel = if inspect then 0 else 1
    end

    -- Stats: bars ease toward the loadout; hovering an option previews it.
    local hover = math.floor(vmNum(self, 'hover', 0) + 0.5)
    local st = statsFor(self.pick)
    for k = 1, 6 do
        self.shown[k] = approach(self.shown[k], st[k], 9, dt)
        setNum(self, 's' .. k, self.shown[k])
    end
    writeStats(self, hover)
    local power = powerOf(st, self.pick, self.skin)
    self.power = approach(self.power, power, 8, dt)
    setStr(self, 'powerText', tostring(math.floor(self.power + 0.5)))
    setNum(self, 'rarity', rarity)
    setStr(self, 'rarityText', RARITY_NAMES[rarity + 1])
    setStr(self, 'ammoText', tostring(AMMO[self.pick[3] + 1]) .. ' RDS')
    setNum(self, 'aPanel', self.aPanel)
    setNum(self, 'toast', math.min(1, self.toast * 2.5))

    -- Camera: frame the focused slot or the whole weapon; idle sway.
    local slot = if self.focus > 0 then SLOTS[self.focus] else nil
    local tTarget = if slot then slot.target else HOME_TARGET
    local tDist = (if slot then slot.dist else HOME_DIST) * self.zoom * (0.82 + 0.18 * self.aPanel)
    self.camTarget = self.camTarget + (tTarget - self.camTarget) * (1 - math.exp(-dt * 4))
    self.camDist = approach(self.camDist, tDist, 4, dt)
    if not self.dragging then
        self.idle += dt
        self.yaw += self.yawVel * dt
        self.yawVel *= math.exp(-dt * 3)
        if inspect then
            self.yaw += dt * 0.25 * math.min(1, self.idle / 2)
        elseif self.idle > 3 then
            local sway = HOME_YAW + math.sin(self.time * 0.35) * 0.18
            self.yaw = approach(self.yaw, sway, 0.8, dt)
            self.pitch = approach(self.pitch, HOME_PITCH, 0.8, dt)
        end
    end
    return true
end

-- ------------------------------------------------------------------ draw
local function draw(self: Viewer, renderer: Renderer)
    ensureTargets(self)
    local canvas, depthView, ubo, pal, mesh, model = self.canvas, self.depthView, self.ubo, self.paletteBuf, self.mesh, self.model
    if canvas == nil or depthView == nil or ubo == nil or pal == nil or mesh == nil or model == nil then
        return
    end
    local aspect = self.pxW / math.max(self.pxH, 1)

    local cp = math.cos(self.pitch)
    local eye = self.camTarget + Vector.xyz(math.sin(self.yaw) * cp, math.sin(self.pitch), math.cos(self.yaw) * cp) * self.camDist
    local view = Mat4.lookAt(eye, self.camTarget, Vector.xyz(0, 1, 0))
    local proj = Mat4.perspective(FOV, aspect, 0.05, 50)
    -- Slide the frame so the weapon sits left of the panel, centred when inspecting.
    local cx = 0.31 + (1 - self.aPanel) * 0.19
    local cy = 0.52
    local shift = Mat4.values(1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, cx * 2 - 1, cy * 2 - 1, 0, 1)
    local viewProj = shift * proj * view

    -- Palette: each part slides in from its side while it materialises.
    for i = 1, model.nodeCount do
        local fit = self.fitted[i] or 0
        local name = model.names[i]
        local off = Vector.xyz(0, 0, 0)
        for _, slot in SLOTS do
            if string.sub(name, 1, #slot.node + 1) == slot.node .. '_' then
                local e = 1 - fit
                off = slot.slide * (e * e)
            end
        end
        local sc = if fit > 0 then 1 else 0
        local m = GLTF.trs(off.x, off.y, off.z, 0, 0, 0, 1, sc, sc, sc)
        m:writeToBuffer(self.paletteData, (i - 1) * 64)
        buffer.writef32(self.paletteData, (i - 1) * 64 + 12, fit)
    end
    pal:write(self.paletteData)

    local d = self.data
    local c = self.colors
    buffer.writef32(d, 0, self.pxW)
    buffer.writef32(d, 4, self.pxH)
    buffer.writef32(d, 8, self.time)
    buffer.writef32(d, 12, aspect)
    buffer.writef32(d, 16, rarityOf(self.pick, self.skin))
    buffer.writef32(d, 20, self.aPanel)
    buffer.writef32(d, 24, self.flash)
    buffer.writef32(d, 28, self.scan)
    for k = 1, 16 do
        buffer.writef32(d, 32 + (k - 1) * 4, c[k])
    end
    buffer.writef32(d, 96, c[17])
    buffer.writef32(d, 100, c[18])
    buffer.writef32(d, 104, c[19])
    buffer.writef32(d, 108, 1)
    buffer.writef32(d, 112, cx)
    buffer.writef32(d, 116, cy)
    buffer.writef32(d, 120, self.zoom)
    buffer.writef32(d, 124, 0)
    viewProj:writeToBuffer(d, 128)
    buffer.writef32(d, 192, eye.x)
    buffer.writef32(d, 196, eye.y)
    buffer.writef32(d, 200, eye.z)
    buffer.writef32(d, 204, 0)
    ubo:write(d)

    local pass = canvas:beginRenderPass({
        color = { { loadOp = 'clear', storeOp = 'store', clearColor = { 0, 0, 0, 1 } } },
        depthStencil = { view = depthView, depthLoadOp = 'clear', depthStoreOp = 'discard', depthClearValue = 1 },
        label = 'armory',
    })
    local p, g = self.pipelines, self.groups
    pass:setPipeline(p.back)
    pass:setBindGroup(0, g.back)
    pass:draw(3)
    pass:setVertexBuffer(0, mesh.vbuf)
    pass:setIndexBuffer(mesh.ibuf, 'uint32')
    pass:setPipeline(p.mesh)
    pass:setBindGroup(0, g.mesh)
    pass:drawIndexed(mesh.count)
    pass:setPipeline(p.front)
    pass:setBindGroup(0, g.front)
    pass:draw(3)
    pass:finish()

    renderer:save()
    renderer:transform(Mat2D.withScale(self.width / self.pxW, self.height / self.pxH))
    renderer:drawImage(canvas.image, ImageSampler('clamp', 'clamp', 'bilinear'), 'srcOver', 1)
    renderer:restore()
end

-- ------------------------------------------------------------------ pointer
-- Only the weapon area orbits; the panel and the buttons keep their clicks.
local function inStage(self: Viewer, pos: Vector): boolean
    if self.width <= 0 then
        return false
    end
    local u = pos.x / self.width
    local v = pos.y / self.height
    if self.aPanel > 0.5 then
        return u < 0.6 and v > 0.08 and v < 0.84
    end
    return v > 0.05 and v < 0.86
end

local function pointerDown(self: Viewer, event: PointerEvent)
    if not inStage(self, event.position) then
        return
    end
    self.dragging = true
    self.last = event.position
    self.idle = 0
    self.yawVel = 0
end

local function pointerMove(self: Viewer, event: PointerEvent)
    if not self.dragging then
        return
    end
    local d = event.position - self.last
    self.last = event.position
    self.yaw -= d.x * 0.008
    self.pitch = math.clamp(self.pitch + d.y * 0.006, -0.7, 0.9)
    self.yawVel = -d.x * 0.008 * 60
    self.idle = 0
end

local function pointerUp(self: Viewer, event: PointerEvent)
    self.dragging = false
end

local function pointerExit(self: Viewer, event: PointerEvent)
    self.dragging = false
end

local function pointerScroll(self: Viewer, event: ScrollEvent)
    if not inStage(self, event.position) then
        return
    end
    self.zoom = math.clamp(self.zoom * math.exp(event.delta.y * 0.0015), 0.55, 1.6)
    self.idle = 0
    event:hit()
end

return function(context: Context): Layout<Viewer>
    return {
        context = nil,
        vm = nil,
        canvas = nil,
        depth = nil,
        depthView = nil,
        pipelines = {},
        groups = {},
        ubo = nil,
        paletteBuf = nil,
        mesh = nil,
        model = nil,
        nodeOf = {},
        fitted = {},
        data = buffer.create(UBO_SIZE),
        paletteData = buffer.create(PALETTE * 64),
        width = 0,
        height = 0,
        pxW = 0,
        pxH = 0,
        time = 0,
        pick = { 0, 0, 0, 0 },
        skin = 0,
        shown = { 0, 0, 0, 0, 0, 0 },
        power = 0,
        colors = {},
        scan = -10,
        flash = 0,
        toast = 0,
        aPanel = 1,
        yaw = HOME_YAW,
        pitch = HOME_PITCH,
        yawVel = 0,
        zoom = 1,
        camTarget = HOME_TARGET,
        camDist = HOME_DIST,
        focus = 0,
        focusSeen = 0,
        focusTimer = 0,
        idle = 10,
        dragging = false,
        last = Vector.xy(0, 0),
        init = init,
        resize = resize,
        advance = advance,
        draw = draw,
        pointerDown = pointerDown,
        pointerMove = pointerMove,
        pointerUp = pointerUp,
        pointerExit = pointerExit,
        pointerScroll = pointerScroll,
    }
end
