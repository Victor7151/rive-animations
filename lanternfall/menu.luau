--!strict
-- Lanternfall menu brain. One focusable ScriptedLayout that owns navigation:
--   keyboard  arrows / WASD move, Enter / Space confirm, Esc / Backspace back,
--             Q / E (or Page Up / Down) switch settings tabs
--   gamepad   d-pad or left stick move, south confirm, east back,
--             shoulders switch tabs
--   pointer   hit areas write `hover` and fire `click`; the brain checks the
--             id belongs to the screen on show before acting on it
-- It only writes the view model; every visual in the markup is bound to it.
--
-- Screens: 0 Title, 1 Continue, 2 Settings.
-- Focus ids: Title 0-4, Continue 10-12, Settings tabs 20-23, rows 30-35.

type Option = {
    key: string,
    label: string,
    help: string,
    choices: { string }?, -- a choice row
    value: number, -- choice index (1-based) or slider 0..100
    step: number?, -- slider step
}

type Tab = { name: string, options: { Option } }

type Brain = {
    vm: ViewModel?,
    screen: Property<number>?,
    focus: Property<number>?,
    hover: Property<number>?,
    fog: Property<number>?,
    dim: Property<number>?,
    aTitle: Property<number>?,
    aCont: Property<number>?,
    aSet: Property<number>?,
    aRows: Property<number>?,
    tab: Property<number>?,
    toast: Property<string>?,
    aToast: Property<number>?,
    helpTitle: Property<string>?,
    helpText: Property<string>?,
    slotChosen: Property<number>?,
    settingKey: Property<string>?,
    settingValue: Property<string>?,
    rowLabel: { Property<string> },
    rowValue: { Property<string> },
    rowSlider: { Property<number> },
    newGame: PropertyTrigger?,
    credits: PropertyTrigger?,
    quit: PropertyTrigger?,
    loadSlot: PropertyTrigger?,
    settingChanged: PropertyTrigger?,
    tabs: { Tab },
    -- transition state
    current: number,
    target: number,
    phase: number, -- 0 idle, 1 fading out, 2 fading in
    t: number,
    alphas: { number },
    dimNow: number,
    toastTime: number,
    stick: number,
    lastFocus: { number },
    -- settings tab swap
    tabNow: number,
    tabNext: number,
    tabPhase: number, -- 0 idle, 1 out, 2 in
    tabT: number,
}

local OUT_TIME = 0.32
local IN_TIME = 0.42
local TAB_OUT = 0.11
local TAB_IN = 0.22
local DIM_FOR = { 0.0, 0.55, 0.62 }
local FIRST = { 0, 10, 30 }
local COUNT = { 5, 3, 6 }
local SLOT_TITLES = { 'The Drowned Stair', 'Salt and Signal', 'Where the Gulls Sleep' }

local function onOff(v: number): { string }
    return { 'Off', 'On' }
end

local function makeTabs(): { Tab }
    return {
        {
            name = 'Game',
            options = {
                { key = 'difficulty', label = 'Difficulty', choices = { 'Wanderer', 'Keeper', 'Drowned' }, value = 2,
                  help = 'How hard the storm pushes back. Wanderer softens every encounter; Drowned removes the lamp\'s second chance.' },
                { key = 'subtitles', label = 'Subtitles', choices = onOff(0), value = 2,
                  help = 'Show spoken lines and important sounds as text at the bottom of the screen.' },
                { key = 'subtitleSize', label = 'Subtitle Size', choices = { 'Small', 'Medium', 'Large', 'Huge' }, value = 2,
                  help = 'Text size for subtitles and captions. Larger sizes add a dark band behind the text.' },
                { key = 'cameraShake', label = 'Camera Shake', value = 70, step = 10,
                  help = 'Strength of the camera\'s reaction to thunder, waves and impacts. Lower it if motion makes you uneasy.' },
                { key = 'hints', label = 'Exploration Hints', choices = { 'Off', 'Subtle', 'Full' }, value = 2,
                  help = 'Nudges toward the next lantern when you have wandered for a while without progress.' },
                { key = 'language', label = 'Language', choices = { 'English', 'Français', 'Español', 'Deutsch', 'Português' }, value = 1,
                  help = 'Language for menus, subtitles and journal pages. Spoken dialogue stays in English.' },
            },
        },
        {
            name = 'Graphics',
            options = {
                { key = 'displayMode', label = 'Display Mode', choices = { 'Fullscreen', 'Borderless', 'Windowed' }, value = 1,
                  help = 'Fullscreen gives the steadiest frame pacing. Borderless switches to other windows faster.' },
                { key = 'resolution', label = 'Resolution', choices = { '1600 × 900', '1920 × 1080', '2560 × 1440', '3840 × 2160' }, value = 2,
                  help = 'Rendering resolution. The interface always draws at the display\'s native sharpness.' },
                { key = 'quality', label = 'Quality Preset', choices = { 'Low', 'Medium', 'High', 'Ultra' }, value = 3,
                  help = 'One switch for fog volume, rain density, shadow detail and the reach of the lighthouse beam.' },
                { key = 'brightness', label = 'Brightness', value = 50, step = 5,
                  help = 'Raise it until the lantern symbol in the corner of the calibration screen is barely visible.' },
                { key = 'fogDensity', label = 'Fog Density', value = 80, step = 10,
                  help = 'Thickness of the sea fog. Lower values show more of the coast and cost less to draw.' },
                { key = 'vsync', label = 'V-Sync', choices = onOff(0), value = 2,
                  help = 'Locks the frame rate to the display to stop tearing, at the cost of a little input latency.' },
            },
        },
        {
            name = 'Audio',
            options = {
                { key = 'master', label = 'Master Volume', value = 80, step = 5,
                  help = 'Overall loudness of the game.' },
                { key = 'music', label = 'Music', value = 65, step = 5,
                  help = 'Volume of the score: the cello themes and the lighthouse\'s music box.' },
                { key = 'effects', label = 'Sound Effects', value = 90, step = 5,
                  help = 'Footsteps, doors, the lamp mechanism and everything you touch.' },
                { key = 'voice', label = 'Voice', value = 100, step = 5,
                  help = 'Volume of the keeper\'s journal readings and every spoken line.' },
                { key = 'storm', label = 'Storm Ambience', value = 70, step = 5,
                  help = 'Wind, rain and surf. Turn it down if the storm drowns out dialogue.' },
                { key = 'mono', label = 'Mono Audio', choices = onOff(0), value = 1,
                  help = 'Mixes both channels into one, for a single earbud or hearing in one ear.' },
            },
        },
        {
            name = 'Controls',
            options = {
                { key = 'invertY', label = 'Invert Look', choices = onOff(0), value = 1,
                  help = 'Pushing up looks down, like a flight stick.' },
                { key = 'sensitivity', label = 'Look Sensitivity', value = 45, step = 5,
                  help = 'How fast the camera turns with the mouse or right stick.' },
                { key = 'vibration', label = 'Vibration', choices = onOff(0), value = 2,
                  help = 'Controller rumble for thunder, waves against the rock and the turning lamp.' },
                { key = 'aimAssist', label = 'Lantern Assist', choices = { 'Off', 'Low', 'High' }, value = 2,
                  help = 'Gently pulls the lantern\'s light toward the thing it can reveal.' },
                { key = 'sprint', label = 'Sprint', choices = { 'Hold', 'Toggle' }, value = 1,
                  help = 'Hold the button to run, or press it once to start and again to stop.' },
                { key = 'prompts', label = 'Button Prompts', choices = { 'Automatic', 'Keyboard', 'Xbox', 'PlayStation' }, value = 1,
                  help = 'Which button icons the game shows. Automatic follows the last device you touched.' },
            },
        },
    }
end

local function setNum(p: Property<number>?, v: number)
    if p ~= nil and p.value ~= v then
        p.value = v
    end
end

local function setStr(p: Property<string>?, v: string)
    if p ~= nil and p.value ~= v then
        p.value = v
    end
end

local function fire(p: PropertyTrigger?)
    if p ~= nil then
        p:fire()
    end
end

local function ownsFocus(screen: number, id: number): boolean
    local first = FIRST[screen + 1]
    return id >= first and id < first + COUNT[screen + 1]
end

local function smooth(x: number): number
    x = math.clamp(x, 0, 1)
    return x * x * (3 - 2 * x)
end

local function showToast(self: Brain, text: string)
    setStr(self.toast, text)
    self.toastTime = 2.4
end

local function valueText(o: Option): string
    local choices = o.choices
    if choices ~= nil then
        return choices[o.value]
    end
    return tostring(math.floor(o.value + 0.5))
end

local function focusedOption(self: Brain): Option?
    if self.focus == nil then
        return nil
    end
    local row = (self.focus :: Property<number>).value - 30
    local options = self.tabs[self.tabNow + 1].options
    if row < 0 or row >= #options then
        return nil
    end
    return options[row + 1]
end

local function writeHelp(self: Brain)
    local o = focusedOption(self)
    if o ~= nil then
        setStr(self.helpTitle, o.label)
        setStr(self.helpText, o.help)
    end
end

local function writeRows(self: Brain)
    local options = self.tabs[self.tabNow + 1].options
    for i = 1, 6 do
        local o = options[i]
        if o ~= nil then
            setStr(self.rowLabel[i], o.label)
            setStr(self.rowValue[i], valueText(o))
            setNum(self.rowSlider[i], if o.choices ~= nil then -1 else o.value / 100)
        end
    end
    setNum(self.tab, self.tabNow)
    writeHelp(self)
end

local function go(self: Brain, screen: number)
    if self.phase ~= 0 or screen == self.current then
        return
    end
    -- Remember where focus was so Back returns to the same item.
    if self.focus ~= nil then
        self.lastFocus[self.current + 1] = (self.focus :: Property<number>).value
    end
    self.target = screen
    self.phase = 1
    self.t = 0
end

local function move(self: Brain, delta: number)
    if self.phase ~= 0 then
        return
    end
    local f = self.focus
    if f == nil then
        return
    end
    local first = FIRST[self.current + 1]
    local count = COUNT[self.current + 1]
    local i = (f.value - first + delta) % count
    f.value = first + i
    if self.current == 2 then
        writeHelp(self)
    end
end

local function switchTab(self: Brain, toTab: number)
    if self.current ~= 2 or self.phase ~= 0 then
        return
    end
    toTab = toTab % 4
    if toTab == self.tabNow and self.tabPhase == 0 then
        return
    end
    self.tabNext = toTab
    -- The tab underline moves at once; the rows fade out, swap and fade in.
    setNum(self.tab, toTab)
    if self.tabPhase == 0 then
        self.tabPhase = 1
        self.tabT = 0
    end
end

local function adjust(self: Brain, delta: number)
    if self.current ~= 2 or self.phase ~= 0 or self.tabPhase ~= 0 then
        return
    end
    local o = focusedOption(self)
    if o == nil or self.focus == nil then
        return
    end
    local choices = o.choices
    if choices ~= nil then
        o.value = ((o.value - 1 + delta) % #choices) + 1
    else
        local step = o.step or 5
        local v = math.clamp(o.value + delta * step, 0, 100)
        if v == o.value then
            return
        end
        o.value = v
    end
    local row = (self.focus :: Property<number>).value - 30 + 1
    setStr(self.rowValue[row], valueText(o))
    setNum(self.rowSlider[row], if o.choices ~= nil then -1 else o.value / 100)
    setStr(self.settingKey, o.key)
    setStr(self.settingValue, valueText(o))
    fire(self.settingChanged)
end

local function activate(self: Brain)
    if self.phase ~= 0 or self.focus == nil then
        return
    end
    local id = (self.focus :: Property<number>).value
    if self.current == 0 then
        if id == 0 then
            go(self, 1)
        elseif id == 1 then
            fire(self.newGame)
            showToast(self, 'A new watch begins...')
        elseif id == 2 then
            go(self, 2)
        elseif id == 3 then
            fire(self.credits)
            showToast(self, 'Lanternfall  ·  a Rive UI study')
        elseif id == 4 then
            fire(self.quit)
            showToast(self, 'The lamp stays lit. Farewell, keeper.')
        end
    elseif self.current == 1 then
        local slot = id - 10
        setNum(self.slotChosen, slot)
        fire(self.loadSlot)
        showToast(self, 'Resuming  "' .. SLOT_TITLES[slot + 1] .. '"')
    elseif self.current == 2 then
        -- Confirm on a row steps its value forward, like a click.
        local o = focusedOption(self)
        if o ~= nil and o.choices ~= nil then
            adjust(self, 1)
        end
    end
end

local function back(self: Brain)
    if self.phase ~= 0 then
        return
    end
    if self.current ~= 0 then
        go(self, 0)
    elseif self.focus ~= nil then
        -- On the title, Back walks to Quit the way consoles do.
        (self.focus :: Property<number>).value = 4
    end
end

local function init(self: Brain, context: Context): boolean
    local vm = context:viewModel()
    if vm == nil then
        return true
    end
    self.vm = vm
    self.screen = vm:getNumber('screen')
    self.focus = vm:getNumber('focus')
    self.hover = vm:getNumber('hover')
    self.fog = vm:getNumber('fog')
    self.dim = vm:getNumber('dim')
    self.aTitle = vm:getNumber('aTitle')
    self.aCont = vm:getNumber('aCont')
    self.aSet = vm:getNumber('aSet')
    self.aRows = vm:getNumber('aRows')
    self.tab = vm:getNumber('tab')
    self.toast = vm:getString('toast')
    self.aToast = vm:getNumber('aToast')
    self.helpTitle = vm:getString('helpTitle')
    self.helpText = vm:getString('helpText')
    self.slotChosen = vm:getNumber('slotChosen')
    self.settingKey = vm:getString('settingKey')
    self.settingValue = vm:getString('settingValue')
    self.newGame = vm:getTrigger('newGame')
    self.credits = vm:getTrigger('credits')
    self.quit = vm:getTrigger('quit')
    self.loadSlot = vm:getTrigger('loadSlot')
    self.settingChanged = vm:getTrigger('settingChanged')
    for i = 0, 5 do
        local l = vm:getString('rowLabel' .. i)
        local v = vm:getString('rowValue' .. i)
        local s = vm:getNumber('rowSlider' .. i)
        if l ~= nil and v ~= nil and s ~= nil then
            table.insert(self.rowLabel, l)
            table.insert(self.rowValue, v)
            table.insert(self.rowSlider, s)
        end
    end
    if #self.rowLabel ~= 6 then
        print('lanternfall ERROR: view model is missing rowLabel/rowValue/rowSlider 0-5')
    end

    local hover = self.hover
    if hover ~= nil then
        hover:addListener(function()
            local h = hover.value
            if h >= 0 and self.phase == 0 and ownsFocus(self.current, h) then
                setNum(self.focus, h)
                if self.current == 2 then
                    writeHelp(self)
                end
            end
        end)
    end
    -- `back` comes from the on-screen ESC BACK hint or from the host (a web
    -- page or Unity), for players without a keyboard or gamepad.
    local backTrigger = vm:getTrigger('back')
    if backTrigger ~= nil then
        backTrigger:addListener(function()
            if self.phase == 0 and self.current ~= 0 then
                back(self)
            end
        end)
    end
    local click = vm:getTrigger('click')
    if click ~= nil then
        click:addListener(function()
            local h = if self.hover ~= nil then (self.hover :: Property<number>).value else -1
            if self.phase ~= 0 then
                return
            end
            if self.current == 2 and h >= 20 and h <= 23 then
                switchTab(self, h - 20)
            elseif ownsFocus(self.current, h) then
                setNum(self.focus, h)
                if self.current == 2 then
                    -- A click on a row steps it forward; sliders wrap to 0.
                    local o = focusedOption(self)
                    if o ~= nil and o.choices == nil and o.value >= 100 then
                        adjust(self, -100)
                    else
                        adjust(self, 1)
                    end
                else
                    activate(self)
                end
            end
        end)
    end

    self.tabs = makeTabs()
    setNum(self.screen, 0)
    setNum(self.focus, 0)
    setNum(self.aRows, 1)
    writeRows(self)
    return true
end

local function advance(self: Brain, seconds: number): boolean
    local dt = math.min(seconds, 0.1)
    if self.phase == 1 then
        self.t += dt / OUT_TIME
        if self.t >= 1 then
            -- Fog is thickest: swap screens behind it.
            self.current = self.target
            setNum(self.screen, self.current)
            setNum(self.focus, self.lastFocus[self.current + 1])
            if self.current == 2 then
                writeRows(self)
            end
            self.phase = 2
            self.t = 0
        end
    elseif self.phase == 2 then
        self.t += dt / IN_TIME
        if self.t >= 1 then
            self.phase = 0
            self.t = 0
        end
    end

    local fog = 0
    if self.phase == 1 then
        fog = smooth(self.t)
    elseif self.phase == 2 then
        fog = 1 - smooth(self.t)
    end
    setNum(self.fog, fog)

    -- Screen alphas: the outgoing screen fades with the rising fog, the
    -- incoming one appears as it clears.
    for i = 0, 2 do
        local a = 0
        if i == self.current then
            if self.phase == 1 then
                a = 1 - smooth(self.t * 1.4)
            elseif self.phase == 2 then
                a = smooth(self.t * 1.25 - 0.1)
            else
                a = 1
            end
        end
        self.alphas[i + 1] = a
    end
    setNum(self.aTitle, self.alphas[1])
    setNum(self.aCont, self.alphas[2])
    setNum(self.aSet, self.alphas[3])

    -- Settings tab swap: rows fade and slide out, refill, slide back in.
    if self.tabPhase == 1 then
        self.tabT += dt / TAB_OUT
        if self.tabT >= 1 then
            self.tabNow = self.tabNext
            writeRows(self)
            self.tabPhase = 2
            self.tabT = 0
        end
        setNum(self.aRows, 1 - smooth(self.tabT))
    elseif self.tabPhase == 2 then
        self.tabT += dt / TAB_IN
        if self.tabT >= 1 then
            self.tabPhase = 0
            self.tabT = 0
            -- A click on another tab during the swap queues one more.
            if self.tabNext ~= self.tabNow then
                self.tabPhase = 1
            end
        end
        setNum(self.aRows, if self.tabPhase == 0 then 1 else smooth(self.tabT))
    end

    local dimTarget = DIM_FOR[(if self.phase == 1 then self.target else self.current) + 1]
    self.dimNow += (dimTarget - self.dimNow) * (1 - math.exp(-dt * 5))
    if math.abs(self.dimNow - dimTarget) < 0.001 then
        self.dimNow = dimTarget
    end
    setNum(self.dim, self.dimNow)

    if self.toastTime > 0 then
        self.toastTime = math.max(0, self.toastTime - dt)
    end
    local ta = math.min(1, self.toastTime / 0.35, (2.4 - self.toastTime) / 0.2)
    setNum(self.aToast, math.max(0, ta))
    return true
end

-- Directional input, shared by keys, d-pad and stick.
local function direction(self: Brain, dx: number, dy: number)
    if self.current == 1 then
        move(self, if dx ~= 0 then dx else dy)
    elseif self.current == 2 and dx ~= 0 then
        adjust(self, dx)
    elseif dy ~= 0 then
        move(self, dy)
    end
end

local function keyboardEvent(self: Brain, event: KeyboardEvent): boolean
    if event.phase == 'up' then
        return false
    end
    local k = event.key
    local press = event.phase == 'down'
    if k == 265 or k == 87 then -- Up, W
        direction(self, 0, -1)
    elseif k == 264 or k == 83 then -- Down, S
        direction(self, 0, 1)
    elseif k == 263 or k == 65 then -- Left, A
        direction(self, -1, 0)
    elseif k == 262 or k == 68 then -- Right, D
        direction(self, 1, 0)
    elseif press and (k == 81 or k == 266) then -- Q, Page Up
        switchTab(self, self.tabNext - 1)
    elseif press and (k == 69 or k == 267) then -- E, Page Down
        switchTab(self, self.tabNext + 1)
    elseif press and (k == 257 or k == 335 or k == 32) then -- Enter, keypad Enter, Space
        activate(self)
    elseif press and (k == 256 or k == 259) then -- Esc, Backspace
        back(self)
    else
        return false
    end
    return true
end

local function gamepadEvent(self: Brain, event: GamepadEvent)
    if event.changeKind == 'button' then
        if event.changeValue < 0.5 then
            return
        end
        local b = event.intentButton
        if b == 'dpadUp' then
            direction(self, 0, -1)
        elseif b == 'dpadDown' then
            direction(self, 0, 1)
        elseif b == 'dpadLeft' then
            direction(self, -1, 0)
        elseif b == 'dpadRight' then
            direction(self, 1, 0)
        elseif b == 'leftShoulder' then
            switchTab(self, self.tabNext - 1)
        elseif b == 'rightShoulder' then
            switchTab(self, self.tabNext + 1)
        elseif b == 'south' or b == 'start' then
            activate(self)
        elseif b == 'east' or b == 'back' then
            back(self)
        end
    else
        -- Left stick: one step per push past the dead zone, on its main axis.
        local s = event.leftStick
        local dir = 0
        if math.abs(s.x) > 0.6 and math.abs(s.x) > math.abs(s.y) then
            dir = if s.x > 0 then 2 else -2
        elseif math.abs(s.y) > 0.6 then
            dir = if s.y > 0 then 1 else -1
        end
        if dir ~= 0 and self.stick == 0 then
            if dir == 2 or dir == -2 then
                direction(self, dir / 2, 0)
            else
                direction(self, 0, dir)
            end
        end
        self.stick = dir
    end
end

return function(context: Context): Layout<Brain>
    return {
        vm = nil,
        screen = nil,
        focus = nil,
        hover = nil,
        fog = nil,
        dim = nil,
        aTitle = nil,
        aCont = nil,
        aSet = nil,
        aRows = nil,
        tab = nil,
        toast = nil,
        aToast = nil,
        helpTitle = nil,
        helpText = nil,
        slotChosen = nil,
        settingKey = nil,
        settingValue = nil,
        rowLabel = {},
        rowValue = {},
        rowSlider = {},
        newGame = nil,
        credits = nil,
        quit = nil,
        loadSlot = nil,
        settingChanged = nil,
        tabs = {},
        current = 0,
        target = 0,
        phase = 0,
        t = 0,
        alphas = { 1, 0, 0 },
        dimNow = 0,
        toastTime = 0,
        stick = 0,
        lastFocus = { 0, 10, 30 },
        tabNow = 0,
        tabNext = 0,
        tabPhase = 0,
        tabT = 0,
        init = init,
        advance = advance,
        keyboardEvent = keyboardEvent,
        gamepadEvent = gamepadEvent,
    }
end
