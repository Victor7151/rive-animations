--!strict
-- The three-tone rule every item and the room shell share.
--
-- A part has one base color. Its faces are drawn in three tones of it:
--   light  top faces       lightness + LIGHT_SHIFT
--   mid    left faces      the base itself
--   dark   right faces     lightness + DARK_SHIFT
-- The shift is in HSL lightness, so hue and saturation hold and a pale color
-- still gets a visible shadow side. blender/export_svg.py uses the same rule
-- for its preview fills.

local Tones = {}

Tones.LIGHT_SHIFT = 0.12
Tones.DARK_SHIFT = -0.13

local function clamp01(x: number): number
    return if x < 0 then 0 elseif x > 1 then 1 else x
end

-- r, g, b in 0..1 -> h (0..1), s, l
function Tones.toHsl(r: number, g: number, b: number): (number, number, number)
    local mx = math.max(r, g, b)
    local mn = math.min(r, g, b)
    local l = (mx + mn) / 2
    if mx == mn then
        return 0, 0, l
    end
    local d = mx - mn
    local s = if l > 0.5 then d / (2 - mx - mn) else d / (mx + mn)
    local h: number
    if mx == r then
        h = (g - b) / d + (if g < b then 6 else 0)
    elseif mx == g then
        h = (b - r) / d + 2
    else
        h = (r - g) / d + 4
    end
    return h / 6, s, l
end

local function hueToRgb(p: number, q: number, t: number): number
    if t < 0 then t += 1 end
    if t > 1 then t -= 1 end
    if t < 1 / 6 then return p + (q - p) * 6 * t end
    if t < 1 / 2 then return q end
    if t < 2 / 3 then return p + (q - p) * (2 / 3 - t) * 6 end
    return p
end

function Tones.fromHsl(h: number, s: number, l: number): (number, number, number)
    if s == 0 then
        return l, l, l
    end
    local q = if l < 0.5 then l * (1 + s) else l + s - l * s
    local p = 2 * l - q
    return hueToRgb(p, q, h + 1 / 3), hueToRgb(p, q, h), hueToRgb(p, q, h - 1 / 3)
end

-- The base color with its lightness moved by `shift` (-1..1), alpha kept.
function Tones.shift(c: Color, shift: number): Color
    if shift == 0 then
        return c
    end
    local h, s, l = Tones.toHsl(
        (Color.red(c) :: number) / 255,
        (Color.green(c) :: number) / 255,
        (Color.blue(c) :: number) / 255)
    local r, g, b = Tones.fromHsl(h, s, clamp01(l + shift))
    return Color.rgba(
        math.floor(r * 255 + 0.5),
        math.floor(g * 255 + 0.5),
        math.floor(b * 255 + 0.5),
        Color.alpha(c) :: number)
end

function Tones.light(c: Color): Color
    return Tones.shift(c, Tones.LIGHT_SHIFT)
end

function Tones.dark(c: Color): Color
    return Tones.shift(c, Tones.DARK_SHIFT)
end

return Tones
