--!strict
-- A data converter: a part's base color in, one of its tones out.
--
-- The file has two of these, ToneLight (shift +0.12) and ToneDark
-- (shift -0.13). Every shape an item's art is made of binds its fill to its
-- part's base color through the converter for its tone; mid-tone shapes bind
-- the base color directly. Recoloring a part is then one view model write.

local Tones = require('game/tones')

type Tone = { shift: Input<number> }

-- A bind hands a converter its value wrapped as a DataValue.
local function convert(self: Tone, input: DataValueColor): DataValueColor
    local out = DataValue.color()
    out.value = Tones.shift(input.value, self.shift)
    return out
end

-- Tones are not reversible (lightness clamps), and nothing writes back.
local function reverseConvert(self: Tone, input: DataValueColor): DataValueColor
    return input
end

return function(): Converter<Tone, DataValueColor, DataValueColor>
    return { shift = 0, convert = convert, reverseConvert = reverseConvert }
end
