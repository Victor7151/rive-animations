--!strict
-- Drawing a rendered item.
--
-- Every item artboard holds, per view, one Image per part (items/*.rml),
-- rendered from Blender in neutral white (blender/render_items.py). Each
-- Image carries a custom number `part`: 1 body, 2 accent, 3 detail, 4 glow.
-- Drawing multiplies each layer by its part's color, so a recolor keeps the
-- rendered light, grain and weave. `tint` (the night) multiplies every layer
-- but the glow, which stays lit.

local Layers = {}

local function channel(c: Color, f: (Color, number?) -> number | Color): number
    return f(c) :: number
end

-- the product of two colors, channel by channel
function Layers.multiply(a: Color, b: Color): Color
    return Color.rgba(
        channel(a, Color.red) * channel(b, Color.red) / 255,
        channel(a, Color.green) * channel(b, Color.green) / 255,
        channel(a, Color.blue) * channel(b, Color.blue) / 255,
        channel(a, Color.alpha) * channel(b, Color.alpha) / 255)
end

-- Draw `inst` with each part layer in its color. `key` is the `part`
-- property key (from any item artboard's propertyKey("part")).
--
-- `shadeLit` (0..1) lifts the night tint off the accent layer: a lamp's
-- shade glows when it is on.
function Layers.draw(inst: Artboard<Data.Item>, vm: Data.Item, renderer: Renderer,
                     key: PropertyKey?, tint: Color, shadeLit: number?)
    if key == nil then
        renderer:setColorModulation(tint)
        inst:draw(renderer)
        return
    end
    local k: PropertyKey = key
    local colors = {
        Layers.multiply(tint, vm.body.value),
        Color.lerp(Layers.multiply(tint, vm.accent.value), vm.accent.value, shadeLit or 0),
        Layers.multiply(tint, vm.detail.value),
        vm.glow.value,
    }
    inst:draw(renderer, function(_ctx: any, drawable: Drawable, r: Renderer)
        local p = drawable:number(k) or 0
        if p >= 1 and p <= 4 then
            r:setColorModulation(colors[p])
        else
            r:setColorModulation(tint)
        end
        drawable:draw(r)
    end)
end

-- Draw the room shell (rml/shell.rml): its layers carry `part` 1 walls,
-- 2 floor (the pattern's Solo picks which), 3 trim (white).
function Layers.drawShell(inst: Artboard<Data.Shell>, vm: Data.Shell, renderer: Renderer,
                          key: PropertyKey?, tint: Color)
    renderer:setColorModulation(tint)
    if key == nil then
        inst:draw(renderer)
        return
    end
    local k: PropertyKey = key
    local colors = {
        Layers.multiply(tint, vm.wall.value),
        Layers.multiply(tint, vm.floor.value),
        tint,
    }
    inst:draw(renderer, function(_ctx: any, drawable: Drawable, r: Renderer)
        local p = drawable:number(k) or 0
        if p >= 1 and p <= 3 then
            r:setColorModulation(colors[p])
        end
        drawable:draw(r)
    end)
end

return Layers
