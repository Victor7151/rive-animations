--!strict
-- Hero Select stage: Mixamo's Remy (remy.glb + remy_*.jpg/png, converted by
-- tools/mixamo_convert.py) on the Energy Shield base, rendered in a GPU Canvas.
--
-- View model `HeroSelect`:
--   skin (0..4)        a change sweeps a scan line up the hero
--   mythicUnlocked     the Mythic skin is a hologram until this is true
--   emote / attack     triggers: Wave / the magic attack (with VFX)
--   skinName, skinRarity, rarityColor   written here for the UI
-- State machine, through the keyed `mode` and `power` inputs:
--   mode 0 intro, 1 browse, 2 denied (No), 3 locked in (Victory, then Dance)

local GLTF = require('gltf')
local Anim = require('anim')

type Skin = {
    name: string,
    rarity: string,
    tier: { number },  -- rarity colour, 0..255
    main: { number },  -- tops, rims, spell colour
    acc: { number },   -- bottoms, shoes
    emissive: number,
    iridescent: number,
    recolor: number,   -- 0 keeps the original textures
}

local SKINS: { Skin } = {
    { name = 'STREET', rarity = 'COMMON', tier = { 148, 163, 184 }, main = { 1.0, 0.55, 0.2 }, acc = { 0.4, 0.42, 0.46 }, emissive = 0.3, iridescent = 0, recolor = 0 },
    { name = 'FROST BYTE', rarity = 'RARE', tier = { 56, 189, 248 }, main = { 0.25, 0.72, 1.0 }, acc = { 0.85, 0.9, 0.96 }, emissive = 0.8, iridescent = 0, recolor = 0.9 },
    { name = 'VOID WALKER', rarity = 'EPIC', tier = { 168, 85, 247 }, main = { 0.6, 0.25, 1.0 }, acc = { 0.12, 0.1, 0.18 }, emissive = 1.1, iridescent = 0, recolor = 0.92 },
    { name = 'SOLAR CROWN', rarity = 'LEGENDARY', tier = { 251, 191, 36 }, main = { 1.0, 0.72, 0.15 }, acc = { 0.95, 0.92, 0.84 }, emissive = 1.3, iridescent = 0, recolor = 0.92 },
    { name = 'PRISM', rarity = 'MYTHIC', tier = { 244, 63, 94 }, main = { 0.95, 0.3, 0.6 }, acc = { 0.14, 0.14, 0.2 }, emissive = 1.5, iridescent = 1, recolor = 0.95 },
}
local MYTHIC = 5

-- glTF material names (set by the converter) -> shader material numbers.
local MATERIALS: { [string]: number } = {
    slot_body = 0, slot_top = 1, slot_bottom = 2, slot_shoes = 3, slot_hair = 4,
}
local PEDESTAL_MATERIAL = 5
local TEXTURES = { 'remy_body', 'remy_top', 'remy_bottom', 'remy_shoes', 'remy_hair' }

-- The magic attack, measured from the clip's hand path (tools/mixamo_convert.py):
-- hands rise from 0.45 s, peak overhead at 1.0 s, slam the ground at 1.38 s.
local CHARGE_START, CHARGE_FULL, IMPACT = 0.45, 1.0, 1.38

type Action = { clip: GLTF.Clip, t: number, loop: boolean, fadeOut: number, after: string? }

type Mesh = { vbuf: GPUBuffer, ibuf: GPUBuffer, count: number, palette: GPUBuffer, group: GPUBindGroup? }

type Stage = {
    context: Context?,
    canvas: GPUCanvas?,
    depth: GPUTexture?,
    depthView: GPUTextureView?,
    ubo: GPUBuffer?,
    uboData: buffer,
    paletteData: buffer,
    pipelines: { [string]: GPUPipeline },
    groups: { [string]: GPUBindGroup },
    images: { Image },
    sampler: GPUSampler?,
    texWait: number,
    warmDraws: number,
    hero: Mesh?,
    pedestal: Mesh?,
    anim: Anim.State?,
    model: GLTF.Model?,
    leftHand: number,
    rightHand: number,
    ready: boolean,
    width: number,
    height: number,
    pxWidth: number,
    pxHeight: number,

    time: number,
    baseT: number,
    actions: { Action },
    heroScale: number,
    heroYaw: number,
    yawVel: number,
    dragging: boolean,
    lastX: number,
    shake: number,

    skin: number,
    prevSkin: number,
    swapT: number,
    burst: number,
    lastMode: number,
    mythicUnlocked: boolean,
    magicImpact: number, -- seconds since the spell landed, <0 none

    nameProp: Property<string>?,
    rarityProp: Property<string>?,
    colorProp: Property<Color>?,

    mode: Input<number>,
    power: Input<number>,
}

local UBO_SIZE = 304
local PALETTE_MAX = 160
local PALETTE_BYTES = PALETTE_MAX * 64
local DEPTH: 'depth32float' = 'depth32float'
local HERO_HEIGHT = 1.45
local PEDESTAL_TOP = 0.075
local SWAP_TIME = 0.75
local SPARKS = 280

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
local ADDITIVE: BlendState = {
    srcColor = 'one', dstColor = 'one', colorOp = 'add',
    srcAlpha = 'zero', dstAlpha = 'one', alphaOp = 'add',
}

local S = {}

function S.fail(message: string)
    print('hero-select ERROR: ' .. message)
end

function S.locked(self: Stage, index: number): boolean
    return index == MYTHIC and not self.mythicUnlocked
end

function S.play(self: Stage, name: string, loop: boolean, after: string?)
    local model = self.model
    local clip = if model then model.clips[name] else nil
    if clip == nil then
        S.fail('no clip named ' .. name)
        return
    end
    for _, a in self.actions do
        a.fadeOut = math.max(a.fadeOut, 0.0001)
        a.loop = false
        a.after = nil
    end
    table.insert(self.actions, { clip = clip, t = 0, loop = loop, fadeOut = 0, after = after })
end

function S.stopLoops(self: Stage)
    for _, a in self.actions do
        a.after = nil
        if a.loop then
            a.loop = false
            a.fadeOut = 0.0001
        end
    end
end

-- The magic attack's progress, or nil when it is not playing.
function S.magicTime(self: Stage): number?
    for _, a in self.actions do
        if a.clip.name == 'Magic' and a.fadeOut == 0 then
            return a.t
        end
    end
    return nil
end

function S.setSkin(self: Stage, index: number, animate: boolean)
    index = math.clamp(math.floor(index + 0.5), 0, #SKINS - 1) + 1
    if index == self.skin then
        return
    end
    self.prevSkin = self.skin
    self.skin = index
    self.swapT = if animate then 0 else -1
    local np, rp, cp = self.nameProp, self.rarityProp, self.colorProp
    if np then
        np.value = SKINS[index].name
    end
    if rp then
        rp.value = if S.locked(self, index) then 'MYTHIC · LOCKED' else SKINS[index].rarity
    end
    if cp then
        local t = SKINS[index].tier
        cp.value = Color.rgb(t[1], t[2], t[3])
    end
    if animate and not S.locked(self, index) and S.magicTime(self) == nil then
        S.play(self, 'ThumbsUp', false)
    end
end

function S.findNode(model: GLTF.Model, suffix: string): number
    for i, name in model.names do
        if string.sub(name, -#suffix) == suffix then
            return i
        end
    end
    return 0
end

function S.upload(self: Stage, context: Context): boolean
    local heroBlob = context:blob('remy')
    local baseBlob = context:blob('energy_shield')
    if heroBlob == nil or baseBlob == nil then
        S.fail('missing blob: ' .. (if heroBlob == nil then 'remy' else 'energy_shield'))
        return false
    end
    local started = os.clock()
    local model, err = GLTF.load(heroBlob.data, nil, nil, MATERIALS)
    if model == nil then
        S.fail('remy.glb import failed: ' .. tostring(err))
        return false
    end
    local loadMs = (os.clock() - started) * 1000
    if model.paletteSize > PALETTE_MAX then
        S.fail('remy needs ' .. tostring(model.paletteSize) .. ' palette matrices, shader holds ' .. tostring(PALETTE_MAX))
        return false
    end
    for _, name in { 'Idle', 'Wave', 'Magic', 'ThumbsUp', 'No', 'Victory', 'Dance' } do
        if model.clips[name] == nil then
            S.fail('remy.glb has no animation ' .. name .. ' (has: ' .. table.concat(model.clipNames, ', ') .. ')')
            return false
        end
    end
    self.leftHand = S.findNode(model, 'LeftHand')
    self.rightHand = S.findNode(model, 'RightHand')
    if self.leftHand == 0 or self.rightHand == 0 then
        S.fail('remy.glb has no LeftHand / RightHand bones')
        return false
    end
    local base, err2 = GLTF.load(baseBlob.data, PEDESTAL_MATERIAL, 'base')
    if base == nil or base.vertexCount == 0 then
        S.fail('energy_shield.glb base import failed: ' .. tostring(err2 or 'no node named base'))
        return false
    end
    self.model = model
    self.anim = Anim.new(model)
    self.heroScale = HERO_HEIGHT / math.max(model.maxY - model.minY, 0.001)

    local function mesh(m: GLTF.Model, label: string): Mesh
        return {
            vbuf = GPUBuffer.new({ size = buffer.len(m.vertices), usage = 'vertex', data = m.vertices, immutable = true, label = label .. ' vertices' }),
            ibuf = GPUBuffer.new({ size = buffer.len(m.indices), usage = 'index', data = m.indices, immutable = true, label = label .. ' indices' }),
            count = m.indexCount,
            palette = GPUBuffer.new({ size = PALETTE_BYTES, usage = 'uniform', label = label .. ' palette' }),
        }
    end
    self.hero = mesh(model, 'hero')
    local ped = mesh(base, 'pedestal')
    local id = Mat4.identity()
    local pd = buffer.create(PALETTE_BYTES)
    for i = 0, PALETTE_MAX - 1 do
        id:writeToBuffer(pd, i * 64)
    end
    ped.palette:write(pd)
    self.pedestal = ped

    for _, name in TEXTURES do
        local img = context:image(name)
        if img == nil then
            S.fail('missing image asset ' .. name)
            return false
        end
        table.insert(self.images, img)
    end
    print(string.format('hero-select: remy %d vertices, %d triangles, %d bones, %d palette, y %.2f..%.2f, parsed in %.0f ms; clips: %s',
        model.vertexCount, model.indexCount // 3, #model.skins > 0 and #model.skins[1].joints or 0,
        model.paletteSize, model.minY, model.maxY, loadMs, table.concat(model.clipNames, ' ')))
    return true
end

function S.buildPipelines(self: Stage, context: Context, format: ColorFormat): boolean
    local shader = context:shader('hero')
    if shader == nil then
        S.fail('shader "hero" not found or failed to compile')
        return false
    end
    local ok, err = pcall(function()
        local function fx(name: string, vs: string, fs: string, blend: BlendState?, layout: { VertexBufferLayout }?,
            compare: CompareFunction, write: boolean)
            self.pipelines[name] = GPUPipeline.new({
                vertex = { module = shader, entryPoint = vs },
                fragment = { module = shader, entryPoint = fs },
                vertexLayout = layout or {},
                colorTargets = { { format = format, blend = blend } },
                depthStencil = { format = DEPTH, compare = compare, write = write },
                cullMode = 'none',
            })
        end
        fx('bg', 'vs_bg', 'fs_bg', nil, nil, 'always', false)
        fx('floor', 'vs_floor', 'fs_floor', PREMULT, nil, 'less', false)
        fx('char', 'vs_char', 'fs_char', PREMULT, LAYOUT, 'less', true)
        fx('circle', 'vs_circle', 'fs_circle', ADDITIVE, nil, 'less-equal', false)
        fx('orb', 'vs_orb', 'fs_orb', ADDITIVE, nil, 'always', false)
        fx('spark', 'vs_spark', 'fs_spark', ADDITIVE, nil, 'less', false)
        fx('pillar', 'vs_pillar', 'fs_pillar', ADDITIVE, nil, 'less', false)
    end)
    if not ok then
        S.fail('pipeline: ' .. tostring(err))
        return false
    end
    local ubo = GPUBuffer.new({ size = UBO_SIZE, usage = 'uniform', label = 'stage uniforms' })
    self.ubo = ubo
    self.sampler = GPUSampler.new({ min = 'linear', mag = 'linear', mipmap = 'linear', wrapU = 'repeat', wrapV = 'repeat' })
    for _, name in { 'bg', 'floor', 'circle', 'orb', 'spark', 'pillar' } do
        self.groups[name] = GPUBindGroup.new({
            layout = self.pipelines[name]:getBindGroupLayout(0),
            ubos = { { slot = 0, buffer = ubo } },
        })
    end
    return true
end

-- The character's bind group needs the decoded textures; images decode
-- after init on the web, so it is made on the first frame they are ready.
function S.ensureCharGroups(self: Stage): boolean
    local hero, ped, ubo, sampler = self.hero, self.pedestal, self.ubo, self.sampler
    if hero == nil or ped == nil or ubo == nil or sampler == nil then
        return false
    end
    if hero.group ~= nil then
        return true
    end
    -- advance() counts frames once every image has decoded; take the views a
    -- few frames later, once the runtime has uploaded the pixels.
    if self.texWait < 4 or self.warmDraws < 2 then
        return false
    end
    print(string.format('hero-select: textures bound (%dx%d) after %d decoded frames',
        self.images[1].width, self.images[1].height, self.texWait))
    local textures: { TextureEntry } = {}
    for i, img in self.images do
        table.insert(textures, { slot = 2 + i, view = img:view() })
    end
    local layout = self.pipelines.char:getBindGroupLayout(0)
    for _, m in { hero, ped } do
        m.group = GPUBindGroup.new({
            layout = layout,
            ubos = { { slot = 0, buffer = ubo }, { slot = 1, buffer = m.palette } },
            samplers = { { slot = 2, sampler = sampler } },
            textures = textures,
        })
    end
    return true
end

function S.ensureTargets(self: Stage)
    local context = self.context
    if context == nil or self.pxWidth < 1 or self.pxHeight < 1 then
        return
    end
    local canvas = self.canvas
    if canvas == nil then
        canvas = context:gpuCanvas({ width = self.pxWidth, height = self.pxHeight })
        self.canvas = canvas
    elseif canvas.width ~= self.pxWidth or canvas.height ~= self.pxHeight then
        canvas:resize(self.pxWidth, self.pxHeight)
    elseif self.depth ~= nil then
        return
    end
    local depth = GPUTexture.new({ width = self.pxWidth, height = self.pxHeight, format = DEPTH, renderTarget = true, label = 'stage depth' })
    self.depth = depth
    self.depthView = depth:view()
end

local function init(self: Stage, context: Context): boolean
    self.context = context
    local vm = context:viewModel()
    if vm == nil then
        return true -- the instance before binding; it is replaced
    end
    if not S.upload(self, context) then
        return true
    end
    local probe = context:gpuCanvas({ width = 4, height = 4 })
    if not S.buildPipelines(self, context, probe.format) then
        return true
    end

    self.nameProp = vm:getString('skinName')
    self.rarityProp = vm:getString('skinRarity')
    self.colorProp = vm:getColor('rarityColor')
    local unlock = vm:getBoolean('mythicUnlocked')
    if unlock then
        self.mythicUnlocked = unlock.value
        unlock:addListener(function()
            self.mythicUnlocked = unlock.value
            local rp = self.rarityProp
            if rp then
                rp.value = if S.locked(self, self.skin) then 'MYTHIC · LOCKED' else SKINS[self.skin].rarity
            end
            context:markNeedsUpdate()
        end)
    end
    local skin = vm:getNumber('skin')
    if skin then
        self.skin = 0
        S.setSkin(self, skin.value, false)
        skin:addListener(function()
            S.setSkin(self, skin.value, true)
            context:markNeedsUpdate()
        end)
    else
        S.fail('view model has no number "skin"')
    end
    local emote = vm:getTrigger('emote')
    if emote then
        emote:addListener(function()
            if self.mode >= 0.5 and self.mode < 2.5 and S.magicTime(self) == nil then
                S.play(self, 'Wave', false)
            end
            context:markNeedsUpdate()
        end)
    end
    local attack = vm:getTrigger('attack')
    if attack then
        attack:addListener(function()
            -- A locked skin is only a preview: it cannot cast.
            if self.mode >= 0.5 and self.mode < 2.5 and not S.locked(self, self.skin) and S.magicTime(self) == nil then
                self.magicImpact = -1
                S.play(self, 'Magic', false)
            end
            context:markNeedsUpdate()
        end)
    end
    self.ready = true
    print('hero-select: ready')
    return true
end

local function resize(self: Stage, size: Vector, scale: number)
    self.width = size.x
    self.height = size.y
    self.pxWidth = math.max(1, math.floor(size.x * scale + 0.5))
    self.pxHeight = math.max(1, math.floor(size.y * scale + 0.5))
    S.ensureTargets(self)
end

local function update(self: Stage)
    local m = math.floor(self.mode + 0.5)
    if m == self.lastMode or not self.ready then
        return
    end
    local last = self.lastMode
    self.lastMode = m
    if m == 2 then
        S.play(self, 'No', false)
    elseif m == 3 then
        self.burst = 0
        S.play(self, 'Victory', false, 'Dance')
    elseif m == 1 and last == 3 then
        S.stopLoops(self)
    end
end

local function advance(self: Stage, seconds: number): boolean
    local dt = math.min(seconds, 0.1)
    if self.ready and (self.hero == nil or (self.hero :: Mesh).group == nil) then
        local decoded = #self.images > 0
        for _, img in self.images do
            decoded = decoded and img.width > 0
        end
        if decoded then
            self.texWait += 1
            S.ensureCharGroups(self)
        end
    end
    self.time += dt
    self.baseT += dt
    if self.swapT >= 0 then
        self.swapT += dt
        if self.swapT > SWAP_TIME then
            self.swapT = -1
        end
    end
    if self.burst >= 0 then
        self.burst += dt
        if self.burst > 4 then
            self.burst = -1
        end
    end
    if self.magicImpact >= 0 then
        self.magicImpact += dt
        if self.magicImpact > 3 then
            self.magicImpact = -1
        end
    end
    self.shake = math.max(self.shake - dt, 0)

    local keep: { Action } = {}
    local queued: Action? = nil
    for _, a in self.actions do
        local before = a.t
        a.t += dt
        if a.fadeOut > 0 then
            a.fadeOut += dt
        end
        if a.clip.name == 'Magic' and a.fadeOut == 0 and before < IMPACT and a.t >= IMPACT then
            self.magicImpact = 0
            self.shake = 0.35
        end
        local ending = not a.loop and a.t >= a.clip.duration - 0.25
        if ending and a.after ~= nil and self.model ~= nil then
            local nextClip = (self.model :: GLTF.Model).clips[a.after :: string]
            a.after = nil
            a.fadeOut = 0.0001
            if nextClip then
                local nextAction: Action = { clip = nextClip, t = 0, loop = true, fadeOut = 0, after = nil }
                queued = nextAction
            end
        end
        local done = a.fadeOut > 0.25 or (not a.loop and a.t >= a.clip.duration)
        if not done then
            table.insert(keep, a)
        end
    end
    if queued ~= nil then
        table.insert(keep, queued :: Action)
    end
    self.actions = keep

    if not self.dragging then
        self.heroYaw += self.yawVel * dt
        self.yawVel *= math.exp(-dt * 4)
        if math.abs(self.yawVel) < 0.3 then
            self.heroYaw *= math.exp(-dt * 1.5)
        end
    end
    return true
end

local function weightOf(a: Action): number
    local w = math.min(a.t / 0.2, 1)
    if a.fadeOut > 0 then
        w *= math.max(1 - a.fadeOut / 0.25, 0)
    elseif not a.loop then
        w *= math.clamp((a.clip.duration - a.t) / 0.25, 0, 1)
    end
    return w
end

local function writeSkin(data: buffer, offset: number, sk: Skin, holo: boolean)
    buffer.writef32(data, offset, sk.main[1])
    buffer.writef32(data, offset + 4, sk.main[2])
    buffer.writef32(data, offset + 8, sk.main[3])
    buffer.writef32(data, offset + 16, sk.acc[1])
    buffer.writef32(data, offset + 20, sk.acc[2])
    buffer.writef32(data, offset + 24, sk.acc[3])
    buffer.writef32(data, offset + 32, sk.emissive)
    buffer.writef32(data, offset + 36, sk.iridescent)
    buffer.writef32(data, offset + 40, if holo then 1 else 0)
    buffer.writef32(data, offset + 44, sk.recolor)
end

local function smooth(e0: number, e1: number, x: number): number
    local t = math.clamp((x - e0) / (e1 - e0), 0, 1)
    return t * t * (3 - 2 * t)
end

local function draw(self: Stage, renderer: Renderer)
    S.ensureTargets(self)
    -- Until the textures are bound, draw each one once (1 px, invisible) so
    -- the runtime creates its GPU texture for image:view() to wrap.
    local heroMesh = self.hero
    if heroMesh ~= nil and heroMesh.group == nil and #self.images > 0 then
        local sampler = ImageSampler('clamp', 'clamp', 'bilinear')
        for _, img in self.images do
            if img.width > 0 then
                renderer:save()
                renderer:transform(Mat2D.withScale(1 / img.width, 1 / img.height))
                renderer:drawImage(img, sampler, 'srcOver', 0.001)
                renderer:restore()
            end
        end
        self.warmDraws += 1
    end
    local canvas, depthView, ubo = self.canvas, self.depthView, self.ubo
    local hero, ped, anim, model = self.hero, self.pedestal, self.anim, self.model
    if not self.ready or canvas == nil or depthView == nil or ubo == nil or hero == nil or ped == nil
        or anim == nil or model == nil or not S.ensureCharGroups(self) then
        return
    end

    Anim.reset(anim)
    local idle = model.clips.Idle
    Anim.apply(anim, idle, self.baseT % idle.duration, 1)
    for _, a in self.actions do
        local t = if a.loop then a.t % a.clip.duration else math.min(a.t, a.clip.duration)
        Anim.apply(anim, a.clip, t, weightOf(a))
    end
    local object = Mat4.fromTranslation(0, PEDESTAL_TOP - model.minY * self.heroScale, 0)
        * Mat4.fromRotationY(self.heroYaw) * Mat4.fromScale(self.heroScale)
    Anim.writePalette(anim, object, self.paletteData)
    hero.palette:write(self.paletteData)

    local data = self.uboData
    local aspect = self.pxWidth / math.max(self.pxHeight, 1)
    local dist = 4.6 * math.max(1, 1.25 / aspect)
    local sx, sy = 0, 0
    if self.shake > 0 then
        local k = self.shake / 0.35
        sx = math.sin(self.time * 71) * 0.035 * k
        sy = math.sin(self.time * 53 + 1.3) * 0.03 * k
    end
    local target = Vector.xyz(sx, 0.86 + sy, 0)
    local pitch = math.rad(7)
    local eye = Vector.xyz(sx, target.y + dist * math.sin(pitch), dist * math.cos(pitch))
    local view = Mat4.lookAt(eye, target, Vector.xyz(0, 1, 0))
    local viewProj = Mat4.perspective(math.rad(30), aspect, 0.05, 60) * view
    viewProj:writeToBuffer(data, 0)
    buffer.writef32(data, 64, eye.x)
    buffer.writef32(data, 68, eye.y)
    buffer.writef32(data, 72, eye.z)
    buffer.writef32(data, 76, self.time)

    local sk = SKINS[self.skin]
    writeSkin(data, 80, sk, S.locked(self, self.skin))
    writeSkin(data, 128, SKINS[self.prevSkin] or sk, S.locked(self, self.prevSkin))

    local lo = PEDESTAL_TOP - 0.05
    local hi = PEDESTAL_TOP + HERO_HEIGHT + 0.08
    local swapping = self.swapT >= 0
    local k = if swapping then math.clamp(self.swapT / SWAP_TIME, 0, 1) else 1
    k = 1 - (1 - k) * (1 - k)
    buffer.writef32(data, 176, lo + (hi - lo) * k)
    buffer.writef32(data, 180, if swapping then 1 else 0)
    buffer.writef32(data, 184, self.burst)
    buffer.writef32(data, 188, math.clamp(self.power, 0, 1))
    buffer.writef32(data, 192, self.pxWidth)
    buffer.writef32(data, 196, self.pxHeight)
    buffer.writef32(data, 200, self.mode)
    buffer.writef32(data, 204, 0.5 + 0.5 * math.sin(self.time * 2.2))
    buffer.writef32(data, 208, view.m11)
    buffer.writef32(data, 212, view.m12)
    buffer.writef32(data, 216, view.m13)
    buffer.writef32(data, 224, view.m21)
    buffer.writef32(data, 228, view.m22)
    buffer.writef32(data, 232, view.m23)

    -- Magic: hands from the posed skeleton, timeline from the clip.
    local mt = S.magicTime(self)
    local charge, circle = 0, 0
    if mt then
        charge = smooth(CHARGE_START, CHARGE_FULL, mt) * (1 - smooth(IMPACT - 0.05, IMPACT + 0.05, mt))
        circle = smooth(0.25, 1.0, mt)
    end
    if self.magicImpact >= 0 then
        circle = math.max(circle, 1 + 1.5 * math.exp(-self.magicImpact * 3)) * (1 - smooth(1.2, 2.2, self.magicImpact))
    end
    local hands = { self.leftHand, self.rightHand }
    for h, node in hands do
        local w = Mat4.identity()
        Mat4.multiply(w, object, anim.world[node])
        local base = 240 + (h - 1) * 16
        buffer.writef32(data, base, w.m14)
        buffer.writef32(data, base + 4, w.m24)
        buffer.writef32(data, base + 8, w.m34)
        local flick = 1 + 0.08 * math.sin(self.time * 40 + h)
        buffer.writef32(data, base + 12, (0.06 + 0.16 * charge) * flick * (if charge > 0.01 then 1 else 0))
    end
    buffer.writef32(data, 272, charge)
    buffer.writef32(data, 276, self.magicImpact)
    buffer.writef32(data, 280, circle)
    buffer.writef32(data, 284, mt or -1)
    local spell = sk.main
    if sk.iridescent > 0.5 then
        local h = (self.time * 0.15) % 1
        spell = { 0.6 + 0.4 * math.cos(6.283 * h), 0.6 + 0.4 * math.cos(6.283 * (h - 0.33)), 0.6 + 0.4 * math.cos(6.283 * (h - 0.66)) }
    end
    buffer.writef32(data, 288, spell[1])
    buffer.writef32(data, 292, spell[2])
    buffer.writef32(data, 296, spell[3])
    ubo:write(data)

    local pass = canvas:beginRenderPass({
        color = { { loadOp = 'clear', storeOp = 'store', clearColor = { 0, 0, 0, 1 } } },
        depthStencil = { view = depthView, depthLoadOp = 'clear', depthStoreOp = 'discard', depthClearValue = 1 },
        label = 'hero select',
    })
    local p, g = self.pipelines, self.groups
    local function simple(name: string, vertices: number, instances: number?)
        pass:setPipeline(p[name])
        pass:setBindGroup(0, g[name])
        pass:draw(vertices, instances)
    end
    local function drawMesh(m: Mesh)
        local bg = m.group
        if bg == nil then
            return
        end
        pass:setBindGroup(0, bg)
        pass:setVertexBuffer(0, m.vbuf)
        pass:setIndexBuffer(m.ibuf, 'uint32')
        pass:drawIndexed(m.count)
    end

    simple('bg', 3)
    pass:setPipeline(p.char)
    drawMesh(ped)
    simple('floor', 6)
    if circle > 0.001 then
        simple('circle', 6)
    end
    pass:setPipeline(p.char)
    drawMesh(hero)
    if charge > 0.001 or self.magicImpact >= 0 then
        simple('spark', 6, SPARKS)
    end
    if self.magicImpact >= 0 then
        simple('pillar', 6)
    end
    if charge > 0.01 then
        simple('orb', 6, 2)
    end
    pass:finish()

    renderer:save()
    renderer:transform(Mat2D.withScale(self.width / self.pxWidth, self.height / self.pxHeight))
    renderer:drawImage(canvas.image, ImageSampler('clamp', 'clamp', 'bilinear'), 'srcOver', 1)
    renderer:restore()
end

local function inside(self: Stage, pos: Vector): boolean
    return pos.x >= 0 and pos.y >= 0 and pos.x <= self.width and pos.y <= self.height
end

local function pointerDown(self: Stage, event: PointerEvent)
    if not inside(self, event.position) then
        return
    end
    self.dragging = true
    self.lastX = event.position.x
    self.yawVel = 0
    event:hit()
end

local function pointerMove(self: Stage, event: PointerEvent)
    if not self.dragging then
        return
    end
    local dx = event.position.x - self.lastX
    self.lastX = event.position.x
    self.heroYaw += dx * 0.012
    self.yawVel = dx * 0.012 * 60
    event:hit()
end

local function pointerUp(self: Stage, event: PointerEvent)
    if self.dragging then
        self.dragging = false
        event:hit()
    end
end

local function pointerExit(self: Stage, event: PointerEvent)
    self.dragging = false
end

return function(context: Context): Layout<Stage>
    return {
        context = nil,
        canvas = nil,
        depth = nil,
        depthView = nil,
        ubo = nil,
        uboData = buffer.create(UBO_SIZE),
        paletteData = buffer.create(PALETTE_BYTES),
        pipelines = {},
        groups = {},
        images = {},
        sampler = nil,
        texWait = 0,
        warmDraws = 0,
        hero = nil,
        pedestal = nil,
        anim = nil,
        model = nil,
        leftHand = 0,
        rightHand = 0,
        ready = false,
        width = 0,
        height = 0,
        pxWidth = 0,
        pxHeight = 0,
        time = 0,
        baseT = 0,
        actions = {},
        heroScale = 1,
        heroYaw = 0,
        yawVel = 0,
        dragging = false,
        lastX = 0,
        shake = 0,
        skin = 1,
        prevSkin = 1,
        swapT = -1,
        burst = -1,
        lastMode = -1,
        mythicUnlocked = false,
        magicImpact = -1,
        nameProp = nil,
        rarityProp = nil,
        colorProp = nil,
        mode = 1,
        power = 1,
        init = init,
        resize = resize,
        update = update,
        advance = advance,
        draw = draw,
        pointerDown = pointerDown,
        pointerMove = pointerMove,
        pointerUp = pointerUp,
        pointerExit = pointerExit,
    }
end
