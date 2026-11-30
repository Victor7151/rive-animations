-- AAA Loot Chest & Gacha Card Reveal Asset
-- Designed for Unity, Unreal, Godot & Web via Rive ViewModel Data-Binding.
-- Features:
--   • 5 Rarity Tiers (0=Common, 1=Rare, 2=Epic, 3=Legendary, 4=Mythic)
--   • Anticipation shake + lock clasp snap + hinged 3D-feel lid slam
--   • Radial god-rays, shockwave rings & 28 physics burst particles
--   • 3D-flipping holographic reward card with pointer parallax sheen
--   • Custom procedural vector artifact emblems per rarity

type RarityPalette = {
	name: string,
	primary: number,
	secondary: number,
	glow: number,
	dark: number,
	trim: number,
}

type Particle = {
	x: number,
	y: number,
	vx: number,
	vy: number,
	size: number,
	life: number,
	maxLife: number,
	kind: number, -- 0=spark, 1=diamond, 2=ring
	color: number,
}

type LootChest = {
	-- ViewModel Bound Inputs
	rarity: Input<number>,
	isOpen: Input<boolean>,
	isFlipped: Input<boolean>,
	rewardName: Input<string>,
	rewardStat: Input<string>,
	pointerX: Input<number>,
	pointerY: Input<number>,
	autoDemo: Input<boolean>,

	-- Internal state
	time: number,
	openTimer: number,
	wasOpen: boolean,
	lidAngle: number,
	lidVel: number,
	chestScaleX: number,
	chestScaleY: number,
	shakeX: number,
	shakeY: number,
	shakeRot: number,
	cardRise: number,
	cardFlip: number, -- 0 = back, 1 = front
	flipAngle: number,
	shockRadius: number,
	shockAlpha: number,
	tiltX: number,
	tiltY: number,
	localOpen: boolean,
	localFlipped: boolean,
	hasLocalOverride: boolean,

	particles: { Particle },
	font: Font?,
}

local PALETTES: { RarityPalette } = {
	{ name = 'COMMON', primary = 0xFF94A3B8, secondary = 0xFFCBD5E1, glow = 0x4494A3B8, dark = 0xFF1E293B, trim = 0xFF64748B },
	{ name = 'RARE', primary = 0xFF38BDF8, secondary = 0xFF7DD3FC, glow = 0x6638BDF8, dark = 0xFF0C2D48, trim = 0xFF0284C7 },
	{ name = 'EPIC', primary = 0xFFA855F7, secondary = 0xFFD8B4FE, glow = 0x77A855F7, dark = 0xFF2E1065, trim = 0xFF7E22CE },
	{ name = 'LEGENDARY', primary = 0xFFFBBF24, secondary = 0xFFFDE68A, glow = 0x88FBBF24, dark = 0xFF451A03, trim = 0xFFD97706 },
	{ name = 'MYTHIC', primary = 0xFFF43F5E, secondary = 0xFFFDA4AF, glow = 0x99F43F5E, dark = 0xFF4C0519, trim = 0xFFE11D48 },
}

local function clamp(v: number, lo: number, hi: number): number
	return if v < lo then lo elseif v > hi then hi else v
end

local function withAlpha(color: number, alpha01: number): number
	local a = math.floor(clamp(alpha01, 0, 1) * 255)
	local rgb = color % 0x1000000
	return a * 0x1000000 + rgb
end

local function circlePath(cx: number, cy: number, r: number, segs: number?): Path
	local n = segs or 28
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
	local N = 5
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

local function quadPath(x1: number, y1: number, x2: number, y2: number, x3: number, y3: number, x4: number, y4: number): Path
	local p = Path.new()
	p:moveTo(Vector.xy(x1, y1))
	p:lineTo(Vector.xy(x2, y2))
	p:lineTo(Vector.xy(x3, y3))
	p:lineTo(Vector.xy(x4, y4))
	p:close()
	return p
end

local function getPalette(self: LootChest): RarityPalette
	local idx = math.floor(clamp(self.rarity, 0, 4) + 0.5) + 1
	return PALETTES[idx]
end

local function spawnBurst(self: LootChest, cx: number, cy: number, pal: RarityPalette)
	self.particles = {}
	for i = 1, 28 do
		local angle = (i / 28) * math.pi * 2 + (math.sin(i * 3.1) * 0.2)
		local spd = 140 + ((i * 53) % 240)
		local col = if (i % 3 == 0) then 0xFFFFFFFF elseif (i % 2 == 0) then pal.secondary else pal.primary
		table.insert(self.particles, {
			x = cx,
			y = cy - 20,
			vx = math.cos(angle) * spd,
			vy = math.sin(angle) * spd - 90,
			size = 4.0 + (i % 5) * 1.8,
			life = 0,
			maxLife = 0.75 + ((i * 17) % 60) * 0.01,
			kind = i % 2,
			color = col,
		})
	end
	self.shockRadius = 15
	self.shockAlpha = 1.0
end

function init(self: LootChest, context: Context): boolean
	self.font = context:font('Inter')
	self.time = 0
	self.openTimer = 0
	self.wasOpen = false
	self.lidAngle = 0
	self.lidVel = 0
	self.chestScaleX = 1
	self.chestScaleY = 1
	self.shakeX = 0
	self.shakeY = 0
	self.shakeRot = 0
	self.cardRise = 0
	self.cardFlip = 0
	self.flipAngle = math.pi
	self.shockRadius = 0
	self.shockAlpha = 0
	self.tiltX = 0
	self.tiltY = 0
	self.localOpen = false
	self.localFlipped = false
	self.hasLocalOverride = false
	self.particles = {}
	return true
end

function update(self: LootChest)
	self.hasLocalOverride = false
end

function advance(self: LootChest, seconds: number): boolean
	local dt = math.min(seconds, 0.05)
	self.time += dt

	local pal = getPalette(self)

	-- Determine active open/flip state (autoDemo cycles smoothly if enabled)
	local targetOpen = if self.hasLocalOverride then self.localOpen else self.isOpen
	local targetFlip = if self.hasLocalOverride then self.localFlipped else self.isFlipped

	if self.autoDemo and not self.hasLocalOverride then
		local cycle = self.time % 8.5
		targetOpen = cycle >= 1.2 and cycle < 7.6
		targetFlip = cycle >= 2.8 and cycle < 7.6
	end

	-- Transition detection
	if targetOpen and not self.wasOpen then
		self.openTimer = 0
		self.wasOpen = true
	elseif not targetOpen and self.wasOpen then
		self.wasOpen = false
		self.openTimer = 0
	end

	-- Smooth pointer tilt
	local ptrEase = 1 - math.exp(-dt * 10)
	self.tiltX += (clamp(self.pointerX, -1, 1) - self.tiltX) * ptrEase
	self.tiltY += (clamp(self.pointerY, -1, 1) - self.tiltY) * ptrEase

	if self.wasOpen then
		self.openTimer += dt
		if self.openTimer < 0.55 then
			-- Phase 1: Anticipation Shake & Squash
			local p = self.openTimer / 0.55
			local amp = 4.0 + p * 14.0
			self.shakeX = math.sin(self.time * 58.0) * amp
			self.shakeY = math.cos(self.time * 47.0) * (amp * 0.45)
			self.shakeRot = math.sin(self.time * 42.0) * (0.04 + p * 0.07)
			self.chestScaleX = 1.0 + p * 0.09
			self.chestScaleY = 1.0 - p * 0.11
			self.lidAngle = p * 0.14
		else
			-- Phase 2: Burst Open!
			if self.openTimer - dt < 0.55 then
				spawnBurst(self, 500, 490, pal)
				self.lidVel = 12.0
				self.chestScaleX = 0.88
				self.chestScaleY = 1.16
			end

			self.shakeX *= math.exp(-dt * 14)
			self.shakeY *= math.exp(-dt * 14)
			self.shakeRot *= math.exp(-dt * 14)

			-- Spring lid open to ~1.85 rad
			local lidTarget = 1.85
			local spring = (lidTarget - self.lidAngle) * 52.0
			self.lidVel = (self.lidVel + spring * dt) * math.exp(-dt * 7.5)
			self.lidAngle += self.lidVel * dt

			-- Squash/stretch settle
			self.chestScaleX += (1.0 - self.chestScaleX) * (1 - math.exp(-dt * 12))
			self.chestScaleY += (1.0 - self.chestScaleY) * (1 - math.exp(-dt * 12))

			-- Card rises out of chest
			self.cardRise += (1.0 - self.cardRise) * (1 - math.exp(-dt * 6.5))
		end
	else
		-- Closed / Idle breathing
		self.shakeX = 0
		self.shakeY = math.sin(self.time * 2.4) * 5.0
		self.shakeRot = math.sin(self.time * 1.4) * 0.012
		self.chestScaleX += (1.0 - self.chestScaleX) * (1 - math.exp(-dt * 8))
		self.chestScaleY += (1.0 - self.chestScaleY) * (1 - math.exp(-dt * 8))
		self.lidAngle += (0.0 - self.lidAngle) * (1 - math.exp(-dt * 10))
		self.cardRise += (0.0 - self.cardRise) * (1 - math.exp(-dt * 12))
	end

	-- 3D Card Flip angle (pi = back, 0 = front)
	local desiredFlip = if (targetFlip and self.cardRise > 0.35) then 0.0 else math.pi
	self.flipAngle += (desiredFlip - self.flipAngle) * (1 - math.exp(-dt * 9.0))

	-- Shockwave ring expansion
	if self.shockAlpha > 0.005 then
		self.shockRadius += dt * 520.0
		self.shockAlpha *= math.exp(-dt * 4.5)
	else
		self.shockAlpha = 0
	end

	-- Advance burst particles
	local alive: { Particle } = {}
	for _, pt in self.particles do
		pt.life += dt
		if pt.life < pt.maxLife then
			pt.vy += 320.0 * dt -- gravity
			pt.vx *= math.exp(-dt * 1.8)
			pt.x += pt.vx * dt
			pt.y += pt.vy * dt
			table.insert(alive, pt)
		end
	end
	self.particles = alive

	return true
end

-- Draw 3D-feel Vector Treasure Chest
local function drawChest(self: LootChest, renderer: Renderer, cx: number, cy: number, pal: RarityPalette)
	local chestY = cy + 115.0 + self.shakeY
	local chestX = cx + self.shakeX

	-- Floor shadow
	local shadowScale = 1.0 - clamp((cy + 115.0 - chestY) * 0.01, -0.2, 0.25)
	local sh = circlePath(cx, chestY + 95.0, 125.0 * shadowScale, 32)
	renderer:save()
	renderer:transform(Mat2D.withScaleAndTranslation(1.0, 0.26, 0, chestY + 95.0 * 0.74))
	renderer:drawPath(sh, Paint.with({ style = 'fill', color = 0x88000000 }))
	renderer:restore()

	-- Ambient rarity aura behind chest
	local auraPulse = 0.65 + 0.35 * math.sin(self.time * 3.0)
	local auraR = if self.wasOpen then 240.0 else (155.0 + auraPulse * 18.0)
	local aura = circlePath(chestX, chestY - 10.0, auraR, 36)
	renderer:drawPath(aura, Paint.with({ style = 'fill', color = withAlpha(pal.primary, if self.wasOpen then 0.14 else 0.08 * auraPulse) }))

	-- Spinning god-rays when chest opens
	if self.lidAngle > 0.2 then
		local rayStrength = clamp((self.lidAngle - 0.2) / 1.4, 0, 1) * (1.0 - self.cardRise * 0.35)
		local nRays = 10
		for i = 0, nRays - 1 do
			local a = (i / nRays) * math.pi * 2 + self.time * 0.35
			local spread = 0.14
			local rLen = 360.0
			local ray = Path.new()
			ray:moveTo(Vector.xy(chestX, chestY - 25.0))
			ray:lineTo(Vector.xy(chestX + math.cos(a - spread) * rLen, chestY - 25.0 + math.sin(a - spread) * rLen))
			ray:lineTo(Vector.xy(chestX + math.cos(a + spread) * rLen, chestY - 25.0 + math.sin(a + spread) * rLen))
			ray:close()
			renderer:drawPath(ray, Paint.with({ style = 'fill', color = withAlpha(pal.secondary, 0.09 * rayStrength) }))
		end
	end

	renderer:save()
	renderer:transform(Mat2D.withTranslation(chestX, chestY))
	renderer:transform(Mat2D.withRotation(self.shakeRot))
	renderer:transform(Mat2D.withScale(self.chestScaleX, self.chestScaleY))

	local bw = 210.0
	local bh = 105.0
	local hw = bw * 0.5

	-- Inner chest cavity glow (visible when lid opens)
	if self.lidAngle > 0.05 then
		local cavity = quadPath(-hw + 14, -18, hw - 14, -18, hw - 6, 8, -hw + 6, 8)
		renderer:drawPath(cavity, Paint.with({ style = 'fill', color = pal.primary }))
		local core = quadPath(-hw + 32, -14, hw - 32, -14, hw - 20, 4, -hw + 20, 4)
		renderer:drawPath(core, Paint.with({ style = 'fill', color = 0xFFFFFFFF }))
	end

	-- Chest Base Body (3D-perspective trapezoid)
	local body = quadPath(-hw, -12, hw, -12, hw - 16, bh, -hw + 16, bh)
	renderer:drawPath(body, Paint.with({ style = 'fill', color = pal.dark }))
	renderer:drawPath(body, Paint.with({ style = 'stroke', thickness = 2.5, color = pal.trim }))

	-- Front center bevel plate
	local frontPlate = quadPath(-hw + 16, -6, hw - 16, -6, hw - 26, bh - 8, -hw + 26, bh - 8)
	renderer:drawPath(frontPlate, Paint.with({ style = 'fill', color = 0xFF131722 }))

	-- Metallic vertical straps
	for _, sx in { -54.0, 54.0 } do
		local strap = quadPath(sx - 10, -12, sx + 10, -12, sx + 8, bh, sx - 8, bh)
		renderer:drawPath(strap, Paint.with({ style = 'fill', color = pal.trim }))
		local strapHi = quadPath(sx - 6, -12, sx - 1, -12, sx - 2, bh, sx - 6, bh)
		renderer:drawPath(strapHi, Paint.with({ style = 'fill', color = withAlpha(pal.secondary, 0.45) }))
	end

	-- Glowing seam energy leak during anticipation shake
	if self.wasOpen and self.openTimer < 0.6 then
		local leakAlpha = clamp(self.openTimer / 0.55, 0, 1)
		local seam = roundedRectPath(-hw + 6, -15, bw - 12, 6, 3)
		renderer:drawPath(seam, Paint.with({ style = 'fill', color = withAlpha(pal.secondary, leakAlpha) }))
	end

	-- Hinged 3D Lid (rotates backward with foreshortening)
	local lidLift = math.sin(self.lidAngle) * 58.0
	local lidScaleY = math.cos(self.lidAngle * 0.72)
	local lidTopY = -12.0 - 62.0 * lidScaleY - lidLift * 0.4
	local lidFrontY = -12.0 - lidLift * 0.25

	-- Lid back interior when flipped open
	if self.lidAngle > 0.85 then
		local lidBack = quadPath(-hw + 4, lidFrontY, hw - 4, lidFrontY, hw - 12, lidTopY, -hw + 12, lidTopY)
		renderer:drawPath(lidBack, Paint.with({ style = 'fill', color = 0xFF0A0D14 }))
		renderer:drawPath(lidBack, Paint.with({ style = 'stroke', thickness = 2.0, color = pal.primary }))
	else
		local lid = quadPath(-hw - 4, lidFrontY, hw + 4, lidFrontY, hw - 14, lidTopY, -hw + 14, lidTopY)
		renderer:drawPath(lid, Paint.with({ style = 'fill', color = pal.dark }))
		renderer:drawPath(lid, Paint.with({ style = 'stroke', thickness = 2.5, color = pal.primary }))

		-- Lid metallic highlight band
		local lidBand = quadPath(-hw + 16, lidFrontY - 8, hw - 16, lidFrontY - 8, hw - 22, lidTopY + 10, -hw + 22, lidTopY + 10)
		renderer:drawPath(lidBand, Paint.with({ style = 'fill', color = 0xFF1A2030 }))

		-- Lid straps
		for _, sx in { -54.0, 54.0 } do
			local ls = quadPath(sx - 10, lidFrontY, sx + 10, lidFrontY, sx + 8, lidTopY, sx - 8, lidTopY)
			renderer:drawPath(ls, Paint.with({ style = 'fill', color = pal.trim }))
		end
	end

	-- Center Lock Clasp & Glowing Keyhole Rune
	local claspY = if self.lidAngle > 0.4 then -10.0 else -16.0
	local clasp = roundedRectPath(-20, claspY, 40, 38, 8)
	renderer:drawPath(clasp, Paint.with({ style = 'fill', color = 0xFF1F2638 }))
	renderer:drawPath(clasp, Paint.with({ style = 'stroke', thickness = 2.0, color = pal.secondary }))

	local gem = circlePath(0, claspY + 19, 8.0, 6) -- hexagonal rune gem
	renderer:drawPath(gem, Paint.with({ style = 'fill', color = pal.primary }))
	local gemCore = circlePath(0, claspY + 19, 3.5, 6)
	renderer:drawPath(gemCore, Paint.with({ style = 'fill', color = 0xFFFFFFFF }))

	renderer:restore()
end

-- Draw Procedural Rarity Artifact Emblem inside Reward Card
local function drawArtifactEmblem(renderer: Renderer, cx: number, cy: number, rarityIdx: number, pal: RarityPalette, t: number)
	-- Glowing emblem pedestal halo
	local halo = circlePath(cx, cy, 56.0, 32)
	renderer:drawPath(halo, Paint.with({ style = 'fill', color = withAlpha(pal.primary, 0.16) }))
	renderer:drawPath(halo, Paint.with({ style = 'stroke', thickness = 1.4, color = withAlpha(pal.secondary, 0.45) }))

	local bob = math.sin(t * 3.0) * 3.5
	renderer:save()
	renderer:transform(Mat2D.withTranslation(cx, cy + bob))

	if rarityIdx == 0 then
		-- Common: Tactile Steel Shield
		local sh = Path.new()
		sh:moveTo(Vector.xy(0, -34))
		sh:lineTo(Vector.xy(28, -22))
		sh:lineTo(Vector.xy(24, 12))
		sh:lineTo(Vector.xy(0, 36))
		sh:lineTo(Vector.xy(-24, 12))
		sh:lineTo(Vector.xy(-28, -22))
		sh:close()
		renderer:drawPath(sh, Paint.with({ style = 'fill', color = pal.primary }))
		renderer:drawPath(sh, Paint.with({ style = 'stroke', thickness = 2.5, color = 0xFFFFFFFF }))
	elseif rarityIdx == 1 then
		-- Rare: Cryo Plasma Core
		local hex = circlePath(0, 0, 28.0, 6)
		renderer:drawPath(hex, Paint.with({ style = 'fill', color = pal.primary }))
		renderer:drawPath(hex, Paint.with({ style = 'stroke', thickness = 2.5, color = 0xFFFFFFFF }))
		local core = circlePath(0, 0, 12.0, 16)
		renderer:drawPath(core, Paint.with({ style = 'fill', color = 0xFFFFFFFF }))
	elseif rarityIdx == 2 then
		-- Epic: Arcane Twin-Crystal
		local cry = Path.new()
		cry:moveTo(Vector.xy(0, -40))
		cry:lineTo(Vector.xy(22, -6))
		cry:lineTo(Vector.xy(0, 38))
		cry:lineTo(Vector.xy(-22, -6))
		cry:close()
		renderer:drawPath(cry, Paint.with({ style = 'fill', color = pal.primary }))
		renderer:drawPath(cry, Paint.with({ style = 'stroke', thickness = 2.2, color = 0xFFFFFFFF }))
		local facet = quadPath(0, -40, 22, -6, 0, 4, 0, -40)
		renderer:drawPath(facet, Paint.with({ style = 'fill', color = withAlpha(0xFFFFFFFF, 0.35) }))
	elseif rarityIdx == 3 then
		-- Legendary: Solar Sovereign Crown
		local crown = Path.new()
		crown:moveTo(Vector.xy(-30, 18))
		crown:lineTo(Vector.xy(-34, -18))
		crown:lineTo(Vector.xy(-14, 0))
		crown:lineTo(Vector.xy(0, -32))
		crown:lineTo(Vector.xy(14, 0))
		crown:lineTo(Vector.xy(34, -18))
		crown:lineTo(Vector.xy(30, 18))
		crown:close()
		renderer:drawPath(crown, Paint.with({ style = 'fill', color = pal.primary }))
		renderer:drawPath(crown, Paint.with({ style = 'stroke', thickness = 2.4, color = 0xFFFFFFFF }))
		local base = roundedRectPath(-30, 22, 60, 8, 3)
		renderer:drawPath(base, Paint.with({ style = 'fill', color = pal.secondary }))
	else
		-- Mythic: Astral Blade & Halo Wings
		local blade = Path.new()
		blade:moveTo(Vector.xy(0, -44))
		blade:lineTo(Vector.xy(9, 10))
		blade:lineTo(Vector.xy(0, 20))
		blade:lineTo(Vector.xy(-9, 10))
		blade:close()
		renderer:drawPath(blade, Paint.with({ style = 'fill', color = 0xFFFFFFFF }))
		local guard = quadPath(-26, 12, 26, 12, 16, 20, -16, 20)
		renderer:drawPath(guard, Paint.with({ style = 'fill', color = pal.primary }))
		local hilt = roundedRectPath(-4, 20, 8, 18, 3)
		renderer:drawPath(hilt, Paint.with({ style = 'fill', color = pal.secondary }))
		-- Wings
		for _, dir in { -1, 1 } do
			local wing = Path.new()
			wing:moveTo(Vector.xy(dir * 14, -4))
			wing:lineTo(Vector.xy(dir * 42, -26))
			wing:lineTo(Vector.xy(dir * 34, 4))
			wing:lineTo(Vector.xy(dir * 16, 8))
			wing:close()
			renderer:drawPath(wing, Paint.with({ style = 'fill', color = withAlpha(pal.primary, 0.85) }))
		end
	end

	renderer:restore()
end

-- Draw 3D-Flipping Reward Card
local function drawRewardCard(self: LootChest, renderer: Renderer, cx: number, cy: number, pal: RarityPalette)
	if self.cardRise < 0.02 then
		return
	end

	local riseEase = 1 - math.pow(1 - self.cardRise, 3)
	local cardX = cx + self.tiltX * 12.0
	local cardY = (cy + 100.0) - riseEase * 235.0 + self.tiltY * 8.0
	local cardScale = 0.25 + riseEase * 0.75

	local cosFlip = math.cos(self.flipAngle)
	local isFront = cosFlip >= 0
	local scaleX = math.max(0.04, math.abs(cosFlip)) * cardScale

	local cw, ch = 260.0, 360.0
	local hw, hh = cw * 0.5, ch * 0.5

	renderer:save()
	renderer:transform(Mat2D.withTranslation(cardX, cardY))
	renderer:transform(Mat2D.withRotation(self.tiltX * 0.04))
	renderer:transform(Mat2D.withScale(scaleX, cardScale))

	-- Card Outer Glow
	local glowCard = roundedRectPath(-hw - 8, -hh - 8, cw + 16, ch + 16, 22)
	renderer:drawPath(glowCard, Paint.with({ style = 'fill', color = withAlpha(pal.primary, 0.22 * riseEase) }))

	-- Card Base Slab
	local base = roundedRectPath(-hw, -hh, cw, ch, 18)
	renderer:drawPath(base, Paint.with({ style = 'fill', color = 0xFF0E121D }))
	renderer:drawPath(base, Paint.with({ style = 'stroke', thickness = 3.0, color = pal.primary }))

	local innerBorder = roundedRectPath(-hw + 10, -hh + 10, cw - 20, ch - 20, 12)
	renderer:drawPath(innerBorder, Paint.with({ style = 'stroke', thickness = 1.0, color = withAlpha(pal.secondary, 0.35) }))

	if isFront then
		-- CARD FRONT: Holographic Sweep + Artifact + Title + Stats
		local sheenOffset = self.tiltX * 90.0 + math.sin(self.time * 1.6) * 35.0
		local sheen = quadPath(
			clamp(-hw + 20 + sheenOffset, -hw + 12, hw - 12), -hh + 12,
			clamp(-hw + 75 + sheenOffset, -hw + 12, hw - 12), -hh + 12,
			clamp(-hw - 25 + sheenOffset, -hw + 12, hw - 12), hh - 12,
			clamp(-hw - 80 + sheenOffset, -hw + 12, hw - 12), hh - 12
		)
		renderer:drawPath(sheen, Paint.with({ style = 'fill', color = withAlpha(0xFFFFFFFF, 0.07) }))

		-- Rarity Ribbon Pill at Top
		local rib = roundedRectPath(-72, -hh + 26, 144, 24, 12)
		renderer:drawPath(rib, Paint.with({ style = 'fill', color = withAlpha(pal.primary, 0.22) }))
		renderer:drawPath(rib, Paint.with({ style = 'stroke', thickness = 1.2, color = pal.primary }))

		local font = self.font
		if font ~= nil then
			local tRib = Text.new()
			tRib:append(pal.name, { font = font, size = 11.0, letterSpacing = 2.0, paint = Paint.with({ style = 'fill', color = pal.secondary }) })
			local rmn, rmx = tRib:bounds()
			renderer:save()
			renderer:transform(Mat2D.withTranslation(-(rmn.x + rmx.x) * 0.5, -hh + 38 - (rmn.y + rmx.y) * 0.5))
			tRib:draw(renderer, Paint.with({ style = 'fill', color = pal.secondary }))
			renderer:restore()
		end

		-- Procedural Artifact Icon
		local rIdx = math.floor(clamp(self.rarity, 0, 4) + 0.5)
		drawArtifactEmblem(renderer, 0, -25, rIdx, pal, self.time)

		-- Item Name & Stat
		if font ~= nil then
			local title = if #self.rewardName > 0 then self.rewardName else 'ASTRAL BLADE'
			local tTitle = Text.new()
			tTitle:append(title, { font = font, size = 21.0, letterSpacing = 1.2, paint = Paint.with({ style = 'fill', color = 0xFFFFFFFF }) })
			local tmn, tmx = tTitle:bounds()
			renderer:save()
			renderer:transform(Mat2D.withTranslation(-(tmn.x + tmx.x) * 0.5, 68 - (tmn.y + tmx.y) * 0.5))
			tTitle:draw(renderer, Paint.with({ style = 'fill', color = 0xFFFFFFFF }))
			renderer:restore()

			local stat = if #self.rewardStat > 0 then self.rewardStat else '+420 ATK  •  CRIT +18%'
			local tStat = Text.new()
			tStat:append(stat, { font = font, size = 11.5, letterSpacing = 0.6, paint = Paint.with({ style = 'fill', color = pal.secondary }) })
			local smn, smx = tStat:bounds()
			renderer:save()
			renderer:transform(Mat2D.withTranslation(-(smn.x + smx.x) * 0.5, 102 - (smn.y + smx.y) * 0.5))
			tStat:draw(renderer, Paint.with({ style = 'fill', color = pal.secondary }))
			renderer:restore()

			-- Bottom divider & verified seal
			local line = quadPath(-70, 128, 70, 128, 70, 129.5, -70, 129.5)
			renderer:drawPath(line, Paint.with({ style = 'fill', color = withAlpha(pal.primary, 0.4) }))

			local tFoot = Text.new()
			tFoot:append('CLICK CARD TO FLIP', { font = font, size = 9.5, letterSpacing = 1.5, paint = Paint.with({ style = 'fill', color = 0x77FFFFFF }) })
			local fmn, fmx = tFoot:bounds()
			renderer:save()
			renderer:transform(Mat2D.withTranslation(-(fmn.x + fmx.x) * 0.5, 148 - (fmn.y + fmx.y) * 0.5))
			tFoot:draw(renderer, Paint.with({ style = 'fill', color = 0x77FFFFFF }))
			renderer:restore()
		end
	else
		-- CARD BACK: Ornate Geometric Crest + Tap to Reveal
		local ring1 = circlePath(0, -10, 62, 6)
		renderer:drawPath(ring1, Paint.with({ style = 'stroke', thickness = 2.0, color = pal.primary }))
		local ring2 = circlePath(0, -10, 42, 32)
		renderer:drawPath(ring2, Paint.with({ style = 'stroke', thickness = 1.2, color = withAlpha(pal.secondary, 0.5) }))
		local gem = circlePath(0, -10, 16, 4)
		renderer:drawPath(gem, Paint.with({ style = 'fill', color = pal.primary }))

		local font = self.font
		if font ~= nil then
			local tTap = Text.new()
			tTap:append('TAP TO REVEAL', { font = font, size = 12.0, letterSpacing = 2.0, paint = Paint.with({ style = 'fill', color = pal.secondary }) })
			local mn, mx = tTap:bounds()
			renderer:save()
			renderer:transform(Mat2D.withTranslation(-(mn.x + mx.x) * 0.5, 118 - (mn.y + mx.y) * 0.5))
			tTap:draw(renderer, Paint.with({ style = 'fill', color = pal.secondary }))
			renderer:restore()
		end
	end

	renderer:restore()
end

function draw(self: LootChest, renderer: Renderer)
	local cx, cy = 500.0, 400.0
	local pal = getPalette(self)

	-- 1. Shockwave Ring on Burst
	if self.shockAlpha > 0.01 then
		local sw = circlePath(cx, cy + 80.0, self.shockRadius, 48)
		renderer:drawPath(sw, Paint.with({ style = 'stroke', thickness = 4.0, color = withAlpha(pal.secondary, self.shockAlpha) }))
	end

	-- 2. 3D-Perspective Treasure Chest
	drawChest(self, renderer, cx, cy, pal)

	-- 3. Physics Burst Particles
	for _, pt in self.particles do
		local fade = 1.0 - clamp(pt.life / pt.maxLife, 0, 1)
		local pPath = circlePath(pt.x, pt.y, pt.size * fade, if pt.kind == 1 then 4 else 10)
		renderer:drawPath(pPath, Paint.with({ style = 'fill', color = withAlpha(pt.color, fade) }))
	end

	-- 4. 3D-Flipping Reward Card
	drawRewardCard(self, renderer, cx, cy, pal)
end

-- Interactive Pointer Support (works standalone in Rive Editor/CLI & Web)
function pointerDown(self: LootChest, event: PointerEvent)
	local px, py = event.position.x, event.position.y
	self.hasLocalOverride = true

	if not self.localOpen then
		self.localOpen = true
		self.localFlipped = false
	elseif py < 430 and math.abs(px - 500) < 160 then
		-- Clicked on the floating card -> flip it!
		self.localFlipped = not self.localFlipped
	else
		-- Clicked chest again -> reset & close
		self.localOpen = false
		self.localFlipped = false
	end
	event:hit()
end

function pointerMove(self: LootChest, event: PointerEvent)
	local px, py = event.position.x, event.position.y
	self.tiltX = clamp((px - 500.0) / 350.0, -1, 1)
	self.tiltY = clamp((py - 400.0) / 300.0, -1, 1)
end

function pointerUp(_self: LootChest, _event: PointerEvent) end
function pointerExit(self: LootChest, _event: PointerEvent)
	self.tiltX = 0
	self.tiltY = 0
end

return function(): Node<LootChest>
	return {
		rarity = 4,
		isOpen = false,
		isFlipped = false,
		rewardName = 'ASTRAL BLADE',
		rewardStat = '+420 ATK  •  CRIT +18%',
		pointerX = 0,
		pointerY = 0,
		autoDemo = true,

		time = 0,
		openTimer = 0,
		wasOpen = false,
		lidAngle = 0,
		lidVel = 0,
		chestScaleX = 1,
		chestScaleY = 1,
		shakeX = 0,
		shakeY = 0,
		shakeRot = 0,
		cardRise = 0,
		cardFlip = 0,
		flipAngle = math.pi,
		shockRadius = 0,
		shockAlpha = 0,
		tiltX = 0,
		tiltY = 0,
		localOpen = false,
		localFlipped = false,
		hasLocalOverride = false,
		particles = {},
		font = nil,

		init = init,
		advance = advance,
		update = update,
		draw = draw,
		pointerDown = pointerDown,
		pointerMove = pointerMove,
		pointerUp = pointerUp,
		pointerExit = pointerExit,
	}
end
