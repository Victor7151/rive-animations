--!strict
-- Unit tests for saving and sharing designs (game/design.luau).
-- Run: rive . --test

local Design = require('game/design')

local SAMPLE: Design.Room = {
    wall = "F1E8D8", floor = "C99A6B", pattern = 1,
    items = {
        { id = "sofa", x = 1, y = 1, r = 2, c = { body = "2F8F8A", accent = "F4EEE4", detail = "8A5A3C" } },
        { id = "window", x = 2, y = 0, r = 0, c = { body = "FFFFFF" } },
    },
}

return function(): Tests
    return function(test: Tester)
        test.group('design', function()
            test.case('a design survives a round trip', function(expect)
                local text = Design.encode(SAMPLE)
                local back = Design.decode(text)
                expect(back ~= nil).is(true)
                if back then
                    expect(Design.encode(back)).is(text)
                    expect(#back.items).is(2)
                    expect(back.items[1].id).is("sofa")
                    expect(back.items[1].r).is(2)
                    expect(back.items[1].c.accent).is("F4EEE4")
                    expect(back.items[2].c.accent == nil).is(true)
                end
            end)
            test.case('the encoding is JSON', function(expect)
                local t = Design.parse(Design.encode(SAMPLE))
                expect(type(t)).is("table")
                expect(t.v).is(1)
                expect(t.items[2].id).is("window")
            end)
            test.case('whitespace and escapes parse', function(expect)
                local t = Design.parse(' { "a" : [ 1 , -2.5, true, null, "q\\"\\u0041" ] } ')
                expect(t.a[1]).is(1)
                expect(t.a[2]).is(-2.5)
                expect(t.a[3]).is(true)
                expect(t.a[5]).is('q"A')
            end)
            test.case('broken text is not a design', function(expect)
                expect(Design.decode("") == nil).is(true)
                expect(Design.decode("{") == nil).is(true)
                expect(Design.decode('{"v":2,"items":[]}') == nil).is(true)
                expect(Design.decode('{"v":1,"items":[]} trailing') == nil).is(true)
            end)
            test.case('bad entries are dropped, good ones kept', function(expect)
                local room = Design.decode('{"v":1,"wall":"nope","items":['
                    .. '{"id":"sofa","x":1,"y":1,"r":0,"c":{"body":"12345G"}},'
                    .. '{"id":"bed","x":"1","y":0,"r":0},'
                    .. '{"id":"rug","x":0.5,"y":0,"r":0}]}')
                expect(room ~= nil).is(true)
                if room then
                    expect(room.wall).is("F1E8D8")
                    expect(#room.items).is(1)
                    expect(room.items[1].c.body == nil).is(true)
                end
            end)
            test.case('colors convert both ways', function(expect)
                local c = Design.color("C86B4E")
                expect(c ~= nil).is(true)
                if c then expect(Design.hex(c)).is("C86B4E") end
                expect(Design.color("C86B4") == nil).is(true)
            end)
        end)
    end
end
