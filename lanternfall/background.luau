--!strict
-- Lanternfall backdrop: the procedural storm coast (lanternfall.wgsl) with the
-- 3D lighthouse (lighthouse.glb) standing on its cliff.
--
-- Inputs (keyed or bound in the scene):
--   fog      0..1 fog surge, used to hide screen swaps
--   dim      0..1 darken for submenus
--   intro    0..1 fade-in
--   preset   0 = main view, 1..3 = save-slot thumbnails (static framing)
--   beam     extra lighthouse beam brightness
-- The pointer adds a gentle parallax (events are read, never claimed).
--
-- The lens is spun here, then projected: where the lamp and each beam arm
-- land on screen goes to the shader, so the drawn beam always leaves the
-- model's lens.

local GLTF = require('gltf')

type Mesh = { vbuf: GPUBuffer, ibuf: GPUBuffer, count: number }

type Bg = {
    context: Context?,
    canvas: GPUCanvas?,
    depth: GPUTexture?,
    depthView: GPUTextureView?,
    pipelines: { [string]: GPUPipeline },
    groups: { [string]: GPUBindGroup },
    ubo: GPUBuffer?,
    paletteBuf: GPUBuffer?,
    mesh: Mesh?,
    model: GLTF.Model?,
    lensNode: number,
    lensY: number,
    data: buffer,
    paletteData: buffer,
    width: number,
    height: number,
    pxW: number,
    pxH: number,
    time: number,
    flash: number,
    nextFlash: number,
    flashAge: number,
    targetPar: Vector,
    par: Vector,
    fog: Input<number>,
    dim: Input<number>,
    intro: Input<number>,
    preset: Input<number>,
    beam: Input<number>,
}

local UBO_SIZE = 192
local PALETTE = 16
local DEPTH: 'depth32float' = 'depth32float'

-- glTF material name -> the number fs_mesh switches on.
local MATERIALS: { [string]: number } = {
    StoneDark = 0, StoneLight = 1, StoneBase = 2, Iron = 3, Glass = 4, Lamp = 5,
    WindowLit = 6, Wood = 7, Cottage = 8, Slate = 9, Rock = 10, Moss = 11,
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

-- Where the lighthouse stands, in screen uv (y up).
local LH_X = 0.80
local LH_SINK = 0.034     -- sink the rock base into the cliff
local LAMP_HEIGHT = 0.30  -- base to lens, as a fraction of screen height
local SPIN = 0.55         -- lens turns, radians per second

-- Camera: a little left of the tower, near lamp height so the beam sweeps
-- flat across the sky; long lens.
local EYE = Vector.xyz(-24, 21, 84)
local TARGET = Vector.xyz(1.5, 13, 0)
local FOV = math.rad(17)

-- ------------------------------------------------------------------ cliff
-- A copy of lanternfall.wgsl's noise and cliffTop, to find the cliff edge.
local function fract(x: number): number
    return x - math.floor(x)
end

local function hash21(x: number, y: number): number
    local qx, qy = fract(x * 123.34), fract(y * 456.21)
    local d = qx * (qx + 45.32) + qy * (qy + 45.32)
    qx += d
    qy += d
    return fract(qx * qy)
end

local function noise(x: number, y: number): number
    local ix, iy = math.floor(x), math.floor(y)
    local fx, fy = x - ix, y - iy
    local wx, wy = fx * fx * (3 - 2 * fx), fy * fy * (3 - 2 * fy)
    local a = hash21(ix, iy) + (hash21(ix + 1, iy) - hash21(ix, iy)) * wx
    local b = hash21(ix, iy + 1) + (hash21(ix + 1, iy + 1) - hash21(ix, iy + 1)) * wx
    return a + (b - a) * wy
end

local function fbm(x: number, y: number): number
    local a, s = 0.5, 0
    for _ = 1, 5 do
        s += a * noise(x, y)
        x, y = x * 2.03 + 17.1, y * 2.03 + 9.2
        a *= 0.5
    end
    return s
end

local function smoothstep(e0: number, e1: number, x: number): number
    local t = math.clamp((x - e0) / (e1 - e0), 0, 1)
    return t * t * (3 - 2 * t)
end

local function cliffTop(x: number): number
    local base = 0.13 + 0.35 * smoothstep(0.44, 0.72, x) + 0.04 * smoothstep(0.75, 0.98, x)
        - 0.30 * smoothstep(0.44, 0.30, x)
    local rough = (fbm(x * 9.0, 3.1) - 0.5) * 0.05 + (fbm(x * 31.0, 7.0) - 0.5) * 0.012
    return base + rough
end

-- ------------------------------------------------------------------ setup
local function fail(message: string)
    print('lanternfall ERROR: ' .. message)
end

local function loadModel(self: Bg, context: Context): boolean
    local blob = context:blob('lighthouse')
    if blob == nil then
        fail('missing blob "lighthouse"')
        return false
    end
    local started = os.clock()
    local model, err = GLTF.load(blob.data, nil, nil, MATERIALS)
    if model == nil then
        fail('lighthouse.glb import failed: ' .. tostring(err))
        return false
    end
    if model.nodeCount > PALETTE then
        fail('lighthouse.glb has ' .. tostring(model.nodeCount) .. ' nodes, the shader holds ' .. tostring(PALETTE))
        return false
    end
    for i, name in model.names do
        if name == 'Lens' then
            self.lensNode = i
            self.lensY = model.rest[(i - 1) * 10 + 2]
        end
    end
    if self.lensNode == 0 then
        fail('lighthouse.glb has no node named Lens')
        return false
    end
    self.model = model
    self.mesh = {
        vbuf = GPUBuffer.new({ size = buffer.len(model.vertices), usage = 'vertex', data = model.vertices, immutable = true, label = 'lighthouse vertices' }),
        ibuf = GPUBuffer.new({ size = buffer.len(model.indices), usage = 'index', data = model.indices, immutable = true, label = 'lighthouse indices' }),
        count = model.indexCount,
    }
    if self.preset < 0.5 then
        print(string.format('lanternfall: lighthouse %d vertices, %d triangles, %d nodes, parsed in %.0f ms',
            model.vertexCount, model.indexCount // 3, model.nodeCount, (os.clock() - started) * 1000))
    end
    return true
end

local function init(self: Bg, context: Context): boolean
    self.context = context
    local shader = context:shader('lanternfall')
    if shader == nil then
        fail('shader "lanternfall" not found or failed to compile')
        return true
    end
    if not loadModel(self, context) then
        return true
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
        make('glass', 'vs_mesh', 'fs_glass', PREMULT, LAYOUT, 'less', false)
        make('front', 'vs_main', 'fs_front', PREMULT, nil, 'always', false)
    end)
    if not ok then
        fail('pipeline: ' .. tostring(err))
        return true
    end
    local ubo = GPUBuffer.new({ size = UBO_SIZE, usage = 'uniform', label = 'lanternfall uniforms' })
    local pal = GPUBuffer.new({ size = PALETTE * 64, usage = 'uniform', label = 'lighthouse palette' })
    self.ubo = ubo
    self.paletteBuf = pal
    for _, name in { 'back', 'front' } do
        self.groups[name] = GPUBindGroup.new({
            layout = self.pipelines[name]:getBindGroupLayout(0),
            ubos = { { slot = 0, buffer = ubo } },
        })
    end
    for _, name in { 'mesh', 'glass' } do
        self.groups[name] = GPUBindGroup.new({
            layout = self.pipelines[name]:getBindGroupLayout(0),
            ubos = { { slot = 0, buffer = ubo }, { slot = 1, buffer = pal } },
        })
    end
    local id = Mat4.identity()
    for i = 0, PALETTE - 1 do
        id:writeToBuffer(self.paletteData, i * 64)
    end
    -- Thumbnails get a different storm offset so they do not all look alike.
    self.time = self.preset * 37.0
    self.nextFlash = 3 + math.random() * 5
    return true
end

local function ensureTargets(self: Bg)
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
    local depth = GPUTexture.new({ width = self.pxW, height = self.pxH, format = DEPTH, renderTarget = true, label = 'lanternfall depth' })
    self.depth = depth
    self.depthView = depth:view()
end

local function resize(self: Bg, size: Vector, scale: number)
    self.width = size.x
    self.height = size.y
    self.pxW = math.max(1, math.floor(size.x * scale + 0.5))
    self.pxH = math.max(1, math.floor(size.y * scale + 0.5))
    ensureTargets(self)
end

local function advance(self: Bg, seconds: number): boolean
    local dt = math.min(seconds, 0.1)
    local thumb = self.preset > 0.5
    self.time += if thumb then dt * 0.35 else dt
    -- Lightning: a double flicker every 7-15 s (not in thumbnails).
    if not thumb then
        self.nextFlash -= dt
        if self.nextFlash <= 0 then
            self.flashAge = 0
            self.nextFlash = 7 + math.random() * 8
        end
    end
    if self.flashAge >= 0 then
        self.flashAge += dt
        local a = self.flashAge
        self.flash = math.exp(-a * 14) + 0.7 * math.exp(-math.max(a - 0.16, 0) * 9) * (if a > 0.16 then 1 else 0)
        if a > 1.2 then
            self.flashAge = -1
            self.flash = 0
        end
    end
    -- Ease the parallax toward the pointer.
    local k = 1 - math.exp(-dt * 3)
    self.par = self.par + (self.targetPar - self.par) * k
    return true
end

-- ------------------------------------------------------------------ draw
-- Clip-space position of a model-space point.
local function project(m: Mat4, x: number, y: number, z: number): (number, number, number)
    local cx = m.m11 * x + m.m12 * y + m.m13 * z + m.m14
    local cy = m.m21 * x + m.m22 * y + m.m23 * z + m.m24
    local cw = m.m41 * x + m.m42 * y + m.m43 * z + m.m44
    return cx, cy, cw
end

local function draw(self: Bg, renderer: Renderer)
    ensureTargets(self)
    local canvas, depthView, ubo, pal, mesh, model = self.canvas, self.depthView, self.ubo, self.paletteBuf, self.mesh, self.model
    if canvas == nil or depthView == nil or ubo == nil or pal == nil or mesh == nil or model == nil then
        return
    end
    local aspect = self.pxW / math.max(self.pxH, 1)
    local preset = self.preset

    -- The view's framing of the world (thumbnails are a window onto it).
    local sclX, sclY, offX, offY = 1, 1, 0, 0
    if preset > 0.5 then
        local k = preset - 1
        sclX, sclY, offX, offY = 0.55, 0.6, 0.38 + 0.08 * k, 0.28 - 0.06 * k
    end

    -- Camera, then a screen-space fit that stands the base on the cliff and
    -- puts the lens LAMP_HEIGHT above it.
    local view = Mat4.lookAt(EYE, TARGET, Vector.xyz(0, 1, 0))
    local proj = Mat4.perspective(FOV, aspect, 1, 400)
    local vp = proj * view
    local bx, by, bw = project(vp, 0, 0, 0)
    local _, ly, lw = project(vp, 0, self.lensY, 0)
    local nbx, nby = bx / bw, by / bw
    local nly = ly / lw
    local sy = (2 * LAMP_HEIGHT / sclY) / math.max(nly - nby, 1e-4)
    local sx = sy * sclY / sclX
    local baseU = LH_X + self.par.x * 0.012
    local baseV = cliffTop(LH_X) - LH_SINK
    local tx = ((baseU - offX) / sclX) * 2 - 1 - nbx * sx
    local ty = ((baseV - offY) / sclY) * 2 - 1 - nby * sy
    local fit = Mat4.values(sx, 0, 0, 0, 0, sy, 0, 0, 0, 0, 1, 0, tx, ty, 0, 1)
    local viewProj = fit * vp

    -- Spin the lens and find the lamp and the two beam arms on screen, in
    -- world uv (the shader's frame for thumbnails too).
    local phi = self.time * SPIN
    local function toWorldUv(x: number, y: number, z: number): (number, number)
        local cx, cy, cw = project(viewProj, x, y, z)
        local w = math.max(cw, 1e-3)
        return ((cx / w) * 0.5 + 0.5) * sclX + offX, ((cy / w) * 0.5 + 0.5) * sclY + offY
    end
    local lampU, lampV = toWorldUv(0, self.lensY, 0)
    local toCam = Vector.normalized(EYE - Vector.xyz(0, self.lensY, 0))
    local arms = {}
    local facing = {}
    for a = 0, 1 do
        local ang = phi + a * math.pi
        local dx, dz = math.cos(ang), math.sin(ang)
        local eu, ev = toWorldUv(dx * 25, self.lensY, dz * 25)
        table.insert(arms, (eu - lampU) * aspect)
        table.insert(arms, ev - lampV)
        table.insert(facing, dx * toCam.x + dz * toCam.z)
    end

    -- Palette: every node at rest, the lens turned about its own axis.
    for i = 1, model.nodeCount do
        local o = (i - 1) * 10
        local r = model.rest
        local m = GLTF.trs(r[o + 1], r[o + 2], r[o + 3], r[o + 4], r[o + 5], r[o + 6], r[o + 7], r[o + 8], r[o + 9], r[o + 10])
        if i == self.lensNode then
            m = m * Mat4.fromRotationY(-phi)
        end
        m:writeToBuffer(self.paletteData, (i - 1) * 64)
    end
    pal:write(self.paletteData)

    local d = self.data
    buffer.writef32(d, 0, self.pxW)
    buffer.writef32(d, 4, self.pxH)
    buffer.writef32(d, 8, self.time)
    buffer.writef32(d, 12, aspect)
    buffer.writef32(d, 16, self.flash)
    buffer.writef32(d, 20, math.clamp(self.fog, 0, 1))
    buffer.writef32(d, 24, math.clamp(self.dim, 0, 1))
    buffer.writef32(d, 28, math.clamp(self.intro, 0, 1))
    buffer.writef32(d, 32, self.par.x)
    buffer.writef32(d, 36, self.par.y)
    buffer.writef32(d, 48, preset)
    buffer.writef32(d, 52, self.beam)
    buffer.writef32(d, 64, lampU)
    buffer.writef32(d, 68, lampV)
    buffer.writef32(d, 72, facing[1])
    buffer.writef32(d, 76, facing[2])
    for i = 1, 4 do
        buffer.writef32(d, 76 + i * 4, arms[i])
    end
    viewProj:writeToBuffer(d, 96)
    buffer.writef32(d, 160, EYE.x)
    buffer.writef32(d, 164, EYE.y)
    buffer.writef32(d, 168, EYE.z)
    buffer.writef32(d, 176, 0)
    buffer.writef32(d, 180, self.lensY)
    buffer.writef32(d, 184, 0)
    buffer.writef32(d, 188, math.sin(self.time * 7.3) * 0.5 + math.sin(self.time * 13.1) * 0.5)
    ubo:write(d)

    local pass = canvas:beginRenderPass({
        color = { { loadOp = 'clear', storeOp = 'store', clearColor = { 0, 0, 0, 1 } } },
        depthStencil = { view = depthView, depthLoadOp = 'clear', depthStoreOp = 'discard', depthClearValue = 1 },
        label = 'lanternfall',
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
    pass:setPipeline(p.glass)
    pass:setBindGroup(0, g.glass)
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

local function pointerMove(self: Bg, event: PointerEvent)
    if self.preset > 0.5 or self.width <= 0 then
        return
    end
    local x = math.clamp(event.position.x / self.width, 0, 1) * 2 - 1
    local y = math.clamp(event.position.y / self.height, 0, 1) * 2 - 1
    self.targetPar = Vector.xy(x, -y)
end

return function(context: Context): Layout<Bg>
    return {
        context = nil,
        canvas = nil,
        depth = nil,
        depthView = nil,
        pipelines = {},
        groups = {},
        ubo = nil,
        paletteBuf = nil,
        mesh = nil,
        model = nil,
        lensNode = 0,
        lensY = 0,
        data = buffer.create(UBO_SIZE),
        paletteData = buffer.create(PALETTE * 64),
        width = 0,
        height = 0,
        pxW = 0,
        pxH = 0,
        time = 0,
        flash = 0,
        nextFlash = 5,
        flashAge = -1,
        targetPar = Vector.xy(0, 0),
        par = Vector.xy(0, 0),
        fog = 0,
        dim = 0,
        intro = 1,
        preset = 0,
        beam = 0,
        init = init,
        resize = resize,
        advance = advance,
        draw = draw,
        pointerMove = pointerMove,
    }
end
