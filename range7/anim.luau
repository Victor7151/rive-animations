--!strict
-- Pose sampling and blending for models from gltf.luau.
--
-- A pose is 10 numbers per node (translation, rotation quaternion, scale).
-- Each frame: reset to the rest pose, apply the base clip, blend an action
-- clip over it by a weight, then build world matrices and write the palette.

local GLTF = require('gltf')

local M = {}

export type State = {
    model: GLTF.Model,
    pose: { number },
    world: { Mat4 },
}

function M.new(model: GLTF.Model): State
    local pose = table.clone(model.rest)
    local world = table.create(model.nodeCount) :: { Mat4 }
    for i = 1, model.nodeCount do
        world[i] = Mat4.identity()
    end
    return { model = model, pose = pose, world = world }
end

function M.reset(s: State)
    table.move(s.model.rest, 1, #s.model.rest, 1, s.pose)
end

-- Index k (1-based) of the last key at or before t.
local function findKey(times: { number }, t: number): number
    local lo, hi = 1, #times
    if t <= times[1] then
        return 1
    end
    if t >= times[hi] then
        return hi
    end
    while hi - lo > 1 do
        local mid = (lo + hi) // 2
        if times[mid] <= t then
            lo = mid
        else
            hi = mid
        end
    end
    return lo
end

-- Samples `clip` at time t (seconds, already wrapped by the caller) and
-- blends it into the pose with `weight` (1 = replace).
function M.apply(s: State, clip: GLTF.Clip, t: number, weight: number)
    if weight <= 0 then
        return
    end
    local pose = s.pose
    for _, ch in clip.channels do
        local times, values, w = ch.times, ch.values, ch.width
        local k = findKey(times, t)
        local k2 = math.min(k + 1, #times)
        local f = 0
        if k2 ~= k then
            f = math.clamp((t - times[k]) / (times[k2] - times[k]), 0, 1)
        end
        local a, b = (k - 1) * w, (k2 - 1) * w
        local o = (ch.node - 1) * 10
        if ch.path == 2 then
            -- Rotation: normalized lerp along the short arc, then blend.
            local ax, ay, az, aw = values[a + 1], values[a + 2], values[a + 3], values[a + 4]
            local bx, by, bz, bw = values[b + 1], values[b + 2], values[b + 3], values[b + 4]
            if ax * bx + ay * by + az * bz + aw * bw < 0 then
                bx, by, bz, bw = -bx, -by, -bz, -bw
            end
            local x, y, z, q = ax + (bx - ax) * f, ay + (by - ay) * f, az + (bz - az) * f, aw + (bw - aw) * f
            if weight < 1 then
                local cx, cy, cz, cw = pose[o + 4], pose[o + 5], pose[o + 6], pose[o + 7]
                if cx * x + cy * y + cz * z + cw * q < 0 then
                    x, y, z, q = -x, -y, -z, -q
                end
                x, y, z, q = cx + (x - cx) * weight, cy + (y - cy) * weight, cz + (z - cz) * weight, cw + (q - cw) * weight
            end
            local len = math.sqrt(x * x + y * y + z * z + q * q)
            if len > 0 then
                pose[o + 4], pose[o + 5], pose[o + 6], pose[o + 7] = x / len, y / len, z / len, q / len
            end
        else
            local base = if ch.path == 1 then o + 1 else o + 8
            for c = 1, 3 do
                local v = values[a + c] + (values[b + c] - values[a + c]) * f
                pose[base + c - 1] = pose[base + c - 1] + (v - pose[base + c - 1]) * weight
            end
        end
    end
end

-- Builds world matrices from the pose and writes the palette (64 bytes per
-- matrix) premultiplied by `object`.
function M.writePalette(s: State, object: Mat4, out: buffer)
    local model, pose, world = s.model, s.pose, s.world
    local parents = model.parents
    for _, i in model.order do
        local o = (i - 1) * 10
        local local_ = GLTF.trs(pose[o + 1], pose[o + 2], pose[o + 3],
            pose[o + 4], pose[o + 5], pose[o + 6], pose[o + 7],
            pose[o + 8], pose[o + 9], pose[o + 10])
        local p = parents[i]
        if p ~= 0 then
            Mat4.multiply(world[i], world[p], local_)
        else
            Mat4.multiply(world[i], Mat4.identity(), local_)
        end
    end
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

return M
