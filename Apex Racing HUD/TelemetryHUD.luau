-- Apex Racing & Telemetry Game HUD
-- High-performance vector HUD for Unity and game engines:
-- Tachometer dial, digital speedometer, gear selector, 10-cell overtake boost,
-- gyro compass minimap radar, clean racing combo banner, and timing telemetry.

type HUD = {
	speed: Input<number>,
	rpm: Input<number>,
	gear: Input<number>,
	boost: Input<number>,
	isBoosting: Input<boolean>,
	heading: Input<number>,
	tcs: Input<boolean>,
	abs: Input<boolean>,
	comboScore: Input<number>,
	autoDrive: Input<boolean>,

	-- internal simulation state
	time: number,
	simSpeed: number,
	simRpm: number,
	simGear: number,
	simBoost: number,
	simBoosting: boolean,
	simHeading: number,
	simTcs: boolean,
	simAbs: boolean,

	-- smoothed display values
	dispSpeed: number,
	dispRpm: number,
	dispGear: number,
	dispBoost: number,
	dispHeading: number,
	needleAngle: number,
	needleVel: number,
	redlineShake: number,

	-- font and pre-baked paints
	font: Font?,
	paintWhite: Paint,
	paintDim: Paint,
	paintMuted: Paint,
	paintCyan: Paint,
	paintCyanGlow: Paint,
	paintAmber: Paint,
	paintRed: Paint,
	paintRedGlow: Paint,
	paintGold: Paint,
	paintPurple: Paint,
	paintBgGlass: Paint,
	paintBgDark: Paint,
	paintStrokeBorder: Paint,
	paintNeedle: Paint,
	paintNeedleTip: Paint,
}

local function clamp01(v: number): number
	return if v < 0 then 0 elseif v > 1 then 1 else v
end

local function _lerp(a: number, b: number, t: number): number
	return a + (b - a) * t
end

local function circlePath(cx: number, cy: number, r: number, segments: number?): Path
	local n = segments or 28
	local p = Path.new()
	for i = 0, n do
		local a = (i / n) * math.pi * 2
		local x = cx + math.cos(a) * r
		local y = cy + math.sin(a) * r
		if i == 0 then
			p:moveTo(Vector.xy(x, y))
		else
			p:lineTo(Vector.xy(x, y))
		end
	end
	p:close()
	return p
end

local function roundedRectPath(x: number, y: number, w: number, h: number, r: number): Path
	local p = Path.new()
	local cr = math.min(r, w * 0.5, h * 0.5)
	local N = 6
	p:moveTo(Vector.xy(x + cr, y))
	p:lineTo(Vector.xy(x + w - cr, y))
	for i = 0, N do
		local a = -math.pi * 0.5 + (i / N) * (math.pi * 0.5)
		p:lineTo(Vector.xy(x + w - cr + math.cos(a) * cr, y + cr + math.sin(a) * cr))
	end
	p:lineTo(Vector.xy(x + w, y + h - cr))
	for i = 0, N do
		local a = (i / N) * (math.pi * 0.5)
		p:lineTo(Vector.xy(x + w - cr + math.cos(a) * cr, y + h - cr + math.sin(a) * cr))
	end
	p:lineTo(Vector.xy(x + cr, y + h))
	for i = 0, N do
		local a = math.pi * 0.5 + (i / N) * (math.pi * 0.5)
		p:lineTo(Vector.xy(x + cr + math.cos(a) * cr, y + h - cr + math.sin(a) * cr))
	end
	p:lineTo(Vector.xy(x, y + cr))
	for i = 0, N do
		local a = math.pi + (i / N) * (math.pi * 0.5)
		p:lineTo(Vector.xy(x + cr + math.cos(a) * cr, y + cr + math.sin(a) * cr))
	end
	p:close()
	return p
end

function init(self: HUD, context: Context): boolean
	self.font = context:font('Inter')

	self.paintWhite = Paint.with({ style = 'fill', color = 0xFFFFFFFF })
	self.paintDim = Paint.with({ style = 'fill', color = 0xAAFFFFFF })
	self.paintMuted = Paint.with({ style = 'fill', color = 0x778E94A4 })
	self.paintCyan = Paint.with({ style = 'fill', color = 0xFF00E5FF })
	self.paintCyanGlow = Paint.with({ style = 'stroke', thickness = 4.0, color = 0x6600E5FF })
	self.paintAmber = Paint.with({ style = 'fill', color = 0xFFFFB800 })
	self.paintRed = Paint.with({ style = 'fill', color = 0xFFFF2A4B })
	self.paintRedGlow = Paint.with({ style = 'stroke', thickness = 4.0, color = 0x88FF2A4B })
	self.paintGold = Paint.with({ style = 'fill', color = 0xFFFFD23F })
	self.paintPurple = Paint.with({ style = 'fill', color = 0xFFA855F7 })

	self.paintBgGlass = Paint.with({ style = 'fill', color = 0xD90E1118 })
	self.paintBgDark = Paint.with({ style = 'fill', color = 0xEE090A0E })
	self.paintStrokeBorder = Paint.with({ style = 'stroke', thickness = 1.2, color = 0x33FFFFFF })
	self.paintNeedle = Paint.with({ style = 'stroke', thickness = 3.5, color = 0xFFFFFFFF, cap = 'round' })
	self.paintNeedleTip = Paint.with({ style = 'stroke', thickness = 4.0, color = 0xFFFF2A4B, cap = 'round' })

	self.time = 8.5
	self.simSpeed = 248
	self.simRpm = 8200
	self.simGear = 5
	self.simBoost = 65
	self.simBoosting = true
	self.simHeading = 320
	self.simTcs = false
	self.simAbs = false

	self.dispSpeed = 248
	self.dispRpm = 8200
	self.dispGear = 5
	self.dispBoost = 65
	self.dispHeading = 320
	self.needleAngle = -135 + 0.82 * 270
	self.needleVel = 0
	self.redlineShake = 0

	return true
end

function update(_self: HUD) end

function advance(self: HUD, seconds: number): boolean
	self.time += seconds
	local dt = math.min(seconds, 0.05)

	local isAuto = self.autoDrive
	if isAuto then
		-- Realistic dynamic supercar acceleration loop (18s full telemetry cycle)
		local cycle = self.time % 18.0
		local targetSpeed = 0
		local targetRpm = 1000
		local targetGear = 1
		local targetBoost = 100
		local isBoosting = false
		local targetHeading = (320 + math.sin(self.time * 0.5) * 45) % 360

		if cycle < 2.0 then
			-- Launch in 1st gear
			targetGear = 1
			local p = cycle / 2.0
			targetSpeed = p * 75
			targetRpm = 1200 + p * 8200
			self.simTcs = p < 0.4 -- wheel spin traction control
			self.simAbs = false
		elseif cycle < 4.2 then
			-- Shift to 2nd gear
			targetGear = 2
			local p = (cycle - 2.0) / 2.2
			targetSpeed = 75 + p * 60
			targetRpm = 5600 + p * 4000
			self.simTcs = false
		elseif cycle < 7.0 then
			-- Shift to 3rd gear
			targetGear = 3
			local p = (cycle - 4.2) / 2.8
			targetSpeed = 135 + p * 60
			targetRpm = 6000 + p * 3800
		elseif cycle < 10.5 then
			-- Shift to 4th & 5th gear with NITRO BOOST!
			targetGear = if cycle < 8.8 then 4 else 5
			local p = (cycle - 7.0) / 3.5
			targetSpeed = 195 + p * 85
			targetRpm = 6400 + p * 3400
			isBoosting = true
			targetBoost = math.max(10, 100 - (cycle - 7.0) * 25)
		elseif cycle < 13.5 then
			-- High-speed 6th gear top cruise
			targetGear = 6
			local p = (cycle - 10.5) / 3.0
			targetSpeed = 280 + p * 32
			targetRpm = 7600 + p * 1800
			targetBoost = math.min(100, 20 + (cycle - 10.5) * 20)
		else
			-- Hard braking & downshift into tight hairpin corner
			local p = (cycle - 13.5) / 4.5
			targetSpeed = 312 * (1 - p * 0.75)
			targetGear = math.max(2, math.floor(6 - p * 4.5))
			targetRpm = 8500 * (1 - p * 0.5)
			self.simAbs = p < 0.6 -- anti-lock brakes pulse
			self.simTcs = false
			targetHeading = (320 + p * 90) % 360
		end

		self.simSpeed = targetSpeed
		self.simRpm = targetRpm
		self.simGear = targetGear
		self.simBoost = targetBoost
		self.simBoosting = isBoosting
		self.simHeading = targetHeading
	else
		-- Driven externally from game engine via bound inputs
		self.simSpeed = self.speed
		self.simRpm = self.rpm
		self.simGear = self.gear
		self.simBoost = self.boost
		self.simBoosting = self.isBoosting
		self.simHeading = self.heading
		self.simTcs = self.tcs
		self.simAbs = self.abs
	end

	-- Smooth display easing
	local ease = 1 - math.exp(-dt * 12)
	self.dispSpeed += (self.simSpeed - self.dispSpeed) * ease
	self.dispRpm += (self.simRpm - self.dispRpm) * (1 - math.exp(-dt * 18))
	self.dispGear = self.simGear
	self.dispBoost += (self.simBoost - self.dispBoost) * ease
	self.dispHeading += (self.simHeading - self.dispHeading) * ease

	-- Needle physics with RPM redline vibration
	local rpmNorm = clamp01(self.dispRpm / 10000)
	local targetAngle = -135 + rpmNorm * 270 -- sweep -135 deg to +135 deg
	if rpmNorm > 0.85 then
		self.redlineShake = math.sin(self.time * 65.0) * ((rpmNorm - 0.85) * 3.5)
		targetAngle += self.redlineShake
	else
		self.redlineShake = 0
	end

	local springForce = (targetAngle - self.needleAngle) * 38.0
	self.needleVel = (self.needleVel + springForce * dt) * math.exp(-dt * 10)
	self.needleAngle += self.needleVel * dt

	return true
end

-- Draw Speedometer & Tachometer Cluster
local function drawTachometerCluster(self: HUD, renderer: Renderer, cx: number, cy: number)
	local r = 160.0

	-- 1. Outer Dark Glass Backing Disc
	local bgPath = circlePath(cx, cy, r + 15, 48)
	renderer:drawPath(bgPath, self.paintBgGlass)
	local borderPaint = Paint.with({ style = 'stroke', thickness = 1.5, color = 0x22FFFFFF })
	renderer:drawPath(bgPath, borderPaint)

	-- 2. RPM Background Arc Track
	local trackPath = Path.new()
	local arcStart = -135
	local arcEnd = 135
	local N_ARC = 48
	for i = 0, N_ARC do
		local a = math.rad(arcStart + (i / N_ARC) * (arcEnd - arcStart) - 90)
		local px = cx + math.cos(a) * 135
		local py = cy + math.sin(a) * 135
		if i == 0 then
			trackPath:moveTo(Vector.xy(px, py))
		else
			trackPath:lineTo(Vector.xy(px, py))
		end
	end
	local trackPaint = Paint.with({ style = 'stroke', thickness = 7.0, color = 0x22FFFFFF, cap = 'round' })
	renderer:drawPath(trackPath, trackPaint)

	-- 3. Dynamic RPM Active Fill Arc
	local rpmNorm = clamp01(self.dispRpm / 10000)
	local curArcEnd = arcStart + rpmNorm * (arcEnd - arcStart)
	local activePath = Path.new()
	local steps = math.max(2, math.floor(N_ARC * rpmNorm))
	for i = 0, steps do
		local a = math.rad(arcStart + (i / steps) * (curArcEnd - arcStart) - 90)
		local px = cx + math.cos(a) * 135
		local py = cy + math.sin(a) * 135
		if i == 0 then
			activePath:moveTo(Vector.xy(px, py))
		else
			activePath:lineTo(Vector.xy(px, py))
		end
	end
	local arcColor = if rpmNorm > 0.82 then 0xFFFF2A4B elseif rpmNorm > 0.65 then 0xFFFFB800 else 0xFF00E5FF
	local activePaint = Paint.with({ style = 'stroke', thickness = 7.0, color = arcColor, cap = 'round' })
	renderer:drawPath(activePath, activePaint)

	-- Redline warning glow if in rev limiter
	if rpmNorm > 0.82 then
		local glowPaint = Paint.with({ style = 'stroke', thickness = 14.0, color = 0x55FF2A4B, cap = 'round' })
		renderer:drawPath(activePath, glowPaint)
	end

	-- 4. Tick Marks (0 to 10k RPM)
	local font = self.font
	for i = 0, 10 do
		local aDeg = arcStart + (i / 10) * (arcEnd - arcStart)
		local a = math.rad(aDeg - 90)
		local isRedline = i >= 8
		local tickLen = if (i % 2 == 0) then 14.0 else 8.0
		local p1x = cx + math.cos(a) * (142 - tickLen)
		local p1y = cy + math.sin(a) * (142 - tickLen)
		local p2x = cx + math.cos(a) * 142
		local p2y = cy + math.sin(a) * 142

		local tp = Path.new()
		tp:moveTo(Vector.xy(p1x, p1y))
		tp:lineTo(Vector.xy(p2x, p2y))
		local tColor = if isRedline then 0xFFFF2A4B else 0xAAFFFFFF
		local tPaint = Paint.with({ style = 'stroke', thickness = if (i % 2 == 0) then 2.2 else 1.2, color = tColor })
		renderer:drawPath(tp, tPaint)

		-- Numeric labels for even ticks
		if (i % 2 == 0 or i == 7 or i == 9) and font ~= nil then
			local tx = cx + math.cos(a) * 114
			local ty = cy + math.sin(a) * 114
			local t = Text.new()
			t:append(tostring(i), {
				font = font,
				size = 13.0,
				paint = if isRedline then self.paintRed else self.paintDim,
			})
			local bMin, bMax = t:bounds()
			local ox = -(bMin.x + bMax.x) * 0.5
			local oy = -(bMin.y + bMax.y) * 0.5
			renderer:save()
			renderer:transform(Mat2D.withTranslation(tx + ox, ty + oy))
			t:draw(renderer, if isRedline then self.paintRed else self.paintDim)
			renderer:restore()
		end
	end

	-- 5. Digital Speed Readout (Large bold numbers)
	if font ~= nil then
		local spd = tostring(math.floor(self.dispSpeed + 0.5))
		local tSpd = Text.new()
		tSpd:append(spd, { font = font, size = 62.0, paint = self.paintWhite })
		local smn, smx = tSpd:bounds()
		local sox = -(smn.x + smx.x) * 0.5
		local soy = -(smn.y + smx.y) * 0.5 - 18.0
		renderer:save()
		renderer:transform(Mat2D.withTranslation(cx + sox, cy + soy))
		tSpd:draw(renderer, self.paintWhite)
		renderer:restore()

		-- km/h sub-label
		local tUnit = Text.new()
		tUnit:append('km/h', { font = font, size = 13.0, letterSpacing = 1.0, paint = self.paintMuted })
		local umn, umx = tUnit:bounds()
		renderer:save()
		renderer:transform(Mat2D.withTranslation(cx - (umn.x + umx.x) * 0.5, cy + 12.0))
		tUnit:draw(renderer, self.paintMuted)
		renderer:restore()

		-- Gear Badge
		local g = math.floor(self.dispGear + 0.5)
		local gStr = if g < 0 then 'R' elseif g == 0 then 'N' else tostring(g)
		local tGear = Text.new()
		tGear:append(gStr, { font = font, size = 30.0, paint = self.paintGold })
		local gmn, gmx = tGear:bounds()

		-- Gear circle badge pill
		local gp = circlePath(cx, cy + 56.0, 21.0, 28)
		local gbgPaint = Paint.with({ style = 'fill', color = 0x55000000 })
		renderer:drawPath(gp, gbgPaint)
		local gStroke = Paint.with({ style = 'stroke', thickness = 1.5, color = 0x77FFD23F })
		renderer:drawPath(gp, gStroke)

		renderer:save()
		renderer:transform(Mat2D.withTranslation(cx - (gmn.x + gmx.x) * 0.5, cy + 56.0 - (gmn.y + gmx.y) * 0.5))
		tGear:draw(renderer, self.paintGold)
		renderer:restore()
	end

	-- Subtle inner ring framing digital readout
	local innerRing = circlePath(cx, cy, 84.0, 36)
	local innerRingPaint = Paint.with({ style = 'stroke', thickness = 1.0, color = 0x18FFFFFF })
	renderer:drawPath(innerRing, innerRingPaint)

	-- 6. Telemetry Warning Pills (ABS / TCS / STM) on left side of dial
	local pillLabels = { 'ABS', 'TCS', 'STM' }
	local pillActive = { self.simAbs, self.simTcs, self.simTcs or self.simAbs }
	for idx, lbl in pillLabels do
		local py = cy - 28.0 + (idx - 1) * 28.0
		local px = cx - 196.0
		local act = pillActive[idx]
		if font ~= nil then
			local pillPath = roundedRectPath(px - 19.0, py - 9.5, 38.0, 19.0, 5.0)
			local pillBg = Paint.with({ style = 'fill', color = if act then 0x33FFB800 else 0x880B0E14 })
			renderer:drawPath(pillPath, pillBg)
			local pillBorder = Paint.with({ style = 'stroke', thickness = 1.0, color = if act then 0xCCFFB800 else 0x22FFFFFF })
			renderer:drawPath(pillPath, pillBorder)

			local t = Text.new()
			local pColor = if act then 0xFFFFB800 else 0x668E94A4
			local paintP = Paint.with({ style = 'fill', color = pColor })
			t:append(lbl, { font = font, size = 10.5, letterSpacing = 0.8, paint = paintP })
			local bmn, bmx = t:bounds()
			renderer:save()
			renderer:transform(Mat2D.withTranslation(px - (bmn.x + bmx.x) * 0.5, py - (bmn.y + bmx.y) * 0.5))
			t:draw(renderer, paintP)
			renderer:restore()
		end
	end

	-- 7. Sweeping Outer Tachometer Needle (starts outside inner ring so numbers stay 100% clear)
	local na = math.rad(self.needleAngle - 90)
	local nStart = 84.0
	local nMid = 116.0
	local nEnd = 138.0
	local nSx = cx + math.cos(na) * nStart
	local nSy = cy + math.sin(na) * nStart
	local nMx = cx + math.cos(na) * nMid
	local nMy = cy + math.sin(na) * nMid
	local nEx = cx + math.cos(na) * nEnd
	local nEy = cy + math.sin(na) * nEnd

	local needleBase = Path.new()
	needleBase:moveTo(Vector.xy(nSx, nSy))
	needleBase:lineTo(Vector.xy(nMx, nMy))
	renderer:drawPath(needleBase, self.paintNeedle)

	local needleTip = Path.new()
	needleTip:moveTo(Vector.xy(nMx, nMy))
	needleTip:lineTo(Vector.xy(nEx, nEy))
	renderer:drawPath(needleTip, self.paintNeedleTip)
end

-- Draw 10-Segmented Overtake / Nitro Boost Bar
local function drawOvertakeBar(self: HUD, renderer: Renderer, cx: number, cy: number)
	local nCells = 10
	local cellW = 32.0
	local cellH = 14.0
	local gap = 6.0
	local totalW = nCells * cellW + (nCells - 1) * gap
	local startX = cx - totalW * 0.5

	local boostVal = clamp01(self.dispBoost / 100)
	local activeCount = math.floor(boostVal * nCells + 0.5)
	local isBurn = self.simBoosting

	for i = 0, nCells - 1 do
		local x = startX + i * (cellW + gap)
		local y = cy
		local isLit = (i < activeCount)
		local isSecondHalf = (i >= 5)

		local p = roundedRectPath(x, y, cellW, cellH, 4.0)

		if isLit then
			local baseColor = if isBurn
				then (if (math.floor(self.time * 20) % 2 == 0) then 0xFFFFB800 else 0xFFFF2A4B)
				elseif isSecondHalf then 0xFFFF4B3A
				else 0xFF00E5FF
			local fPaint = Paint.with({ style = 'fill', color = baseColor })
			renderer:drawPath(p, fPaint)

			-- Bloom glow
			local gPaint = Paint.with({ style = 'stroke', thickness = 3.0, color = baseColor })
			renderer:drawPath(p, gPaint)
		else
			local dimPaint = Paint.with({ style = 'fill', color = 0x22FFFFFF })
			renderer:drawPath(p, dimPaint)
		end
	end

	-- Sub-badge: OVERTAKE / R2
	if self.font ~= nil then
		local t = Text.new()
		local txt = if isBurn then '⚡ NITRO ACTIVE ⚡' else 'OVERTAKE   [SPACEBAR / R2]'
		local c = if isBurn then self.paintRed else self.paintMuted
		t:append(txt, { font = self.font, size = 11.5, letterSpacing = 1.4, paint = c })
		local bmn, bmx = t:bounds()
		renderer:save()
		renderer:transform(Mat2D.withTranslation(cx - (bmn.x + bmx.x) * 0.5, cy + 28.0))
		t:draw(renderer, c)
		renderer:restore()
	end
end

-- Draw Gyro Radar Minimap & Compass
local function drawRadarMinimap(self: HUD, renderer: Renderer, cx: number, cy: number)
	local r = 115.0

	-- Frosted glass backing
	local bg = circlePath(cx, cy, r, 48)
	renderer:drawPath(bg, self.paintBgGlass)
	local stroke = Paint.with({ style = 'stroke', thickness = 1.2, color = 0x33FFFFFF })
	renderer:drawPath(bg, stroke)

	-- Concentric range rings
	for _, rad in { 45.0, 80.0 } do
		local ring = circlePath(cx, cy, rad, 36)
		local ringPaint = Paint.with({ style = 'stroke', thickness = 0.8, color = 0x1AFFFFFF })
		renderer:drawPath(ring, ringPaint)
	end

	-- Rotating degree rim ticks (every 15 deg)
	local head = math.rad(-self.dispHeading)
	for deg = 0, 345, 15 do
		local a = head + math.rad(deg - 90)
		local isCardinal = (deg % 90 == 0)
		local rIn = if isCardinal then (r - 8) else (r - 4)
		local tp = Path.new()
		tp:moveTo(Vector.xy(cx + math.cos(a) * rIn, cy + math.sin(a) * rIn))
		tp:lineTo(Vector.xy(cx + math.cos(a) * (r - 1), cy + math.sin(a) * (r - 1)))
		local tCol = if deg == 0 then 0xFFFF2A4B elseif isCardinal then 0x99FFFFFF else 0x33FFFFFF
		local tPaint = Paint.with({ style = 'stroke', thickness = if isCardinal then 1.8 else 1.0, color = tCol })
		renderer:drawPath(tp, tPaint)
	end

	-- Rotating compass N/E/S/W labels
	local font = self.font
	type DirInfo = { name: string, deg: number, isN: boolean }
	local dirs: { DirInfo } = {
		{ name = 'N', deg = 0, isN = true },
		{ name = 'E', deg = 90, isN = false },
		{ name = 'S', deg = 180, isN = false },
		{ name = 'W', deg = 270, isN = false },
	}
	for _, d in dirs do
		local a = head + math.rad(d.deg - 90)
		local tx = cx + math.cos(a) * (r - 18)
		local ty = cy + math.sin(a) * (r - 18)

		if font ~= nil then
			local t = Text.new()
			local p = if d.isN then self.paintRed else self.paintDim
			t:append(d.name, { font = font, size = 10.0, paint = p })
			local bmn, bmx = t:bounds()
			renderer:save()
			renderer:transform(Mat2D.withTranslation(tx - (bmn.x + bmx.x) * 0.5, ty - (bmn.y + bmx.y) * 0.5))
			t:draw(renderer, p)
			renderer:restore()
		end
	end

	-- Winding track route (rotates subtly with compass)
	renderer:save()
	renderer:transform(Mat2D.withTranslation(cx, cy))
	renderer:transform(Mat2D.withRotation(head * 0.35))
	local track = Path.new()
	track:moveTo(Vector.xy(-32, 62))
	track:cubicTo(Vector.xy(-46, 26), Vector.xy(-8, -18), Vector.xy(24, -44))
	track:cubicTo(Vector.xy(54, -62), Vector.xy(64, -8), Vector.xy(36, 26))
	track:cubicTo(Vector.xy(8, 52), Vector.xy(-18, 70), Vector.xy(-32, 62))
	local routeBgPaint = Paint.with({ style = 'stroke', thickness = 7.0, color = 0x3300E5FF, cap = 'round' })
	renderer:drawPath(track, routeBgPaint)
	local routePaint = Paint.with({ style = 'stroke', thickness = 3.0, color = 0xCC00E5FF, cap = 'round' })
	renderer:drawPath(track, routePaint)
	renderer:restore()

	-- Forward FOV cone
	local fov = Path.new()
	fov:moveTo(Vector.xy(cx, cy))
	fov:lineTo(Vector.xy(cx - 26, cy - 52))
	fov:lineTo(Vector.xy(cx + 26, cy - 52))
	fov:close()
	local fovPaint = Paint.with({ style = 'fill', color = 0x1A00E5FF })
	renderer:drawPath(fov, fovPaint)

	-- Player Vehicle Arrow
	local player = Path.new()
	player:moveTo(Vector.xy(cx, cy - 11))
	player:lineTo(Vector.xy(cx + 7, cy + 7))
	player:lineTo(Vector.xy(cx, cy + 3))
	player:lineTo(Vector.xy(cx - 7, cy + 7))
	player:close()
	local arrowPaint = Paint.with({ style = 'fill', color = 0xFFFFFFFF })
	renderer:drawPath(player, arrowPaint)

	-- Distance + Heading pill badge below minimap
	if font ~= nil then
		local hDeg = math.floor(self.dispHeading % 360 + 0.5)
		local badgeW, badgeH = 128.0, 24.0
		local bx = cx - badgeW * 0.5
		local by = cy + r + 10.0
		local bp = roundedRectPath(bx, by, badgeW, badgeH, 12.0)
		renderer:drawPath(bp, Paint.with({ style = 'fill', color = 0xCC0B0E14 }))
		renderer:drawPath(bp, Paint.with({ style = 'stroke', thickness = 1.0, color = 0x26FFFFFF }))

		-- Crisp vector waypoint dot
		local pin = circlePath(bx + 16.0, by + 12.0, 3.5, 12)
		renderer:drawPath(pin, self.paintCyan)

		local t = Text.new()
		t:append(string.format('295 m  •  %03d°', hDeg), { font = font, size = 11.0, letterSpacing = 0.4, paint = self.paintWhite })
		local bmn, bmx = t:bounds()
		renderer:save()
		renderer:transform(Mat2D.withTranslation(bx + 26.0, by + 12.0 - (bmn.y + bmx.y) * 0.5))
		t:draw(renderer, self.paintWhite)
		renderer:restore()
	end
end

-- Draw Skill Combo Pop-Up Banner (Top-Center)
local function drawSkillBanner(self: HUD, renderer: Renderer, cx: number, cy: number)
	local font = self.font
	if font == nil then
		return
	end

	local scoreVal = math.floor(self.comboScore)
	local scoreStr = tostring(scoreVal)
	if scoreVal >= 1000 then
		local k = math.floor(scoreVal / 1000)
		local rem = scoreVal % 1000
		scoreStr = string.format('%d,%03d', k, rem)
	end

	local tScore = Text.new()
	tScore:append(scoreStr .. ' × 1.3', { font = font, size = 26.0, letterSpacing = 1.0, paint = self.paintGold })
	local smn, smx = tScore:bounds()

	renderer:save()
	renderer:transform(Mat2D.withTranslation(cx - (smn.x + smx.x) * 0.5, cy - 30.0))
	tScore:draw(renderer, self.paintGold)
	renderer:restore()

	-- Clean Racing pill card
	local bw, bh = 192.0, 26.0
	local bx = cx - bw * 0.5
	local by = cy + 10.0
	local cp = roundedRectPath(bx, by, bw, bh, 13.0)
	local cardBg = Paint.with({ style = 'fill', color = 0xD910121A })
	renderer:drawPath(cp, cardBg)
	local cardStroke = Paint.with({ style = 'stroke', thickness = 1.2, color = 0x88FFD23F })
	renderer:drawPath(cp, cardStroke)

	local tSkill = Text.new()
	tSkill:append('★ CLEAN RACING   100', { font = font, size = 11.5, letterSpacing = 1.0, paint = self.paintWhite })
	local kmn, kmx = tSkill:bounds()
	renderer:save()
	renderer:transform(Mat2D.withTranslation(cx - (kmn.x + kmx.x) * 0.5, by + 13.0 - (kmn.y + kmx.y) * 0.5))
	tSkill:draw(renderer, self.paintWhite)
	renderer:restore()
end

-- Draw Race Position & Leaderboard (Top-Left)
local function drawRacePosition(self: HUD, renderer: Renderer, x: number, y: number)
	local font = self.font
	if font == nil then
		return
	end

	-- Eyebrow
	local tEye = Text.new()
	tEye:append('POSITION', { font = font, size = 11.0, letterSpacing = 1.2, paint = self.paintMuted })
	renderer:save()
	renderer:transform(Mat2D.withTranslation(x, y))
	tEye:draw(renderer, self.paintMuted)
	renderer:restore()

	-- Position number
	local tPos = Text.new()
	tPos:append('2 / 12', { font = font, size = 36.0, paint = self.paintWhite })
	renderer:save()
	renderer:transform(Mat2D.withTranslation(x, y + 14))
	tPos:draw(renderer, self.paintWhite)
	renderer:restore()

	-- Frosted Glass Backing Card for Leaderboard
	local cardPath = roundedRectPath(x - 10, y + 66, 206, 94, 8.0)
	renderer:drawPath(cardPath, Paint.with({ style = 'fill', color = 0xB80A0D14 }))
	renderer:drawPath(cardPath, Paint.with({ style = 'stroke', thickness = 1.0, color = 0x1FFFFFFF }))

	-- Leaderboard Card (3 entries)
	local rows = {
		{ pos = '1', name = 'Ethan C.', delta = '+0.230', isPlayer = false },
		{ pos = '2', name = 'Player One', delta = 'LEADER', isPlayer = true },
		{ pos = '3', name = 'Maya S.', delta = '-1.560', isPlayer = false },
	}

	for idx, row in rows do
		local ry = y + 76.0 + (idx - 1) * 28.0
		if row.isPlayer then
			-- Purple highlighted pill
			local bar = roundedRectPath(x - 6, ry - 4, 198, 24, 5.0)
			local bPaint = Paint.with({ style = 'fill', color = 0xCC9333EA })
			renderer:drawPath(bar, bPaint)
		end

		local tRow = Text.new()
		local textColor = if row.isPlayer then self.paintWhite else self.paintDim
		tRow:append(row.pos .. '   ' .. row.name, { font = font, size = 12.0, paint = textColor })
		renderer:save()
		renderer:transform(Mat2D.withTranslation(x, ry))
		tRow:draw(renderer, textColor)
		renderer:restore()

		local tDelta = Text.new()
		local dColor = if row.isPlayer then self.paintWhite else self.paintMuted
		tDelta:append(row.delta, { font = font, size = 11.0, paint = dColor })
		local dmn, dmx = tDelta:bounds()
		renderer:save()
		renderer:transform(Mat2D.withTranslation(x + 184 - (dmx.x - dmn.x), ry + 1))
		tDelta:draw(renderer, dColor)
		renderer:restore()
	end
end

-- Draw Lap & Timing Telemetry + Objectives (Top-Right)
local function drawTimingTelemetry(self: HUD, renderer: Renderer, x: number, y: number)
	local font = self.font
	if font == nil then
		return
	end

	-- Lap indicator
	local tLapEye = Text.new()
	tLapEye:append('LAP', { font = font, size = 11.0, letterSpacing = 1.2, paint = self.paintMuted })
	renderer:save()
	renderer:transform(Mat2D.withTranslation(x - 60, y))
	tLapEye:draw(renderer, self.paintMuted)
	renderer:restore()

	local tLap = Text.new()
	tLap:append('2 / 3', { font = font, size = 36.0, paint = self.paintWhite })
	renderer:save()
	renderer:transform(Mat2D.withTranslation(x - 74, y + 14))
	tLap:draw(renderer, self.paintWhite)
	renderer:restore()

	-- Timing Card
	local tCard = roundedRectPath(x - 160, y + 66, 174, 84, 8.0)
	renderer:drawPath(tCard, Paint.with({ style = 'fill', color = 0xB80A0D14 }))
	renderer:drawPath(tCard, Paint.with({ style = 'stroke', thickness = 1.0, color = 0x1FFFFFFF }))

	local times = {
		{ label = 'TIME', val = '01:32.750', color = self.paintWhite },
		{ label = 'LAP', val = '00:43.210', color = self.paintWhite },
		{ label = 'BEST', val = '00:49.540', color = self.paintPurple },
	}

	for idx, row in times do
		local ry = y + 76.0 + (idx - 1) * 24.0
		local tLbl = Text.new()
		tLbl:append(row.label, { font = font, size = 11.0, letterSpacing = 1.0, paint = self.paintMuted })
		renderer:save()
		renderer:transform(Mat2D.withTranslation(x - 146, ry))
		tLbl:draw(renderer, self.paintMuted)
		renderer:restore()

		local tVal = Text.new()
		tVal:append(row.val, { font = font, size = 13.0, paint = row.color })
		renderer:save()
		renderer:transform(Mat2D.withTranslation(x - 62, ry - 1))
		tVal:draw(renderer, row.color)
		renderer:restore()
	end

	-- Objectives Module below Timing
	local oY = y + 172.0
	local tObjEye = Text.new()
	tObjEye:append('OBJECTIVES', { font = font, size = 10.5, letterSpacing = 1.2, paint = self.paintMuted })
	renderer:save()
	renderer:transform(Mat2D.withTranslation(x - 160, oY))
	tObjEye:draw(renderer, self.paintMuted)
	renderer:restore()

	local oCard = roundedRectPath(x - 160, oY + 18, 174, 76, 8.0)
	renderer:drawPath(oCard, Paint.with({ style = 'fill', color = 0xB80A0D14 }))
	renderer:drawPath(oCard, Paint.with({ style = 'stroke', thickness = 1.0, color = 0x1FFFFFFF }))

	local objs = {
		{ text = 'Finish in top 3', done = true },
		{ text = 'Drift for 10s', done = false },
		{ text = 'Hit 5 Speed Traps', done = false },
	}
	for idx, obj in objs do
		local ry = oY + 28.0 + (idx - 1) * 22.0
		local dot = circlePath(x - 146, ry + 6, 4.0, 12)
		if obj.done then
			renderer:drawPath(dot, self.paintPurple)
		else
			renderer:drawPath(dot, Paint.with({ style = 'stroke', thickness = 1.2, color = 0x66FFFFFF }))
		end

		local tObj = Text.new()
		local c = if obj.done then self.paintWhite else self.paintDim
		tObj:append(obj.text, { font = font, size = 11.0, paint = c })
		renderer:save()
		renderer:transform(Mat2D.withTranslation(x - 134, ry))
		tObj:draw(renderer, c)
		renderer:restore()
	end
end

function draw(self: HUD, renderer: Renderer)
	-- 1. Bottom-Right: Speedometer & Tachometer Cluster
	drawTachometerCluster(self, renderer, 1600.0, 840.0)

	-- 2. Bottom-Center: 10-Cell Overtake Boost Meter
	drawOvertakeBar(self, renderer, 960.0, 960.0)

	-- 3. Bottom-Left: Gyro Radar Minimap & Compass
	drawRadarMinimap(self, renderer, 240.0, 840.0)

	-- 4. Top-Center: Skill Combo Banner
	drawSkillBanner(self, renderer, 960.0, 80.0)

	-- 5. Top-Left: Race Position & Leaderboard
	drawRacePosition(self, renderer, 80.0, 60.0)

	-- 6. Top-Right: Lap Timing
	drawTimingTelemetry(self, renderer, 1820.0, 60.0)
end

return function(): Node<HUD>
	return {
		speed = 278,
		rpm = 8200,
		gear = 6,
		boost = 65,
		isBoosting = false,
		heading = 320,
		tcs = false,
		abs = false,
		comboScore = 1250,
		autoDrive = true,

		time = 8.5,
		simSpeed = 248,
		simRpm = 8200,
		simGear = 5,
		simBoost = 65,
		simBoosting = true,
		simHeading = 320,
		simTcs = false,
		simAbs = false,

		dispSpeed = 248,
		dispRpm = 8200,
		dispGear = 5,
		dispBoost = 65,
		dispHeading = 320,
		needleAngle = -135 + 0.82 * 270,
		needleVel = 0,
		redlineShake = 0,

		font = nil,
		paintWhite = nil :: any,
		paintDim = nil :: any,
		paintMuted = nil :: any,
		paintCyan = nil :: any,
		paintCyanGlow = nil :: any,
		paintAmber = nil :: any,
		paintRed = nil :: any,
		paintRedGlow = nil :: any,
		paintGold = nil :: any,
		paintPurple = nil :: any,
		paintBgGlass = nil :: any,
		paintBgDark = nil :: any,
		paintStrokeBorder = nil :: any,
		paintNeedle = nil :: any,
		paintNeedleTip = nil :: any,

		init = init,
		advance = advance,
		update = update,
		draw = draw,
	}
end

