--!strict
-- glTF 2.0 binary (.glb) loader for animated characters.
--
-- Every primitive of every mesh node is merged into ONE vertex buffer and ONE
-- index buffer so a whole model draws in a single call. Each vertex carries
-- up to four indices into a matrix palette:
--   palette[0 .. nodeCount-1]           node world matrices (rigid parts)
--   palette[nodeCount + s*J + j]        skin s, joint j: world(joint) * inverseBind
-- A rigid part points at its own node with weight 1; a skinned part points at
-- its skin's joints. The renderer fills the palette each frame (see Anim).
--
-- Vertex layout, 56 bytes:
--   0  position  float32x3
--   12 normal    float32x3
--   24 palette   uint8x4
--   28 weights   float32x4
--   44 material  float32   (glTF material index, `materialMap[name]`, or `materialOverride`)
--   48 uv        float32x2

local M = {}

M.STRIDE = 56 -- bytes per vertex

export type Channel = {
    node: number,     -- 1-based node index
    path: number,     -- 1 translation, 2 rotation, 3 scale
    times: { number },
    values: { number }, -- flat, 3 or 4 per key
    width: number,
}

export type Clip = { name: string, duration: number, channels: { Channel } }

export type Skin = { joints: { number }, inverseBind: { Mat4 } } -- 1-based node indices

export type Model = {
    vertices: buffer,
    vertexCount: number,
    indices: buffer, -- uint32
    indexCount: number,
    nodeCount: number,
    paletteSize: number,
    names: { string },
    parents: { number }, -- 0 for roots
    order: { number },   -- parents before children
    rest: { number },    -- 10 per node: tx ty tz qx qy qz qw sx sy sz
    skins: { Skin },
    clips: { [string]: Clip },
    clipNames: { string },
    materials: { string },
    minY: number,
    maxY: number,
}

-- ---------------------------------------------------------------------------
-- JSON
-- ---------------------------------------------------------------------------

type Parser = { s: string, i: number }

local parseValue: (p: Parser) -> any

local function skipWs(p: Parser)
    local _, e = string.find(p.s, '^[ \t\r\n]*', p.i)
    if e then
        p.i = e + 1
    end
end

local function parseString(p: Parser): string
    local out = {}
    local i = p.i + 1
    local s = p.s
    while true do
        local a = string.find(s, '["\\]', i)
        if a == nil then
            error('json: unterminated string')
        end
        table.insert(out, string.sub(s, i, a - 1))
        if string.sub(s, a, a) == '"' then
            p.i = a + 1
            break
        end
        local esc = string.sub(s, a + 1, a + 1)
        if esc == 'u' then
            table.insert(out, utf8.char(tonumber(string.sub(s, a + 2, a + 5), 16) or 63))
            i = a + 6
            continue
        end
        local map: { [string]: string } = { n = '\n', t = '\t', r = '\r', b = '', f = '' }
        table.insert(out, map[esc] or esc)
        i = a + 2
    end
    return table.concat(out)
end

local function parseNumber(p: Parser): number
    local token = string.match(p.s, '^-?[%d%.eE+-]+', p.i)
    if token == nil then
        error('json: bad number at ' .. tostring(p.i))
    end
    p.i += #token
    return tonumber(token) or error('json: bad number ' .. token)
end

local function parseArray(p: Parser): { any }
    p.i += 1
    local arr = {}
    skipWs(p)
    if string.sub(p.s, p.i, p.i) == ']' then
        p.i += 1
        return arr
    end
    while true do
        table.insert(arr, parseValue(p))
        skipWs(p)
        local c = string.sub(p.s, p.i, p.i)
        p.i += 1
        if c == ']' then
            break
        elseif c ~= ',' then
            error('json: expected , or ] at ' .. tostring(p.i - 1))
        end
    end
    return arr
end

local function parseObject(p: Parser): { [string]: any }
    p.i += 1
    local obj: { [string]: any } = {}
    skipWs(p)
    if string.sub(p.s, p.i, p.i) == '}' then
        p.i += 1
        return obj
    end
    while true do
        skipWs(p)
        local key = parseString(p)
        skipWs(p)
        p.i += 1 -- ':'
        obj[key] = parseValue(p)
        skipWs(p)
        local c = string.sub(p.s, p.i, p.i)
        p.i += 1
        if c == '}' then
            break
        elseif c ~= ',' then
            error('json: expected , or } at ' .. tostring(p.i - 1))
        end
    end
    return obj
end

parseValue = function(p: Parser): any
    skipWs(p)
    local c = string.sub(p.s, p.i, p.i)
    if c == '{' then
        return parseObject(p)
    elseif c == '[' then
        return parseArray(p)
    elseif c == '"' then
        return parseString(p)
    elseif string.sub(p.s, p.i, p.i + 3) == 'true' then
        p.i += 4
        return true
    elseif string.sub(p.s, p.i, p.i + 4) == 'false' then
        p.i += 5
        return false
    elseif string.sub(p.s, p.i, p.i + 3) == 'null' then
        p.i += 4
        return nil
    end
    return parseNumber(p)
end

-- ---------------------------------------------------------------------------
-- Accessors
-- ---------------------------------------------------------------------------

local COMPONENTS: { [string]: number } = { SCALAR = 1, VEC2 = 2, VEC3 = 3, VEC4 = 4, MAT4 = 16 }
local COMPONENT_BYTES: { [number]: number } = {
    [5120] = 1, [5121] = 1, [5122] = 2, [5123] = 2, [5125] = 4, [5126] = 4,
}

type Ctx = { gltf: any, data: buffer, bin: number }

type View = { offset: number, stride: number, count: number, ctype: number, comps: number }

local function view(ctx: Ctx, index: number): View
    local acc = ctx.gltf.accessors[index + 1]
    if acc == nil then
        error('glb: missing accessor ' .. tostring(index))
    end
    if acc.sparse ~= nil then
        error('glb: sparse accessors are not supported')
    end
    local bv = ctx.gltf.bufferViews[(acc.bufferView :: number) + 1]
    local comps = COMPONENTS[acc.type :: string] or 1
    local bytes = COMPONENT_BYTES[acc.componentType :: number] or 4
    return {
        offset = ctx.bin + (bv.byteOffset or 0) + (acc.byteOffset or 0),
        stride = bv.byteStride or comps * bytes,
        count = acc.count :: number,
        ctype = acc.componentType :: number,
        comps = comps,
    }
end

-- Component c (0-based) of element i, as a number (normalized ints are not
-- rescaled: only joints and indices are integers here).
local function read(ctx: Ctx, v: View, i: number, c: number): number
    local o = v.offset + i * v.stride
    local t = v.ctype
    if t == 5126 then
        return buffer.readf32(ctx.data, o + c * 4)
    elseif t == 5123 then
        return buffer.readu16(ctx.data, o + c * 2)
    elseif t == 5125 then
        return buffer.readu32(ctx.data, o + c * 4)
    elseif t == 5121 then
        return buffer.readu8(ctx.data, o + c)
    elseif t == 5122 then
        return buffer.readi16(ctx.data, o + c * 2)
    end
    return buffer.readi8(ctx.data, o + c)
end

local function floats(ctx: Ctx, index: number): ({ number }, number)
    local v = view(ctx, index)
    local comps = v.comps
    local out: { number } = table.create(v.count * comps, 0)
    local n = 0
    if v.ctype == 5126 then
        -- Fast path: float32, read directly (animation data is almost all this).
        local data, stride, base = ctx.data, v.stride, v.offset
        for i = 0, v.count - 1 do
            local o = base + i * stride
            for c = 0, comps - 1 do
                n += 1
                out[n] = buffer.readf32(data, o + c * 4)
            end
        end
        return out, comps
    end
    for i = 0, v.count - 1 do
        for c = 0, comps - 1 do
            n += 1
            out[n] = read(ctx, v, i, c)
        end
    end
    return out, comps
end

-- ---------------------------------------------------------------------------
-- Matrices
-- ---------------------------------------------------------------------------

-- Column-major TRS matrix.
function M.trs(tx: number, ty: number, tz: number, qx: number, qy: number, qz: number, qw: number,
    sx: number, sy: number, sz: number): Mat4
    local xx, yy, zz = qx * qx, qy * qy, qz * qz
    local xy, xz, yz = qx * qy, qx * qz, qy * qz
    local wx, wy, wz = qw * qx, qw * qy, qw * qz
    return Mat4.values(
        (1 - 2 * (yy + zz)) * sx, (2 * (xy + wz)) * sx, (2 * (xz - wy)) * sx, 0,
        (2 * (xy - wz)) * sy, (1 - 2 * (xx + zz)) * sy, (2 * (yz + wx)) * sy, 0,
        (2 * (xz + wy)) * sz, (2 * (yz - wx)) * sz, (1 - 2 * (xx + yy)) * sz, 0,
        tx, ty, tz, 1)
end

local function nodeMatrix(n: any): Mat4
    if n.matrix ~= nil then
        local m = n.matrix
        return Mat4.values(m[1], m[2], m[3], m[4], m[5], m[6], m[7], m[8],
            m[9], m[10], m[11], m[12], m[13], m[14], m[15], m[16])
    end
    local t = n.translation or { 0, 0, 0 }
    local r = n.rotation or { 0, 0, 0, 1 }
    local s = n.scale or { 1, 1, 1 }
    return M.trs(t[1], t[2], t[3], r[1], r[2], r[3], r[4], s[1], s[2], s[3])
end

-- ---------------------------------------------------------------------------
-- Load
-- ---------------------------------------------------------------------------

local function build(data: buffer, materialOverride: number?, onlyNode: string?,
    materialMap: { [string]: number }?): Model
    local size = buffer.len(data)
    if size < 20 or buffer.readu32(data, 0) ~= 0x46546C67 then
        error('glb: not a binary glTF file')
    end
    if buffer.readu32(data, 4) ~= 2 then
        error('glb: unsupported version ' .. tostring(buffer.readu32(data, 4)))
    end
    local jsonLen = buffer.readu32(data, 12)
    local gltf = M.parseJson(buffer.readstring(data, 20, jsonLen))
    local binHeader = 20 + jsonLen
    if binHeader + 8 > size or buffer.readu32(data, binHeader + 4) ~= 0x004E4942 then
        error('glb: missing BIN chunk')
    end
    local ctx: Ctx = { gltf = gltf, data = data, bin = binHeader + 8 }
    for _, ext in gltf.extensionsRequired or {} do
        error('glb: requires unsupported extension ' .. tostring(ext))
    end

    local nodes = gltf.nodes :: { any }
    local nodeCount = #nodes

    -- Hierarchy and rest pose.
    local parents = table.create(nodeCount, 0)
    local names = table.create(nodeCount, '')
    local rest = table.create(nodeCount * 10, 0)
    for i, n in nodes do
        names[i] = n.name or ('node' .. tostring(i))
        for _, c in n.children or {} do
            parents[(c :: number) + 1] = i
        end
        local t = n.translation or { 0, 0, 0 }
        local r = n.rotation or { 0, 0, 0, 1 }
        local s = n.scale or { 1, 1, 1 }
        local o = (i - 1) * 10
        rest[o + 1], rest[o + 2], rest[o + 3] = t[1], t[2], t[3]
        rest[o + 4], rest[o + 5], rest[o + 6], rest[o + 7] = r[1], r[2], r[3], r[4]
        rest[o + 8], rest[o + 9], rest[o + 10] = s[1], s[2], s[3]
    end
    local order = {}
    local placed = table.create(nodeCount, false)
    local function place(i: number)
        if placed[i] then
            return
        end
        if parents[i] ~= 0 then
            place(parents[i])
        end
        placed[i] = true
        table.insert(order, i)
    end
    for i = 1, nodeCount do
        place(i)
    end

    -- Rest-pose world matrices, for bounds.
    local world = table.create(nodeCount) :: { Mat4 }
    for _, i in order do
        local local_ = nodeMatrix(nodes[i])
        world[i] = if parents[i] ~= 0 then world[parents[i]] * local_ else local_
    end

    -- Skins.
    local skins: { Skin } = {}
    local jointBase = nodeCount
    local paletteSize = nodeCount
    for _, s in gltf.skins or {} do
        local joints = {}
        for _, j in s.joints do
            table.insert(joints, (j :: number) + 1)
        end
        local ib: { Mat4 } = {}
        if s.inverseBindMatrices ~= nil then
            local f = floats(ctx, s.inverseBindMatrices)
            for k = 0, #joints - 1 do
                local b = k * 16
                ib[k + 1] = Mat4.values(f[b + 1], f[b + 2], f[b + 3], f[b + 4], f[b + 5], f[b + 6], f[b + 7],
                    f[b + 8], f[b + 9], f[b + 10], f[b + 11], f[b + 12], f[b + 13], f[b + 14], f[b + 15], f[b + 16])
            end
        else
            for k = 1, #joints do
                ib[k] = Mat4.identity()
            end
        end
        table.insert(skins, { joints = joints, inverseBind = ib })
        paletteSize += #joints
    end
    if paletteSize > 255 then
        error('glb: palette of ' .. tostring(paletteSize) .. ' matrices does not fit uint8 indices')
    end

    -- Count geometry.
    local vertexCount, indexCount = 0, 0
    for _, n in nodes do
        if n.mesh ~= nil and (onlyNode == nil or n.name == onlyNode) then
            for _, prim in gltf.meshes[(n.mesh :: number) + 1].primitives do
                local mode = prim.mode or 4
                if mode ~= 4 then
                    error('glb: only triangle lists are supported')
                end
                vertexCount += view(ctx, prim.attributes.POSITION).count
                indexCount += if prim.indices ~= nil then view(ctx, prim.indices).count
                    else view(ctx, prim.attributes.POSITION).count
            end
        end
    end

    local vb = buffer.create(vertexCount * M.STRIDE)
    local ib = buffer.create(indexCount * 4)
    local vBase, iBase = 0, 0
    local minY, maxY = math.huge, -math.huge

    -- Skin palette offsets.
    local skinOffset = {}
    do
        local off = jointBase
        for s, skin in skins do
            skinOffset[s] = off
            off += #skin.joints
        end
    end

    for ni, n in nodes do
        if n.mesh == nil or (onlyNode ~= nil and n.name ~= onlyNode) then
            continue
        end
        local skinIndex: number? = if n.skin ~= nil then (n.skin :: number) + 1 else nil
        for _, prim in gltf.meshes[(n.mesh :: number) + 1].primitives do
            local attrs = prim.attributes
            local pos = view(ctx, attrs.POSITION)
            if pos.ctype ~= 5126 then
                error('glb: POSITION must be float32')
            end
            local nrm: View? = if attrs.NORMAL ~= nil then view(ctx, attrs.NORMAL) else nil
            if nrm and nrm.ctype ~= 5126 then
                error('glb: NORMAL must be float32')
            end
            local jnt: View? = if skinIndex and attrs.JOINTS_0 ~= nil then view(ctx, attrs.JOINTS_0) else nil
            local wgt: View? = if skinIndex and attrs.WEIGHTS_0 ~= nil then view(ctx, attrs.WEIGHTS_0) else nil
            local uv: View? = if attrs.TEXCOORD_0 ~= nil then view(ctx, attrs.TEXCOORD_0) else nil
            local material = materialOverride or prim.material or 0
            if materialOverride == nil and materialMap ~= nil and prim.material ~= nil then
                local m = gltf.materials[(prim.material :: number) + 1]
                material = materialMap[m.name or ''] or material
            end
            local rigid = world[ni]
            for v = 0, pos.count - 1 do
                local o = (vBase + v) * M.STRIDE
                local po = pos.offset + v * pos.stride
                local x, y, z = buffer.readf32(data, po), buffer.readf32(data, po + 4), buffer.readf32(data, po + 8)
                buffer.writef32(vb, o, x)
                buffer.writef32(vb, o + 4, y)
                buffer.writef32(vb, o + 8, z)
                if nrm then
                    local no = nrm.offset + v * nrm.stride
                    buffer.writef32(vb, o + 12, buffer.readf32(data, no))
                    buffer.writef32(vb, o + 16, buffer.readf32(data, no + 4))
                    buffer.writef32(vb, o + 20, buffer.readf32(data, no + 8))
                else
                    buffer.writef32(vb, o + 16, 1)
                end
                if skinIndex and jnt and wgt then
                    local base = skinOffset[skinIndex]
                    local wo = wgt.offset + v * wgt.stride
                    for c = 0, 3 do
                        buffer.writeu8(vb, o + 24 + c, base + read(ctx, jnt, v, c))
                        if wgt.ctype == 5126 then
                            buffer.writef32(vb, o + 28 + c * 4, buffer.readf32(data, wo + c * 4))
                        else
                            buffer.writef32(vb, o + 28 + c * 4, read(ctx, wgt, v, c))
                        end
                    end
                else
                    buffer.writeu8(vb, o + 24, ni - 1)
                    buffer.writef32(vb, o + 28, 1)
                end
                -- Rest bounds; every 5th vertex is plenty. glTF ignores a skinned
                -- mesh's node transform: its bind-pose positions are already in
                -- model space.
                if v % 5 == 0 then
                    local py = if skinIndex then y else rigid:transformPoint(x, y, z).y
                    minY = math.min(minY, py)
                    maxY = math.max(maxY, py)
                end
                buffer.writef32(vb, o + 44, material)
                if uv then
                    if uv.ctype == 5126 then
                        local uo = uv.offset + v * uv.stride
                        buffer.writef32(vb, o + 48, buffer.readf32(data, uo))
                        buffer.writef32(vb, o + 52, buffer.readf32(data, uo + 4))
                    else
                        buffer.writef32(vb, o + 48, read(ctx, uv, v, 0))
                        buffer.writef32(vb, o + 52, read(ctx, uv, v, 1))
                    end
                end
            end
            if prim.indices ~= nil then
                local idx = view(ctx, prim.indices)
                for k = 0, idx.count - 1 do
                    buffer.writeu32(ib, (iBase + k) * 4, vBase + read(ctx, idx, k, 0))
                end
                iBase += idx.count
            else
                for k = 0, pos.count - 1 do
                    buffer.writeu32(ib, (iBase + k) * 4, vBase + k)
                end
                iBase += pos.count
            end
            vBase += pos.count
        end
    end

    -- Animation clips.
    local clips: { [string]: Clip } = {}
    local clipNames = {}
    local PATHS: { [string]: number } = { translation = 1, rotation = 2, scale = 3 }
    for ai, a in gltf.animations or {} do
        local name = a.name or ('clip' .. tostring(ai))
        local channels: { Channel } = {}
        local duration = 0
        for _, ch in a.channels do
            local path = PATHS[ch.target.path :: string]
            if path == nil or ch.target.node == nil then
                continue -- morph weights and pointer targets are skipped
            end
            local sampler = a.samplers[(ch.sampler :: number) + 1]
            local times = floats(ctx, sampler.input)
            local values, width = floats(ctx, sampler.output)
            if sampler.interpolation == 'CUBICSPLINE' then
                -- Keep only the value of each in/value/out triple.
                local stripped = {}
                for k = 0, #times - 1 do
                    for c = 1, width do
                        table.insert(stripped, values[(k * 3 + 1) * width + c])
                    end
                end
                values = stripped
            end
            duration = math.max(duration, times[#times])
            table.insert(channels, {
                node = (ch.target.node :: number) + 1, path = path,
                times = times, values = values, width = width,
            })
        end
        clips[name] = { name = name, duration = duration, channels = channels }
        table.insert(clipNames, name)
    end

    local materials = {}
    for _, m in gltf.materials or {} do
        table.insert(materials, m.name or '?')
    end

    return {
        vertices = vb, vertexCount = vertexCount,
        indices = ib, indexCount = indexCount,
        nodeCount = nodeCount, paletteSize = paletteSize,
        names = names, parents = parents, order = order, rest = rest,
        skins = skins, clips = clips, clipNames = clipNames, materials = materials,
        minY = minY, maxY = maxY,
    }
end

function M.parseJson(s: string): any
    return parseValue({ s = s, i = 1 })
end

-- Parses a .glb. Returns the model, or nil and an error message.
-- `onlyNode` keeps just the mesh node with that name.
-- `materialMap` turns glTF material names into the material number the shader sees.
function M.load(data: buffer, materialOverride: number?, onlyNode: string?,
    materialMap: { [string]: number }?): (Model?, string?)
    local ok, result = pcall(build, data, materialOverride, onlyNode, materialMap)
    if ok then
        return result, nil
    end
    return nil, tostring(result)
end

return M
