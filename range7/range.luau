--!strict
-- Range 7: an indoor shooting range for learning to shoot.
--
-- One ScriptedLayout draws the warehouse (range.glb) and the shooter
-- (soldier.glb: Mixamo X Bot with the Armory KV-7) in a GPU canvas with
-- range7.wgsl, then the crosshair, tracers and muzzle flash on top in 2D.
-- It runs six drills, scores them and writes the `Range` view model; the
-- menus and HUD in scene.rml only read it.
--
--   in  (listeners / host):
--       drill (1..6), difficulty (0 Recruit, 1 Regular, 2 Veteran), sfxOn,
--       sight, barrel, mag, stock (0..2), skin (0..3), progress ("3,2,0,0,0,0")
--       triggers: brief, start, retry, next, menu, aimToggle, reload
--   out: screen (0 menu, 1 brief, 2 drill, 3 results), aMenu, aBrief, aHud,
--        aResults, aCount, ads, reloadP, lastA, resStars, stars1..6, lock1..6,
--        texts (drillTitle, drillNum, drillGoal, drillTip, diffName, hudScore,
--        hudTime, hudAmmo, hudInfo, countText, lastText, prompt, resTitle,
--        resScore, resLine1..3, resTip, starsTotal, progress),
--        drillComplete (trigger)
--
-- Controls: the mouse aims (the crosshair follows it), click or hold to fire,
-- Space / AIM aims down sights, Shift holds your breath, R / RELOAD reloads.

local GLTF = require('gltf')
local Anim = require('anim')

-- ------------------------------------------------------------------ types
type Mesh = { vbuf: GPUBuffer, ibuf: GPUBuffer, count: number }

type Posed = { model: GLTF.Model, mesh: Mesh, anim: Anim.State, idx: { [string]: number } }

type Target = {
    n: number,
    kind: number,
    half: number,
    base: number,
    flip: number, -- 0 when the target has none
    hinge: number,
    face: number,
    alt: number,
    faceNode: number,
    altNode: number,
    home: Vector,
    raise: number,
    raiseWant: number,
    up: number,
    upWant: number,
    civilian: boolean,
    swing: number,
    swingVel: number,
    phase: number,
    hits: number,
    timer: number,
    shownAt: number,
}

type Drill = {
    title: string,
    goal: string,
    tip: string,
    targets: { number },
    mode: string,
    rounds: number?,
    time: number?,
    count: number?,
    up: number?,
    stars: { number },
}

type Diff = { name: string, sway: number, recoil: number, time: number, speed: number }

type Run = {
    t: number,
    lastBeep: number,
    score: number,
    shots: number,
    hits: number,
    roundsLeft: number,
    timeLeft: number,
    presented: number,
    gap: number,
    current: Target?,
    last: Target?,
    reacts: { number },
    correct: number,
    civHits: number,
    missedHostiles: number,
    offX: number,
    offY: number,
    offN: number,
    offXX: number,
    offYY: number,
    bursts: number,
    burstShots: number,
    burstLen: number,
    lastShot: number,
    plates: number,
    endT: number,
    done: boolean,
}

type Shot = { target: Target?, node: number, x: number, y: number, zone: number, point: Vector }
type Tracer = { to: Vector, age: number }
type Impact = { p: Vector, age: number, steel: boolean }

type Range = {
    context: Context?,
    vm: ViewModel?,
    canvas: GPUCanvas?,
    depth: GPUTexture?,
    depthView: GPUTextureView?,
    pipelines: { [string]: GPUPipeline },
    groups: { [string]: GPUBindGroup },
    ubo: GPUBuffer?,
    palRange: GPUBuffer?,
    palSoldier: GPUBuffer?,
    data: buffer,
    palRangeData: buffer,
    palSoldierData: buffer,
    range: Posed?,
    soldier: Posed?,
    targets: { Target },
    ready: boolean,
    loadStep: number,
    width: number,
    height: number,
    pxW: number,
    pxH: number,
    time: number,
    sounds: { [string]: AudioSource },
    hum: AudioSound?,
    humEnd: number,
    alpha: { [string]: number },
    screen: number,
    drill: number,
    run: Run?,
    best: { number },
    ads: number,
    adsWant: number,
    trigger: boolean,
    cooldown: number,
    ammo: number,
    cap: number,
    reloadT: number,
    reloadDur: number,
    stats: { number },
    recoil: Vector,
    kick: number,
    flash: number,
    marker: number,
    markerCiv: boolean,
    hurt: number,
    lastA: number,
    goT: number,
    breath: number,
    holdBreath: boolean,
    swayT: number,
    fov: number,
    pointer: Vector?,
    aimScreen: Vector,
    holes: { { number } },
    holeNext: number,
    tracers: { Tracer },
    impacts: { Impact },
    aimW: number,
    idleT: number,
    aimT: number,
    fireT: number,
    yaw: number,
    object: Mat4,
    muzzle: Vector?,
    aMenuCam: number,
    viewProj: Mat4?,
    invViewProj: Mat4?,
    drawViewProj: Mat4?,
    eye: Vector,
    scope: number,
}

-- ------------------------------------------------------------------ constants
local UBO_SIZE = 960
local HOLES = 48
local PALETTE = 192
local DEPTH: 'depth32float' = 'depth32float'

local MATERIALS: { [string]: number } = {
    Concrete = 0, Wall = 1, Steel = 2, Wood = 3, Paper = 4, Plate = 5, Hostile = 6, Civilian = 7,
    Lamp = 8, Paint = 9, Sign = 10, SignText = 11, Sandbag = 12, Backstop = 13, Rail = 14, Panel = 15,
    Body = 16, Polymer = 17, Metal = 18, Accent = 19, Glow = 20, Lens = 21, Rubber = 22,
    BotSurface = 24, BotJoints = 25,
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

local SFX = { 'shot', 'shot_supp', 'steel', 'paper', 'popup', 'dry', 'reload', 'beep', 'buzzer', 'done', 'hum' }

-- Rifle: the same parts and stats as Armory.
local BASE: { number } = { 58, 52, 48, 62, 60, 66 } -- damage, range, stability, handling, mobility, fire rate
local SLOT_KEYS = { 'sight', 'barrel', 'mag', 'stock' }
local SLOT_NODES = { 'Sight', 'Barrel', 'Mag', 'Stock' }
local MODS: { { { number } } } = {
    { { 0, 0, 0, 0, 0, 0 }, { 0, 6, 4, -3, 0, 0 }, { 0, 22, 6, -12, -6, 0 } },
    { { 0, 0, 0, 0, 0, 0 }, { -4, 8, 6, 0, -4, 0 }, { 4, 0, 14, -5, 0, 0 } },
    { { 0, 0, 0, 0, 0, 0 }, { 0, 0, 2, -6, -4, 4 }, { 0, 0, 4, -14, -10, 10 } },
    { { 0, 0, 0, 0, 0, 0 }, { 0, 0, -8, 8, 10, 0 }, { 0, 0, 16, -6, -8, 0 } },
}
local MAG_SIZE = { 30, 45, 75 }
local SKINS: { { number } } = {
    { 0.30, 0.34, 0.40, 0.45, 0.30, 0.34, 0.40, 0.0, 0.90, 0.38, 0.16, 0.0, 0.25, 0.85, 1.00, 2.2 },
    { 0.60, 0.49, 0.34, 0.15, 0.40, 0.31, 0.20, 1.0, 0.30, 0.33, 0.20, 0.0, 1.00, 0.66, 0.25, 2.0 },
    { 0.80, 0.85, 0.90, 0.10, 0.52, 0.60, 0.70, 1.0, 0.15, 0.62, 0.95, 0.0, 0.55, 0.90, 1.00, 2.4 },
    { 0.07, 0.065, 0.065, 0.45, 0.07, 0.065, 0.065, 0.0, 1.00, 0.42, 0.08, 1.0, 1.00, 0.45, 0.08, 3.0 },
}
-- Where the palms hold the rifle (rifle space, glTF axes) and how it is scaled:
-- matches tools/mixamo_convert.py.
local RIFLE_SCALE = 0.82
local GRIP = Vector.xyz(-0.050, -0.085, 0)
local FORE = Vector.xyz(0.330, -0.010, 0)

-- Difficulty: sway, recoil, how long targets stay up, how fast they move.
local DIFFS: { Diff } = {
    { name = 'RECRUIT', sway = 0.6, recoil = 0.7, time = 1.4, speed = 0.75 },
    { name = 'REGULAR', sway = 1.0, recoil = 1.0, time = 1.0, speed = 1.0 },
    { name = 'VETERAN', sway = 1.45, recoil = 1.3, time = 0.7, speed = 1.35 },
}

-- Target kinds by number (tools/build_range.py).
local PAPER, PLATE, POPUP = 1, 2, 3
local function kindOf(n: number): number
    if n <= 5 or n >= 15 then
        return PAPER
    elseif n <= 8 then
        return PLATE
    end
    return POPUP
end
local function halfOf(n: number): number
    if n >= 17 then
        return 0.22
    elseif n >= 15 then
        return 0.28
    end
    return 0.33
end

local DRILLS: { Drill } = {
    {
        title = 'FUNDAMENTALS', goal = 'Five paper targets at 10 m. 20 rounds. Every ring scores, the bullseye is 10.',
        tip = 'Put the crosshair on the centre, settle, then click once. Slow is smooth, smooth is fast.',
        targets = { 1, 2, 3, 4, 5 }, mode = 'paper', rounds = 20, time = 60, stars = { 80, 125, 160 },
    },
    {
        title = 'RECOIL CONTROL', goal = 'Three steel plates at 16 m. Ring each one 3 times. Hold to fire full auto.',
        tip = 'Every round kicks the muzzle up. Fire bursts of 2 or 3, let the crosshair settle, then go again.',
        targets = { 6, 7, 8 }, mode = 'steel', time = 45, stars = { 35, 55, 75 },
    },
    {
        title = 'REACTION', goal = '12 hostiles pop up one at a time. Hit each before it drops.',
        tip = 'Rest the crosshair in the middle of the lanes. The less you travel, the faster you hit.',
        targets = { 9, 10, 11, 12, 13, 14 }, mode = 'popup', count = 12, up = 1.8, stars = { 6, 9, 11 },
    },
    {
        title = 'TRACKING', goal = 'Two targets slide on rails for 25 seconds. Rings score as usual.',
        tip = 'Lead a moving target: aim a little ahead of its centre, in the direction it is going.',
        targets = { 15, 16 }, mode = 'track', time = 25, stars = { 60, 110, 160 },
    },
    {
        title = 'PRECISION', goal = 'Three small targets at 40 m. 10 rounds. Rings score as usual.',
        tip = 'Aim down sights (Space or AIM) and hold Shift to steady your breath. A 6x scope helps.',
        targets = { 17, 18, 19 }, mode = 'paper', rounds = 10, time = 60, stars = { 45, 65, 80 },
    },
    {
        title = 'JUDGEMENT', goal = '14 pop-ups: shoot red hostiles, never the blue no-shoot targets.',
        tip = 'Confirm before you fire. Blue with open hands is a no-shoot, and costs 150 points.',
        targets = { 9, 10, 11, 12, 13, 14 }, mode = 'judge', count = 14, up = 2.0, stars = { 8, 11, 13 },
    },
}

-- Camera (glTF space: the shooter stands at the origin facing +Z).
local HIP_EYE = Vector.xyz(-0.8, 2.0, -2.1)
local HIP_LOOK = Vector.xyz(-0.62, 1.4, 14)
local ADS_EYE = Vector.xyz(-0.52, 1.72, -0.9)
local SCOPE_EYE = Vector.xyz(-0.13, 1.5, 0.75)
local MENU_EYE = Vector.xyz(1.6, 1.55, -2.4)
local MENU_LOOK = Vector.xyz(-0.4, 1.3, 6)
local HIP_FOV = 52
local ADS_FOV = { 40, 32, 9 }
local UP = Vector.xyz(0, 1, 0)

-- ------------------------------------------------------------------ helpers
local function fail(msg: string)
    print('range7 ERROR: ' .. msg)
end

local function approach(v: number, target: number, rate: number, dt: number): number
    return v + (target - v) * (1 - math.exp(-rate * dt))
end

local function qmul(ax: number, ay: number, az: number, aw: number, bx: number, by: number, bz: number, bw: number): (number, number, number, number)
    return aw * bx + ax * bw + ay * bz - az * by,
        aw * by - ax * bz + ay * bw + az * bx,
        aw * bz + ax * by - ay * bx + az * bw,
        aw * bw - ax * bx - ay * by - az * bz
end

local function num(self: Range, name: string, default: number): number
    local vm = self.vm
    if vm == nil then
        return default
    end
    local p = vm:getNumber(name)
    return if p == nil then default else p.value
end

local function pickOf(self: Range, name: string, default: number, top: number): number
    return math.clamp(math.floor(num(self, name, default) + 0.5), 0, top)
end

local function setNum(self: Range, name: string, v: number)
    local vm = self.vm
    if vm == nil then
        return
    end
    local p = vm:getNumber(name)
    if p ~= nil and p.value ~= v then
        p.value = v
    end
end

local function setStr(self: Range, name: string, v: string)
    local vm = self.vm
    if vm == nil then
        return
    end
    local p = vm:getString(name)
    if p ~= nil and p.value ~= v then
        p.value = v
    end
end

local function str(self: Range, name: string, default: string): string
    local vm = self.vm
    if vm == nil then
        return default
    end
    local p = vm:getString(name)
    return if p == nil then default else p.value
end

local function fireTrigger(self: Range, name: string)
    local vm = self.vm
    if vm == nil then
        return
    end
    local t = vm:getTrigger(name)
    if t ~= nil then
        t:fire()
    end
end

local function playSfx(self: Range, name: string, volume: number)
    if num(self, 'sfxOn', 1) < 0.5 then
        return
    end
    local src = self.sounds[name]
    if src == nil then
        return
    end
    local snd = Audio.play(src)
    if snd ~= nil then
        snd.volume = volume
    end
end

-- A gapless room-tone loop on the audio clock.
local function updateHum(self: Range)
    local src = self.sounds.hum
    if src == nil then
        return
    end
    if num(self, 'sfxOn', 1) < 0.5 then
        local hum = self.hum
        if hum ~= nil then
            hum:stop(math.floor(Audio.sampleRate() * 0.3))
            self.hum = nil
        end
        return
    end
    local now = Audio.time()
    local dur = src.duration
    if dur < 0.5 then
        return
    end
    if self.hum == nil or now > self.humEnd + 0.5 then
        local snd = Audio.play(src)
        if snd ~= nil then
            snd.volume = 0.35
            self.hum = snd
            self.humEnd = now + dur
        end
    elseif now >= self.humEnd - 0.25 then
        local nxt = Audio.playAtTime(src, self.humEnd)
        if nxt ~= nil then
            nxt.volume = 0.35
            self.hum = nxt
        end
        self.humEnd += dur
    end
end

-- ------------------------------------------------------------------ loadout
local function loadoutPick(self: Range): { number }
    local pick = {}
    for j, key in SLOT_KEYS do
        pick[j] = pickOf(self, key, 0, 2)
    end
    return pick
end

local function loadoutStats(self: Range): { number }
    local pick = loadoutPick(self)
    local s = table.clone(BASE)
    for j = 1, 4 do
        local m = MODS[j][pick[j] + 1]
        for k = 1, 6 do
            s[k] = math.clamp(s[k] + m[k], 0, 100)
        end
    end
    return s
end

-- ------------------------------------------------------------------ models
local function makeMesh(model: GLTF.Model, label: string): Mesh
    return {
        vbuf = GPUBuffer.new({ size = buffer.len(model.vertices), usage = 'vertex', data = model.vertices, immutable = true, label = label .. ' vertices' }),
        ibuf = GPUBuffer.new({ size = buffer.len(model.indices), usage = 'index', data = model.indices, immutable = true, label = label .. ' indices' }),
        count = model.indexCount,
    }
end

local function loadPosed(self: Range, name: string): Posed?
    local context = self.context
    if context == nil then
        return nil
    end
    local blob = context:blob(name)
    if blob == nil then
        fail('missing blob "' .. name .. '"')
        return nil
    end
    local started = os.clock()
    local model, err = GLTF.load(blob.data, nil, nil, MATERIALS)
    if model == nil then
        fail(name .. '.glb: ' .. tostring(err))
        return nil
    end
    if model.paletteSize > PALETTE then
        fail(name .. '.glb needs ' .. tostring(model.paletteSize) .. ' matrices, the shader holds ' .. tostring(PALETTE))
        return nil
    end
    local idx: { [string]: number } = {}
    for i, n in model.names do
        idx[n] = i
    end
    print(string.format('range7: %s %d tris, %d palette, parsed in %.0f ms', name, model.indexCount // 3, model.paletteSize, (os.clock() - started) * 1000))
    return { model = model, mesh = makeMesh(model, name), anim = Anim.new(model), idx = idx }
end

local function loadRange(self: Range): boolean
    local ra = loadPosed(self, 'range')
    if ra == nil then
        return false
    end
    self.range = ra
    local idx = ra.idx
    local r = ra.model.rest
    self.targets = {}
    for n = 1, 19 do
        local base = idx['T' .. n]
        if base == nil then
            fail('range.glb has no target T' .. n)
            return false
        end
        local kind = kindOf(n)
        local face = idx['T' .. n .. '_Face_Mesh']
        local faceNode = idx['T' .. n .. '_Face']
        if face == nil or faceNode == nil then
            fail('range.glb target T' .. n .. ' has no face')
            return false
        end
        local flip, hinge = idx['T' .. n .. '_Flip'] or 0, idx['T' .. n .. '_Hinge'] or 0
        local alt, altNode = idx['T' .. n .. '_Alt_Mesh'] or 0, idx['T' .. n .. '_Alt'] or 0
        if kind == POPUP and (flip == 0 or alt == 0 or altNode == 0) then
            fail('range.glb pop-up T' .. n .. ' is missing its flip or no-shoot face')
            return false
        elseif kind == PLATE and hinge == 0 then
            fail('range.glb plate T' .. n .. ' has no hinge')
            return false
        end
        local o = (base - 1) * 10
        self.targets[n] = {
            n = n, kind = kind, half = halfOf(n),
            base = base, flip = flip, hinge = hinge, face = face, alt = alt, faceNode = faceNode, altNode = altNode,
            home = Vector.xyz(r[o + 1], r[o + 2], r[o + 3]),
            raise = 0, raiseWant = 0, up = 1, upWant = 1, civilian = false,
            swing = 0, swingVel = 0, phase = n * 1.3, hits = 0,
            timer = 0, shownAt = -1,
        }
    end
    return true
end

local function loadSoldier(self: Range): boolean
    local so = loadPosed(self, 'soldier')
    if so == nil then
        return false
    end
    for _, c in { 'Idle', 'Aim', 'Fire', 'Reload' } do
        if so.model.clips[c] == nil then
            fail('soldier.glb has no clip ' .. c .. ' (has: ' .. table.concat(so.model.clipNames, ', ') .. ')')
            return false
        end
    end
    self.soldier = so
    return true
end

local function makePipelines(self: Range): boolean
    local context = self.context
    if context == nil then
        return false
    end
    local shader = context:shader('range7')
    if shader == nil then
        fail('shader "range7" not found or failed to compile')
        return false
    end
    local probe = context:gpuCanvas({ width = 4, height = 4 })
    local ok, err = pcall(function()
        self.pipelines.mesh = GPUPipeline.new({
            vertex = { module = shader, entryPoint = 'vs_mesh' },
            fragment = { module = shader, entryPoint = 'fs_mesh' },
            vertexLayout = LAYOUT,
            colorTargets = { { format = probe.format } },
            depthStencil = { format = DEPTH, compare = 'less', write = true },
            cullMode = 'none',
        })
        self.pipelines.front = GPUPipeline.new({
            vertex = { module = shader, entryPoint = 'vs_full' },
            fragment = { module = shader, entryPoint = 'fs_front' },
            vertexLayout = {},
            colorTargets = { { format = probe.format, blend = PREMULT } },
            depthStencil = { format = DEPTH, compare = 'always', write = false },
            cullMode = 'none',
        })
    end)
    if not ok then
        fail('pipeline: ' .. tostring(err))
        return false
    end
    local ubo = GPUBuffer.new({ size = UBO_SIZE, usage = 'uniform', label = 'range uniforms' })
    local palRange = GPUBuffer.new({ size = PALETTE * 64, usage = 'uniform', label = 'range palette' })
    local palSoldier = GPUBuffer.new({ size = PALETTE * 64, usage = 'uniform', label = 'soldier palette' })
    self.ubo = ubo
    self.palRange = palRange
    self.palSoldier = palSoldier
    local layout = self.pipelines.mesh:getBindGroupLayout(0)
    self.groups.range = GPUBindGroup.new({ layout = layout, ubos = { { slot = 0, buffer = ubo }, { slot = 1, buffer = palRange } } })
    self.groups.soldier = GPUBindGroup.new({ layout = layout, ubos = { { slot = 0, buffer = ubo }, { slot = 1, buffer = palSoldier } } })
    self.groups.front = GPUBindGroup.new({ layout = self.pipelines.front:getBindGroupLayout(0), ubos = { { slot = 0, buffer = ubo } } })
    return true
end

-- World matrices for a posed model. `override(i, world)` may replace a node's
-- world matrix before its children are built (the rifle, between the palms).
local function buildWorld(st: Posed, override: ((number, Mat4) -> ())?)
    local model, pose, world = st.model, st.anim.pose, st.anim.world
    local parents = model.parents
    for _, i in model.order do
        local o = (i - 1) * 10
        local loc = GLTF.trs(pose[o + 1], pose[o + 2], pose[o + 3], pose[o + 4], pose[o + 5], pose[o + 6], pose[o + 7], pose[o + 8], pose[o + 9], pose[o + 10])
        local p = parents[i]
        if p ~= 0 then
            Mat4.multiply(world[i], world[p], loc)
        else
            world[i] = loc
        end
        if override ~= nil then
            override(i, world[i])
        end
    end
end

local function writePalette(st: Posed, object: Mat4, out: buffer)
    local model, world = st.model, st.anim.world
    local tmp = Mat4.identity()
    for i = 1, model.nodeCount do
        Mat4.multiply(tmp, object, world[i])
        tmp:writeToBuffer(out, (i - 1) * 64)
    end
    local slot = model.nodeCount
    for _, skin in model.skins do
        for k, j in skin.joints do
            Mat4.multiply(tmp, world[j], skin.inverseBind[k])
            Mat4.multiply(tmp, object, tmp)
            tmp:writeToBuffer(out, slot * 64)
            slot += 1
        end
    end
end

local function translationOf(m: Mat4): Vector
    return Vector.xyz(m[13], m[14], m[15])
end

-- ------------------------------------------------------------------ screens
local function setScreen(self: Range, s: number)
    self.screen = s
    setNum(self, 'screen', s)
end

local function difficulty(self: Range): Diff
    return DIFFS[pickOf(self, 'difficulty', 1, 2) + 1]
end

-- Raise this drill's targets, sink the rest, clear the holes.
local function stageTargets(self: Range, drill: number?)
    local set: { [number]: boolean } = {}
    local live = false
    if drill ~= nil then
        local d = DRILLS[drill]
        for _, n in d.targets do
            set[n] = true
        end
        live = d.mode == 'popup' or d.mode == 'judge'
    end
    for n, t in self.targets do
        t.raiseWant = if set[n] then 1 else 0
        t.hits = 0
        t.civilian = false
        t.timer = 0
        t.shownAt = -1
        if t.kind == POPUP then
            t.upWant = if live then 0 else 1
        end
    end
    for k = 1, HOLES do
        self.holes[k] = { -1, 0, 0, 0 }
    end
    self.holeNext = 1
end

local function updateMeta(self: Range)
    local total = 0
    local parts = {}
    for k = 1, 6 do
        local s = self.best[k] or 0
        total += s
        parts[k] = tostring(s)
        setNum(self, 'stars' .. k, s)
        local locked = k > 1 and (self.best[k - 1] or 0) < 1
        setNum(self, 'lock' .. k, if locked then 1 else 0)
    end
    setStr(self, 'starsTotal', tostring(total) .. ' / 18')
    setStr(self, 'progress', table.concat(parts, ','))
end

local function readProgress(self: Range)
    local s = str(self, 'progress', '')
    local k = 0
    for v in string.gmatch(s, '[^,]+') do
        k += 1
        if k <= 6 then
            self.best[k] = math.clamp(math.floor(tonumber(v) or 0), 0, 3)
        end
    end
    for j = 1, 6 do
        self.best[j] = self.best[j] or 0
    end
    updateMeta(self)
end

local function showBrief(self: Range, drill: number)
    if drill < 1 or drill > 6 then
        return
    end
    if drill > 1 and self.best[drill - 1] < 1 then
        return -- locked
    end
    self.drill = drill
    setNum(self, 'drill', drill)
    local d = DRILLS[drill]
    setStr(self, 'drillNum', string.format('DRILL %02d', drill))
    setStr(self, 'drillTitle', d.title)
    setStr(self, 'drillGoal', d.goal)
    setStr(self, 'drillTip', d.tip)
    stageTargets(self, drill)
    setScreen(self, 1)
end

local function startDrill(self: Range)
    local d = DRILLS[self.drill]
    self.run = {
        t = -3.2, -- countdown
        lastBeep = 4,
        score = 0, shots = 0, hits = 0,
        roundsLeft = d.rounds or 0, timeLeft = d.time or 0,
        presented = 0, gap = 1.0, current = nil, last = nil, reacts = {}, correct = 0, civHits = 0, missedHostiles = 0,
        offX = 0, offY = 0, offN = 0, offXX = 0, offYY = 0,
        bursts = 0, burstShots = 0, burstLen = 0, lastShot = -10,
        plates = 0, endT = 0,
        done = false,
    }
    local cap = MAG_SIZE[pickOf(self, 'mag', 0, 2) + 1]
    local rounds = d.rounds
    if rounds ~= nil then
        cap = math.min(cap, rounds)
    end
    self.cap = cap
    self.ammo = cap
    self.reloadT = -1
    self.adsWant = 0
    self.trigger = false
    self.recoil = Vector.xy(0, 0)
    self.stats = loadoutStats(self)
    stageTargets(self, self.drill)
    setNum(self, 'resStars', 0)
    setStr(self, 'lastText', '')
    setStr(self, 'countText', '3')
    setScreen(self, 2)
end

local function finishDrill(self: Range, timeUp: boolean)
    local run = self.run
    if run == nil or run.done then
        return
    end
    run.done = true
    local d = DRILLS[self.drill]
    local acc = if run.shots > 0 then run.hits / run.shots * 100 else 0
    local measure: number
    if d.mode == 'steel' then
        -- Accuracy counts once all nine rings are in; short of that, no stars.
        measure = if run.plates >= 9 then acc else 0
    elseif d.mode == 'popup' then
        measure = run.hits
    elseif d.mode == 'judge' then
        measure = run.correct
    else
        measure = run.score
    end
    local stars = 0
    for k = 1, 3 do
        if measure >= d.stars[k] then
            stars = k
        end
    end
    if d.mode == 'judge' then
        if run.civHits > 1 then
            stars = math.min(stars, 1)
        elseif run.civHits == 1 then
            stars = math.min(stars, 2)
        end
    end
    -- Results.
    setStr(self, 'resTitle', if stars > 0 then 'DRILL COMPLETE' elseif timeUp then 'TIME UP' else 'TRY AGAIN')
    setNum(self, 'resStars', stars)
    local count = d.count or 0
    if d.mode == 'steel' then
        setStr(self, 'resScore', string.format('%d / 9 PLATES', run.plates))
    elseif d.mode == 'popup' then
        setStr(self, 'resScore', string.format('%d / %d HITS', run.hits, count))
    elseif d.mode == 'judge' then
        setStr(self, 'resScore', string.format('%d / %d CORRECT', run.correct, count))
    else
        setStr(self, 'resScore', tostring(run.score) .. ' POINTS')
    end
    setStr(self, 'resLine1', string.format('ACCURACY  %d%%  (%d / %d)', math.floor(acc + 0.5), run.hits, run.shots))
    local mx = if run.offN > 0 then run.offX / run.offN else 0
    local my = if run.offN > 0 then run.offY / run.offN else 0
    local spread = if run.offN > 1 then math.sqrt(math.max(0, run.offXX / run.offN - mx * mx) + math.max(0, run.offYY / run.offN - my * my)) else 0
    local avg = 0
    if #run.reacts > 0 then
        for _, r in run.reacts do
            avg += r
        end
        avg /= #run.reacts
        setStr(self, 'resLine2', string.format('AVG REACTION  %.2f s', avg))
    elseif d.mode == 'steel' then
        setStr(self, 'resLine2', string.format('TIME  %.1f s', (d.time or 0) - math.max(run.timeLeft, 0)))
    elseif run.offN > 1 then
        setStr(self, 'resLine2', string.format('GROUP  %d cm', math.floor(spread * 200 + 0.5)))
    else
        setStr(self, 'resLine2', 'GROUP  —')
    end
    -- Coaching: the one thing that would help most.
    local tip: string
    if d.mode == 'judge' and run.civHits > 0 then
        tip = 'You hit a no-shoot. Confirm the target first: blue with open hands means hold fire.'
    elseif d.mode == 'steel' and run.burstLen > 4 then
        tip = string.format('Your bursts averaged %d rounds. Fire 2 or 3, let the sight settle, then fire again.', math.floor(run.burstLen + 0.5))
    elseif (d.mode == 'popup' or d.mode == 'judge') and avg > 0.85 then
        tip = 'Rest the crosshair at the centre of the lanes between targets to cut your reaction time.'
    elseif d.mode == 'track' and run.offN > 2 and math.abs(mx) > 0.05 then
        tip = 'Your hits trail the targets. Lead them: aim ahead of the centre in the direction they move.'
    elseif run.offN >= 4 and (math.abs(mx) > 0.05 or math.abs(my) > 0.05) then
        local v = if my < -0.05 then 'low' elseif my > 0.05 then 'high' else ''
        local h = if mx < -0.05 then 'left' elseif mx > 0.05 then 'right' else ''
        local where = if v ~= '' and h ~= '' then v .. '-' .. h else v .. h
        if my < -0.05 then
            tip = 'Your group sits ' .. where .. ': you are jerking the trigger. Squeeze it straight back.'
        elseif my > 0.05 then
            tip = 'Your group sits ' .. where .. ': you fire before the recoil settles. Wait a beat.'
        else
            tip = 'Your group sits ' .. where .. '. Centre the crosshair and let it settle before you fire.'
        end
    elseif spread > 0.09 then
        tip = 'Your group is wide. Aim down sights (Space or AIM) and hold Shift to steady before you fire.'
    elseif stars >= 3 then
        tip = if pickOf(self, 'difficulty', 1, 2) < 2 then 'Clean shooting. Try it on Veteran.' else 'Clean shooting. That is range-master work.'
    else
        tip = d.tip
    end
    setStr(self, 'resTip', tip)
    local before = self.best[self.drill]
    if stars > before then
        self.best[self.drill] = stars
    end
    setStr(self, 'resLine3', if stars > before and before > 0 then 'NEW BEST' else string.format('BEST  %d / 3', self.best[self.drill]))
    updateMeta(self)
    setNum(self, 'canNext', if self.drill < 6 and self.best[self.drill] >= 1 then 1 else 0)
    playSfx(self, if stars > 0 then 'done' else 'buzzer', 0.7)
    fireTrigger(self, 'drillComplete')
    self.adsWant = 0
    self.trigger = false
    setScreen(self, 3)
end

-- ------------------------------------------------------------------ shooting
-- A ray through a screen point (layout units) with the steady camera.
local function rayAt(self: Range, sx: number, sy: number): (Vector?, Vector)
    local inv = self.invViewProj
    if inv == nil or self.width <= 0 then
        return nil, UP
    end
    local x = sx / self.width * 2 - 1
    local y = 1 - sy / self.height * 2
    local ax, ay, az, aw = inv:transformVec4(x, y, 0, 1)
    local bx, by, bz, bw = inv:transformVec4(x, y, 1, 1)
    local a = Vector.xyz(ax / aw, ay / aw, az / aw)
    local b = Vector.xyz(bx / bw, by / bw, bz / bw)
    return a, Vector.normalized(b - a)
end

local function toScreen(self: Range, p: Vector): (Vector, boolean)
    local vp = self.drawViewProj
    if vp == nil then
        return Vector.xy(-100, -100), false
    end
    local x, y, _, w = vp:transformVec4(p.x, p.y, p.z, 1)
    if w <= 0.001 then
        return Vector.xy(-100, -100), false
    end
    return Vector.xy((x / w * 0.5 + 0.5) * self.width, (0.5 - y / w * 0.5) * self.height), true
end

local function addHole(self: Range, node: number, x: number, y: number, steel: boolean)
    self.holes[self.holeNext] = { node - 1, x, y, if steel then 1 else 0 }
    self.holeNext = self.holeNext % HOLES + 1
end

-- What the ray hits first: a target face, or the room.
local function castShot(self: Range, origin: Vector, dir: Vector): Shot
    local ra = self.range
    local best: Shot? = nil
    local bestT = 200
    local inv = Mat4.identity()
    if ra ~= nil then
        for _, t in self.targets do
            if t.raise > 0.9 and (t.kind ~= POPUP or t.up > 0.85) then
                local node = if t.kind == POPUP and t.civilian then t.alt else t.face
                local W = ra.anim.world[node]
                if Mat4.invert(inv, W) then
                    local o = inv:transformPoint(origin.x, origin.y, origin.z)
                    local e = inv:transformPoint(origin.x + dir.x, origin.y + dir.y, origin.z + dir.z)
                    local dz = e.z - o.z
                    if math.abs(dz) > 1e-6 then
                        local s = -o.z / dz
                        if s > 0 then
                            local hx = o.x + (e.x - o.x) * s
                            local hy = o.y + (e.y - o.y) * s
                            local hit = false
                            local zone = 0
                            if t.kind == PAPER then
                                hit = math.abs(hx) < t.half and math.abs(hy) < t.half
                                local r = math.sqrt(hx * hx + hy * hy)
                                zone = if r < 0.30 then 10 - math.floor(r / 0.03) else 0
                            elseif t.kind == PLATE then
                                hit = hx * hx + hy * hy < 0.25 * 0.25
                            else
                                local hd = math.sqrt(hx * hx + (hy - 0.33) ^ 2)
                                hit = hd < 0.12 or (math.abs(hx) < 0.23 and hy > -0.41 and hy < 0.09)
                                    or (math.abs(hx) < 0.18 and hy >= 0.06 and hy < 0.18) or (math.abs(hx) < 0.06 and hy >= 0.15 and hy < 0.27)
                                local cd = math.sqrt(hx * hx + ((hy + 0.08) / 0.75) ^ 2)
                                zone = if hd < 0.06 or cd < 0.1 then 5 else 3
                            end
                            if hit then
                                local wp = W:transformPoint(hx, hy, 0)
                                local dist = Vector.length(wp - origin)
                                if dist < bestT then
                                    bestT = dist
                                    local found: Shot = { target = t, node = node, x = hx, y = hy, zone = zone, point = wp }
                                    best = found
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    if best ~= nil then
        return best
    end
    -- The room: the floor, or the berm at the far end.
    local tFloor = if dir.y < -1e-4 then -origin.y / dir.y else 999
    local tBack = if dir.z > 1e-4 then (46.5 - origin.z) / dir.z else 999
    local s = math.min(tFloor, tBack, 80)
    return { target = nil, node = 0, x = 0, y = 0, zone = 0, point = origin + dir * s }
end

local function shoot(self: Range)
    local run = self.run
    if run == nil or run.done or run.t < 0 or self.reloadT >= 0 then
        return
    end
    if self.ammo <= 0 then
        playSfx(self, 'dry', 0.8)
        self.cooldown = 0.25
        return
    end
    local d = DRILLS[self.drill]
    local limited = d.rounds ~= nil
    if limited and run.roundsLeft <= 0 then
        return
    end
    self.ammo -= 1
    if limited then
        run.roundsLeft -= 1
    end
    run.shots += 1
    -- Bursts (for coaching): shots closer than 0.2 s belong together.
    if self.time - run.lastShot < 0.2 then
        run.burstShots += 1
    else
        if run.burstShots > 0 then
            run.bursts += 1
            run.burstLen = run.burstLen + (run.burstShots - run.burstLen) / run.bursts
        end
        run.burstShots = 1
    end
    run.lastShot = self.time

    local diff = difficulty(self)
    local stab = self.stats[3]
    local suppressed = pickOf(self, 'barrel', 0, 2) == 1
    playSfx(self, if suppressed then 'shot_supp' else 'shot', if suppressed then 0.8 else 0.9)
    self.flash = if suppressed then 0.4 else 1
    self.fireT = 0
    self.kick = 1

    -- Spread: wider from the hip.
    local spreadDeg = (0.45 * (1 - self.ads) + 0.05) * (1.4 - self.stats[2] / 100)
    local a = math.random() * math.pi * 2
    local r = math.sqrt(math.random()) * spreadDeg
    local pxPerDeg = self.height / self.fov
    local sx = self.aimScreen.x + math.cos(a) * r * pxPerDeg
    local sy = self.aimScreen.y + math.sin(a) * r * pxPerDeg
    local origin, dir = rayAt(self, sx, sy)
    -- Recoil for the next shot: up, a little sideways.
    local kickDeg = 0.62 * (1.55 - stab / 100) * diff.recoil * (1 - 0.35 * self.ads)
    self.recoil = self.recoil + Vector.xy((math.random() - 0.45) * kickDeg * 0.45, kickDeg)
    if origin == nil then
        return
    end
    local res = castShot(self, origin, dir)
    table.insert(self.tracers, { to = res.point, age = 0 })
    local t = res.target
    self.lastA = 1
    if t == nil then
        table.insert(self.impacts, { p = res.point, age = 0, steel = false })
        setStr(self, 'lastText', 'MISS')
        return
    end
    local dist = Vector.length(res.point - origin)
    local vol = math.clamp(1.2 - dist / 40, 0.35, 1)
    self.marker = 1
    self.markerCiv = false
    if t.kind == PLATE then
        t.swingVel += 4.5
        t.hits += 1
        addHole(self, res.node, res.x, res.y, true)
        table.insert(self.impacts, { p = res.point, age = 0, steel = true })
        playSfx(self, 'steel', vol)
        run.hits += 1
        local plates = 0
        for _, n in d.targets do
            plates += math.min(self.targets[n].hits, 3)
        end
        run.plates = plates
        setStr(self, 'lastText', if t.hits <= 3 then string.format('PLATE %d / 3', t.hits) else 'CLEARED')
        if plates >= 9 then
            finishDrill(self, false)
        end
        return
    end
    addHole(self, res.node, res.x, res.y, false)
    playSfx(self, 'paper', vol)
    -- Offsets for coaching (screen-right is -x on the face; up is +y).
    local cy = if t.kind == PAPER then 0 else -0.08
    local ox, oy = -res.x, res.y - cy
    if t.kind == PAPER then
        run.hits += 1
        run.score += res.zone
        run.offX += ox
        run.offY += oy
        run.offXX += ox * ox
        run.offYY += oy * oy
        run.offN += 1
        setStr(self, 'lastText', '+' .. tostring(res.zone))
    elseif t.civilian then
        run.civHits += 1
        run.score -= 150
        self.hurt = 1
        self.markerCiv = true
        playSfx(self, 'buzzer', 0.6)
        setStr(self, 'lastText', 'NO-SHOOT  -150')
        t.upWant = 0
        if t == run.current then
            run.current = nil
            run.gap = 0.8
        end
    else
        run.hits += 1
        run.offX += ox
        run.offY += oy
        run.offXX += ox * ox
        run.offYY += oy * oy
        run.offN += 1
        if t == run.current and t.shownAt >= 0 then
            local react = self.time - t.shownAt
            table.insert(run.reacts, react)
            local up = (d.up or 1.8) * diff.time
            local bonus = math.floor(math.max(0, 1 - react / up) * 50 + 0.5)
            run.score += 50 + bonus + res.zone * 2
            run.correct += 1
            setStr(self, 'lastText', string.format('%.2f s', react))
            t.upWant = 0
            run.current = nil
            run.gap = 0.5 + math.random() * 0.7
        else
            setStr(self, 'lastText', 'HIT')
        end
    end
end

local function startReload(self: Range)
    local run = self.run
    if run == nil or run.done or self.reloadT >= 0 or self.ammo >= self.cap then
        return
    end
    local d = DRILLS[self.drill]
    if d.rounds ~= nil and run.roundsLeft <= self.ammo then
        return -- no rounds left to load
    end
    self.reloadT = 0
    self.reloadDur = 2.6 * (1.25 - self.stats[4] / 200)
    self.trigger = false
    playSfx(self, 'reload', 0.8)
end

-- ------------------------------------------------------------------ drill logic
local function presentNext(self: Range, run: Run, d: Drill, diff: Diff)
    local count = d.count or 0
    if run.presented >= count then
        if run.current == nil then
            finishDrill(self, false)
        end
        return
    end
    local pool: { Target } = {}
    for _, n in d.targets do
        local cand = self.targets[n]
        if cand ~= run.last then
            table.insert(pool, cand)
        end
    end
    local t = pool[math.random(1, #pool)]
    run.last = t
    run.current = t
    run.presented += 1
    t.civilian = d.mode == 'judge' and math.random() < 0.35
    t.upWant = 1
    t.timer = (d.up or 1.8) * diff.time + 0.25
    t.shownAt = -1
    playSfx(self, 'popup', 0.5)
end

local function updateDrill(self: Range, dt: number)
    local run = self.run
    if run == nil or run.done then
        return
    end
    local d = DRILLS[self.drill]
    local diff = difficulty(self)
    run.t += dt
    if run.t < 0 then
        local c = math.ceil(-run.t)
        if c ~= run.lastBeep and c <= 3 then
            run.lastBeep = c
            playSfx(self, 'beep', 0.5)
        end
        setStr(self, 'countText', tostring(c))
        setNum(self, 'aCount', 1)
        return
    end
    if run.lastBeep ~= 0 then
        run.lastBeep = 0
        playSfx(self, 'beep', 0.8)
        setStr(self, 'countText', 'GO')
        self.goT = 0.6
    end
    if self.goT > 0 then
        self.goT -= dt
        setNum(self, 'aCount', math.clamp(self.goT / 0.3, 0, 1))
    else
        setNum(self, 'aCount', 0)
    end

    if d.time ~= nil then
        run.timeLeft -= dt
        if run.timeLeft <= 0 then
            finishDrill(self, true)
            return
        end
    end
    if d.rounds ~= nil and run.roundsLeft <= 0 then
        run.endT += dt
        if run.endT > 0.8 then
            finishDrill(self, false)
            return
        end
    end
    if d.mode == 'popup' or d.mode == 'judge' then
        local cur = run.current
        if cur ~= nil then
            if cur.up > 0.95 and cur.shownAt < 0 then
                cur.shownAt = self.time
            end
            cur.timer -= dt
            if cur.timer <= 0 then
                cur.upWant = 0
                if not cur.civilian then
                    run.missedHostiles += 1
                    setStr(self, 'lastText', 'TOO SLOW')
                    self.lastA = 1
                else
                    run.correct += 1 -- a no-shoot left alone is the right call
                    run.score += 50
                end
                run.current = nil
                run.gap = 0.5 + math.random() * 0.8
            end
        else
            run.gap -= dt
            if run.gap <= 0 then
                presentNext(self, run, d, diff)
            end
        end
    end
end

-- ------------------------------------------------------------------ init
local function init(self: Range, context: Context): boolean
    self.context = context
    self.vm = context:viewModel()
    for _, name in SFX do
        local src = context:audio(name)
        if src ~= nil then
            self.sounds[name] = src
        else
            print('range7: missing sound ' .. name)
        end
    end
    local vm = self.vm
    if vm ~= nil then
        local function on(name: string, fn: () -> ())
            local t = vm:getTrigger(name)
            if t ~= nil then
                t:addListener(function()
                    fn()
                    context:markNeedsUpdate()
                end)
            else
                fail('view model has no trigger ' .. name)
            end
        end
        -- Each trigger only acts on the screen it belongs to.
        on('brief', function()
            if self.screen == 0 or self.screen == 3 then
                showBrief(self, pickOf(self, 'drill', 1, 6))
            end
        end)
        on('start', function()
            if self.screen == 1 then
                startDrill(self)
            end
        end)
        on('retry', function()
            if self.screen == 3 then
                startDrill(self)
            end
        end)
        on('next', function()
            if self.screen == 3 and self.drill < 6 then
                showBrief(self, self.drill + 1)
            end
        end)
        on('menu', function()
            if self.screen ~= 0 then
                self.run = nil
                self.adsWant = 0
                self.trigger = false
                self.reloadT = -1
                stageTargets(self, nil)
                setScreen(self, 0)
            end
        end)
        on('aimToggle', function()
            if self.screen == 2 then
                self.adsWant = 1 - self.adsWant
            end
        end)
        on('reload', function()
            if self.screen == 2 then
                startReload(self)
            end
        end)
    end
    for k = 1, HOLES do
        self.holes[k] = { -1, 0, 0, 0 }
    end
    self.stats = loadoutStats(self)
    readProgress(self)
    setScreen(self, 0)
    return true
end

local function ensureTargets(self: Range)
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
    local depth = GPUTexture.new({ width = self.pxW, height = self.pxH, format = DEPTH, renderTarget = true, label = 'range depth' })
    self.depth = depth
    self.depthView = depth:view()
end

local function resize(self: Range, size: Vector, scale: number)
    self.width = size.x
    self.height = size.y
    self.pxW = math.max(1, math.floor(size.x * scale + 0.5))
    self.pxH = math.max(1, math.floor(size.y * scale + 0.5))
    ensureTargets(self)
end

-- ------------------------------------------------------------------ advance
local function ease(self: Range, name: string, want: number, rate: number, dt: number)
    local v = approach(self.alpha[name] or 0, want, rate, dt)
    if math.abs(v - want) < 0.003 then
        v = want
    end
    self.alpha[name] = v
    setNum(self, name, v)
end

local function poseTargets(self: Range, ra: Posed, dt: number, inDrill: boolean, diff: Diff)
    local anim = ra.anim
    Anim.reset(anim)
    local pose = anim.pose
    local run = self.run
    local moving = inDrill and run ~= nil and run.t >= 0
    for _, t in self.targets do
        t.raise = approach(t.raise, t.raiseWant, 4, dt)
        local o = (t.base - 1) * 10
        local sink = 1 - t.raise
        pose[o + 2] = t.home.y - sink * sink * 2.6
        if t.n == 15 or t.n == 16 then
            local speed = (if t.n == 15 then 1.5 else 2.3) * diff.speed
            if moving then
                t.phase += dt * speed / 5
            end
            pose[o + 1] = t.home.x + math.sin(t.phase) * 5
        end
        if t.kind == POPUP then
            local rate = if t.upWant > t.up then 7 else 5
            t.up = approach(t.up, t.upWant, rate, dt)
            local fo = (t.flip - 1) * 10
            local a = (1 - t.up) * math.pi * 0.49
            local qx, qy, qz, qw = qmul(pose[fo + 4], pose[fo + 5], pose[fo + 6], pose[fo + 7], math.sin(a / 2), 0, 0, math.cos(a / 2))
            pose[fo + 4], pose[fo + 5], pose[fo + 6], pose[fo + 7] = qx, qy, qz, qw
            local fn, an = (t.faceNode - 1) * 10, (t.altNode - 1) * 10
            local sf = if t.civilian then 0 else 1
            pose[fn + 8], pose[fn + 9], pose[fn + 10] = sf, sf, sf
            pose[an + 8], pose[an + 9], pose[an + 10] = 1 - sf, 1 - sf, 1 - sf
        elseif t.kind == PLATE then
            t.swingVel += (-t.swing * 38 - t.swingVel * 2.2) * dt
            t.swing += t.swingVel * dt
            local ho = (t.hinge - 1) * 10
            local a = t.swing * 0.35
            local qx, qy, qz, qw = qmul(pose[ho + 4], pose[ho + 5], pose[ho + 6], pose[ho + 7], math.sin(a / 2), 0, 0, math.cos(a / 2))
            pose[ho + 4], pose[ho + 5], pose[ho + 6], pose[ho + 7] = qx, qy, qz, qw
        end
    end
    buildWorld(ra, nil)
end

local function poseSoldier(self: Range, so: Posed, dt: number)
    local model = so.model
    local anim = so.anim
    local aimWant = if self.screen == 0 then 0 else 1
    self.aimW = approach(self.aimW, aimWant, 4, dt)
    self.idleT += dt
    self.aimT += dt
    Anim.reset(anim)
    local idle, aim = model.clips.Idle, model.clips.Aim
    Anim.apply(anim, idle, self.idleT % idle.duration, 1)
    Anim.apply(anim, aim, self.aimT % aim.duration, self.aimW)
    if self.fireT >= 0 then
        local fc = model.clips.Fire
        self.fireT += dt * 1.6
        local w = math.clamp(1 - self.fireT / 0.5, 0, 1) * 0.8
        if w > 0 then
            Anim.apply(anim, fc, math.min(self.fireT, fc.duration), w)
        else
            self.fireT = -1
        end
    end
    local rw = 0
    if self.reloadT >= 0 then
        local rc = model.clips.Reload
        local f = self.reloadT / self.reloadDur
        rw = math.clamp(math.min(f / 0.08, (1 - f) / 0.1), 0, 1)
        Anim.apply(anim, rc, f * rc.duration, rw)
    end
    -- Attachments: hide the parts not fitted.
    local pick = loadoutPick(self)
    for j, base in SLOT_NODES do
        for k = 0, 2 do
            local node = so.idx[base .. '_' .. k]
            if node ~= nil then
                local o = (node - 1) * 10
                local s = if k == pick[j] then 1 else 0
                anim.pose[o + 8], anim.pose[o + 9], anim.pose[o + 10] = s, s, s
            end
        end
    end
    -- The rifle: held in the right hand, but in the idle (low ready) it
    -- lies along the line between the palms.
    local rifleNode = so.idx.Rifle or 0
    local rh, rm = so.idx['mixamorig:RightHand'], so.idx['mixamorig:RightHandMiddle1']
    local lh, lm = so.idx['mixamorig:LeftHand'], so.idx['mixamorig:LeftHandMiddle1']
    local palmW = (1 - self.aimW) * (1 - rw)
    local world = anim.world
    if rh ~= nil and rm ~= nil and lh ~= nil and lm ~= nil and palmW > 0.01 then
        buildWorld(so, function(i: number, w: Mat4)
            if i ~= rifleNode then
                return
            end
            local rp = Vector.lerp(translationOf(world[rh]), translationOf(world[rm]), 0.6)
            local lp = Vector.lerp(translationOf(world[lh]), translationOf(world[lm]), 0.6)
            local f = Vector.normalized(lp - rp)
            local side = Vector.normalized(Vector.cross3(f, UP))
            local up = Vector.cross3(side, f)
            local dd = FORE - GRIP
            local tilt = math.atan2(dd.y, dd.x)
            local c, s = math.cos(tilt), math.sin(tilt)
            -- Rifle x runs along the palm line once GRIP->FORE's tilt is undone.
            local fx = f * c - up * s
            local fy = up * c + f * s
            local sc = RIFLE_SCALE
            local origin = rp - fx * (GRIP.x * sc) - fy * (GRIP.y * sc)
            local m = Mat4.values(
                fx.x * sc, fx.y * sc, fx.z * sc, 0,
                fy.x * sc, fy.y * sc, fy.z * sc, 0,
                side.x * sc, side.y * sc, side.z * sc, 0,
                origin.x, origin.y, origin.z, 1)
            for k = 1, 16 do
                w[k] = w[k] + (m[k] - w[k]) * palmW
            end
        end)
    else
        buildWorld(so, nil)
    end
    -- Turn the body toward the aim.
    local origin, dir = rayAt(self, self.aimScreen.x, self.aimScreen.y)
    if origin ~= nil and self.screen ~= 0 then
        local tt = if dir.z > 0.01 then (15 - origin.z) / dir.z else 15
        local aimPt = origin + dir * tt
        local want = math.atan2(aimPt.x + 0.12, aimPt.z)
        self.yaw = approach(self.yaw, math.clamp(want, -0.6, 0.6), 10, dt)
    else
        self.yaw = approach(self.yaw, 0, 3, dt)
    end
    self.object = Mat4.fromRotationY(self.yaw)
    local mz = so.idx.Muzzle
    if mz ~= nil then
        local mw = self.object * world[mz]
        local barrel = pickOf(self, 'barrel', 0, 2)
        local fwd = Vector.normalized(Vector.xyz(mw[1], mw[2], mw[3]))
        local extra = if barrel == 1 then 0.14 elseif barrel == 2 then 0.03 else 0
        self.muzzle = translationOf(mw) + fwd * extra
    end
end

local function updateHud(self: Range, run: Run)
    local d = DRILLS[self.drill]
    if d.mode == 'steel' then
        setStr(self, 'hudScore', string.format('%d / 9', run.plates))
        setStr(self, 'hudInfo', 'PLATES RUNG')
    elseif d.mode == 'popup' or d.mode == 'judge' then
        setStr(self, 'hudScore', tostring(run.score))
        setStr(self, 'hudInfo', string.format('TARGET %d / %d', run.presented, d.count or 0))
    else
        setStr(self, 'hudScore', tostring(run.score))
        setStr(self, 'hudInfo', 'POINTS')
    end
    local total = d.time
    if total ~= nil then
        local tl = math.max(0, if run.t < 0 then total else run.timeLeft)
        setStr(self, 'hudTime', string.format('%d:%02d', math.floor(tl / 60), math.floor(tl % 60)))
    else
        setStr(self, 'hudTime', '—')
    end
    if d.rounds ~= nil then
        setStr(self, 'hudAmmo', string.format('%d / %d', self.ammo, math.max(0, run.roundsLeft)))
    else
        setStr(self, 'hudAmmo', string.format('%d / %d', self.ammo, self.cap))
    end
    if self.reloadT >= 0 then
        setStr(self, 'prompt', 'RELOADING')
    elseif self.ammo <= 0 and not (d.rounds ~= nil and run.roundsLeft <= 0) then
        setStr(self, 'prompt', 'PRESS R TO RELOAD')
    else
        setStr(self, 'prompt', '')
    end
end

local function advance(self: Range, seconds: number): boolean
    local dt = math.min(seconds, 0.1)
    self.time += dt
    -- Load in steps: native runtimes cut a script call off after 200 ms.
    if self.loadStep < 3 then
        self.loadStep += 1
        local ok = true
        if self.loadStep == 1 then
            ok = loadRange(self)
            if ok then
                stageTargets(self, nil)
            end
        elseif self.loadStep == 2 then
            ok = loadSoldier(self)
        else
            ok = makePipelines(self)
            self.ready = ok and self.range ~= nil and self.soldier ~= nil
        end
        if not ok then
            self.loadStep = 99
        end
        return true
    end
    updateHum(self)
    local run = self.run
    local inDrill = self.screen == 2 and run ~= nil and not run.done

    -- Screens ease.
    ease(self, 'aMenu', if self.screen == 0 then 1 else 0, 9, dt)
    ease(self, 'aBrief', if self.screen == 1 then 1 else 0, 9, dt)
    ease(self, 'aHud', if self.screen == 2 then 1 else 0, 9, dt)
    ease(self, 'aResults', if self.screen == 3 then 1 else 0, 9, dt)
    self.aMenuCam = approach(self.aMenuCam, if self.screen == 0 then 1 else 0, 2.2, dt)
    local diff = difficulty(self)
    setStr(self, 'diffName', diff.name)

    -- Weapon.
    if not inDrill then
        self.stats = loadoutStats(self)
    end
    self.ads = approach(self.ads, if inDrill then self.adsWant else 0, 9 * (0.6 + self.stats[4] / 100), dt)
    setNum(self, 'ads', self.ads)
    self.cooldown = math.max(0, self.cooldown - dt)
    if inDrill and self.trigger and self.cooldown <= 0 then
        shoot(self)
        self.cooldown = math.max(self.cooldown, 60 / (450 + self.stats[6] * 3))
        if self.ammo <= 0 then
            self.trigger = false
        end
    end
    if self.reloadT >= 0 then
        self.reloadT += dt
        setNum(self, 'reloadP', math.clamp(self.reloadT / self.reloadDur, 0, 1))
        if self.reloadT >= self.reloadDur then
            local refill = self.cap
            if run ~= nil and DRILLS[self.drill].rounds ~= nil then
                refill = math.min(self.cap, run.roundsLeft)
            end
            self.ammo = refill
            self.reloadT = -1
            setNum(self, 'reloadP', 0)
        end
    end
    self.recoil = self.recoil * math.exp(-dt * 5.5)
    self.kick = math.max(0, self.kick - dt * 9)
    self.flash = math.max(0, self.flash - dt * 16)
    self.marker = math.max(0, self.marker - dt * 4)
    self.hurt = math.max(0, self.hurt - dt * 2)
    self.lastA = math.max(0, self.lastA - dt * 0.9)
    setNum(self, 'lastA', math.min(1, self.lastA * 2))

    -- Breath: Shift steadies for 4 s, then the shakes set in until you let go.
    if self.holdBreath and self.breath > 0 then
        self.breath = math.max(0, self.breath - dt / 4)
    elseif not self.holdBreath then
        self.breath = math.min(1, self.breath + dt / 3)
    end
    local steady = if self.holdBreath and self.breath > 0 then 0.25 elseif self.holdBreath then 1.8 else 1
    self.swayT += dt
    local amp = (0.38 * (1 - self.ads) + 0.16 * self.ads) * diff.sway * steady * (1.15 - self.stats[4] / 300)
    if not inDrill then
        amp = 0
    end
    local st = self.swayT
    local sway = Vector.xy(math.sin(st * 1.1) * 0.8 + math.sin(st * 2.9 + 1) * 0.25, math.sin(st * 1.7 + 0.5) * 0.6 + math.cos(st * 3.3) * 0.2) * amp

    -- Camera.
    local sight = pickOf(self, 'sight', 2, 2)
    local ads = self.ads
    local menu = self.aMenuCam
    local eye = Vector.lerp(HIP_EYE, if sight == 2 then SCOPE_EYE else ADS_EYE, ads)
    eye = Vector.lerp(eye, MENU_EYE, menu)
    local look = Vector.lerp(HIP_LOOK, MENU_LOOK, menu)
    local fov = HIP_FOV + (ADS_FOV[sight + 1] - HIP_FOV) * ads
    fov = fov + (44 - fov) * menu
    self.fov = fov
    self.scope = if sight == 2 then ads else 0
    local pxPerDeg = self.height / fov
    local p = self.pointer or Vector.xy(self.width * 0.5, self.height * 0.45)
    self.aimScreen = Vector.xy(p.x + (sway.x - self.recoil.x) * pxPerDeg, p.y - (sway.y + self.recoil.y) * pxPerDeg)

    local aspect = self.pxW / math.max(self.pxH, 1)
    local proj = Mat4.perspective(math.rad(fov), aspect, 0.05, 120)
    local viewProj = proj * Mat4.lookAt(eye, look, UP)
    self.viewProj = viewProj
    self.invViewProj = viewProj:invert()
    -- Camera kick (visual only; the aim uses the steady camera).
    local kick = Vector.xyz(0, self.kick * 0.04, 0)
    self.drawViewProj = proj * Mat4.lookAt(eye + kick, look + kick * 6, UP)
    self.eye = eye

    if run ~= nil and self.screen == 2 then
        updateHud(self, run)
    end
    updateDrill(self, dt)

    local ra = self.range
    if ra ~= nil then
        poseTargets(self, ra, dt, inDrill, diff)
    end
    local so = self.soldier
    if so ~= nil then
        poseSoldier(self, so, dt)
    end

    -- Effects age.
    for k = #self.tracers, 1, -1 do
        local tr = self.tracers[k]
        tr.age += dt
        if tr.age > 0.08 then
            table.remove(self.tracers, k)
        end
    end
    for k = #self.impacts, 1, -1 do
        local im = self.impacts[k]
        im.age += dt
        if im.age > 0.35 then
            table.remove(self.impacts, k)
        end
    end
    return true
end

-- ------------------------------------------------------------------ draw
local function line(path: Path, a: Vector, b: Vector)
    path:moveTo(a)
    path:lineTo(b)
end

local function circle(path: Path, c: Vector, r: number, segments: number)
    for k = 0, segments - 1 do
        local a = k / segments * math.pi * 2
        local pt = c + Vector.xy(math.cos(a) * r, math.sin(a) * r)
        if k == 0 then
            path:moveTo(pt)
        else
            path:lineTo(pt)
        end
    end
    path:close()
end

local function alpha(v: number): number
    return math.clamp(math.floor(v + 0.5), 0, 255)
end

local function drawEffects(self: Range, renderer: Renderer)
    local mz, ok = Vector.xy(0, 0), false
    local muzzle = self.muzzle
    if muzzle ~= nil then
        mz, ok = toScreen(self, muzzle)
    end
    local thirdPerson = self.scope < 0.5
    for _, tr in self.tracers do
        local b, okb = toScreen(self, tr.to)
        if ok and okb and thirdPerson then
            local a = Vector.lerp(mz, b, math.clamp(tr.age / 0.08, 0, 0.7))
            local path = Path.new()
            line(path, a, Vector.lerp(a, b, 0.35))
            renderer:drawPath(path, Paint.with({ style = 'stroke', thickness = 2, cap = 'round', color = Color.rgba(255, 220, 140, alpha(200 * (1 - tr.age / 0.08))) }))
        end
    end
    if self.flash > 0 and ok and thirdPerson then
        local r = 26 + 22 * self.flash
        local path = Path.new()
        local spikes = 7
        local rot = self.time * 37
        for k = 0, spikes * 2 - 1 do
            local a = rot + k * math.pi / spikes
            local rr = if k % 2 == 0 then r else r * 0.38
            local pnt = mz + Vector.xy(math.cos(a) * rr, math.sin(a) * rr * 0.7)
            if k == 0 then
                path:moveTo(pnt)
            else
                path:lineTo(pnt)
            end
        end
        path:close()
        renderer:drawPath(path, Paint.with({
            style = 'fill', blendMode = 'additive',
            gradient = Gradient.radial(mz, r, {
                { position = 0, color = Color.rgba(255, 250, 220, alpha(255 * self.flash)) },
                { position = 0.5, color = Color.rgba(255, 170, 60, alpha(200 * self.flash)) },
                { position = 1, color = Color.rgba(255, 90, 20, 0) },
            }),
        }))
    end
    -- Impacts: dust puffs, steel sparks.
    for _, im in self.impacts do
        local s, oks = toScreen(self, im.p)
        if oks then
            local f = im.age / 0.35
            local path = Path.new()
            if im.steel then
                for k = 0, 7 do
                    local a = k * 0.8 + im.p.x * 10
                    local r1 = 4 + 30 * f
                    line(path, s + Vector.xy(math.cos(a) * r1 * 0.4, math.sin(a) * r1 * 0.4), s + Vector.xy(math.cos(a) * r1, math.sin(a) * r1))
                end
                renderer:drawPath(path, Paint.with({ style = 'stroke', thickness = 2, cap = 'round', blendMode = 'additive', color = Color.rgba(255, 200, 110, alpha(255 * (1 - f))) }))
            else
                circle(path, s, 4 + 16 * f, 12)
                renderer:drawPath(path, Paint.with({ style = 'fill', color = Color.rgba(190, 180, 160, alpha(150 * (1 - f))) }))
            end
        end
    end
end

local function drawCrosshair(self: Range, renderer: Renderer)
    local c = self.aimScreen
    local white = Color.rgba(255, 255, 255, 235)
    local shade = Color.rgba(0, 0, 0, 140)
    if self.scope > 0.5 then
        -- Scope reticle: fine cross, thick posts, a red centre dot.
        local R = self.height * 0.42
        local path = Path.new()
        line(path, c + Vector.xy(-R, 0), c + Vector.xy(R, 0))
        line(path, c + Vector.xy(0, -R), c + Vector.xy(0, R))
        renderer:drawPath(path, Paint.with({ style = 'stroke', thickness = 1.5, color = Color.rgba(10, 10, 10, 230) }))
        local posts = Path.new()
        line(posts, c + Vector.xy(-R, 0), c + Vector.xy(-R * 0.35, 0))
        line(posts, c + Vector.xy(R * 0.35, 0), c + Vector.xy(R, 0))
        line(posts, c + Vector.xy(0, R * 0.35), c + Vector.xy(0, R))
        renderer:drawPath(posts, Paint.with({ style = 'stroke', thickness = 6, color = Color.rgba(10, 10, 10, 240) }))
        local dot = Path.new()
        circle(dot, c, 2.5, 12)
        renderer:drawPath(dot, Paint.with({ style = 'fill', color = Color.rgba(255, 60, 40, 255) }))
    elseif self.ads > 0.5 then
        -- Red dot in a ring.
        local dot = Path.new()
        circle(dot, c, 3, 16)
        renderer:drawPath(dot, Paint.with({ style = 'fill', color = Color.rgba(255, 50, 40, 255) }))
        local ring = Path.new()
        circle(ring, c, if pickOf(self, 'sight', 2, 2) == 0 then 16 else 22, 32)
        renderer:drawPath(ring, Paint.with({ style = 'stroke', thickness = 1.5, color = Color.rgba(255, 80, 60, 180) }))
    else
        -- Hip: four lines whose gap shows the recoil.
        local gap = 10 + self.recoil.y * 14 + 6
        local len = 12
        local path = Path.new()
        line(path, c + Vector.xy(-gap - len, 0), c + Vector.xy(-gap, 0))
        line(path, c + Vector.xy(gap, 0), c + Vector.xy(gap + len, 0))
        line(path, c + Vector.xy(0, -gap - len), c + Vector.xy(0, -gap))
        line(path, c + Vector.xy(0, gap), c + Vector.xy(0, gap + len))
        renderer:drawPath(path, Paint.with({ style = 'stroke', thickness = 4, cap = 'round', color = shade }))
        renderer:drawPath(path, Paint.with({ style = 'stroke', thickness = 2, cap = 'round', color = white }))
        local dot = Path.new()
        circle(dot, c, 1.8, 8)
        renderer:drawPath(dot, Paint.with({ style = 'fill', color = white }))
    end
    -- Hit marker.
    if self.marker > 0 then
        local m = 14 + (1 - self.marker) * 6
        local path = Path.new()
        line(path, c + Vector.xy(-m, -m), c + Vector.xy(-m * 0.45, -m * 0.45))
        line(path, c + Vector.xy(m, -m), c + Vector.xy(m * 0.45, -m * 0.45))
        line(path, c + Vector.xy(-m, m), c + Vector.xy(-m * 0.45, m * 0.45))
        line(path, c + Vector.xy(m, m), c + Vector.xy(m * 0.45, m * 0.45))
        local col = if self.markerCiv then Color.rgba(255, 70, 60, alpha(255 * self.marker)) else Color.rgba(255, 255, 255, alpha(255 * self.marker))
        renderer:drawPath(path, Paint.with({ style = 'stroke', thickness = 2.5, cap = 'round', color = col }))
    end
end

local function draw(self: Range, renderer: Renderer)
    ensureTargets(self)
    local canvas, depthView, ubo = self.canvas, self.depthView, self.ubo
    local ra, so, palRange, palSoldier, dvp = self.range, self.soldier, self.palRange, self.palSoldier, self.drawViewProj
    if not self.ready or canvas == nil or depthView == nil or ubo == nil or ra == nil or so == nil or palRange == nil or palSoldier == nil or dvp == nil then
        return
    end
    writePalette(ra, Mat4.identity(), self.palRangeData)
    palRange:write(self.palRangeData)
    writePalette(so, self.object, self.palSoldierData)
    palSoldier:write(self.palSoldierData)

    local d = self.data
    buffer.writef32(d, 0, self.pxW)
    buffer.writef32(d, 4, self.pxH)
    buffer.writef32(d, 8, self.time)
    buffer.writef32(d, 12, self.pxW / math.max(self.pxH, 1))
    dvp:writeToBuffer(d, 16)
    local eye = self.eye
    buffer.writef32(d, 80, eye.x)
    buffer.writef32(d, 84, eye.y)
    buffer.writef32(d, 88, eye.z)
    buffer.writef32(d, 92, self.ads)
    local mz = self.muzzle or Vector.xyz(0, 1.4, 1)
    buffer.writef32(d, 96, mz.x)
    buffer.writef32(d, 100, mz.y)
    buffer.writef32(d, 104, mz.z)
    buffer.writef32(d, 108, self.flash)
    buffer.writef32(d, 112, self.aimScreen.x / math.max(self.width, 1))
    buffer.writef32(d, 116, self.aimScreen.y / math.max(self.height, 1))
    buffer.writef32(d, 120, if self.screen == 2 then self.scope else 0)
    buffer.writef32(d, 124, self.hurt)
    local skin = SKINS[pickOf(self, 'skin', 0, 3) + 1]
    for k = 1, 16 do
        buffer.writef32(d, 128 + (k - 1) * 4, skin[k])
    end
    for k = 1, HOLES do
        local h = self.holes[k]
        local o = 192 + (k - 1) * 16
        buffer.writef32(d, o, h[1])
        buffer.writef32(d, o + 4, h[2])
        buffer.writef32(d, o + 8, h[3])
        buffer.writef32(d, o + 12, h[4])
    end
    ubo:write(d)

    local pass = canvas:beginRenderPass({
        color = { { loadOp = 'clear', storeOp = 'store', clearColor = { 0.04, 0.045, 0.05, 1 } } },
        depthStencil = { view = depthView, depthLoadOp = 'clear', depthStoreOp = 'discard', depthClearValue = 1 },
        label = 'range',
    })
    pass:setPipeline(self.pipelines.mesh)
    pass:setBindGroup(0, self.groups.range)
    pass:setVertexBuffer(0, ra.mesh.vbuf)
    pass:setIndexBuffer(ra.mesh.ibuf, 'uint32')
    pass:drawIndexed(ra.mesh.count)
    if self.scope < 0.6 then
        pass:setBindGroup(0, self.groups.soldier)
        pass:setVertexBuffer(0, so.mesh.vbuf)
        pass:setIndexBuffer(so.mesh.ibuf, 'uint32')
        pass:drawIndexed(so.mesh.count)
    end
    pass:setPipeline(self.pipelines.front)
    pass:setBindGroup(0, self.groups.front)
    pass:draw(3)
    pass:finish()

    renderer:save()
    renderer:transform(Mat2D.withScale(self.width / self.pxW, self.height / self.pxH))
    renderer:drawImage(canvas.image, ImageSampler('clamp', 'clamp', 'bilinear'), 'srcOver', 1)
    renderer:restore()
    drawEffects(self, renderer)
    if self.screen == 2 and self.run ~= nil then
        drawCrosshair(self, renderer)
    end
end

-- ------------------------------------------------------------------ input
-- The HUD buttons keep their clicks: AIM / RELOAD bottom right, END DRILL top right.
local function onButton(self: Range, pos: Vector): boolean
    local u, v = pos.x / math.max(self.width, 1), pos.y / math.max(self.height, 1)
    return (u > 0.77 and v > 0.84) or (u > 0.88 and v < 0.11)
end

local function pointerDown(self: Range, event: PointerEvent)
    -- A HUD button click leaves the aim (and the scope) where it was.
    if onButton(self, event.position) then
        return
    end
    self.pointer = event.position
    if self.screen == 2 then
        self.trigger = true
        if self.cooldown <= 0 then
            shoot(self)
            self.cooldown = 60 / (450 + self.stats[6] * 3)
        end
    end
end

local function pointerMove(self: Range, event: PointerEvent)
    if self.screen ~= 2 or not onButton(self, event.position) then
        self.pointer = event.position
    end
end

local function pointerUp(self: Range, event: PointerEvent)
    self.trigger = false
end

local function pointerExit(self: Range, event: PointerEvent)
    self.trigger = false
end

local function keyboardEvent(self: Range, event: KeyboardEvent): boolean
    local k = event.key
    if k == 340 or k == 344 then -- Shift
        self.holdBreath = event.phase ~= 'up'
        return true
    end
    if event.phase ~= 'down' or self.screen ~= 2 then
        return false
    end
    if k == 32 or k == 81 then -- Space, Q
        self.adsWant = 1 - self.adsWant
    elseif k == 82 then -- R
        startReload(self)
    else
        return false
    end
    return true
end

return function(context: Context): Layout<Range>
    return {
        context = nil, vm = nil, canvas = nil, depth = nil, depthView = nil,
        pipelines = {}, groups = {}, ubo = nil, palRange = nil, palSoldier = nil,
        data = buffer.create(UBO_SIZE),
        palRangeData = buffer.create(PALETTE * 64),
        palSoldierData = buffer.create(PALETTE * 64),
        range = nil, soldier = nil, targets = {}, ready = false, loadStep = 0,
        width = 0, height = 0, pxW = 0, pxH = 0, time = 0,
        sounds = {}, hum = nil, humEnd = 0,
        alpha = {}, screen = 0, drill = 1, run = nil, best = { 0, 0, 0, 0, 0, 0 },
        ads = 0, adsWant = 0, trigger = false, cooldown = 0, ammo = 30, cap = 30, reloadT = -1, reloadDur = 2.4,
        stats = table.clone(BASE), recoil = Vector.xy(0, 0), kick = 0, flash = 0, marker = 0, markerCiv = false, hurt = 0,
        lastA = 0, goT = 0, breath = 1, holdBreath = false, swayT = 0, fov = HIP_FOV,
        pointer = nil, aimScreen = Vector.xy(960, 480),
        holes = {}, holeNext = 1, tracers = {}, impacts = {},
        aimW = 0, idleT = 0, aimT = 0, fireT = -1, yaw = 0, object = Mat4.identity(), muzzle = nil,
        aMenuCam = 1, viewProj = nil, invViewProj = nil, drawViewProj = nil, eye = HIP_EYE, scope = 0,
        init = init, resize = resize, advance = advance, draw = draw,
        pointerDown = pointerDown, pointerMove = pointerMove, pointerUp = pointerUp, pointerExit = pointerExit,
        keyboardEvent = keyboardEvent,
    }
end
