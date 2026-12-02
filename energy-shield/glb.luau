--!strict
-- Minimal glTF 2.0 binary (.glb) loader.
-- Reads the JSON chunk with a small JSON parser and the BIN chunk through
-- accessors, then returns one interleaved mesh per scene node:
--   position f32x3 | normal f32x3 | uv f32x2   (32 bytes per vertex)
-- Node translation / rotation / scale are baked into the vertices.

local M = {}

export type MeshData = {
    name: string,
    vertices: buffer, -- interleaved, 32 bytes per vertex
    vertexCount: number,
    indices: buffer, -- uint16 or uint32, padded to 4 bytes
    indexCount: number,
    indexFormat: 'uint16' | 'uint32',
    minY: number,
    maxY: number,
}

export type Model = { meshes: { [string]: MeshData }, names: { string } }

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
    -- p.i points at the opening quote
    local out = {}
    local i = p.i + 1
    local s = p.s
    while true do
        local a, b = string.find(s, '["\\]', i)
        if a == nil or b == nil then
            error('json: unterminated string')
        end
        table.insert(out, string.sub(s, i, a - 1))
        local c = string.sub(s, a, a)
        if c == '"' then
            p.i = a + 1
            break
        end
        local esc = string.sub(s, a + 1, a + 1)
        if esc == 'n' then
            table.insert(out, '\n')
        elseif esc == 't' then
            table.insert(out, '\t')
        elseif esc == 'r' then
            table.insert(out, '\r')
        elseif esc == 'b' or esc == 'f' then
            -- dropped
        elseif esc == 'u' then
            local hex = string.sub(s, a + 2, a + 5)
            local code = tonumber(hex, 16) or 63
            table.insert(out, utf8.char(code))
            i = a + 6
            continue
        else
            table.insert(out, esc)
        end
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
    local n = tonumber(token)
    if n == nil then
        error('json: bad number ' .. token)
    end
    return n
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
        if string.sub(p.s, p.i, p.i) ~= '"' then
            error('json: expected key at ' .. tostring(p.i))
        end
        local key = parseString(p)
        skipWs(p)
        if string.sub(p.s, p.i, p.i) ~= ':' then
            error('json: expected : at ' .. tostring(p.i))
        end
        p.i += 1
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

function M.parseJson(s: string): any
    local p: Parser = { s = s, i = 1 }
    return parseValue(p)
end

-- ---------------------------------------------------------------------------
-- glTF accessors
-- ---------------------------------------------------------------------------

local COMPONENTS: { [string]: number } = {
    SCALAR = 1, VEC2 = 2, VEC3 = 3, VEC4 = 4, MAT4 = 16,
}

local COMPONENT_BYTES: { [number]: number } = {
    [5120] = 1, [5121] = 1, [5122] = 2, [5123] = 2, [5125] = 4, [5126] = 4,
}

type View = { offset: number, stride: number, count: number, componentType: number, components: number }

local function accessorView(gltf: any, binStart: number, index: number): View
    local acc = gltf.accessors[index + 1]
    if acc == nil then
        error('glb: missing accessor ' .. tostring(index))
    end
    local bv = gltf.bufferViews[(acc.bufferView :: number) + 1]
    if bv == nil then
        error('glb: accessor ' .. tostring(index) .. ' has no bufferView')
    end
    local components = COMPONENTS[acc.type :: string] or 1
    local compBytes = COMPONENT_BYTES[acc.componentType :: number] or 4
    local stride: number = bv.byteStride or (components * compBytes)
    return {
        offset = binStart + (bv.byteOffset or 0) + (acc.byteOffset or 0),
        stride = stride,
        count = acc.count :: number,
        componentType = acc.componentType :: number,
        components = components,
    }
end

-- Rotates (x, y, z) by unit quaternion (qx, qy, qz, qw).
local function rotate(qx: number, qy: number, qz: number, qw: number,
    x: number, y: number, z: number): (number, number, number)
    local tx = 2 * (qy * z - qz * y)
    local ty = 2 * (qz * x - qx * z)
    local tz = 2 * (qx * y - qy * x)
    return x + qw * tx + (qy * tz - qz * ty),
        y + qw * ty + (qz * tx - qx * tz),
        z + qw * tz + (qx * ty - qy * tx)
end

local function buildMesh(gltf: any, data: buffer, binStart: number, node: any): MeshData
    local mesh = gltf.meshes[(node.mesh :: number) + 1]
    local prim = mesh.primitives[1]
    local attrs = prim.attributes
    if attrs.POSITION == nil then
        error('glb: mesh ' .. tostring(mesh.name) .. ' has no POSITION')
    end
    if prim.indices == nil then
        error('glb: mesh ' .. tostring(mesh.name) .. ' is not indexed')
    end

    local pos = accessorView(gltf, binStart, attrs.POSITION)
    local nrm: View? = if attrs.NORMAL ~= nil then accessorView(gltf, binStart, attrs.NORMAL) else nil
    local uv: View? = if attrs.TEXCOORD_0 ~= nil then accessorView(gltf, binStart, attrs.TEXCOORD_0) else nil
    if pos.componentType ~= 5126 then
        error('glb: POSITION must be float32')
    end

    local t = node.translation or { 0, 0, 0 }
    local r = node.rotation or { 0, 0, 0, 1 }
    local s = node.scale or { 1, 1, 1 }
    local tx: number, ty: number, tz: number = t[1], t[2], t[3]
    local qx: number, qy: number, qz: number, qw: number = r[1], r[2], r[3], r[4]
    local sx: number, sy: number, sz: number = s[1], s[2], s[3]

    local count = pos.count
    local out = buffer.create(count * 32)
    local minY, maxY = math.huge, -math.huge
    for i = 0, count - 1 do
        local o = pos.offset + i * pos.stride
        local x = buffer.readf32(data, o) * sx
        local y = buffer.readf32(data, o + 4) * sy
        local z = buffer.readf32(data, o + 8) * sz
        x, y, z = rotate(qx, qy, qz, qw, x, y, z)
        x += tx
        y += ty
        z += tz
        minY = math.min(minY, y)
        maxY = math.max(maxY, y)
        local w = i * 32
        buffer.writef32(out, w, x)
        buffer.writef32(out, w + 4, y)
        buffer.writef32(out, w + 8, z)
        local nx, ny, nz = 0, 1, 0
        if nrm then
            local no = nrm.offset + i * nrm.stride
            nx, ny, nz = rotate(qx, qy, qz, qw,
                buffer.readf32(data, no), buffer.readf32(data, no + 4), buffer.readf32(data, no + 8))
        end
        buffer.writef32(out, w + 12, nx)
        buffer.writef32(out, w + 16, ny)
        buffer.writef32(out, w + 20, nz)
        if uv then
            local uo = uv.offset + i * uv.stride
            buffer.writef32(out, w + 24, buffer.readf32(data, uo))
            buffer.writef32(out, w + 28, buffer.readf32(data, uo + 4))
        end
    end

    local idx = accessorView(gltf, binStart, prim.indices)
    local indexFormat: 'uint16' | 'uint32' = 'uint16'
    local indices: buffer
    if idx.componentType == 5123 then
        local bytes = idx.count * 2
        indices = buffer.create(math.ceil(bytes / 4) * 4)
        buffer.copy(indices, 0, data, idx.offset, bytes)
    elseif idx.componentType == 5125 then
        indexFormat = 'uint32'
        indices = buffer.create(idx.count * 4)
        buffer.copy(indices, 0, data, idx.offset, idx.count * 4)
    elseif idx.componentType == 5121 then
        local bytes = idx.count * 2
        indices = buffer.create(math.ceil(bytes / 4) * 4)
        for i = 0, idx.count - 1 do
            buffer.writeu16(indices, i * 2, buffer.readu8(data, idx.offset + i))
        end
    else
        error('glb: unsupported index type ' .. tostring(idx.componentType))
    end

    return {
        name = node.name or mesh.name or '?',
        vertices = out,
        vertexCount = count,
        indices = indices,
        indexCount = idx.count,
        indexFormat = indexFormat,
        minY = minY,
        maxY = maxY,
    }
end

-- Parses a .glb. Returns the model, or nil and an error message.
function M.load(data: buffer): (Model?, string?)
    local ok, result = pcall(function(): Model
        local size = buffer.len(data)
        if size < 20 then
            error('glb: file is only ' .. tostring(size) .. ' bytes')
        end
        if buffer.readu32(data, 0) ~= 0x46546C67 then
            error('glb: bad magic (not a binary glTF file)')
        end
        local version = buffer.readu32(data, 4)
        if version ~= 2 then
            error('glb: unsupported version ' .. tostring(version))
        end
        local jsonLen = buffer.readu32(data, 12)
        if buffer.readu32(data, 16) ~= 0x4E4F534A then
            error('glb: first chunk is not JSON')
        end
        local gltf = M.parseJson(buffer.readstring(data, 20, jsonLen))
        local binHeader = 20 + jsonLen
        if binHeader + 8 > size or buffer.readu32(data, binHeader + 4) ~= 0x004E4942 then
            error('glb: missing BIN chunk')
        end
        local binStart = binHeader + 8

        local model: Model = { meshes = {}, names = {} }
        for _, node in gltf.nodes do
            if node.mesh ~= nil then
                local m = buildMesh(gltf, data, binStart, node)
                model.meshes[m.name] = m
                table.insert(model.names, m.name)
            end
        end
        return model
    end)
    if ok then
        return result, nil
    end
    return nil, tostring(result)
end

return M
