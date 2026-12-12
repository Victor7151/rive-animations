--!strict
-- Unit tests for the room rules (game/grid.luau) and the tone rule
-- (game/tones.luau). Run: rive . --test

local Grid = require('game/grid')
local Tones = require('game/tones')

type Placed = Grid.Placed

local function item(uid: number, id: string, kind: string, w: number, d: number,
                    x: number, y: number, rot: number): Placed
    return { uid = uid, id = id, kind = kind, w = w, d = d, x = x, y = y, rot = rot }
end

-- the catalog's shapes, for the fuzz test
local SHAPES = {
    { "sofa", "floor", 3, 1 }, { "armchair", "floor", 1, 1 }, { "bed", "floor", 2, 3 },
    { "coffee_table", "floor", 2, 1 }, { "tv_unit", "floor", 2, 1 }, { "fridge", "floor", 1, 1 },
    { "bookshelf", "floor", 2, 1 }, { "wardrobe", "floor", 2, 1 }, { "plant", "floor", 1, 1 },
    { "floor_lamp", "floor", 1, 1 }, { "rug", "rug", 3, 2 }, { "wall_ac", "wall", 2, 1 },
    { "window", "wall", 2, 1 }, { "picture", "wall", 1, 1 }, { "wall_lamp", "wall", 1, 1 },
    { "ceiling_fan", "ceiling", 1, 1 },
}

return function(): Tests
    return function(test: Tester)
        test.group('footprint', function()
            test.case('rotation swaps width and depth', function(expect)
                local w0, d0 = Grid.size("floor", 3, 1, 0)
                local w1, d1 = Grid.size("floor", 3, 1, 1)
                expect(w0).is(3); expect(d0).is(1)
                expect(w1).is(1); expect(d1).is(3)
            end)
            test.case('a sofa fits along the wall, not past it', function(expect)
                local room = Grid.newRoom()
                expect(Grid.fits(room, "floor", 3, 1, 3, 0, 0, -1)).is(true)
                expect(Grid.fits(room, "floor", 3, 1, 4, 0, 0, -1)).is(false)
                expect(Grid.fits(room, "floor", 3, 1, -1, 0, 0, -1)).is(false)
                expect(Grid.fits(room, "floor", 3, 1, 5, 3, 1, -1)).is(true)
                expect(Grid.fits(room, "floor", 3, 1, 5, 4, 1, -1)).is(false)
            end)
            test.case('half tiles are refused', function(expect)
                expect(Grid.fits(Grid.newRoom(), "floor", 1, 1, 1.5, 2, 0, -1)).is(false)
            end)
        end)

        test.group('collision', function()
            test.case('floor items may not overlap', function(expect)
                local room = Grid.newRoom()
                table.insert(room.items, item(1, "sofa", "floor", 3, 1, 0, 0, 0))
                expect(Grid.fits(room, "floor", 1, 1, 2, 0, 0, -1)).is(false)
                expect(Grid.fits(room, "floor", 1, 1, 3, 0, 0, -1)).is(true)
                expect(Grid.fits(room, "floor", 1, 1, 0, 1, 0, -1)).is(true)
            end)
            test.case('an item never collides with itself', function(expect)
                local room = Grid.newRoom()
                table.insert(room.items, item(1, "sofa", "floor", 3, 1, 0, 0, 0))
                expect(Grid.fits(room, "floor", 3, 1, 1, 0, 0, 1)).is(true)
            end)
            test.case('rotating into a neighbour is refused', function(expect)
                local room = Grid.newRoom()
                table.insert(room.items, item(1, "sofa", "floor", 3, 1, 0, 0, 0))
                table.insert(room.items, item(2, "plant", "floor", 1, 1, 0, 1, 0))
                expect(Grid.fits(room, "floor", 3, 1, 0, 0, 1, 1)).is(false)
            end)
            test.case('a rug lies under furniture but not under another rug', function(expect)
                local room = Grid.newRoom()
                table.insert(room.items, item(1, "sofa", "floor", 3, 1, 0, 0, 0))
                expect(Grid.fits(room, "rug", 3, 2, 0, 0, 0, -1)).is(true)
                table.insert(room.items, item(2, "rug", "rug", 3, 2, 0, 0, 0))
                expect(Grid.fits(room, "rug", 3, 2, 2, 1, 0, -1)).is(false)
                expect(Grid.fits(room, "floor", 1, 1, 1, 1, 0, -1)).is(true)
            end)
            test.case('wall items share a wall without overlapping', function(expect)
                local room = Grid.newRoom()
                table.insert(room.items, item(1, "window", "wall", 2, 1, 1, 0, 0))
                expect(Grid.fits(room, "wall", 1, 1, 2, 0, 0, -1)).is(false)
                expect(Grid.fits(room, "wall", 1, 1, 3, 0, 0, -1)).is(true)
                expect(Grid.fits(room, "wall", 1, 1, 2, 0, 1, -1)).is(true)
                expect(Grid.fits(room, "wall", 2, 1, 5, 0, 0, -1)).is(false)
            end)
        end)

        test.group('placement', function()
            test.case('a new item finds a free spot', function(expect)
                local room = Grid.newRoom()
                local x, y, r = Grid.findSpot(room, "floor", 3, 1, 0)
                expect(x ~= nil).is(true)
                if x then
                    expect(Grid.fits(room, "floor", 3, 1, x, y, r, -1)).is(true)
                end
            end)
            test.case('a full room has no spot', function(expect)
                local room = Grid.newRoom()
                local uid = 0
                for y = 0, 5 do
                    for x = 0, 5 do
                        uid += 1
                        table.insert(room.items, item(uid, "plant", "floor", 1, 1, x, y, 0))
                    end
                end
                local x, _, _ = Grid.findSpot(room, "floor", 1, 1, 0)
                expect(x == nil).is(true)
            end)
            test.case('occupancy marks a rotated footprint', function(expect)
                local room = Grid.newRoom()
                table.insert(room.items, item(7, "sofa", "floor", 3, 1, 2, 1, 1))
                local cells = Grid.occupancy(room)
                expect(cells[1 * 6 + 2 + 1]).is(7)
                expect(cells[3 * 6 + 2 + 1]).is(7)
                expect(cells[4 * 6 + 2 + 1]).is(0)
                expect(cells[1 * 6 + 3 + 1]).is(0)
            end)
        end)

        test.group('depth', function()
            test.case('an item nearer the camera draws later', function(expect)
                local room = Grid.newRoom()
                -- the camera looks from +x, -y: (4, 0) is nearer than (0, 4)
                table.insert(room.items, item(1, "plant", "floor", 1, 1, 4, 0, 0))
                table.insert(room.items, item(2, "plant", "floor", 1, 1, 0, 4, 0))
                local order = Grid.depthOrder(room)
                expect(order[1].uid).is(2)
                expect(order[2].uid).is(1)
            end)
            test.case('a long sofa behind a lamp stays behind it', function(expect)
                local room = Grid.newRoom()
                -- the sofa's front corner is further right than the lamp's,
                -- but the lamp stands wholly in front of it (lower y)
                table.insert(room.items, item(1, "sofa", "floor", 3, 1, 1, 3, 0))
                table.insert(room.items, item(2, "lamp", "floor", 1, 1, 1, 2, 0))
                local order = Grid.depthOrder(room)
                expect(order[1].uid).is(1)
                expect(order[2].uid).is(2)
            end)
            test.case('rugs and wall items are not depth sorted', function(expect)
                local room = Grid.newRoom()
                table.insert(room.items, item(1, "rug", "rug", 3, 2, 0, 0, 0))
                table.insert(room.items, item(2, "window", "wall", 2, 1, 0, 0, 0))
                table.insert(room.items, item(3, "plant", "floor", 1, 1, 0, 0, 0))
                expect(#Grid.depthOrder(room)).is(1)
            end)
        end)

        test.group('fuzz', function()
          for seed = 1, 4 do
            test.case('no sequence of moves breaks the rules (seed ' .. seed .. ')', function(expect)
                math.randomseed(seed * 7919)
                local room = Grid.newRoom()
                local nextUid = 0
                local legal = true
                local depthOk = true
                for step = 1, 700 do
                    local op = math.random(1, 10)
                    if op <= 2 or #room.items == 0 then
                        local s = SHAPES[math.random(1, #SHAPES)]
                        local w, d = s[3] :: number, s[4] :: number
                        local x, y, r = Grid.findSpot(room, s[2] :: string, w, d, math.random(0, 3))
                        if x then
                            nextUid += 1
                            table.insert(room.items, item(nextUid, s[1] :: string, s[2] :: string, w, d, x, y, r))
                        end
                    elseif op == 3 then
                        table.remove(room.items, math.random(1, #room.items))
                    else
                        -- a drag or a rotate: applied only when it fits,
                        -- exactly as the game does on release
                        local o = room.items[math.random(1, #room.items)]
                        local nx = math.random(-2, 7)
                        local ny = math.random(-2, 7)
                        local nr = if op >= 8 then (o.rot + 1) % (if o.kind == "wall" then 2 else 4) else o.rot
                        if op >= 8 then nx, ny = o.x, o.y end
                        if Grid.fits(room, o.kind, o.w, o.d, nx, ny, nr, o.uid) then
                            o.x, o.y, o.rot = nx, ny, nr
                        end
                    end
                    if not Grid.isLegal(room) then
                        legal = false
                    end
                    if step % 5 == 0 then
                        local order = Grid.depthOrder(room)
                        for i = 1, #order do
                            for j = i + 1, #order do
                                -- drawn later, so it must not belong behind
                                if order[i].kind == order[j].kind and Grid.behind(order[j], order[i]) then
                                    depthOk = false
                                end
                            end
                        end
                    end
                end
                expect(legal).is(true)
                expect(depthOk).is(true)
            end)
          end
        end)

        test.group('tones', function()
            test.case('mid is the base color', function(expect)
                expect(Tones.shift(0xFF2F8F8A, 0)).is(0xFF2F8F8A)
            end)
            test.case('light is lighter and dark is darker', function(expect)
                local base = 0xFF2F8F8A
                local function lum(c: number): number
                    return (Color.red(c) :: number) + (Color.green(c) :: number) + (Color.blue(c) :: number)
                end
                expect(lum(Tones.light(base))).greaterThan(lum(base))
                expect(lum(Tones.dark(base))).lessThan(lum(base))
            end)
            test.case('the HSL round trip holds', function(expect)
                local h, s, l = Tones.toHsl(0.2, 0.5, 0.8)
                local r, g, b = Tones.fromHsl(h, s, l)
                expect(math.abs(r - 0.2) < 1e-6).is(true)
                expect(math.abs(g - 0.5) < 1e-6).is(true)
                expect(math.abs(b - 0.8) < 1e-6).is(true)
            end)
            test.case('alpha is kept', function(expect)
                expect(Color.alpha(Tones.dark(0x80FFFFFF))).is(0x80)
            end)
        end)
    end
end
