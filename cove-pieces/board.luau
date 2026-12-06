--!strict
-- Cove Pieces board. Owns the playfield: the grid, the picture frame, the
-- pieces, dragging and snapping, the timer and the win / lose rules.
--
-- Each level's picture (a Blender render, 200 px per cell) is cut into
-- polyomino pieces by clipping. Drag a piece and drop it on any free cells;
-- the level is solved when every piece sits at its spot inside the frame.
--
-- It also runs the front end: which screen shows (home, levels, game,
-- settings), the sounds, the saved stars and the settings.
--
-- The script only writes the `Puzzle` view model; the screens, HUD and result
-- overlays in the markup are bound to it.
--   in:  reset, next, peek, goHome, goLevels, goSettings, playMain,
--        play1..play6, toggleSfx, toggleAmb, toggleTimer, resetProgress
--   out: levelLabel, levelName, timeText, timeLow, placedText, state
--        (0 play, 1 won, 2 lost), aWin, aLose, stars, resultText, nextLabel,
--        moves, peeksLeft, aHome, aLevels, aSettings, best1..6, lock1..6,
--        starsText, playLabel, contLabel, resetLabel, bob,
--        solved / timeUp (triggers)
--   both: progress ("3,2,0,0,0,0": best stars per level), sfxOn, ambOn,
--        timerOn. A .riv keeps nothing between visits, so a host page that
--        wants saves stores these and writes them back on load.
--
-- There is no guide image in the frame: `peek` shows the whole picture for
-- a moment, a limited number of times per level. Three stars need a solve
-- with no peeks; peeking caps the result at two.

local COLS = 9
local ROWS = 14
local SRC_CELL = 200 -- source pixels per cell in every render
local TOP = 262 -- board top, below the HUD
local PEEK_SECONDS = 2.5
local OCEAN_VOLUME = 0.32

-- Screens. The game sits at the bottom; the others are layers above it.
local SCREEN_HOME = 0
local SCREEN_LEVELS = 1
local SCREEN_GAME = 2
local SCREEN_SETTINGS = 3
local LAYERS: { { screen: number, prop: string } } = {
    { screen = SCREEN_HOME, prop = 'aHome' },
    { screen = SCREEN_LEVELS, prop = 'aLevels' },
    { screen = SCREEN_SETTINGS, prop = 'aSettings' },
}
local SFX = { 'tap', 'pick', 'drop', 'wrong', 'snap', 'peek', 'win', 'lose', 'tick', 'ocean' }

type LevelDef = {
    name: string,
    image: string,
    cols: number,
    rows: number,
    time: number,
    peeks: number,
    map: { string },
}

local LEVELS: { LevelDef } = {
    {
        name = 'Morning Light',
        image = 'level1',
        cols = 4,
        rows = 4,
        time = 90,
        peeks = 3,
        map = { 'AABB', 'ACCB', 'DCCE', 'DDEE' },
    },
    {
        name = "Keeper's Cottage",
        image = 'level2',
        cols = 5,
        rows = 4,
        time = 120,
        peeks = 2,
        map = { 'AABBB', 'ACCDB', 'ECFDD', 'EEFFG' },
    },
    {
        name = 'Whale Cove',
        image = 'level3',
        cols = 6,
        rows = 5,
        time = 150,
        peeks = 2,
        map = { 'AABBCC', 'ADDBCE', 'FFDGGE', 'FHHGEE', 'IIHHHE' },
    },
    {
        name = 'Storm Rising',
        image = 'level4',
        cols = 5,
        rows = 5,
        time = 150,
        peeks = 2,
        map = { 'AABBC', 'ADBCC', 'EDDFC', 'EGGFH', 'IIGHH' },
    },
    {
        name = 'Night Watch',
        image = 'level5',
        cols = 6,
        rows = 5,
        time = 180,
        peeks = 1,
        map = { 'AABCCD', 'EABBCD', 'EFFGDD', 'HHFGGI', 'JHKKII' },
    },
    {
        name = 'Harbour Sunset',
        image = 'level6',
        cols = 7,
        rows = 5,
        time = 210,
        peeks = 1,
        map = { 'AABBCCC', 'ADDBEEC', 'FFDGGEH', 'FIIGJHH', 'KKIJJLL' },
    },
    {
        name = 'Foggy Dawn',
        image = 'level7',
        cols = 6,
        rows = 5,
        time = 180,
        peeks = 1,
        map = { 'AABCCD', 'ABBCDD', 'EEFGGH', 'IEFFGH', 'IIJJJH' },
    },
    {
        name = 'Gull Rock',
        image = 'level8',
        cols = 6,
        rows = 6,
        time = 210,
        peeks = 1,
        map = { 'AABBCC', 'ADDBEC', 'FFDGEE', 'FHHGGI', 'JJHKKI', 'JLLLKI' },
    },
    {
        name = 'Twilight Sail',
        image = 'level9',
        cols = 7,
        rows = 5,
        time = 210,
        peeks = 1,
        map = { 'AABBCCD', 'AEEBCDD', 'FFEGGHH', 'FIIJGKH', 'LLIJJKK' },
    },
    {
        name = 'Squall Line',
        image = 'level10',
        cols = 7,
        rows = 6,
        time = 240,
        peeks = 1,
        map = { 'AABCCDD', 'ABBCEED', 'FFGGHEI', 'JFGHHII', 'JKKLLMM', 'JKNNLLM' },
    },
    {
        name = 'Moonlit Whale',
        image = 'level11',
        cols = 6,
        rows = 6,
        time = 210,
        peeks = 1,
        map = { 'ABBCCD', 'AABCDD', 'EEFFGG', 'HEFIIG', 'HJJIKK', 'HHJLLK' },
    },
    {
        name = 'Last Light',
        image = 'level12',
        cols = 7,
        rows = 6,
        time = 240,
        peeks = 1,
        map = { 'AABBCDD', 'EABCCDF', 'EEGGHFF', 'IJGHHKK', 'IJJLMMK', 'IILLLMM' },
    },
}

type Cell = { c: number, r: number }

type Piece = {
    cells: { Cell },
    w: number,
    h: number,
    solC: number, -- bbox origin inside the picture
    solR: number,
    col: number, -- bbox origin on the grid
    row: number,
    x: number, -- drawn position, eased toward the cell
    y: number,
    lift: number,
    pop: number,
    clip: Path,
    edge: Path,
}

type Board = {
    context: Context?,
    vm: ViewModel?,
    images: { [string]: Image },
    sampler: ImageSampler,
    size: Vector,
    cell: number,
    ox: number,
    oy: number,
    levelIndex: number,
    level: LevelDef,
    frameCol: number,
    frameRow: number,
    pieces: { Piece },
    grid: Path,
    frame: Path,
    frameClip: Path,
    dragging: Piece?,
    grab: Vector,
    downPos: Vector,
    timeLeft: number,
    elapsed: number,
    moves: number,
    state: number,
    aWin: number,
    aLose: number,
    celebrate: number, -- seconds since solved, -1 while playing
    seed: number,
    lastTimeText: string,
    peeksLeft: number,
    peekTime: number, -- seconds of peek left
    peekAlpha: number,
    relaxed: boolean, -- timer off for this level
    -- front end
    screen: number,
    alpha: { number }, -- per entry of LAYERS
    pendingLoad: number, -- level to load on the next advance, 0 none
    best: { number },
    progressText: string,
    resetArmed: boolean,
    resetTimer: number,
    clock: number,
    sounds: { [string]: AudioSource },
    ocean: AudioSound?,
    oceanPrev: AudioSound?,
    oceanEnd: number,
    -- paints
    pCell: Paint,
    pFrameCell: Paint,
    pFrameEdge: Paint,
    pBase: Paint,
    pShadow: Paint,
    pEdge: Paint,
    pShine: Paint,
    pPeekEdge: Paint,
}

-- ------------------------------------------------------------ view model io
local function setNum(self: Board, name: string, v: number)
    local vm = self.vm
    if vm == nil then
        return
    end
    local p = vm:getNumber(name)
    if p ~= nil and p.value ~= v then
        p.value = v
    end
end

local function setStr(self: Board, name: string, v: string)
    local vm = self.vm
    if vm == nil then
        return
    end
    local p = vm:getString(name)
    if p ~= nil and p.value ~= v then
        p.value = v
    end
end

local function fire(self: Board, name: string)
    local vm = self.vm
    if vm == nil then
        return
    end
    local t = vm:getTrigger(name)
    if t ~= nil then
        t:fire()
    end
end

local function getNum(self: Board, name: string, default: number): number
    local vm = self.vm
    if vm == nil then
        return default
    end
    local p = vm:getNumber(name)
    if p == nil then
        return default
    end
    return p.value
end

-- ------------------------------------------------------------------- sound
local function playSfx(self: Board, name: string, volume: number)
    if getNum(self, 'sfxOn', 1) == 0 then
        return
    end
    local src = self.sounds[name]
    if src == nil then
        return
    end
    local snd = Audio.play(src)
    if snd ~= nil then
        snd.volume = volume
    end
end

local function stopOcean(self: Board)
    local fade = math.floor(Audio.sampleRate() * 0.5)
    local a = self.ocean
    if a ~= nil then
        a:stop(fade)
    end
    local b = self.oceanPrev
    if b ~= nil then
        b:stop(fade)
    end
    self.ocean = nil
    self.oceanPrev = nil
end

-- The ocean bed loops seamlessly: each pass is scheduled to start on the
-- audio clock exactly where the last one ends.
local function updateOcean(self: Board)
    local src = self.sounds['ocean']
    if src == nil then
        return
    end
    if getNum(self, 'ambOn', 1) == 0 then
        if self.ocean ~= nil then
            stopOcean(self)
        end
        return
    end
    local now = Audio.time()
    local dur = src.duration
    if self.ocean == nil or (dur > 0.5 and now > self.oceanEnd + 0.5) then
        if self.ocean ~= nil then
            stopOcean(self)
        end
        local snd = Audio.play(src)
        if snd ~= nil then
            snd.volume = OCEAN_VOLUME
            self.ocean = snd
            self.oceanEnd = now + dur
        end
        return
    end
    if dur > 0.5 then
        if now >= self.oceanEnd - 0.25 then
            local nxt = Audio.playAtTime(src, self.oceanEnd)
            if nxt ~= nil then
                nxt.volume = OCEAN_VOLUME
                self.oceanPrev = self.ocean
                self.ocean = nxt
            end
            self.oceanEnd += dur
        end
    else
        local cur = self.ocean
        if cur ~= nil and cur:completed() then
            cur:play()
        end
    end
end

-- ---------------------------------------------------------------- progress
local function isUnlocked(self: Board, index: number): boolean
    return index == 1 or self.best[index - 1] > 0
end

local function continueLevel(self: Board): number
    for i = 1, #LEVELS do
        if isUnlocked(self, i) and self.best[i] == 0 then
            return i
        end
    end
    for i = 1, #LEVELS do
        if self.best[i] < 3 then
            return i
        end
    end
    return 1
end

-- Push stars, locks and the home labels out to the view model.
local function updateMeta(self: Board)
    local total = 0
    for i = 1, #LEVELS do
        total += self.best[i]
        setNum(self, 'best' .. i, self.best[i])
        setNum(self, 'lock' .. i, if isUnlocked(self, i) then 0 else 1)
    end
    setStr(self, 'starsText', string.format('%d / %d', total, #LEVELS * 3))
    local k = continueLevel(self)
    setStr(self, 'playLabel', if total == 0 or total == #LEVELS * 3 then 'PLAY' else 'CONTINUE')
    setStr(self, 'contLabel', string.format('Level %d · %s', k, LEVELS[k].name))
end

local function writeProgress(self: Board)
    local parts: { string } = {}
    for i = 1, #LEVELS do
        table.insert(parts, tostring(self.best[i]))
    end
    self.progressText = table.concat(parts, ',')
    setStr(self, 'progress', self.progressText)
end

-- Read `progress` when a host writes a saved value into it.
local function readProgress(self: Board)
    local vm = self.vm
    if vm == nil then
        return
    end
    local p = vm:getString('progress')
    if p == nil or p.value == self.progressText then
        return
    end
    self.progressText = p.value
    local i = 1
    for d in string.gmatch(p.value, '%d+') do
        if i > #LEVELS then
            break
        end
        self.best[i] = math.clamp(tonumber(d) or 0, 0, 3)
        i += 1
    end
    for j = i, #LEVELS do
        self.best[j] = 0
    end
    updateMeta(self)
end

-- ------------------------------------------------------------------ helpers
local function rand(self: Board): number
    -- Small LCG so a level's scatter is repeatable per seed.
    self.seed = (self.seed * 1103515245 + 12345) % 2147483648
    return self.seed / 2147483648
end

local function roundRect(path: Path, x: number, y: number, w: number, h: number, r: number)
    local k = r * 0.4477
    path:moveTo(Vector.xy(x + r, y))
    path:lineTo(Vector.xy(x + w - r, y))
    path:cubicTo(Vector.xy(x + w - k, y), Vector.xy(x + w, y + k), Vector.xy(x + w, y + r))
    path:lineTo(Vector.xy(x + w, y + h - r))
    path:cubicTo(Vector.xy(x + w, y + h - k), Vector.xy(x + w - k, y + h), Vector.xy(x + w - r, y + h))
    path:lineTo(Vector.xy(x + r, y + h))
    path:cubicTo(Vector.xy(x + k, y + h), Vector.xy(x, y + h - k), Vector.xy(x, y + h - r))
    path:lineTo(Vector.xy(x, y + r))
    path:cubicTo(Vector.xy(x, y + k), Vector.xy(x + k, y), Vector.xy(x + r, y))
    path:close()
end

local function formatTime(t: number): string
    local s = math.max(0, math.ceil(t))
    return string.format('%d:%02d', s // 60, s % 60)
end

local function cellX(self: Board, col: number): number
    return self.ox + col * self.cell
end

local function cellY(self: Board, row: number): number
    return self.oy + row * self.cell
end

-- A piece's paths, in its own coordinates (origin = its bbox top-left).
local function buildPiecePaths(self: Board, p: Piece)
    local s = self.cell
    local clip = Path.new()
    local has: { [number]: boolean } = {}
    for _, c in p.cells do
        has[c.r * 16 + c.c] = true
    end
    -- Cells overlap by half a pixel so the union has no seams.
    for _, c in p.cells do
        local x = c.c * s
        local y = c.r * s
        clip:moveTo(Vector.xy(x - 0.5, y - 0.5))
        clip:lineTo(Vector.xy(x + s + 0.5, y - 0.5))
        clip:lineTo(Vector.xy(x + s + 0.5, y + s + 0.5))
        clip:lineTo(Vector.xy(x - 0.5, y + s + 0.5))
        clip:close()
    end
    -- Outline: only the edges with no neighbour across them.
    local edge = Path.new()
    for _, c in p.cells do
        local x = c.c * s
        local y = c.r * s
        if not has[(c.r - 1) * 16 + c.c] then
            edge:moveTo(Vector.xy(x, y))
            edge:lineTo(Vector.xy(x + s, y))
        end
        if not has[(c.r + 1) * 16 + c.c] then
            edge:moveTo(Vector.xy(x, y + s))
            edge:lineTo(Vector.xy(x + s, y + s))
        end
        if not has[c.r * 16 + c.c - 1] then
            edge:moveTo(Vector.xy(x, y))
            edge:lineTo(Vector.xy(x, y + s))
        end
        if not has[c.r * 16 + c.c + 1] then
            edge:moveTo(Vector.xy(x + s, y))
            edge:lineTo(Vector.xy(x + s, y + s))
        end
    end
    p.clip = clip
    p.edge = edge
end

local function buildBoardPaths(self: Board)
    local s = self.cell
    local grid = Path.new()
    local frame = Path.new()
    local lv = self.level
    for r = 0, ROWS - 1 do
        for c = 0, COLS - 1 do
            local inFrame = c >= self.frameCol
                and c < self.frameCol + lv.cols
                and r >= self.frameRow
                and r < self.frameRow + lv.rows
            local path = if inFrame then frame else grid
            roundRect(path, cellX(self, c) + 5, cellY(self, r) + 5, s - 10, s - 10, s * 0.14)
        end
    end
    self.grid = grid
    self.frame = frame
    local clip = Path.new()
    roundRect(clip, cellX(self, self.frameCol), cellY(self, self.frameRow), lv.cols * s, lv.rows * s, s * 0.12)
    self.frameClip = clip
end

-- ---------------------------------------------------------------- the level
local function occupied(self: Board, skip: Piece?): { [number]: boolean }
    local occ: { [number]: boolean } = {}
    for _, p in self.pieces do
        if p ~= skip then
            for _, c in p.cells do
                occ[(p.row + c.r) * 16 + p.col + c.c] = true
            end
        end
    end
    return occ
end

local function fits(self: Board, p: Piece, col: number, row: number, occ: { [number]: boolean }, margin: number,
    avoidFrame: boolean): boolean
    local lv = self.level
    for _, c in p.cells do
        local cc = col + c.c
        local rr = row + c.r
        if cc < 0 or cc >= COLS or rr < 0 or rr >= ROWS then
            return false
        end
        if avoidFrame and cc >= self.frameCol - 1 and cc <= self.frameCol + lv.cols
            and rr >= self.frameRow - 1 and rr < self.frameRow + lv.rows then
            return false
        end
        for dr = -margin, margin do
            for dc = -margin, margin do
                -- Gaps along the sides only; diagonal neighbours may touch.
                if math.abs(dr) + math.abs(dc) <= margin and occ[(rr + dr) * 16 + cc + dc] then
                    return false
                end
            end
        end
    end
    return true
end

local function scatter(self: Board)
    -- Shuffle, then drop each piece at a random free spot below the frame,
    -- keeping a one-cell gap where there is room.
    local order = table.clone(self.pieces)
    for i = #order, 2, -1 do
        local j = math.floor(rand(self) * i) + 1
        order[i], order[j] = order[j], order[i]
    end
    for _, p in order do
        p.col = -99
        p.row = -99
    end
    local top = self.frameRow + self.level.rows
    for _, p in order do
        local placed = false
        for pass = 1, 3 do
            local occ = occupied(self, p)
            local margin = if pass == 1 then 1 else 0
            local minRow = if pass == 3 then 0 else top
            for _ = 1, 1500 do
                local col = math.floor(rand(self) * (COLS - p.w + 1))
                local row = minRow + math.floor(rand(self) * math.max(1, ROWS - minRow - p.h + 1))
                if fits(self, p, col, row, occ, margin, true) then
                    p.col = col
                    p.row = row
                    placed = true
                    break
                end
            end
            if placed then
                break
            end
        end
        -- Random tries can miss on the biggest pictures: scan every spot.
        if not placed then
            local occ = occupied(self, p)
            for row = 0, ROWS - p.h do
                for col = 0, COLS - p.w do
                    if not placed and fits(self, p, col, row, occ, 0, true) then
                        p.col = col
                        p.row = row
                        placed = true
                    end
                end
            end
        end
        -- No room left at all: start the piece at home, so it still shows.
        if not placed then
            p.col = self.frameCol + p.solC
            p.row = self.frameRow + p.solR
        end
        p.x = cellX(self, p.col)
        p.y = cellY(self, p.row) + 40
    end
end

local function loadLevel(self: Board, index: number)
    self.levelIndex = index
    local lv = LEVELS[index]
    self.level = lv
    self.frameCol = (COLS - lv.cols) // 2
    self.frameRow = 1
    -- Group the map letters into pieces.
    local byLetter: { [string]: { Cell } } = {}
    local letters: { string } = {}
    for r, line in lv.map do
        for c = 1, #line do
            local ch = string.sub(line, c, c)
            if byLetter[ch] == nil then
                byLetter[ch] = {}
                table.insert(letters, ch)
            end
            table.insert(byLetter[ch], { c = c - 1, r = r - 1 })
        end
    end
    local pieces: { Piece } = {}
    for _, ch in letters do
        local cells = byLetter[ch]
        local minC, minR, maxC, maxR = 99, 99, -1, -1
        for _, c in cells do
            minC = math.min(minC, c.c)
            minR = math.min(minR, c.r)
            maxC = math.max(maxC, c.c)
            maxR = math.max(maxR, c.r)
        end
        local rel: { Cell } = {}
        for _, c in cells do
            table.insert(rel, { c = c.c - minC, r = c.r - minR })
        end
        local p: Piece = {
            cells = rel,
            w = maxC - minC + 1,
            h = maxR - minR + 1,
            solC = minC,
            solR = minR,
            col = 0,
            row = 0,
            x = 0,
            y = 0,
            lift = 0,
            pop = 0,
            clip = Path.new(),
            edge = Path.new(),
        }
        buildPiecePaths(self, p)
        table.insert(pieces, p)
    end
    self.pieces = pieces
    buildBoardPaths(self)
    scatter(self)
    self.dragging = nil
    self.timeLeft = lv.time
    self.elapsed = 0
    self.moves = 0
    self.state = 0
    self.celebrate = -1
    self.lastTimeText = ''
    self.peeksLeft = lv.peeks
    self.peekTime = 0
    self.peekAlpha = 0
    self.relaxed = getNum(self, 'timerOn', 1) == 0
    if self.relaxed then
        setStr(self, 'timeText', 'Relaxed')
    end
    setNum(self, 'peeksLeft', lv.peeks)
    setStr(self, 'peekText', tostring(lv.peeks))
    setNum(self, 'state', 0)
    setNum(self, 'stars', 0)
    setNum(self, 'moves', 0)
    setNum(self, 'timeLow', 0)
    setStr(self, 'levelLabel', string.format('LEVEL %d', index))
    setStr(self, 'levelName', lv.name)
    setStr(self, 'nextLabel', if index < #LEVELS then 'NEXT LEVEL' else 'ALL PICTURES')
end

local function isHome(self: Board, p: Piece): boolean
    return p.col == self.frameCol + p.solC and p.row == self.frameRow + p.solR
end

local function countPlaced(self: Board): number
    local n = 0
    for _, p in self.pieces do
        if isHome(self, p) then
            n += 1
        end
    end
    return n
end

local function writePlaced(self: Board)
    setStr(self, 'placedText', string.format('%d / %d placed', countPlaced(self), #self.pieces))
end

local function wake(self: Board)
    local ctx = self.context
    if ctx ~= nil then
        ctx:markNeedsUpdate()
    end
end

-- ---------------------------------------------------------------- lifecycle
local function relayout(self: Board)
    local cell = math.floor(math.min((self.size.x - 48) / COLS, (self.size.y - TOP - 40) / ROWS))
    self.cell = cell
    self.ox = (self.size.x - cell * COLS) / 2
    self.oy = TOP
end

function init(self: Board, context: Context): boolean
    self.context = context
    self.vm = context:viewModel()
    for _, lv in LEVELS do
        local img = context:image(lv.image)
        if img ~= nil then
            self.images[lv.image] = img
        else
            print('cove-pieces: missing image ' .. lv.image)
        end
    end
    for _, name in SFX do
        local src = context:audio(name)
        if src ~= nil then
            self.sounds[name] = src
        else
            print('cove-pieces: missing sound ' .. name)
        end
    end
    local vm = self.vm
    if vm ~= nil then
        local function on(name: string, fn: () -> ())
            local t = vm:getTrigger(name)
            if t ~= nil then
                t:addListener(function()
                    fn()
                    wake(self)
                end)
            end
        end
        local function goTo(screen: number)
            self.screen = screen
            self.dragging = nil
            if screen ~= SCREEN_SETTINGS and self.resetArmed then
                self.resetArmed = false
                self.resetTimer = 0
                setStr(self, 'resetLabel', 'RESET PROGRESS')
            end
        end
        -- A button counts only when its screen is fully shown and nothing is
        -- above it. Listeners fire on every shape under the pointer, so this
        -- keeps a click from reaching the screens underneath.
        local function ready(screen: number): boolean
            if self.screen ~= screen then
                return false
            end
            if screen == SCREEN_GAME then
                return self.alpha[1] + self.alpha[2] + self.alpha[3] == 0
            end
            for i, layer in LAYERS do
                if layer.screen == screen then
                    for j = i + 1, #LAYERS do
                        if self.alpha[j] > 0 then
                            return false
                        end
                    end
                    return self.alpha[i] >= 1
                end
            end
            return false
        end
        local function playLevel(index: number)
            self.pendingLoad = index
            goTo(SCREEN_GAME)
        end

        -- In game
        on('reset', function()
            if ready(SCREEN_GAME) then
                playSfx(self, 'tap', 0.5)
                self.seed += 7919
                self.pendingLoad = self.levelIndex
            end
        end)
        on('peek', function()
            if not ready(SCREEN_GAME) or self.state ~= 0 or self.celebrate >= 0 then
                return
            end
            if self.peeksLeft > 0 and self.peekTime <= 0 then
                self.peeksLeft -= 1
                self.peekTime = PEEK_SECONDS
                setNum(self, 'peeksLeft', self.peeksLeft)
                setStr(self, 'peekText', tostring(self.peeksLeft))
                playSfx(self, 'peek', 0.55)
            elseif self.peeksLeft <= 0 then
                playSfx(self, 'wrong', 0.5)
            end
        end)
        on('next', function()
            if not ready(SCREEN_GAME) or self.state ~= 1 then
                return
            end
            playSfx(self, 'tap', 0.5)
            if self.levelIndex < #LEVELS then
                self.pendingLoad = self.levelIndex + 1
            else
                goTo(SCREEN_LEVELS)
            end
        end)

        -- Navigation
        on('goHome', function()
            if ready(SCREEN_LEVELS) or ready(SCREEN_SETTINGS) then
                playSfx(self, 'tap', 0.5)
                goTo(SCREEN_HOME)
            end
        end)
        on('goLevels', function()
            if ready(SCREEN_HOME) or ready(SCREEN_GAME) then
                playSfx(self, 'tap', 0.5)
                self.peekTime = 0
                goTo(SCREEN_LEVELS)
            end
        end)
        on('goSettings', function()
            if ready(SCREEN_HOME) then
                playSfx(self, 'tap', 0.5)
                goTo(SCREEN_SETTINGS)
            end
        end)
        on('playMain', function()
            if ready(SCREEN_HOME) then
                playSfx(self, 'tap', 0.5)
                playLevel(continueLevel(self))
            end
        end)
        for i = 1, #LEVELS do
            on('play' .. i, function()
                if not ready(SCREEN_LEVELS) then
                    return
                end
                if isUnlocked(self, i) then
                    playSfx(self, 'tap', 0.5)
                    playLevel(i)
                else
                    playSfx(self, 'wrong', 0.6)
                end
            end)
        end

        -- Settings
        local function toggle(name: string)
            local on = if getNum(self, name, 1) == 0 then 1 else 0
            setNum(self, name, on)
            playSfx(self, 'tap', 0.5)
        end
        on('toggleSfx', function()
            if ready(SCREEN_SETTINGS) then
                toggle('sfxOn')
            end
        end)
        on('toggleAmb', function()
            if ready(SCREEN_SETTINGS) then
                toggle('ambOn')
            end
        end)
        on('toggleTimer', function()
            if ready(SCREEN_SETTINGS) then
                toggle('timerOn')
            end
        end)
        on('resetProgress', function()
            if not ready(SCREEN_SETTINGS) then
                return
            end
            if self.resetArmed then
                for i = 1, #LEVELS do
                    self.best[i] = 0
                end
                writeProgress(self)
                updateMeta(self)
                self.resetArmed = false
                self.resetTimer = 1.8
                setStr(self, 'resetLabel', 'PROGRESS CLEARED')
                playSfx(self, 'lose', 0.5)
            else
                self.resetArmed = true
                self.resetTimer = 3
                setStr(self, 'resetLabel', 'TAP AGAIN TO CONFIRM')
                playSfx(self, 'wrong', 0.5)
            end
        end)
    end
    relayout(self)
    readProgress(self)
    updateMeta(self)
    loadLevel(self, 1)
    writePlaced(self)
    return true
end

function resize(self: Board, size: Vector, scale: number)
    if size.x == self.size.x and size.y == self.size.y then
        return
    end
    self.size = size
    relayout(self)
    for _, p in self.pieces do
        buildPiecePaths(self, p)
        p.x = cellX(self, p.col)
        p.y = cellY(self, p.row)
    end
    buildBoardPaths(self)
end

local function approach(v: number, target: number, rate: number, dt: number): number
    return v + (target - v) * math.min(1, rate * dt)
end

function advance(self: Board, seconds: number): boolean
    local dt = math.min(seconds, 0.05)

    if self.pendingLoad ~= 0 then
        local index = self.pendingLoad
        self.pendingLoad = 0
        loadLevel(self, index)
        writePlaced(self)
    end

    readProgress(self)
    updateOcean(self)

    -- Screens: the one shown fades in over the others; going back down,
    -- the one below is already there and the top one fades away.
    local cur = 0
    for i, layer in LAYERS do
        if layer.screen == self.screen then
            cur = i
        end
    end
    for i, layer in LAYERS do
        local a = self.alpha[i]
        if i == cur then
            local above = false
            for j = i + 1, #LAYERS do
                if self.alpha[j] > 0 then
                    above = true
                end
            end
            a = if above then 1 else approach(a, 1, 11, dt)
            if a > 0.99 then
                a = 1
            end
        elseif cur > i then
            if self.alpha[cur] >= 1 then
                a = 0
            end
        else
            a = approach(a, 0, 11, dt)
            if a < 0.01 then
                a = 0
            end
        end
        self.alpha[i] = a
        setNum(self, layer.prop, a)
    end
    self.clock += dt
    if self.alpha[1] > 0 then
        setNum(self, 'bob', math.sin(self.clock * 1.6))
    end
    if self.resetTimer > 0 then
        self.resetTimer -= dt
        if self.resetTimer <= 0 then
            self.resetArmed = false
            setStr(self, 'resetLabel', 'RESET PROGRESS')
        end
    end

    -- Timer: runs only while the game is on screen.
    if self.state == 0 and self.screen == SCREEN_GAME and not self.relaxed then
        self.elapsed += dt
        self.timeLeft -= dt
        if self.timeLeft <= 0 then
            self.timeLeft = 0
            self.state = 2
            self.dragging = nil
            setNum(self, 'state', 2)
            setStr(self, 'resultText', string.format('%d of %d pieces placed', countPlaced(self), #self.pieces))
            fire(self, 'timeUp')
            playSfx(self, 'lose', 0.7)
        end
        local text = formatTime(self.timeLeft)
        if text ~= self.lastTimeText then
            self.lastTimeText = text
            setStr(self, 'timeText', text)
            setNum(self, 'timeLow', if self.timeLeft <= 15 then 1 else 0)
            if self.timeLeft > 0 and self.timeLeft <= 10 then
                playSfx(self, 'tick', 0.45)
            end
        end
    elseif self.state == 0 and self.screen == SCREEN_GAME and self.celebrate < 0 then
        self.elapsed += dt
    end

    -- Pieces ease toward their cells; the held one follows the pointer.
    for _, p in self.pieces do
        if p ~= self.dragging then
            p.x = approach(p.x, cellX(self, p.col), 18, dt)
            p.y = approach(p.y, cellY(self, p.row), 18, dt)
        end
        p.lift = approach(p.lift, if p == self.dragging then 1 else 0, 16, dt)
        if p.pop > 0 then
            p.pop = math.max(0, p.pop - dt * 3.2)
        end
    end

    -- Peek: fade the picture in, hold, fade out.
    if self.peekTime > 0 then
        self.peekTime = math.max(0, self.peekTime - dt)
    end
    self.peekAlpha = approach(self.peekAlpha, if self.peekTime > 0.3 then 1 else 0, 12, dt)
    if self.peekTime <= 0 and self.peekAlpha < 0.01 then
        self.peekAlpha = 0
    end

    -- Celebrate, then raise the result card.
    if self.celebrate >= 0 then
        self.celebrate += dt
        if self.celebrate > 1.1 and self.state == 0 then
            self.state = 1
            setNum(self, 'state', 1)
            playSfx(self, 'win', 0.8)
        end
    end
    local aWin = approach(self.aWin, if self.state == 1 then 1 else 0, 7, dt)
    local aLose = approach(self.aLose, if self.state == 2 then 1 else 0, 7, dt)
    if math.abs(aWin - (if self.state == 1 then 1 else 0)) < 0.01 then
        aWin = if self.state == 1 then 1 else 0
    end
    if math.abs(aLose - (if self.state == 2 then 1 else 0)) < 0.01 then
        aLose = if self.state == 2 then 1 else 0
    end
    self.aWin = aWin
    self.aLose = aLose
    setNum(self, 'aWin', aWin)
    setNum(self, 'aLose', aLose)
    return true
end

-- ------------------------------------------------------------------ drawing
function draw(self: Board, renderer: Renderer)
    local s = self.cell
    local lv = self.level
    local img = self.images[lv.image]
    local k = s / SRC_CELL

    renderer:drawPath(self.grid, self.pCell)
    renderer:drawPath(self.frame, self.pFrameCell)

    renderer:drawPath(self.frameClip, self.pFrameEdge)

    -- Pieces: settled ones first, the held one last (on top).
    local solvedFade = if self.celebrate >= 0 then math.min(1, self.celebrate * 2.5) else 0
    local function drawPiece(p: Piece)
        local cx = p.w * s / 2
        local cy = p.h * s / 2
        local pop = math.sin(p.pop * math.pi) * 0.05
        local sc = 1 + 0.05 * p.lift + pop
        local m = Mat2D.withTranslation(p.x + cx, p.y + cy - 10 * p.lift)
            * Mat2D.withScale(sc, sc)
            * Mat2D.withTranslation(-cx, -cy)
        -- Drop shadow while lifted.
        if p.lift > 0.02 then
            renderer:save()
            renderer:transform(Mat2D.withTranslation(p.x + 4, p.y + 14 * p.lift + 6))
            self.pShadow.color = Color.rgba(18, 38, 58, math.floor(90 * p.lift))
            renderer:drawPath(p.clip, self.pShadow)
            renderer:restore()
        end
        renderer:save()
        renderer:transform(m)
        -- Tile thickness: a darker copy just below.
        if solvedFade < 1 then
            renderer:save()
            renderer:transform(Mat2D.withTranslation(0, 6))
            self.pBase.color = Color.rgba(30, 53, 80, math.floor(255 * (1 - solvedFade)))
            renderer:drawPath(p.clip, self.pBase)
            renderer:restore()
        end
        if img ~= nil then
            renderer:save()
            renderer:clipPath(p.clip)
            renderer:transform(Mat2D.withScaleAndTranslation(k, k, -p.solC * s, -p.solR * s))
            renderer:drawImage(img, self.sampler, 'srcOver', 1)
            renderer:restore()
        end
        if solvedFade < 1 then
            self.pEdge.color = Color.rgba(30, 53, 80, math.floor(235 * (1 - solvedFade)))
            renderer:drawPath(p.edge, self.pEdge)
        end
        renderer:restore()
    end
    for _, p in self.pieces do
        if p ~= self.dragging then
            drawPiece(p)
        end
    end
    -- Peek: the whole picture over the frame for a moment.
    if img ~= nil and self.peekAlpha > 0 then
        renderer:save()
        renderer:clipPath(self.frameClip)
        renderer:transform(Mat2D.withScaleAndTranslation(k, k, cellX(self, self.frameCol), cellY(self, self.frameRow)))
        renderer:drawImage(img, self.sampler, 'srcOver', self.peekAlpha)
        renderer:restore()
        self.pPeekEdge.color = Color.rgba(255, 248, 234, math.floor(255 * self.peekAlpha))
        renderer:drawPath(self.frameClip, self.pPeekEdge)
    end
    local held = self.dragging
    if held ~= nil then
        drawPiece(held)
    end

    -- A shine sweeps across the finished picture.
    if self.celebrate >= 0 and self.celebrate < 1.4 then
        local t = self.celebrate / 1.2
        local fx = cellX(self, self.frameCol)
        local fy = cellY(self, self.frameRow)
        local fw = lv.cols * s
        local fh = lv.rows * s
        local bx = fx - fh + (fw + fh * 2) * t
        local band = Path.new()
        band:moveTo(Vector.xy(bx, fy))
        band:lineTo(Vector.xy(bx + s * 0.9, fy))
        band:lineTo(Vector.xy(bx + s * 0.9 - fh, fy + fh))
        band:lineTo(Vector.xy(bx - fh, fy + fh))
        band:close()
        renderer:save()
        renderer:clipPath(self.frameClip)
        self.pShine.color = Color.rgba(255, 255, 255, math.floor(150 * math.sin(math.min(1, t) * math.pi)))
        renderer:drawPath(band, self.pShine)
        renderer:restore()
    end
end

-- ------------------------------------------------------------------ pointer
local function pieceAt(self: Board, pos: Vector): Piece?
    local s = self.cell
    for i = #self.pieces, 1, -1 do
        local p = self.pieces[i]
        for _, c in p.cells do
            local x = p.x + c.c * s
            local y = p.y + c.r * s
            if pos.x >= x and pos.x < x + s and pos.y >= y and pos.y < y + s then
                return p
            end
        end
    end
    return nil
end

function pointerDown(self: Board, event: PointerEvent)
    if self.screen ~= SCREEN_GAME or self.alpha[1] + self.alpha[2] + self.alpha[3] > 0 then
        return
    end
    if self.state ~= 0 or self.celebrate >= 0 or self.dragging ~= nil then
        return
    end
    local p = pieceAt(self, event.position)
    if p == nil then
        return
    end
    -- Raise it to the top of the draw order.
    local idx = table.find(self.pieces, p)
    if idx ~= nil then
        table.remove(self.pieces, idx)
        table.insert(self.pieces, p)
    end
    self.dragging = p
    playSfx(self, 'pick', 0.55)
    self.grab = event.position - Vector.xy(p.x, p.y)
    self.downPos = event.position
    event:hit()
end

function pointerMove(self: Board, event: PointerEvent)
    local p = self.dragging
    if p == nil then
        return
    end
    p.x = event.position.x - self.grab.x
    p.y = event.position.y - self.grab.y
    event:hit()
end

local function drop(self: Board)
    local p = self.dragging
    if p == nil then
        return
    end
    self.dragging = nil
    local col = math.floor((p.x - self.ox) / self.cell + 0.5)
    local row = math.floor((p.y - self.oy) / self.cell + 0.5)
    if col == p.col and row == p.row then
        playSfx(self, 'drop', 0.35)
    elseif not fits(self, p, col, row, occupied(self, p), 0, false) then
        playSfx(self, 'wrong', 0.55)
    else
        p.col = col
        p.row = row
        self.moves += 1
        setNum(self, 'moves', self.moves)
        if isHome(self, p) then
            p.pop = 1
            playSfx(self, 'snap', 0.55)
        else
            playSfx(self, 'drop', 0.6)
        end
        writePlaced(self)
        if countPlaced(self) == #self.pieces then
            self.celebrate = 0
            local frac = self.timeLeft / self.level.time
            local stars = if self.relaxed then 3 elseif frac >= 0.5 then 3 elseif frac >= 0.25 then 2 else 1
            -- Three stars are for solving from memory alone.
            local peeked = self.peeksLeft < self.level.peeks
            if peeked then
                stars = math.min(stars, 2)
            end
            setNum(self, 'stars', stars)
            if stars > self.best[self.levelIndex] then
                self.best[self.levelIndex] = stars
                writeProgress(self)
                updateMeta(self)
            end
            if peeked then
                setStr(self, 'resultText', string.format('Solved in %s  ·  solve without peeking for 3 stars',
                    formatTime(self.elapsed)))
            else
                setStr(self, 'resultText', string.format('Solved in %s  ·  no peeks  ·  %d moves',
                    formatTime(self.elapsed), self.moves))
            end
            fire(self, 'solved')
        end
    end
end

function pointerUp(self: Board, event: PointerEvent)
    if self.dragging ~= nil then
        drop(self)
        event:hit()
    end
end

function pointerExit(self: Board, event: PointerEvent)
    if self.dragging ~= nil then
        drop(self)
    end
end

return function(context: Context): Layout<Board>
    local navy = Color.rgb(30, 53, 80)
    return {
        context = nil,
        vm = nil,
        images = {},
        sampler = ImageSampler('clamp', 'clamp', 'bilinear'),
        size = Vector.xy(900, 1600),
        cell = 90,
        ox = 0,
        oy = TOP,
        levelIndex = 1,
        level = LEVELS[1],
        frameCol = 0,
        frameRow = 1,
        pieces = {},
        grid = Path.new(),
        frame = Path.new(),
        frameClip = Path.new(),
        dragging = nil,
        grab = Vector.xy(0, 0),
        downPos = Vector.xy(0, 0),
        timeLeft = 0,
        elapsed = 0,
        moves = 0,
        state = 0,
        aWin = 0,
        aLose = 0,
        celebrate = -1,
        seed = 20261206,
        relaxed = false,
        screen = SCREEN_HOME,
        alpha = { 1, 0, 0 },
        pendingLoad = 0,
        best = { 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0 },
        progressText = '0,0,0,0,0,0,0,0,0,0,0,0',
        resetArmed = false,
        resetTimer = 0,
        clock = 0,
        sounds = {},
        ocean = nil,
        oceanPrev = nil,
        oceanEnd = 0,
        lastTimeText = '',
        peeksLeft = 0,
        peekTime = 0,
        peekAlpha = 0,
        pCell = Paint.with({ color = Color.rgb(183, 215, 211) }),
        pFrameCell = Paint.with({ color = Color.rgb(160, 199, 198) }),
        pFrameEdge = Paint.with({ style = 'stroke', thickness = 4, join = 'round', color = Color.rgba(46, 74, 107, 110) }),
        pBase = Paint.with({ color = navy }),
        pShadow = Paint.with({ color = navy, feather = 18 }),
        pEdge = Paint.with({ style = 'stroke', thickness = 4, cap = 'square', color = navy }),
        pShine = Paint.with({ color = Color.rgb(255, 255, 255) }),
        pPeekEdge = Paint.with({ style = 'stroke', thickness = 8, join = 'round', color = Color.rgb(255, 248, 234) }),
        init = init,
        resize = resize,
        advance = advance,
        draw = draw,
        pointerDown = pointerDown,
        pointerMove = pointerMove,
        pointerUp = pointerUp,
        pointerExit = pointerExit,
    }
end
