--!strict
-- A room design as JSON: what is saved, shared and undone.
--
--   {"v":1,"wall":"F1E8D8","floor":"C99A6B","pattern":1,
--    "items":[{"id":"sofa","x":1,"y":1,"r":2,"c":{"body":"2F8F8A"}}]}
--
-- `r` is the rotation (wall items: the wall). `c` holds a color per part,
-- six hex digits. A small JSON reader and writer cover exactly what this
-- needs: objects, arrays, strings, numbers, booleans and null.

local Design = {}

export type Item = { id: string, x: number, y: number, r: number, c: { [string]: string } }
export type Room = { wall: string, floor: string, pattern: number, items: { Item } }

-- ---- colors ----------------------------------------------------------------

function Design.hex(c: Color): string
    return string.format("%02X%02X%02X", Color.red(c), Color.green(c), Color.blue(c))
end

function Design.color(s: string): Color?
    if #s ~= 6 or not string.match(s, "^%x+$") then
        return nil
    end
    local n = tonumber(s, 16)
    if n == nil then return nil end
    return Color.rgb(bit32.rshift(n, 16) % 256, bit32.rshift(n, 8) % 256, n % 256)
end

-- ---- writing ---------------------------------------------------------------

local function quote(s: string): string
    return '"' .. string.gsub(s, '[%c"\\]', function(ch: string): string
        if ch == '"' then return '\\"' end
        if ch == "\\" then return "\\\\" end
        return string.format("\\u%04x", string.byte(ch))
    end) .. '"'
end

local function num(n: number): string
    if n == math.floor(n) then
        return tostring(math.floor(n))
    end
    return tostring(n)
end

function Design.encode(room: Room): string
    local items: { string } = {}
    for _, it in room.items do
        local parts: { string } = {}
        -- a fixed order, so the same room always encodes the same
        for _, part in { "body", "accent", "detail" } do
            local c = it.c[part]
            if c then
                table.insert(parts, quote(part) .. ":" .. quote(c))
            end
        end
        table.insert(items, string.format('{"id":%s,"x":%s,"y":%s,"r":%s,"c":{%s}}',
            quote(it.id), num(it.x), num(it.y), num(it.r), table.concat(parts, ",")))
    end
    return string.format('{"v":1,"wall":%s,"floor":%s,"pattern":%s,"items":[%s]}',
        quote(room.wall), quote(room.floor), num(room.pattern), table.concat(items, ","))
end

-- ---- reading ---------------------------------------------------------------

type Reader = { s: string, i: number }

local function skip(r: Reader)
    local _, e = string.find(r.s, "^[ \t\r\n]*", r.i)
    r.i = (e or r.i - 1) + 1
end

local value: (r: Reader) -> any

local function str(r: Reader): string?
    if string.sub(r.s, r.i, r.i) ~= '"' then return nil end
    local out: { string } = {}
    local i = r.i + 1
    while i <= #r.s do
        local ch = string.sub(r.s, i, i)
        if ch == '"' then
            r.i = i + 1
            return table.concat(out)
        elseif ch == "\\" then
            local esc = string.sub(r.s, i + 1, i + 1)
            if esc == "u" then
                local code = tonumber(string.sub(r.s, i + 2, i + 5), 16)
                if code == nil then return nil end
                table.insert(out, utf8.char(code))
                i += 6
            else
                local map: { [string]: string } = { n = "\n", t = "\t", r = "\r", b = "\b", f = "\f" }
                table.insert(out, map[esc] or esc)
                i += 2
            end
        else
            table.insert(out, ch)
            i += 1
        end
    end
    return nil
end

value = function(r: Reader): any
    skip(r)
    local ch = string.sub(r.s, r.i, r.i)
    if ch == "{" then
        r.i += 1
        local obj: { [string]: any } = {}
        skip(r)
        if string.sub(r.s, r.i, r.i) == "}" then
            r.i += 1
            return obj
        end
        while true do
            skip(r)
            local k = str(r)
            if k == nil then return nil end
            skip(r)
            if string.sub(r.s, r.i, r.i) ~= ":" then return nil end
            r.i += 1
            obj[k] = value(r)
            skip(r)
            local sep = string.sub(r.s, r.i, r.i)
            r.i += 1
            if sep == "}" then return obj end
            if sep ~= "," then return nil end
        end
    elseif ch == "[" then
        r.i += 1
        local arr: { any } = {}
        local n = 0
        skip(r)
        if string.sub(r.s, r.i, r.i) == "]" then
            r.i += 1
            return arr
        end
        while true do
            -- by index: a null keeps its place
            n += 1
            arr[n] = value(r)
            skip(r)
            local sep = string.sub(r.s, r.i, r.i)
            r.i += 1
            if sep == "]" then return arr end
            if sep ~= "," then return nil end
        end
    elseif ch == '"' then
        return str(r)
    elseif string.sub(r.s, r.i, r.i + 3) == "true" then
        r.i += 4
        return true
    elseif string.sub(r.s, r.i, r.i + 4) == "false" then
        r.i += 5
        return false
    elseif string.sub(r.s, r.i, r.i + 3) == "null" then
        r.i += 4
        return nil
    end
    local _, e, lit = string.find(r.s, "^(-?%d+%.?%d*[eE]?[-+]?%d*)", r.i)
    if e == nil then return nil end
    r.i = e + 1
    return tonumber(lit)
end

-- Parse any JSON value; nil when the text is not JSON.
function Design.parse(s: string): any
    local r: Reader = { s = s, i = 1 }
    local ok, v = pcall(value, r)
    if not ok then return nil end
    skip(r)
    if r.i <= #s then return nil end
    return v
end

local function isHex(v: any): boolean
    return type(v) == "string" and Design.color(v) ~= nil
end

local function isInt(v: any): boolean
    return type(v) == "number" and v == math.floor(v)
end

-- Read a design, keeping only what is well formed. Nil when it is not a design.
function Design.decode(s: string): Room?
    local t = Design.parse(s)
    if type(t) ~= "table" or t.v ~= 1 or type(t.items) ~= "table" then
        return nil
    end
    local room: Room = {
        wall = if isHex(t.wall) then t.wall else "F1E8D8",
        floor = if isHex(t.floor) then t.floor else "C99A6B",
        pattern = if isInt(t.pattern) and t.pattern >= 0 and t.pattern <= 2 then t.pattern else 1,
        items = {},
    }
    for _, it in t.items do
        if type(it) == "table" and type(it.id) == "string"
            and isInt(it.x) and isInt(it.y) and isInt(it.r) then
            local c: { [string]: string } = {}
            if type(it.c) == "table" then
                for _, part in { "body", "accent", "detail" } do
                    if isHex(it.c[part]) then c[part] = it.c[part] end
                end
            end
            table.insert(room.items, { id = it.id, x = it.x, y = it.y, r = it.r, c = c })
        end
    end
    return room
end

return Design
