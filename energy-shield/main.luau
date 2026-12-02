--!strict
-- Energy shield viewport: loads energy_shield.glb from a blob, draws it into
-- a GPU canvas with a camera, lights and a sci-fi backdrop, and reacts to
-- the state machine through keyed script inputs:
--   power  0..1   shield strength (Activate ramps it, Break flickers it out)
--   damage 0..1   crack amount and red shift (Damaged state)
--   flash  0..1   hit flash (Hit state)
--   mode   0..5   Off, Activate, Idle, Hit, Damaged, Break
-- The view model's `hit` trigger spawns a ripple at a random impact point.

local GLB = require('glb')

type Mesh = { vbuf: GPUBuffer, ibuf: GPUBuffer, count: number, format: 'uint16' | 'uint32' }

type Scene = {
    context: Context?,
    canvas: GPUCanvas?,
    depth: GPUTexture?,
    depthView: GPUTextureView?,
    ubo: GPUBuffer?,
    uboData: buffer,
    pipelines: { [string]: GPUPipeline },
    groups: { [string]: GPUBindGroup },
    meshes: { [string]: Mesh },
    ready: boolean,
    width: number,
    height: number,
    pxWidth: number,
    pxHeight: number,

    time: number,
    spin: number,
    yaw: number,
    pitch: number,
    distance: number,
    dragging: boolean,
    lastX: number,
    lastY: number,
    yawVel: number,

    hits: { number }, -- 4 x (x, y, z, age)
    nextHit: number,
    healthProp: Property<number>?,

    power: Input<number>,
    damage: Input<number>,
    flash: Input<number>,
    mode: Input<number>,
}

local UBO_SIZE = 272
local DEPTH_FORMAT: 'depth32float' = 'depth32float'
local VERTEX_LAYOUT: { VertexBufferLayout } = {
    {
        stride = 32,
        attributes = {
            { format = 'float32x3', slot = 0, offset = 0 },
            { format = 'float32x3', slot = 1, offset = 12 },
            { format = 'float32x2', slot = 2, offset = 24 },
        },
    },
}

local Scene = {}

function Scene.fail(message: string)
    print('energy-shield ERROR: ' .. message)
end

function Scene.uploadMeshes(self: Scene, context: Context): boolean
    local blob = context:blob('energy_shield')
    if blob == nil then
        Scene.fail('blob "energy_shield" not found (is the BlobAsset declared?)')
        return false
    end
    local model, err = GLB.load(blob.data)
    if model == nil then
        Scene.fail('energy_shield.glb import failed: ' .. tostring(err))
        return false
    end
    for _, name in { 'base', 'core', 'shield' } do
        local m = model.meshes[name]
        if m == nil then
            Scene.fail('energy_shield.glb has no object named "' .. name .. '" (found: '
                .. table.concat(model.names, ', ') .. ')')
            return false
        end
        self.meshes[name] = {
            vbuf = GPUBuffer.new({
                size = buffer.len(m.vertices), usage = 'vertex', data = m.vertices,
                immutable = true, label = name .. ' vertices',
            }),
            ibuf = GPUBuffer.new({
                size = buffer.len(m.indices), usage = 'index', data = m.indices,
                immutable = true, label = name .. ' indices',
            }),
            count = m.indexCount,
            format = m.indexFormat,
        }
        print(string.format('energy-shield: loaded %s (%d vertices, %d triangles, y %.3f..%.3f)',
            name, m.vertexCount, m.indexCount // 3, m.minY, m.maxY))
    end
    return true
end

local PREMULT: BlendState = {
    srcColor = 'one', dstColor = 'one-minus-src-alpha', colorOp = 'add',
    srcAlpha = 'zero', dstAlpha = 'one', alphaOp = 'add',
}
local ADDITIVE: BlendState = {
    srcColor = 'one', dstColor = 'one', colorOp = 'add',
    srcAlpha = 'zero', dstAlpha = 'one', alphaOp = 'add',
}

function Scene.buildPipelines(self: Scene, context: Context, format: ColorFormat): boolean
    local sceneShader = context:shader('scene')
    local shieldShader = context:shader('shield')
    if sceneShader == nil then
        Scene.fail('shader "scene" not found or failed to compile')
        return false
    end
    if shieldShader == nil then
        Scene.fail('shader "shield" not found or failed to compile')
        return false
    end

    local function make(name: string, desc: any)
        local ok, result = pcall(function()
            return GPUPipeline.new(desc)
        end)
        if not ok then
            error('pipeline ' .. name .. ': ' .. tostring(result))
        end
        self.pipelines[name] = result
    end

    local ok, err = pcall(function()
        make('bg', {
            vertex = { module = sceneShader, entryPoint = 'vs_bg' },
            fragment = { module = sceneShader, entryPoint = 'fs_bg' },
            vertexLayout = {},
            colorTargets = { { format = format } },
            depthStencil = { format = DEPTH_FORMAT, compare = 'always', write = false },
        })
        make('floor', {
            vertex = { module = sceneShader, entryPoint = 'vs_floor' },
            fragment = { module = sceneShader, entryPoint = 'fs_floor' },
            vertexLayout = {},
            colorTargets = { { format = format, blend = PREMULT } },
            depthStencil = { format = DEPTH_FORMAT, compare = 'less', write = false },
        })
        make('base', {
            vertex = { module = sceneShader, entryPoint = 'vs_mesh' },
            fragment = { module = sceneShader, entryPoint = 'fs_base' },
            vertexLayout = VERTEX_LAYOUT,
            colorTargets = { { format = format } },
            depthStencil = { format = DEPTH_FORMAT, compare = 'less', write = true },
            cullMode = 'none',
        })
        make('core', {
            vertex = { module = sceneShader, entryPoint = 'vs_mesh' },
            fragment = { module = sceneShader, entryPoint = 'fs_core' },
            vertexLayout = VERTEX_LAYOUT,
            colorTargets = { { format = format } },
            depthStencil = { format = DEPTH_FORMAT, compare = 'less', write = true },
            cullMode = 'back',
        })
        make('glow', {
            vertex = { module = sceneShader, entryPoint = 'vs_glow' },
            fragment = { module = sceneShader, entryPoint = 'fs_glow' },
            vertexLayout = {},
            colorTargets = { { format = format, blend = ADDITIVE } },
            depthStencil = { format = DEPTH_FORMAT, compare = 'always', write = false },
        })
        -- The dome is drawn twice: inside faces first, then outside faces.
        make('shieldBack', {
            vertex = { module = shieldShader, entryPoint = 'vs_shield' },
            fragment = { module = shieldShader, entryPoint = 'fs_shield' },
            vertexLayout = VERTEX_LAYOUT,
            colorTargets = { { format = format, blend = PREMULT } },
            depthStencil = { format = DEPTH_FORMAT, compare = 'less', write = false },
            cullMode = 'front',
        })
        make('shieldFront', {
            vertex = { module = shieldShader, entryPoint = 'vs_shield' },
            fragment = { module = shieldShader, entryPoint = 'fs_shield' },
            vertexLayout = VERTEX_LAYOUT,
            colorTargets = { { format = format, blend = PREMULT } },
            depthStencil = { format = DEPTH_FORMAT, compare = 'less', write = false },
            cullMode = 'back',
        })
    end)
    if not ok then
        Scene.fail(tostring(err))
        return false
    end

    local ubo = GPUBuffer.new({ size = UBO_SIZE, usage = 'uniform', label = 'shield uniforms' })
    self.ubo = ubo
    for name, pipeline in self.pipelines do
        self.groups[name] = GPUBindGroup.new({
            layout = pipeline:getBindGroupLayout(0),
            ubos = { { slot = 0, buffer = ubo } },
        })
    end
    return true
end

function Scene.ensureTargets(self: Scene)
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
    else
        if self.depth ~= nil then
            return
        end
    end
    local depth = GPUTexture.new({
        width = self.pxWidth, height = self.pxHeight,
        format = DEPTH_FORMAT, renderTarget = true, label = 'shield depth',
    })
    self.depth = depth
    self.depthView = depth:view()
end

local function init(self: Scene, context: Context): boolean
    self.context = context
    local vm = context:viewModel()
    if vm == nil then
        -- First instance, before the view model is bound; it is replaced.
        return true
    end
    self.healthProp = vm:getNumber('health')
    local hit = vm:getTrigger('hit')
    if hit then
        hit:addListener(function()
            -- Only an active shield takes a ripple.
            local m = self.mode
            if m >= 1.5 and m < 4.5 then
                -- Pick a point on the side of the dome facing the camera, in
                -- model space (the model is turned by `spin`).
                local toCam = Mat4.fromRotationY(-self.spin):transformPoint(
                    math.sin(self.yaw), 0, math.cos(self.yaw))
                local a = math.atan2(toCam.z, toCam.x) + (math.random() - 0.5) * math.rad(110)
                local elev = math.rad(12 + math.random() * 50)
                local i = self.nextHit
                self.hits[i * 4 + 1] = math.cos(a) * math.cos(elev)
                self.hits[i * 4 + 2] = 0.0737 + math.sin(elev)
                self.hits[i * 4 + 3] = math.sin(a) * math.cos(elev)
                self.hits[i * 4 + 4] = 0
                self.nextHit = (i + 1) % 4
            end
            context:markNeedsUpdate()
        end)
    else
        Scene.fail('view model has no trigger named "hit"')
    end

    if not Scene.uploadMeshes(self, context) then
        return true
    end
    -- The canvas format is always rgba8unorm; ask a temporary canvas so the
    -- pipeline formats come from the API rather than a literal.
    local probe = context:gpuCanvas({ width = 4, height = 4 })
    if not Scene.buildPipelines(self, context, probe.format) then
        return true
    end
    self.ready = true
    print('energy-shield: pipelines ready')
    return true
end

local function resize(self: Scene, size: Vector, scale: number)
    self.width = size.x
    self.height = size.y
    self.pxWidth = math.max(1, math.floor(size.x * scale + 0.5))
    self.pxHeight = math.max(1, math.floor(size.y * scale + 0.5))
    Scene.ensureTargets(self)
end

local function advance(self: Scene, seconds: number): boolean
    local dt = math.min(seconds, 0.1)
    self.time += dt
    self.spin += dt * 0.25 -- slow turntable
    if not self.dragging then
        self.yaw += self.yawVel * dt
        self.yawVel *= math.exp(-dt * 3)
    end
    for i = 0, 3 do
        local ageIndex = i * 4 + 4
        if self.hits[ageIndex] >= 0 then
            self.hits[ageIndex] += dt
            if self.hits[ageIndex] > 2 then
                self.hits[ageIndex] = -1
            end
        end
    end
    return true
end

local function writeUniforms(self: Scene)
    local ubo = self.ubo
    if ubo == nil then
        return
    end
    local data = self.uboData
    local aspect = self.pxWidth / math.max(self.pxHeight, 1)
    local target = Vector.xyz(0, 0.42, 0)
    local cp = math.cos(self.pitch)
    -- Narrow or portrait views (phones) pull the camera back so the 2.2-wide
    -- base still fits across the screen.
    local distance = self.distance * math.max(1, 1.3 / aspect)
    local eye = Vector.xyz(
        target.x + distance * cp * math.sin(self.yaw),
        target.y + distance * math.sin(self.pitch),
        target.z + distance * cp * math.cos(self.yaw))
    local view = Mat4.lookAt(eye, target, Vector.xyz(0, 1, 0))
    local proj = Mat4.perspective(math.rad(38), aspect, 0.05, 50)
    local viewProj = proj * view
    local model = Mat4.fromRotationY(self.spin)
    viewProj:writeToBuffer(data, 0)
    model:writeToBuffer(data, 64)

    buffer.writef32(data, 128, eye.x)
    buffer.writef32(data, 132, eye.y)
    buffer.writef32(data, 136, eye.z)
    buffer.writef32(data, 140, self.time)

    local health = 1
    local hp = self.healthProp
    if hp then
        health = math.clamp(hp.value / 100, 0, 1)
    end
    buffer.writef32(data, 144, math.max(self.power, 0))
    buffer.writef32(data, 148, self.damage)
    buffer.writef32(data, 152, self.flash)
    buffer.writef32(data, 156, health)

    local pulse = 0.5 + 0.5 * math.sin(self.time * 3.2)
    pulse = pulse * pulse
    buffer.writef32(data, 160, self.pxWidth)
    buffer.writef32(data, 164, self.pxHeight)
    buffer.writef32(data, 168, pulse)
    buffer.writef32(data, 172, self.mode)

    -- Camera basis for billboards: rows of the view matrix.
    buffer.writef32(data, 176, view.m11)
    buffer.writef32(data, 180, view.m12)
    buffer.writef32(data, 184, view.m13)
    buffer.writef32(data, 188, 0)
    buffer.writef32(data, 192, view.m21)
    buffer.writef32(data, 196, view.m22)
    buffer.writef32(data, 200, view.m23)
    buffer.writef32(data, 204, 0)

    for i = 1, 16 do
        buffer.writef32(data, 208 + (i - 1) * 4, self.hits[i])
    end
    ubo:write(data)
end

local function drawMesh(pass: GPURenderPass, mesh: Mesh)
    pass:setVertexBuffer(0, mesh.vbuf)
    pass:setIndexBuffer(mesh.ibuf, mesh.format)
    pass:drawIndexed(mesh.count)
end

local function draw(self: Scene, renderer: Renderer)
    Scene.ensureTargets(self)
    local canvas, depthView = self.canvas, self.depthView
    if not self.ready or canvas == nil or depthView == nil then
        return
    end
    writeUniforms(self)

    local pass = canvas:beginRenderPass({
        color = { { loadOp = 'clear', storeOp = 'store', clearColor = { 0, 0, 0, 1 } } },
        depthStencil = { view = depthView, depthLoadOp = 'clear', depthStoreOp = 'discard', depthClearValue = 1 },
        label = 'energy shield',
    })
    local p, g, m = self.pipelines, self.groups, self.meshes

    pass:setPipeline(p.bg)
    pass:setBindGroup(0, g.bg)
    pass:draw(3)

    pass:setPipeline(p.base)
    pass:setBindGroup(0, g.base)
    drawMesh(pass, m.base)

    pass:setPipeline(p.core)
    pass:setBindGroup(0, g.core)
    drawMesh(pass, m.core)

    pass:setPipeline(p.floor)
    pass:setBindGroup(0, g.floor)
    pass:draw(6)

    if self.power > 0.002 then
        pass:setPipeline(p.shieldBack)
        pass:setBindGroup(0, g.shieldBack)
        drawMesh(pass, m.shield)
        pass:setPipeline(p.shieldFront)
        pass:setBindGroup(0, g.shieldFront)
        drawMesh(pass, m.shield)
    end

    pass:setPipeline(p.glow)
    pass:setBindGroup(0, g.glow)
    pass:draw(6)
    pass:finish()

    renderer:save()
    renderer:transform(Mat2D.withScale(self.width / self.pxWidth, self.height / self.pxHeight))
    renderer:drawImage(canvas.image, ImageSampler('clamp', 'clamp', 'bilinear'), 'srcOver', 1)
    renderer:restore()
end

-- Drag anywhere in the viewport to orbit the camera.
local function inside(self: Scene, pos: Vector): boolean
    return pos.x >= 0 and pos.y >= 0 and pos.x <= self.width and pos.y <= self.height
end

local function pointerDown(self: Scene, event: PointerEvent)
    if not inside(self, event.position) then
        return
    end
    self.dragging = true
    self.lastX = event.position.x
    self.lastY = event.position.y
    self.yawVel = 0
    event:hit()
end

local function pointerMove(self: Scene, event: PointerEvent)
    if not self.dragging then
        return
    end
    local dx = event.position.x - self.lastX
    local dy = event.position.y - self.lastY
    self.lastX = event.position.x
    self.lastY = event.position.y
    self.yaw -= dx * 0.008
    self.pitch = math.clamp(self.pitch + dy * 0.006, math.rad(-8), math.rad(75))
    self.yawVel = -dx * 0.008 * 60
    event:hit()
end

local function pointerUp(self: Scene, event: PointerEvent)
    if self.dragging then
        self.dragging = false
        event:hit()
    end
end

local function pointerExit(self: Scene, event: PointerEvent)
    self.dragging = false
end

return function(context: Context): Layout<Scene>
    return {
        context = nil,
        canvas = nil,
        depth = nil,
        depthView = nil,
        ubo = nil,
        uboData = buffer.create(UBO_SIZE),
        pipelines = {},
        groups = {},
        meshes = {},
        ready = false,
        width = 0,
        height = 0,
        pxWidth = 0,
        pxHeight = 0,
        time = 0,
        spin = 0.6,
        yaw = 0,
        pitch = math.rad(20),
        distance = 3.6,
        dragging = false,
        lastX = 0,
        lastY = 0,
        yawVel = 0,
        hits = { 0, 0, 0, -1, 0, 0, 0, -1, 0, 0, 0, -1, 0, 0, 0, -1 },
        nextHit = 0,
        healthProp = nil,
        power = 1,
        damage = 0,
        flash = 0,
        mode = 2,
        init = init,
        resize = resize,
        advance = advance,
        draw = draw,
        pointerDown = pointerDown,
        pointerMove = pointerMove,
        pointerUp = pointerUp,
        pointerExit = pointerExit,
    }
end
