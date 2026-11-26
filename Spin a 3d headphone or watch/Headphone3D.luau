-- Realistic 3D headphone: smooth-shaded, textured image meshes with
-- studio lighting matcaps, custom laser-engraved monogram on the ear cups,
-- interactive 3D drag-to-orbit with physics inertia, exploded view,
-- studio lighting environment presets, holographic x-ray acoustic core,
-- and interactive 3D perspective feature hotspots.

type Unit = {
	kind: number,
	cx: number,
	cy: number,
	cz: number,
	verts: { number }, -- global vertex index per local vertex
	tris: { number }, -- local indices, 3 per triangle (0-based)
	ntris: number,
	vb: VertexBuffer,
	mcuv: VertexBuffer,
	gruv: VertexBuffer,
	tb: TriangleBuffer,
	visible: boolean,
	depth: number,
}

type Maps = { d: { number }, e: { number }, ss: { number }, sh: { number }, rim: { number } }

type HotspotInfo = {
	title: string,
	desc: string,
	x: number,
	y: number,
	z: number,
	signX: number,
	titleText: Text?,
	descText: Text?,
}

type Headphone = {
	baseColor: Input<Color>,
	accentColor: Input<Color>,
	material: Input<number>,
	spinSpeed: Input<number>,
	size: Input<number>,
	engraving: Input<string>,
	exploded: Input<boolean>,
	lightPreset: Input<number>, -- 0 = Studio Clean, 1 = Cyber Neon, 2 = Warm Sunset
	xray: Input<boolean>, -- holographic x-ray acoustic anatomy mode
	showHotspots: Input<boolean>, -- interactive 3D feature hotspot pins
	focusTarget: Input<number>, -- 0 = Overview, 1 = Monogram Disc, 2 = Driver, 3 = Slider
	angle: number,
	tilt: number,
	userTilt: number,
	velYaw: number,
	velPitch: number,
	isDragging: boolean,
	lastPtrX: number,
	lastPtrY: number,
	curExplode: number,
	curXray: number,
	curLight: number,
	curZoom: number,
	curPanX: number,
	curPanY: number,
	activeHotspot: number,
	time: number,
	curBase: Color,
	curAccent: Color,
	curMat: number,
	-- mesh
	nv: number,
	px: { number },
	py: { number },
	pz: { number },
	nx: { number },
	ny: { number },
	nz: { number },
	tu: { number },
	tv: { number },
	units: { Unit },
	order: { Unit },
	-- per frame
	tx: { number },
	ty: { number },
	tz: { number },
	sp: { Vector },
	mc: { Vector },
	triDepth: { number },
	triIdx: { number },
	-- materials
	maps: Maps?,
	imgShell: Image?,
	imgCushion: Image?,
	imgAccent: Image?,
	imgFabric: Image?,
	imgPad: Image?,
	texLeather: Image?,
	texFabric: Image?,
	texMicro: Image?,
	clampS: ImageSampler?,
	repeatS: ImageSampler?,
	pixels: buffer?,
	lastKey: string,
	leather: number,
	ready: boolean,
	-- engraving
	font: Font?,
	curEngraving: string,
	engraveText: Text?,
	engraveOffsetX: number,
	engraveOffsetY: number,
	subText: Text?,
	subOffsetX: number,
	subOffsetY: number,
	engravePaint: Paint,
	engravePaintShadow: Paint,
	subPaint: Paint,
	ringPath: Path,
	ringPaint: Paint,
	-- holographic x-ray
	coreRingPath: Path,
	coreSpokesPath: Path,
	xrayPaint: Paint,
	xrayWirePaint: Paint,
	-- 3D hotspots
	hotspots: { HotspotInfo },
	projectedHotspots: { { x: number, y: number, vis: boolean, idx: number } },
	dotPaint: Paint,
	haloPaint: Paint,
	badgeFillPaint: Paint,
	badgeStrokePaint: Paint,
	badgeTextPaint: Paint,
	badgeSubPaint: Paint,
}

local FOCAL = 1100
local MC = 96 -- matcap resolution
local MC_R = 0.47 -- matcap disc radius in UV space
local GRAIN_REPEAT = 7

local KIND_SHELL = 1
local KIND_CUSHION = 2
local KIND_ACCENT = 3
local KIND_FABRIC = 4
local KIND_PAD = 5

local function clamp01(v: number): number
	return if v < 0 then 0 elseif v > 1 then 1 else v
end

local function smooth(a: number, b: number, x: number): number
	local t = clamp01((x - a) / (b - a))
	return t * t * (3 - 2 * t)
end

local function norm3(x: number, y: number, z: number): (number, number, number)
	local l = math.sqrt(x * x + y * y + z * z)
	return x / l, y / l, z / l
end

local K1x, K1y, K1z = norm3(-0.55, -0.75, -0.55) -- key: upper left front
local K2x, K2y, K2z = norm3(0.85, -0.15, -0.45) -- fill: right
local K3x, K3y, K3z = norm3(0.2, -0.55, 0.8) -- rim: behind, above

local function env(rx: number, ry: number, rz: number): number
	local up = -ry
	local v = 0.2 + 0.38 * smooth(-0.3, 0.9, up)
	local d1 = rx * K1x + ry * K1y + rz * K1z
	v += 1.2 * smooth(0.7, 0.92, d1)
	local strip = smooth(0.22, 0.06, math.abs(rx - 0.75)) * smooth(-0.8, -0.3, -math.abs(ry + 0.1))
	v += 0.9 * strip
	v += 0.25 * smooth(0.22, 0.0, math.abs(up - 0.05))
	v += 0.08 * smooth(0.0, -0.8, up)
	return v
end

local function buildMaps(): Maps
	local d, e, ss, sh, rim = {}, {}, {}, {}, {}
	for j = 0, MC - 1 do
		for i = 0, MC - 1 do
			local x = ((i + 0.5) / MC - 0.5) / MC_R
			local y = ((j + 0.5) / MC - 0.5) / MC_R
			local r2 = x * x + y * y
			if r2 > 0.999 then
				local s = 0.9995 / math.sqrt(r2)
				x *= s
				y *= s
				r2 = 0.999
			end
			local z = -math.sqrt(1 - r2)
			local l1 = clamp01((x * K1x + y * K1y + z * K1z + 0.25) / 1.25)
			local l2 = clamp01((x * K2x + y * K2y + z * K2z + 0.2) / 1.2)
			local bounce = clamp01(y) * 0.12
			local facing = -z
			local occl = 0.75 + 0.25 * facing
			local k = (0.3 + 0.85 * l1 + 0.3 * l2 + bounce) * occl
			local dn = z
			local rx, ry, rz = -2 * dn * x, -2 * dn * y, 1 - 2 * dn * z
			local h1x, h1y, h1z = norm3(K1x, K1y, K1z - 1)
			local h2x, h2y, h2z = norm3(K2x, K2y, K2z - 1)
			local n1 = math.max(0, x * h1x + y * h1y + z * h1z)
			local n2 = math.max(0, x * h2x + y * h2y + z * h2z)
			local rimL = math.max(0, x * K3x + y * K3y + z * K3z)
			local idx = j * MC + i + 1
			d[idx] = k
			e[idx] = env(rx, ry, rz)
			ss[idx] = math.pow(n1, 18) * 0.7 + math.pow(n2, 10) * 0.25
			sh[idx] = math.pow(n1, 140) * 1.4 + math.pow(n2, 60) * 0.5
			rim[idx] = math.pow(1 - facing, 2.5) * (0.35 + rimL)
			rim[idx] += e[idx] * (0.06 + 0.5 * math.pow(1 - facing, 4)) * 0.6
		end
	end
	return { d = d, e = e, ss = ss, sh = sh, rim = rim }
end

local function bakeMatcap(
	self: Headphone,
	tint: Color,
	metal: number,
	soft: number,
	sharp: number,
	rimAmt: number
): Image?
	local maps = self.maps
	local pix = self.pixels
	if maps == nil or pix == nil then
		return nil
	end
	local tr = (Color.red(tint) :: number) / 255
	local tg = (Color.green(tint) :: number) / 255
	local tb = (Color.blue(tint) :: number) / 255
	local d, e, ss, sh, rim = maps.d, maps.e, maps.ss, maps.sh, maps.rim
	local n = MC * MC

	-- Lighting environment profiles
	local light = math.round(self.curLight)
	local specR, specG, specB = 1.0, 1.0, 1.0
	local sheenR, sheenG, sheenB = 1.0, 1.0, 1.0
	local ambR, ambG, ambB = 0.0, 0.0, 0.0
	if light == 1 then -- Cyber Neon: electric cyan key + magenta rim
		specR, specG, specB = 0.2, 0.95, 1.0
		sheenR, sheenG, sheenB = 1.0, 0.15, 0.75
		ambR, ambG, ambB = 0.04, 0.06, 0.15
	elseif light == 2 then -- Warm Sunset: golden amber key + champagne rose rim
		specR, specG, specB = 1.0, 0.82, 0.45
		sheenR, sheenG, sheenB = 1.0, 0.55, 0.35
		ambR, ambG, ambB = 0.12, 0.06, 0.02
	end

	for idx = 1, n do
		local diff = d[idx] * (1 - metal) + (e[idx] * 0.85 + d[idx] * 0.2) * metal
		local spec = ss[idx] * soft + sh[idx] * sharp
		local sheen = rim[idx] * rimAmt
		local sr = spec * specR * (1 - metal + metal * tr) + sheen * sheenR + ambR
		local sg = spec * specG * (1 - metal + metal * tg) + sheen * sheenG + ambG
		local sb = spec * specB * (1 - metal + metal * tb) + sheen * sheenB + ambB
		local r = math.floor(clamp01(tr * diff + sr) * 255 + 0.5)
		local g = math.floor(clamp01(tg * diff + sg) * 255 + 0.5)
		local b = math.floor(clamp01(tb * diff + sb) * 255 + 0.5)
		buffer.writeu32(pix, (idx - 1) * 4, 0xFF000000 + b * 65536 + g * 256 + r)
	end
	return Image.fromPixels(MC, MC, pix)
end

local function rebakeIfNeeded(self: Headphone)
	if self.maps == nil then
		return
	end
	local m = math.clamp(self.curMat, 0, 2)
	local metal = clamp01(1 - math.abs(m - 1))
	local leather = clamp01(m - 1)
	self.leather = leather
	local key = string.format(
		'%d|%d|%.3f|%d',
		self.curBase :: number,
		self.curAccent :: number,
		m,
		math.round(self.curLight)
	)
	if key == self.lastKey then
		return
	end
	self.lastKey = key
	local cushion = Color.lerp(self.curBase, 0xFF141518, 0.72 - 0.25 * leather)
	self.imgShell = bakeMatcap(
		self,
		self.curBase,
		metal * 0.9,
		0.4 + 0.2 * leather,
		0.12 + 0.85 * metal,
		0.45 - 0.15 * leather
	)
	self.imgCushion = bakeMatcap(self, cushion, 0, 0.32, 0.03, 0.3)
	self.imgPad = bakeMatcap(self, Color.lerp(cushion, 0xFF000000, 0.1), 0, 0.25, 0.02, 0.25)
	self.imgAccent = bakeMatcap(self, self.curAccent, 1, 0.3, 1.0, 0.1)
	self.imgFabric = bakeMatcap(self, 0xFF222328, 0, 0.05, 0, 0.1)
end

local function updateEngraving(self: Headphone)
	local txt = self.engraving
	if txt == nil or txt == '' then
		txt = 'VICTOR'
	end
	if txt == self.curEngraving and self.engraveText ~= nil then
		return
	end
	self.curEngraving = txt
	local font = self.font
	if font == nil then
		return
	end

	-- Auto-scale font size and spacing so any length name fits on the center disc
	local len = #txt
	local fontSize = if len <= 6 then 8.5 elseif len <= 10 then 6.5 else 5.2
	local letterSpacing = if len <= 6 then 1.6 elseif len <= 10 then 1.1 else 0.8

	local t = Text.new()
	t:append(txt, {
		font = font,
		size = fontSize,
		letterSpacing = letterSpacing,
		paint = self.engravePaint,
	})
	self.engraveText = t
	local bMin, bMax = t:bounds()
	self.engraveOffsetX = -(bMin.x + bMax.x) * 0.5
	self.engraveOffsetY = -(bMin.y + bMax.y) * 0.5 + 1.2
end

local function rebuild(self: Headphone, seconds: number)
	self.time += seconds

	-- camera focus & zoom targeting (0 = overview, 1 = disc monogram, 2 = 40mm driver, 3 = slider)
	local focus = math.round(self.focusTarget)
	if focus == 0 and self.activeHotspot > 0 then
		focus = self.activeHotspot
	end

	local targetZoom = 1.0
	local targetPanX = 0.0
	local targetPanY = 0.0
	local targetAngle: number? = nil
	local targetTilt: number? = nil

	if focus == 1 then -- Monogram Disc
		targetZoom = 2.45
		targetPanX = -45.0
		targetPanY = -180.0
		targetAngle = 1.45
		targetTilt = 0.06
	elseif focus == 2 then -- 40mm Acoustic Driver
		targetZoom = 2.2
		targetPanX = -55.0
		targetPanY = -160.0
		targetAngle = 1.25
		targetTilt = 0.1
	elseif focus == 3 then -- Stepless Headband Slider
		targetZoom = 2.25
		targetPanX = -70.0
		targetPanY = 60.0
		targetAngle = 0.95
		targetTilt = 0.22
	end

	local zoomEase = if seconds == 0 then 1.0 else (1 - math.exp(-seconds * 6))
	self.curZoom += (targetZoom - self.curZoom) * zoomEase
	self.curPanX += (targetPanX - self.curPanX) * zoomEase
	self.curPanY += (targetPanY - self.curPanY) * zoomEase

	-- 3D orbit pointer drag momentum & idle auto-spin
	if self.isDragging then
		-- directly tracking pointer in pointerMove
	else
		if math.abs(self.velYaw) > 0.001 then
			self.angle += self.velYaw * seconds
			self.velYaw *= math.exp(-seconds * 4)
		elseif focus > 0 and targetAngle ~= nil then
			local dAngle = (targetAngle - self.angle)
			dAngle = (dAngle + math.pi) % (math.pi * 2) - math.pi
			self.angle += dAngle * (1 - math.exp(-seconds * 4.5))
		else
			self.angle += seconds * self.spinSpeed
		end

		if math.abs(self.velPitch) > 0.001 then
			self.userTilt = math.clamp(self.userTilt + self.velPitch * seconds, -0.65, 0.65)
			self.velPitch *= math.exp(-seconds * 5)
		elseif focus > 0 and targetTilt ~= nil then
			self.userTilt += (targetTilt - self.userTilt) * (1 - math.exp(-seconds * 4.5))
		else
			self.userTilt += (0.22 - self.userTilt) * (1 - math.exp(-seconds * 2))
		end
	end

	-- exploded view animation
	local targetExplode = if self.exploded then 1.0 else 0.0
	if seconds == 0 then
		self.curExplode = targetExplode
	else
		self.curExplode += (targetExplode - self.curExplode) * (1 - math.exp(-seconds * 8))
	end

	-- holographic x-ray animation
	local targetXray = if self.xray then 1.0 else 0.0
	if seconds == 0 then
		self.curXray = targetXray
	else
		self.curXray += (targetXray - self.curXray) * (1 - math.exp(-seconds * 8))
	end

	-- lighting preset
	self.curLight = self.lightPreset

	-- ease toward requested colourway / material
	local e = 1 - math.exp(-seconds * 6)
	if seconds == 0 then
		e = 1
	end
	self.curBase = Color.lerp(self.curBase, self.baseColor, e)
	self.curAccent = Color.lerp(self.curAccent, self.accentColor, e)
	self.curMat += (self.material - self.curMat) * e
	if math.abs(self.material - self.curMat) < 0.002 then
		self.curMat = self.material
	end
	rebakeIfNeeded(self)

	-- update engraved typography
	updateEngraving(self)
	self.engravePaint.color = self.curAccent
	self.haloPaint.color = self.curAccent
	self.badgeStrokePaint.color = self.curAccent

	local scale = self.size * self.curZoom
	local panX = self.curPanX
	local panY = self.curPanY
	local ca, sa = math.cos(self.angle), math.sin(self.angle)
	local tilt = self.userTilt + 0.04 * math.sin(self.time * 0.7)
	self.tilt = tilt
	local cb, sb = math.cos(tilt), math.sin(tilt)
	local bob = math.sin(self.time * 1.3) * 6

	-- 1. transform every vertex and its normal
	local px, py, pz = self.px, self.py, self.pz
	local nx, ny, nz = self.nx, self.ny, self.nz
	local tx, ty, tz = self.tx, self.ty, self.tz
	local sp, mc = self.sp, self.mc
	for i = 1, self.nv do
		local x, y, z = px[i], py[i], pz[i]
		local rx = x * ca + z * sa
		local rz = -x * sa + z * ca
		local qy = y * cb - rz * sb
		local qz = y * sb + rz * cb
		tx[i] = rx
		ty[i] = qy
		tz[i] = qz
		local s = FOCAL / (FOCAL + qz) * scale
		sp[i] = Vector.xy(rx * s + panX, qy * s + bob + panY)

		local a, b, c = nx[i], ny[i], nz[i]
		local ra = a * ca + c * sa
		local rc = -a * sa + c * ca
		local qb = b * cb - rc * sb
		mc[i] = Vector.xy(0.5 + ra * MC_R, 0.5 + qb * MC_R)
	end

	-- 2. per unit: apply exploded offset, cull, sort triangles, fill buffers
	local triDepth, triIdx = self.triDepth, self.triIdx
	local order = self.order
	table.clear(order)

	local explodeAmt = self.curExplode
	for _, u in self.units do
		u.visible = false
		local verts = u.verts
		local tris = u.tris

		-- calculate unit rigid exploded displacement
		local ox, oy, oz = 0, 0, 0
		if explodeAmt > 0.001 then
			local signX = if u.cx > 0 then 1 else -1
			if u.kind == KIND_CUSHION then
				ox = -22 * signX * explodeAmt
			elseif u.kind == KIND_ACCENT then
				ox = 32 * signX * explodeAmt
			elseif u.kind == KIND_SHELL then
				if u.cy < -10 then
					oy = -18 * explodeAmt
				else
					ox = 12 * signX * explodeAmt
				end
			elseif u.kind == KIND_FABRIC then
				ox = -8 * signX * explodeAmt
			elseif u.kind == KIND_PAD then
				oy = -10 * explodeAmt
			end
		end

		local count = 0
		for t = 0, u.ntris - 1 do
			local a = verts[tris[t * 3 + 1] + 1]
			local b = verts[tris[t * 3 + 2] + 1]
			local c = verts[tris[t * 3 + 3] + 1]
			local ax, ay, az = tx[a], ty[a], tz[a]
			local d1x, d1y, d1z = tx[b] - ax, ty[b] - ay, tz[b] - az
			local d2x, d2y, d2z = tx[c] - ax, ty[c] - ay, tz[c] - az
			local fx = d1y * d2z - d1z * d2y
			local fy = d1z * d2x - d1x * d2z
			local fz = d1x * d2y - d1y * d2x
			local cz = (az + tz[b] + tz[c]) / 3
			local vx = -(ax + tx[b] + tx[c]) / 3
			local vy = -(ay + ty[b] + ty[c]) / 3
			if fx * vx + fy * vy + fz * (-FOCAL - cz) > 0 then
				count += 1
				triIdx[count] = t
				triDepth[t] = cz
			end
		end

		if count > 0 then
			u.visible = true
			for k = count + 1, #triIdx do
				triIdx[k] = nil
			end
			table.sort(triIdx, function(p: number, q: number): boolean
				return triDepth[p] > triDepth[q]
			end)
			local tb = u.tb
			tb:reset()
			for k = 1, count do
				local t = triIdx[k]
				tb:add(tris[t * 3 + 1], tris[t * 3 + 2], tris[t * 3 + 3])
			end

			local vb, uvb = u.vb, u.mcuv
			vb:reset()
			uvb:reset()
			for _, g in verts do
				if explodeAmt > 0.001 then
					local x, y, z = px[g] + ox, py[g] + oy, pz[g] + oz
					local rx = x * ca + z * sa
					local rz = -x * sa + z * ca
					local qy = y * cb - rz * sb
					local qz = y * sb + rz * cb
					local s = FOCAL / (FOCAL + qz) * scale
					vb:add(Vector.xy(rx * s + panX, qy * s + bob + panY))
				else
					vb:add(sp[g])
				end
				uvb:add(mc[g])
			end

			local rx = (u.cx + ox) * ca + (u.cz + oz) * sa
			local rz = -(u.cx + ox) * sa + (u.cz + oz) * ca
			u.depth = (u.cy + oy) * sb + rz * cb
			local _ = rx
			table.insert(order, u)
		end
	end
	table.sort(order, function(p: Unit, q: Unit): boolean
		return p.depth > q.depth
	end)

	-- 3. Update projected 3D feature hotspots
	table.clear(self.projectedHotspots)
	if self.showHotspots then
		local function tfPoint(x: number, y: number, z: number): (number, number, number)
			local rx = x * ca + z * sa
			local rz = -x * sa + z * ca
			local qy = y * cb - rz * sb
			local qz = y * sb + rz * cb
			local s = FOCAL / (FOCAL + qz) * scale
			return rx * s + panX, qy * s + bob + panY, qz
		end

		for idx, hp in self.hotspots do
			local signX = if ca > 0 then 1 else -1
			local ox = 0
			if idx == 1 then -- disc
				ox = 32 * signX * explodeAmt
			elseif idx == 2 then -- driver
				ox = -8 * signX * explodeAmt
			elseif idx == 3 then -- slider
				ox = 12 * signX * explodeAmt
			end
			local hx, hy, hz = hp.x * signX + ox, hp.y, hp.z
			local sx, sy, sz = tfPoint(hx, hy, hz)
			local vis = sz < 120 -- visible when not occluded in background
			table.insert(self.projectedHotspots, { x = sx, y = sy, vis = vis, idx = idx })
		end
	end
end

local function loadMesh(self: Headphone, blob: Blob)
	local data = blob.data
	local nv = buffer.readu16(data, 0)
	local nu = buffer.readu16(data, 2)
	self.nv = nv
	local off = 4
	for i = 1, nv do
		self.px[i] = buffer.readf32(data, off)
		self.py[i] = buffer.readf32(data, off + 4)
		self.pz[i] = buffer.readf32(data, off + 8)
		self.nx[i] = buffer.readf32(data, off + 12)
		self.ny[i] = buffer.readf32(data, off + 16)
		self.nz[i] = buffer.readf32(data, off + 20)
		self.tu[i] = buffer.readf32(data, off + 24)
		self.tv[i] = buffer.readf32(data, off + 28)
		off += 32
	end
	for _ = 1, nu do
		local kind = buffer.readu16(data, off)
		local ntris = buffer.readu16(data, off + 2)
		local u: Unit = {
			kind = kind,
			cx = buffer.readf32(data, off + 4),
			cy = buffer.readf32(data, off + 8),
			cz = buffer.readf32(data, off + 12),
			verts = {},
			tris = {},
			ntris = ntris,
			vb = VertexBuffer(),
			mcuv = VertexBuffer(),
			gruv = VertexBuffer(),
			tb = TriangleBuffer(),
			visible = false,
			depth = 0,
		}
		off += 16
		local loc: { [number]: number } = {}
		for t = 0, ntris * 3 - 1 do
			local g = buffer.readu16(data, off + t * 2) + 1
			local l = loc[g]
			if l == nil then
				table.insert(u.verts, g)
				l = #u.verts - 1
				loc[g] = l
			end
			u.tris[t + 1] = l
		end
		off += ntris * 6
		for _, g in u.verts do
			u.gruv:add(Vector.xy(self.tu[g] * GRAIN_REPEAT, self.tv[g] * GRAIN_REPEAT))
		end
		table.insert(self.units, u)
	end
end

function init(self: Headphone, context: Context): boolean
	local blob = context:blob('headphone')
	if blob ~= nil then
		loadMesh(self, blob)
	end
	self.texLeather = context:image('leather')
	self.texFabric = context:image('fabric')
	self.texMicro = context:image('micro')
	self.clampS = ImageSampler('clamp', 'clamp', 'bilinear')
	self.repeatS = ImageSampler('repeat', 'repeat', 'bilinear')
	self.pixels = buffer.create(MC * MC * 4)
	self.maps = buildMaps()
	self.curBase = self.baseColor
	self.curAccent = self.accentColor
	self.curMat = self.material
	self.curLight = self.lightPreset
	self.curXray = if self.xray then 1.0 else 0.0
	self.curZoom = 1.0
	self.curPanX = 0.0
	self.curPanY = 0.0

	-- engraving setup
	local font = context:font('Inter')
	self.font = font
	self.engravePaint = Paint.with({ style = 'fill', color = 0xFFC9A86A })
	self.engravePaintShadow = Paint.with({ style = 'fill', color = 0x88000000 })
	self.subPaint = Paint.with({ style = 'fill', color = 0xAAFFFFFF })
	self.ringPaint = Paint.with({ style = 'stroke', thickness = 0.6, color = 0x66FFFFFF })

	local rp = Path.new()
	local NR = 32
	local RAD = 21.0
	for i = 0, NR do
		local a = (i / NR) * math.pi * 2
		local rx = math.cos(a) * RAD
		local ry = math.sin(a) * RAD
		if i == 0 then
			rp:moveTo(Vector.xy(rx, ry))
		else
			rp:lineTo(Vector.xy(rx, ry))
		end
	end
	rp:close()
	self.ringPath = rp

	if font ~= nil then
		local sub = Text.new()
		sub:append('AURA AUDIO', {
			font = font,
			size = 3.8,
			letterSpacing = 1.4,
			paint = self.subPaint,
		})
		self.subText = sub
		local smn, smx = sub:bounds()
		self.subOffsetX = -(smn.x + smx.x) * 0.5
		self.subOffsetY = -8.2
	end

	-- holographic x-ray acoustic core paths
	self.xrayPaint = Paint.with({ style = 'stroke', thickness = 1.2, color = 0xEE00E5FF })
	self.xrayWirePaint = Paint.with({ style = 'stroke', thickness = 0.8, color = 0x6600E5FF })
	local crp = Path.new()
	for _, r in { 8, 14, 20, 26 } do
		for i = 0, 24 do
			local a = (i / 24) * math.pi * 2
			local rx = math.cos(a) * r
			local ry = math.sin(a) * r
			if i == 0 then
				crp:moveTo(Vector.xy(rx, ry))
			else
				crp:lineTo(Vector.xy(rx, ry))
			end
		end
		crp:close()
	end
	self.coreRingPath = crp

	local csp = Path.new()
	for i = 0, 7 do
		local a = (i / 8) * math.pi * 2
		csp:moveTo(Vector.xy(math.cos(a) * 6, math.sin(a) * 6))
		csp:lineTo(Vector.xy(math.cos(a) * 28, math.sin(a) * 28))
	end
	self.coreSpokesPath = csp

	-- 3D interactive feature hotspots
	self.dotPaint = Paint.with({ style = 'fill', color = 0xFFFFFFFF })
	self.haloPaint = Paint.with({ style = 'stroke', thickness = 1.4, color = 0xAAFFC9A8 })
	self.badgeFillPaint = Paint.with({ style = 'fill', color = 0xF2111318 })
	self.badgeStrokePaint = Paint.with({ style = 'stroke', thickness = 1.0, color = 0x77FFC9A8 })
	self.badgeTextPaint = Paint.with({ style = 'fill', color = 0xFFFFFFFF })
	self.badgeSubPaint = Paint.with({ style = 'fill', color = 0xFF9EA3B0 })

	self.hotspots = {}
	local hp1: HotspotInfo = {
		title = 'ALUMINUM CAP DISC',
		desc = 'Laser-etched monogram',
		x = 109.2,
		y = 66.4,
		z = 0.0,
		signX = 1,
		titleText = nil,
		descText = nil,
	}
	local hp2: HotspotInfo = {
		title = '40MM BERYLLIUM DRIVER',
		desc = 'Audiophile acoustic core (<0.1% THD)',
		x = 68.0,
		y = 66.4,
		z = 0.0,
		signX = 1,
		titleText = nil,
		descText = nil,
	}
	local hp3: HotspotInfo = {
		title = 'STEPLESS CNC SLIDER',
		desc = 'Micrometer aluminum rail',
		x = 96.0,
		y = -14.0,
		z = 0.0,
		signX = 1,
		titleText = nil,
		descText = nil,
	}
	for _, hp in { hp1, hp2, hp3 } do
		if font ~= nil then
			local t1 = Text.new()
			t1:append(hp.title, { font = font, size = 9.5, letterSpacing = 0.8, paint = self.badgeTextPaint })
			hp.titleText = t1
			local t2 = Text.new()
			t2:append(hp.desc, { font = font, size = 8.2, letterSpacing = 0.4, paint = self.badgeSubPaint })
			hp.descText = t2
		end
		table.insert(self.hotspots, hp)
	end
	self.projectedHotspots = {}

	rebuild(self, 0)
	return true
end

function advance(self: Headphone, seconds: number): boolean
	rebuild(self, seconds)
	return true
end

function update(self: Headphone) end

-- Pointer interaction protocol
function pointerDown(self: Headphone, event: PointerEvent)
	local rawX, rawY = event.position.x, event.position.y
	local px = if math.abs(rawX) <= 300 then rawX else rawX - 300
	local py = if math.abs(rawY) <= 300 then rawY else rawY - 300

	-- Check hotspot click hit
	if self.showHotspots and #self.projectedHotspots > 0 then
		for _, hp in self.projectedHotspots do
			local dx = px - hp.x
			local dy = py - hp.y
			if hp.vis and (dx * dx + dy * dy) < 625 then
				self.activeHotspot = if self.activeHotspot == hp.idx then 0 else hp.idx
				event:hit()
				return
			end
		end
	end

	if px >= -300 and px <= 300 and py >= -300 and py <= 300 then
		self.isDragging = true
		self.lastPtrX = px
		self.lastPtrY = py
		self.velYaw = 0
		self.velPitch = 0
		event:hit()
	end
end

function pointerMove(self: Headphone, event: PointerEvent)
	if self.isDragging then
		local px, py = event.position.x, event.position.y
		local dx = px - self.lastPtrX
		local dy = py - self.lastPtrY
		self.lastPtrX = px
		self.lastPtrY = py
		self.angle += dx * 0.008
		self.userTilt = math.clamp(self.userTilt + dy * 0.008, -0.65, 0.65)
		self.velYaw = dx * 0.4
		self.velPitch = dy * 0.4
		event:hit()
	end
end

function pointerUp(self: Headphone, event: PointerEvent)
	if self.isDragging then
		self.isDragging = false
		event:hit()
	end
end

function pointerExit(self: Headphone, _event: PointerEvent)
	self.isDragging = false
end

local function matcapFor(self: Headphone, kind: number): Image?
	if kind == KIND_SHELL then
		return self.imgShell
	elseif kind == KIND_CUSHION then
		return self.imgCushion
	elseif kind == KIND_ACCENT then
		return self.imgAccent
	elseif kind == KIND_PAD then
		return self.imgPad
	end
	return self.imgFabric
end

local function drawEngravingOnDisc(
	self: Headphone,
	renderer: Renderer,
	cx: number,
	cy: number,
	cz: number,
	normX: number,
	uSign: number,
	ca: number,
	sa: number,
	cb: number,
	sb: number,
	bob: number,
	scale: number,
	panX: number,
	panY: number
)
	local nz = -normX * sa * cb
	if nz >= -0.05 then
		return -- disc faces away from camera
	end

	local function tfProj(x: number, y: number, z: number): (number, number)
		local rx = x * ca + z * sa
		local rz = -x * sa + z * ca
		local qy = y * cb - rz * sb
		local qz = y * sb + rz * cb
		local s = (FOCAL / (FOCAL + qz)) * scale
		return rx * s + panX, qy * s + bob + panY
	end

	local s0x, s0y = tfProj(cx, cy, cz)
	local sux, suy = tfProj(cx, cy, cz + uSign)
	local svx, svy = tfProj(cx, cy + 1.0, cz)

	local dxX = sux - s0x
	local dxY = suy - s0y
	local dyX = svx - s0x
	local dyY = svy - s0y

	local m = Mat2D.identity()
	m.xx = dxX
	m.xy = dxY
	m.yx = dyX
	m.yy = dyY
	m.tx = s0x
	m.ty = s0y

	renderer:save()
	renderer:transform(m)

	-- concentric decorative ring
	renderer:drawPath(self.ringPath, self.ringPaint)

	-- micro eyebrow
	if self.subText ~= nil then
		renderer:save()
		renderer:transform(Mat2D.withTranslation(self.subOffsetX, self.subOffsetY))
		self.subText:draw(renderer, self.subPaint)
		renderer:restore()
	end

	-- custom engraved name (shadow groove + crisp highlight)
	if self.engraveText ~= nil then
		renderer:save()
		renderer:transform(Mat2D.withTranslation(self.engraveOffsetX + 0.35, self.engraveOffsetY + 0.35))
		self.engraveText:draw(renderer, self.engravePaintShadow)
		renderer:restore()

		renderer:save()
		renderer:transform(Mat2D.withTranslation(self.engraveOffsetX, self.engraveOffsetY))
		self.engraveText:draw(renderer, self.engravePaint)
		renderer:restore()
	end

	renderer:restore()
end

local function drawInternalAcousticCore(
	self: Headphone,
	renderer: Renderer,
	cx: number,
	cy: number,
	cz: number,
	normX: number,
	uSign: number,
	ca: number,
	sa: number,
	cb: number,
	sb: number,
	bob: number,
	scale: number,
	panX: number,
	panY: number
)
	local function tfProj(x: number, y: number, z: number): (number, number)
		local rx = x * ca + z * sa
		local rz = -x * sa + z * ca
		local qy = y * cb - rz * sb
		local qz = y * sb + rz * cb
		local s = (FOCAL / (FOCAL + qz)) * scale
		return rx * s + panX, qy * s + bob + panY
	end

	local s0x, s0y = tfProj(cx, cy, cz)
	local sux, suy = tfProj(cx, cy, cz + uSign)
	local svx, svy = tfProj(cx, cy + 1.0, cz)

	local m = Mat2D.identity()
	m.xx = sux - s0x
	m.xy = suy - s0y
	m.yx = svx - s0x
	m.yy = svy - s0y
	m.tx = s0x
	m.ty = s0y

	renderer:save()
	renderer:transform(m)
	renderer:drawPath(self.coreRingPath, self.xrayPaint)
	renderer:drawPath(self.coreSpokesPath, self.xrayWirePaint)
	renderer:restore()
end

function draw(self: Headphone, renderer: Renderer)
	local cs = self.clampS
	local rs = self.repeatS
	if cs == nil or rs == nil then
		return
	end

	local scale = self.size * self.curZoom
	local panX = self.curPanX
	local panY = self.curPanY
	local ca, sa = math.cos(self.angle), math.sin(self.angle)
	local cb, sb = math.cos(self.tilt), math.sin(self.tilt)
	local bob = math.sin(self.time * 1.3) * 6
	local explodeAmt = self.curExplode
	local xrayAmt = self.curXray

	-- Render 3D mesh components
	local baseOpacity = 1.0 - 0.75 * xrayAmt
	for _, u in self.order do
		local img = matcapFor(self, u.kind)
		if img ~= nil then
			local op = if u.kind == KIND_SHELL or u.kind == KIND_CUSHION then baseOpacity else 1.0
			renderer:drawImageMesh(img, cs, u.vb, u.mcuv, u.tb, 'srcOver', op)
		end
		-- surface grain
		local detail: Image? = nil
		local amount = 0
		if u.kind == KIND_CUSHION or u.kind == KIND_PAD then
			detail, amount = self.texLeather, 0.9 * (1.0 - 0.5 * xrayAmt)
		elseif u.kind == KIND_FABRIC then
			detail, amount = self.texFabric, 1 * (1.0 - 0.5 * xrayAmt)
		elseif u.kind == KIND_SHELL then
			if self.leather > 0.02 then
				detail, amount = self.texLeather, 0.85 * self.leather * (1.0 - 0.5 * xrayAmt)
			else
				detail, amount = self.texMicro, 0.8 * (1.0 - 0.5 * xrayAmt)
			end
		end
		if detail ~= nil and amount > 0.01 then
			renderer:drawImageMesh(detail, rs, u.vb, u.gruv, u.tb, 'overlay', amount)
		end

		-- Draw custom laser engraving on outer cup aluminum cap discs
		if u.kind == KIND_ACCENT and math.abs(u.cx) > 80 then
			local signX = if u.cx > 0 then 1 else -1
			local discX = signX * (109.2 + 32 * explodeAmt)
			drawEngravingOnDisc(
				self,
				renderer,
				discX,
				66.4,
				0.0,
				signX,
				signX,
				ca,
				sa,
				cb,
				sb,
				bob,
				scale,
				panX,
				panY
			)
			if xrayAmt > 0.05 then
				local coreX = signX * (72.0 - 8 * explodeAmt)
				drawInternalAcousticCore(
					self,
					renderer,
					coreX,
					66.4,
					0.0,
					signX,
					signX,
					ca,
					sa,
					cb,
					sb,
					bob,
					scale,
					panX,
					panY
				)
			end
		end
	end

	-- Render 3D interactive feature hotspot pins & callouts
	if self.showHotspots and #self.projectedHotspots > 0 then
		local time = self.time
		for _, hp in self.projectedHotspots do
			if hp.vis then
				local hx, hy = hp.x, hp.y
				-- Pulsing halo ring
				local haloRad = 7.0 + 1.8 * math.sin(time * 4.0 + hp.idx)
				local hpHalo = Path.new()
				for i = 0, 16 do
					local a = (i / 16) * math.pi * 2
					local rx = hx + math.cos(a) * haloRad
					local ry = hy + math.sin(a) * haloRad
					if i == 0 then
						hpHalo:moveTo(Vector.xy(rx, ry))
					else
						hpHalo:lineTo(Vector.xy(rx, ry))
					end
				end
				hpHalo:close()
				renderer:drawPath(hpHalo, self.haloPaint)

				-- Solid center pin
				local hpDot = Path.new()
				for i = 0, 12 do
					local a = (i / 12) * math.pi * 2
					local rx = hx + math.cos(a) * 3.2
					local ry = hy + math.sin(a) * 3.2
					if i == 0 then
						hpDot:moveTo(Vector.xy(rx, ry))
					else
						hpDot:lineTo(Vector.xy(rx, ry))
					end
				end
				hpDot:close()
				renderer:drawPath(hpDot, self.dotPaint)

				-- Active callout badge tooltip
				if self.activeHotspot == hp.idx then
					local info = self.hotspots[hp.idx]
					local bw, bh, cr = 168.0, 42.0, 7.0
					local bx = hx + 28.0
					local by = hy - 32.0

					-- Connecting leader line
					local lp = Path.new()
					lp:moveTo(Vector.xy(hx, hy))
					lp:lineTo(Vector.xy(hx + 18, hy - 14))
					lp:lineTo(Vector.xy(bx, by + bh * 0.5))
					renderer:drawPath(lp, self.badgeStrokePaint)

					-- Rounded badge card
					local cp = Path.new()
					cp:moveTo(Vector.xy(bx + cr, by))
					cp:lineTo(Vector.xy(bx + bw - cr, by))
					cp:quadTo(Vector.xy(bx + bw, by), Vector.xy(bx + bw, by + cr))
					cp:lineTo(Vector.xy(bx + bw, by + bh - cr))
					cp:quadTo(Vector.xy(bx + bw, by + bh), Vector.xy(bx + bw - cr, by + bh))
					cp:lineTo(Vector.xy(bx + cr, by + bh))
					cp:quadTo(Vector.xy(bx, by + bh), Vector.xy(bx, by + bh - cr))
					cp:lineTo(Vector.xy(bx, by + cr))
					cp:quadTo(Vector.xy(bx, by), Vector.xy(bx + cr, by))
					cp:close()
					renderer:drawPath(cp, self.badgeFillPaint)
					renderer:drawPath(cp, self.badgeStrokePaint)

					if info.titleText ~= nil then
						renderer:save()
						renderer:transform(Mat2D.withTranslation(bx + 12, by + 16))
						info.titleText:draw(renderer, self.badgeTextPaint)
						renderer:restore()
					end
					if info.descText ~= nil then
						renderer:save()
						renderer:transform(Mat2D.withTranslation(bx + 12, by + 30))
						info.descText:draw(renderer, self.badgeSubPaint)
						renderer:restore()
					end
				end
			end
		end
	end
end

return function(): Node<Headphone>
	return {
		baseColor = 0xFF2E3038,
		accentColor = 0xFFC9A86A,
		material = 0,
		spinSpeed = 0.7,
		size = 1.25,
		engraving = 'VICTOR',
		exploded = false,
		lightPreset = 0,
		xray = false,
		showHotspots = true,
		focusTarget = 0,
		angle = 0.6,
		tilt = 0.22,
		userTilt = 0.22,
		velYaw = 0,
		velPitch = 0,
		isDragging = false,
		lastPtrX = 0,
		lastPtrY = 0,
		curExplode = 0,
		curXray = 0,
		curLight = 0,
		curZoom = 1.0,
		curPanX = 0,
		curPanY = 0,
		activeHotspot = 0,
		time = 0,
		curBase = 0xFF2E3038,
		curAccent = 0xFFC9A86A,
		curMat = 0,
		nv = 0,
		px = {},
		py = {},
		pz = {},
		nx = {},
		ny = {},
		nz = {},
		tu = {},
		tv = {},
		units = {},
		order = {},
		tx = {},
		ty = {},
		tz = {},
		sp = {},
		mc = {},
		triDepth = {},
		triIdx = {},
		maps = nil,
		imgShell = nil,
		imgCushion = nil,
		imgAccent = nil,
		imgFabric = nil,
		imgPad = nil,
		texLeather = nil,
		texFabric = nil,
		texMicro = nil,
		clampS = nil,
		repeatS = nil,
		pixels = nil,
		lastKey = '',
		leather = 0,
		ready = false,
		font = nil,
		curEngraving = '',
		engraveText = nil,
		engraveOffsetX = 0,
		engraveOffsetY = 0,
		subText = nil,
		subOffsetX = 0,
		subOffsetY = 0,
		engravePaint = nil :: any,
		engravePaintShadow = nil :: any,
		subPaint = nil :: any,
		ringPath = nil :: any,
		ringPaint = nil :: any,
		coreRingPath = nil :: any,
		coreSpokesPath = nil :: any,
		xrayPaint = nil :: any,
		xrayWirePaint = nil :: any,
		hotspots = {},
		projectedHotspots = {},
		dotPaint = nil :: any,
		haloPaint = nil :: any,
		badgeFillPaint = nil :: any,
		badgeStrokePaint = nil :: any,
		badgeTextPaint = nil :: any,
		badgeSubPaint = nil :: any,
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
