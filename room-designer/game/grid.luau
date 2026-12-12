--!strict
-- The room's rules: where things may stand, and in what order they draw.
-- Pure functions over plain tables, so game/grid_test.luau can drive them
-- through any sequence of moves without a scene.
--
-- The room is N x N tiles. Tile (i, j) covers x in [i, i+1], y in [j, j+1].
-- The back walls stand on x = 0 (seen on the left) and y = N (on the right).
--
-- Kinds
--   floor    blocks its footprint; floor items may not overlap
--   rug      lies under everything; may overlap floor items, not other rugs
--   wall     hangs on wall 0 (x = 0, slides along y) or wall 1 (y = N,
--            slides along x); `w` tiles wide; may not overlap on one wall
--   ceiling  hangs over one tile; may not overlap other ceiling items
--
-- A floor item's footprint is w x d at rotation 0 and 2; rotations 1 and 3
-- swap them. Its position (x, y) is the footprint's lowest corner.

local Grid = {}

Grid.N = 6

export type Placed = {
    uid: number,
    id: string,       -- catalog id, e.g. "sofa"
    kind: string,     -- floor | rug | wall | ceiling
    w: number,        -- footprint at rotation 0 (wall items: width along the wall)
    d: number,
    x: number,        -- floor/rug/ceiling: lowest tile; wall: tile along the wall
    y: number,        -- floor/rug/ceiling only
    rot: number,      -- 0..3 quarter turns (floor/rug); wall items: the wall, 0 or 1
}

export type Room = { items: { Placed } }

function Grid.newRoom(): Room
    return { items = {} }
end

-- The footprint as placed: w and d swap on odd rotations.
function Grid.size(kind: string, w: number, d: number, rot: number): (number, number)
    if kind == "wall" then
        return w, 1
    end
    if rot % 2 == 1 then
        return d, w
    end
    return w, d
end

local function rectsOverlap(ax: number, ay: number, aw: number, ad: number,
                            bx: number, by: number, bw: number, bd: number): boolean
    return ax < bx + bw and bx < ax + aw and ay < by + bd and by < ay + ad
end

-- Which other items an item of this kind collides with.
local function blocks(kind: string, other: string): boolean
    if kind == "floor" then return other == "floor" end
    if kind == "rug" then return other == "rug" end
    if kind == "ceiling" then return other == "ceiling" end
    return false   -- wall items are checked per wall below
end

-- May an item of kind/w/d stand at (x, y, rot)? `ignoreUid` is the item being
-- moved, which never collides with itself.
function Grid.fits(room: Room, kind: string, w: number, d: number,
                   x: number, y: number, rot: number, ignoreUid: number): boolean
    local N = Grid.N
    if x ~= math.floor(x) or y ~= math.floor(y) then
        return false
    end
    if kind == "wall" then
        if rot ~= 0 and rot ~= 1 then return false end
        if x < 0 or x + w > N then return false end
        for _, o in room.items do
            if o.uid ~= ignoreUid and o.kind == "wall" and o.rot == rot
                and x < o.x + o.w and o.x < x + w then
                return false
            end
        end
        return true
    end
    local rw, rd = Grid.size(kind, w, d, rot)
    if x < 0 or y < 0 or x + rw > N or y + rd > N then
        return false
    end
    for _, o in room.items do
        if o.uid ~= ignoreUid and blocks(kind, o.kind) then
            local ow, od = Grid.size(o.kind, o.w, o.d, o.rot)
            if rectsOverlap(x, y, rw, rd, o.x, o.y, ow, od) then
                return false
            end
        end
    end
    return true
end

-- The first free spot for a new item, scanning from the front corner of the
-- room (nearest the viewer) back. Tries every rotation for floor items.
-- Returns x, y, rot, or nil when the room is full.
function Grid.findSpot(room: Room, kind: string, w: number, d: number,
                       preferRot: number): (number?, number, number)
    local N = Grid.N
    if kind == "wall" then
        for _, wall in { preferRot % 2, 1 - preferRot % 2 } do
            for x = 0, N - w do
                if Grid.fits(room, kind, w, d, x, 0, wall, -1) then
                    return x, 0, wall
                end
            end
        end
        return nil, 0, 0
    end
    local rots = { preferRot, (preferRot + 1) % 4, (preferRot + 2) % 4, (preferRot + 3) % 4 }
    -- spiral out from the middle, so new things land where they are seen
    local best: { number }? = nil
    local bestD = math.huge
    local c = N / 2
    for _, r in rots do
        local rw, rd = Grid.size(kind, w, d, r)
        for y = 0, N - rd do
            for x = 0, N - rw do
                if Grid.fits(room, kind, w, d, x, y, r, -1) then
                    local dx = x + rw / 2 - c
                    local dy = y + rd / 2 - c
                    local dist = dx * dx + dy * dy + (if r == preferRot then 0 else 0.5)
                    if dist < bestD then
                        bestD = dist
                        best = { x, y, r }
                    end
                end
            end
        end
    end
    if best then
        return best[1], best[2], best[3]
    end
    return nil, 0, 0
end

-- The occupancy grid: index y * N + x + 1 holds the uid of the floor item on
-- that tile, or 0.
function Grid.occupancy(room: Room): { number }
    local N = Grid.N
    local cells = table.create(N * N, 0)
    for _, o in room.items do
        if o.kind == "floor" then
            local rw, rd = Grid.size(o.kind, o.w, o.d, o.rot)
            for j = o.y, o.y + rd - 1 do
                for i = o.x, o.x + rw - 1 do
                    cells[j * N + i + 1] = o.uid
                end
            end
        end
    end
    return cells
end

-- Does `a` have to be drawn before (behind) `b`? The camera looks from +x, -y,
-- so `a` is behind `b` when it lies wholly on b's -x side or wholly on its +y
-- side. When it is also wholly on b's -y side (or +x side), the two are
-- separated along x + y, their silhouettes cannot overlap on screen, and
-- neither order matters, so that pair puts no constraint on the sort.
function Grid.behind(a: Placed, b: Placed): boolean
    local aw, ad = Grid.size(a.kind, a.w, a.d, a.rot)
    local bw, bd = Grid.size(b.kind, b.w, b.d, b.rot)
    local towardMinusX = a.x + aw <= b.x
    local towardPlusY = a.y >= b.y + bd
    local towardMinusY = a.y + ad <= b.y
    local towardPlusX = a.x >= b.x + bw
    return (towardMinusX or towardPlusY) and not towardMinusY and not towardPlusX
end

-- Floor and ceiling items in draw order, back to front. Rugs come first (they
-- lie under everything) and wall items are drawn with the walls, so neither
-- is in this list. The sort is topological over `behind`, with the front
-- corner's depth (x + w) - y breaking ties, so a tall item never ends up
-- drawn behind a short one in front of it.
function Grid.depthOrder(room: Room): { Placed }
    local list: { Placed } = {}
    for _, o in room.items do
        if o.kind == "floor" or o.kind == "ceiling" then
            table.insert(list, o)
        end
    end
    local function key(o: Placed): number
        local w, _ = Grid.size(o.kind, o.w, o.d, o.rot)
        return (o.x + w) - o.y + (if o.kind == "ceiling" then 100 else 0)
    end
    table.sort(list, function(a: Placed, b: Placed): boolean
        local ka, kb = key(a), key(b)
        if ka ~= kb then return ka < kb end
        return a.uid < b.uid
    end)
    -- repair the key order wherever the geometry disagrees (rare: wide items)
    local out: { Placed } = {}
    local done: { [number]: boolean } = {}
    local remaining = #list
    while remaining > 0 do
        local picked = false
        for _, o in list do
            if not done[o.uid] then
                local free = true
                for _, p in list do
                    if not done[p.uid] and p.uid ~= o.uid and o.kind == p.kind and Grid.behind(p, o) then
                        free = false
                        break
                    end
                end
                if free then
                    table.insert(out, o)
                    done[o.uid] = true
                    remaining -= 1
                    picked = true
                    break
                end
            end
        end
        if not picked then
            -- only reachable with overlapping items; fall back to the key order
            for _, o in list do
                if not done[o.uid] then
                    table.insert(out, o)
                    done[o.uid] = true
                end
            end
            remaining = 0
        end
    end
    return out
end

-- Every rule at once, for the tests: no item outside the room and no two
-- items overlapping that may not.
function Grid.isLegal(room: Room): boolean
    for _, o in room.items do
        if not Grid.fits(room, o.kind, o.w, o.d, o.x, o.y, o.rot, o.uid) then
            return false
        end
    end
    return true
end

return Grid
