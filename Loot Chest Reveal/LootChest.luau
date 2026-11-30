-- Realistic 3D Loot Chest & Holographic Card Reveal Asset
-- True 3D multi-part mesh with studio PBR matcap shading, procedural wood/metal grain,
-- 3D-hinged arched vault lid, drag-to-orbit camera inertia, burst particles & 3D card flip.

type Unit = {
	kind: number, -- 0=Wood/Body, 1=Metal Trim, 2=Velvet Interior, 3=Rarity Gem
	isLid: boolean,
	cx: number,
	cy: number,
	cz: number,
	verts: { number },
	tris: { number },
	ntris: number,
	vb: VertexBuffer,
	mcuv: VertexBuffer,
	gruv: VertexBuffer,
	tb: TriangleBuffer,
	visible: boolean,
	depth: number,
}

type Maps = { d: { number }, e: { number }, ss: { number }, sh: { number }, rim: { number } }

type RarityPalette = {
	name: string,
	primary: number,
	secondary: number,
	dark: number,
}

type Particle = {
	x: number,
	y: number,
	vx: number,
	vy: number,
	size: number,
	life: number,
	maxLife: number,
	kind: number,
	color: number,
}

type LootChest = {
	-- ViewModel Inputs
	rarity: Input<number>,
	materialPreset: Input<number>, -- 0=Royal Mahogany & Gold, 1=Obsidian & Brass, 2=Cyber Titanium
	isOpen: Input<boolean>,
	isFlipped: Input<boolean>,
	rewardName: Input<string>,
	rewardStat: Input<string>,
	pointerX: Input<number>,
	pointerY: Input<number>,
	autoDemo: Input<boolean>,

	-- Camera & Physics
	yaw: number,
	pitch: number,
	velYaw: number,
	velPitch: number,
	isDragging: boolean,
	dragDist: number,
	lastPtrX: number,
	lastPtrY: number,

	time: number,
	openTimer: number,
	wasOpen: boolean,
	lidAngle: number,
	lidVel: number,
	shakeX: number,
	shakeY: number,
	shakeRot: number,
	cardRise: number,
	flipAngle: number,
	shockRadius: number,
	shockAlpha: number,
	tiltX: number,
	tiltY: number,
	localOpen: boolean,
	localFlipped: boolean,
	hasLocalOverride: boolean,

	-- 3D Mesh Buffers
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
	tx: { number },
	ty: { number },
	tz: { number },
	sp: { Vector },
	mc: { Vector },
	triDepth: { number },
	triIdx: { number },

	-- Studio Matcaps & Surface Textures
	maps: Maps?,
	pixels: buffer?,
	texPix: buffer?,
	clampS: ImageSampler?,
	repeatS: ImageSampler?,
	imgWood: Image?,
	imgMetal: Image?,
	imgVelvet: Image?,
	imgGem: Image?,
	texWood: Image?,
	texMetal: Image?,
	lastMatKey: string,

	particles: { Particle },
	font: Font?,
}

local KIND_WOOD = 0
local KIND_METAL = 1
local KIND_VELVET = 2
local KIND_GEM = 3

local MC = 64
local MC_R = 0.45
local TEX_SZ = 128

local PALETTES: { RarityPalette } = {
	{ name = 'COMMON', primary = 0xFF94A3B8, secondary = 0xFFCBD5E1, dark = 0xFF1E293B },
	{ name = 'RARE', primary = 0xFF38BDF8, secondary = 0xFF7DD3FC, dark = 0xFF0C2D48 },
	{ name = 'EPIC', primary = 0xFFA855F7, secondary = 0xFFD8B4FE, dark = 0xFF2E1065 },
	{ name = 'LEGENDARY', primary = 0xFFFBBF24, secondary = 0xFFFDE68A, dark = 0xFF451A03 },
	{ name = 'MYTHIC', primary = 0xFFF43F5E, secondary = 0xFFFDA4AF, dark = 0xFF4C0519 },
}

local function clamp(v: number, lo: number, hi: number): number
	return if v < lo then lo elseif v > hi then hi else v
end

local function clamp01(v: number): number
	return if v < 0 then 0 elseif v > 1 then 1 else v
end

local function smooth(a: number, b: number, x: number): number
	local t = clamp01((x - a) / (b - a))
	return t * t * (3 - 2 * t)
end

local function norm3(x: number, y: number, z: number): (number, number, number)
	local l = math.sqrt(x * x + y * y + z * z)
	if l < 1e-9 then
		return 0, 0, -1
	end
	return x / l, y / l, z / l
end

local function withAlpha(color: number, alpha01: number): number
	local a = math.floor(clamp01(alpha01) * 255)
	local rgb = color % 0x1000000
	return a * 0x1000000 + rgb
end

-- Studio 3-point lighting matcap precompute (balanced for realistic PBR tone mapping)
local K1x, K1y, K1z = norm3(-0.52, -0.68, -0.52) -- key top-left-front
local K2x, K2y, K2z = norm3(0.72, 0.15, -0.68) -- fill right
local K3x, K3y, K3z = norm3(0.18, -0.58, 0.79) -- rim behind-above

local function env(rx: number, ry: number, rz: number): number
	local up = -ry
	local v = 0.16 + 0.30 * smooth(-0.35, 0.9, up)
	local d1 = rx * K1x + ry * K1y + rz * K1z
	v += 0.72 * smooth(0.55, 0.92, d1)
	local strip = smooth(0.24, 0.05, math.abs(rx - 0.74)) * smooth(-0.8, -0.25, -math.abs(ry + 0.1))
	v += 0.55 * strip
	v += 0.18 * smooth(0.22, 0.0, math.abs(up - 0.05))
	-- Subtle warm floor bounce
	v += 0.06 * smooth(0.0, -0.8, up)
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
			local l1 = clamp01((x * K1x + y * K1y + z * K1z + 0.2) / 1.2)
			local l2 = clamp01((x * K2x + y * K2y + z * K2z + 0.18) / 1.18)
			local bounce = clamp01(y) * 0.12
			local facing = -z
			local occl = 0.62 + 0.38 * facing
			local k = (0.24 + 0.72 * l1 + 0.24 * l2 + bounce) * occl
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
			ss[idx] = math.pow(n1, 18) * 0.55 + math.pow(n2, 10) * 0.20
			sh[idx] = math.pow(n1, 120) * 1.15 + math.pow(n2, 55) * 0.42
			rim[idx] = math.pow(1 - facing, 2.4) * (0.28 + rimL * 0.85)
		end
	end
	return { d = d, e = e, ss = ss, sh = sh, rim = rim }
end

local function toneMap(x: number): number
	-- Soft filmic curve prevents midtone clipping while preserving crisp specular sparkle
	local c = math.max(0, x)
	return c / (1.0 + c * 0.28) * 1.22
end

local function bakeMatcap(self: LootChest, col: number, metal: number, soft: number, sharp: number, rimAmt: number, emissive: number): Image?
	local maps = self.maps
	local pix = self.pixels
	if maps == nil or pix == nil then
		return nil
	end
	local tr = math.floor(col / 65536) % 256 / 255
	local tg = math.floor(col / 256) % 256 / 255
	local tb = (col % 256) / 255
	local d, e, ss, sh, rim = maps.d, maps.e, maps.ss, maps.sh, maps.rim
	local n = MC * MC

	for idx = 1, n do
		local diff = d[idx] * (1 - metal) + (e[idx] * 0.78 + d[idx] * 0.28) * metal + emissive
		local spec = ss[idx] * soft + sh[idx] * sharp
		local sheen = rim[idx] * rimAmt
		local sr = spec * (1 - metal * 0.35 + metal * 0.35 * tr) + sheen
		local sg = spec * (1 - metal * 0.35 + metal * 0.35 * tg) + sheen
		local sb = spec * (1 - metal * 0.35 + metal * 0.35 * tb) + sheen
		local r = math.floor(clamp01(toneMap(tr * diff + sr)) * 255 + 0.5)
		local g = math.floor(clamp01(toneMap(tg * diff + sg)) * 255 + 0.5)
		local b = math.floor(clamp01(toneMap(tb * diff + sb)) * 255 + 0.5)
		buffer.writeu32(pix, (idx - 1) * 4, 0xFF000000 + b * 65536 + g * 256 + r)
	end
	return Image.fromPixels(MC, MC, pix)
end

-- Procedural Wood Grain & Brushed Metal Surface Textures
local function bakeSurfaceTextures(self: LootChest)
	local pix = self.texPix
	if pix == nil then
		return
	end
	-- 1. Rich wood planks + organic knots/grain
	for j = 0, TEX_SZ - 1 do
		for i = 0, TEX_SZ - 1 do
			local u = i / TEX_SZ
			local v = j / TEX_SZ
			local warp = math.sin(u * 12.56 + math.cos(v * 6.28) * 0.8) * 0.45
			local grain = math.sin((v * 52 + warp * 8.0)) * 0.11 + math.sin(v * 110 + u * 18) * 0.04
			local jm = j % 32
			local plankSeam = if (jm == 0 or jm == 1) then -0.26 elseif (jm == 2) then 0.08 else 0.0
			local fine = math.sin(u * 95 + v * 17) * 0.025
			local val = math.floor(clamp01(0.5 + grain + plankSeam + fine) * 255 + 0.5)
			local idx = j * TEX_SZ + i
			buffer.writeu32(pix, idx * 4, 0xFF000000 + val * 65536 + val * 256 + val)
		end
	end
	self.texWood = Image.fromPixels(TEX_SZ, TEX_SZ, pix)

	-- 2. Brushed metal micro-anisotropy + subtle hammered patina
	for j = 0, TEX_SZ - 1 do
		for i = 0, TEX_SZ - 1 do
			local u = i / TEX_SZ
			local v = j / TEX_SZ
			local brush = math.sin(u * 160 + math.cos(v * 20) * 1.2) * 0.065 + math.sin(v * 42 + u * 12) * 0.025
			local val = math.floor(clamp01(0.49 + brush) * 255 + 0.5)
			local idx = j * TEX_SZ + i
			buffer.writeu32(pix, idx * 4, 0xFF000000 + val * 65536 + val * 256 + val)
		end
	end
	self.texMetal = Image.fromPixels(TEX_SZ, TEX_SZ, pix)
end

-- Helper to add a flat quad in 3D mesh with computed normal
local function addMeshQuad(
	self: LootChest,
	unitVerts: { number },
	unitTris: { number },
	x1: number, y1: number, z1: number,
	x2: number, y2: number, z2: number,
	x3: number, y3: number, z3: number,
	x4: number, y4: number, z4: number,
	uScale: number, vScale: number
)
	local ux, uy, uz = x2 - x1, y2 - y1, z2 - z1
	local vx, vy, vz = x4 - x1, y4 - y1, z4 - z1
	local nx, ny, nz = norm3(uy * vz - uz * vy, uz * vx - ux * vz, ux * vy - uy * vx)

	local baseIdx = #unitVerts
	local coords = {
		{ x = x1, y = y1, z = z1, u = 0, v = 0 },
		{ x = x2, y = y2, z = z2, u = uScale, v = 0 },
		{ x = x3, y = y3, z = z3, u = uScale, v = vScale },
		{ x = x4, y = y4, z = z4, u = 0, v = vScale },
	}
	for _, c in coords do
		self.nv += 1
		local gi = self.nv
		self.px[gi] = c.x
		self.py[gi] = c.y
		self.pz[gi] = c.z
		self.nx[gi] = nx
		self.ny[gi] = ny
		self.nz[gi] = nz
		self.tu[gi] = c.u
		self.tv[gi] = c.v
		table.insert(unitVerts, gi)
	end

	-- Two triangles (0-based local indices)
	table.insert(unitTris, baseIdx + 0)
	table.insert(unitTris, baseIdx + 1)
	table.insert(unitTris, baseIdx + 2)
	table.insert(unitTris, baseIdx + 0)
	table.insert(unitTris, baseIdx + 2)
	table.insert(unitTris, baseIdx + 3)
end

-- Helper to add a single triangle with exact face normal
local function addMeshTri(
	self: LootChest,
	unitVerts: { number },
	unitTris: { number },
	x1: number, y1: number, z1: number,
	x2: number, y2: number, z2: number,
	x3: number, y3: number, z3: number,
	u1: number, v1: number,
	u2: number, v2: number,
	u3: number, v3: number
)
	local ux, uy, uz = x2 - x1, y2 - y1, z2 - z1
	local vx, vy, vz = x3 - x1, y3 - y1, z3 - z1
	local nx, ny, nz = norm3(uy * vz - uz * vy, uz * vx - ux * vz, ux * vy - uy * vx)

	local baseIdx = #unitVerts
	local pts = {
		{ x = x1, y = y1, z = z1, u = u1, v = v1 },
		{ x = x2, y = y2, z = z2, u = u2, v = v2 },
		{ x = x3, y = y3, z = z3, u = u3, v = v3 },
	}
	for _, c in pts do
		self.nv += 1
		local gi = self.nv
		self.px[gi] = c.x
		self.py[gi] = c.y
		self.pz[gi] = c.z
		self.nx[gi] = nx
		self.ny[gi] = ny
		self.nz[gi] = nz
		self.tu[gi] = c.u
		self.tv[gi] = c.v
		table.insert(unitVerts, gi)
	end
	table.insert(unitTris, baseIdx + 0)
	table.insert(unitTris, baseIdx + 1)
	table.insert(unitTris, baseIdx + 2)
end

-- Helper to add a smoothly shaded curved quad (explicit per-vertex normals)
local function addSmoothQuad(
	self: LootChest,
	uv: { number },
	ut: { number },
	x1: number, y1: number, z1: number, nx1: number, ny1: number, nz1: number,
	x2: number, y2: number, z2: number, nx2: number, ny2: number, nz2: number,
	x3: number, y3: number, z3: number, nx3: number, ny3: number, nz3: number,
	x4: number, y4: number, z4: number, nx4: number, ny4: number, nz4: number,
	uScale: number, vScale: number
)
	local baseIdx = #uv
	local coords = {
		{ x = x1, y = y1, z = z1, nx = nx1, ny = ny1, nz = nz1, u = 0, v = 0 },
		{ x = x2, y = y2, z = z2, nx = nx2, ny = ny2, nz = nz2, u = uScale, v = 0 },
		{ x = x3, y = y3, z = z3, nx = nx3, ny = ny3, nz = nz3, u = uScale, v = vScale },
		{ x = x4, y = y4, z = z4, nx = nx4, ny = ny4, nz = nz4, u = 0, v = vScale },
	}
	for _, c in coords do
		self.nv += 1
		local gi = self.nv
		self.px[gi] = c.x
		self.py[gi] = c.y
		self.pz[gi] = c.z
		self.nx[gi] = c.nx
		self.ny[gi] = c.ny
		self.nz[gi] = c.nz
		self.tu[gi] = c.u
		self.tv[gi] = c.v
		table.insert(uv, gi)
	end
	table.insert(ut, baseIdx + 0)
	table.insert(ut, baseIdx + 1)
	table.insert(ut, baseIdx + 2)
	table.insert(ut, baseIdx + 0)
	table.insert(ut, baseIdx + 2)
	table.insert(ut, baseIdx + 3)
end

-- Subdivided grid quad for perspective-accurate procedural wood/velvet textures
local function addSubdivQuad(
	self: LootChest,
	uv: { number },
	ut: { number },
	x1: number, y1: number, z1: number,
	x2: number, y2: number, z2: number,
	x3: number, y3: number, z3: number,
	x4: number, y4: number, z4: number,
	uScale: number, vScale: number,
	nxSub: number, nySub: number
)
	for j = 0, nySub - 1 do
		local v0 = j / nySub
		local v1 = (j + 1) / nySub
		for i = 0, nxSub - 1 do
			local u0 = i / nxSub
			local u1 = (i + 1) / nxSub
			local function bilerp(u: number, v: number): (number, number, number)
				local ax = x1 + (x2 - x1) * u
				local ay = y1 + (y2 - y1) * u
				local az = z1 + (z2 - z1) * u
				local bx = x4 + (x3 - x4) * u
				local by = y4 + (y3 - y4) * u
				local bz = z4 + (z3 - z4) * u
				return ax + (bx - ax) * v, ay + (by - ay) * v, az + (bz - az) * v
			end
			local p1x, p1y, p1z = bilerp(u0, v0)
			local p2x, p2y, p2z = bilerp(u1, v0)
			local p3x, p3y, p3z = bilerp(u1, v1)
			local p4x, p4y, p4z = bilerp(u0, v1)
			local ux, uy, uz = p2x - p1x, p2y - p1y, p2z - p1z
			local vx, vy, vz = p4x - p1x, p4y - p1y, p4z - p1z
			local nx, ny, nz = norm3(uy * vz - uz * vy, uz * vx - ux * vz, ux * vy - uy * vx)
			local baseIdx = #uv
			local pts = {
				{ x = p1x, y = p1y, z = p1z, u = u0 * uScale, v = v0 * vScale },
				{ x = p2x, y = p2y, z = p2z, u = u1 * uScale, v = v0 * vScale },
				{ x = p3x, y = p3y, z = p3z, u = u1 * uScale, v = v1 * vScale },
				{ x = p4x, y = p4y, z = p4z, u = u0 * uScale, v = v1 * vScale },
			}
			for _, c in pts do
				self.nv += 1
				local gi = self.nv
				self.px[gi], self.py[gi], self.pz[gi] = c.x, c.y, c.z
				self.nx[gi], self.ny[gi], self.nz[gi] = nx, ny, nz
				self.tu[gi], self.tv[gi] = c.u, c.v
				table.insert(uv, gi)
			end
			table.insert(ut, baseIdx + 0)
			table.insert(ut, baseIdx + 1)
			table.insert(ut, baseIdx + 2)
			table.insert(ut, baseIdx + 0)
			table.insert(ut, baseIdx + 2)
			table.insert(ut, baseIdx + 3)
		end
	end
end

-- Add a 3D box (tapered or straight) to a unit
local function addBox(
	self: LootChest,
	uv: { number },
	ut: { number },
	xMinB: number, xMaxB: number,
	xMinT: number, xMaxT: number,
	yBot: number, yTop: number,
	zMinB: number, zMaxB: number,
	zMinT: number, zMaxT: number,
	uScale: number?, vScale: number?,
	subdiv: number?
)
	local us = uScale or 1.0
	local vs = vScale or 1.0
	local sd = subdiv or 1
	-- Back (+z)
	addSubdivQuad(self, uv, ut, xMinT, yTop, zMaxT, xMaxT, yTop, zMaxT, xMaxB, yBot, zMaxB, xMinB, yBot, zMaxB, us, vs, sd, sd)
	-- Front (-z)
	addSubdivQuad(self, uv, ut, xMaxT, yTop, zMinT, xMinT, yTop, zMinT, xMinB, yBot, zMinB, xMaxB, yBot, zMinB, us, vs, sd, sd)
	-- Left (-x)
	addSubdivQuad(self, uv, ut, xMinT, yTop, zMinT, xMinT, yTop, zMaxT, xMinB, yBot, zMaxB, xMinB, yBot, zMinB, us * 0.7, vs, sd, sd)
	-- Right (+x)
	addSubdivQuad(self, uv, ut, xMaxT, yTop, zMaxT, xMaxT, yTop, zMinT, xMaxB, yBot, zMinB, xMaxB, yBot, zMaxB, us * 0.7, vs, sd, sd)
	-- Top (-y)
	addSubdivQuad(self, uv, ut, xMinT, yTop, zMinT, xMaxT, yTop, zMinT, xMaxT, yTop, zMaxT, xMinT, yTop, zMaxT, us, us * 0.7, sd, sd)
	-- Bottom (+y)
	addMeshQuad(self, uv, ut, xMinB, yBot, zMaxB, xMaxB, yBot, zMaxB, xMaxB, yBot, zMinB, xMinB, yBot, zMinB, us, us * 0.7)
end

-- Add a 3D domed rivet stud (smooth spherical normals for crisp metallic glint)
local function addRivet(self: LootChest, uv: { number }, ut: { number }, cx: number, cy: number, cz: number, r: number, nxDir: number, nyDir: number, nzDir: number)
	-- Build 4-sided raised dome along dominant normal axis
	local h = r * 0.75
	local ax, ay, az = cx + nxDir * h, cy + nyDir * h, cz + nzDir * h
	if math.abs(nzDir) > 0.5 then
		local pts = {
			{ cx - r, cy - r * 0.4, cz },
			{ cx + r * 0.4, cy - r, cz },
			{ cx + r, cy + r * 0.4, cz },
			{ cx - r * 0.4, cy + r, cz },
		}
		for i = 1, 4 do
			local p1 = pts[i]
			local p2 = pts[(i % 4) + 1]
			if nzDir < 0 then
				addMeshTri(self, uv, ut, ax, ay, az, p2[1], p2[2], p2[3], p1[1], p1[2], p1[3], 0.5, 0.5, 1, 0, 0, 1)
			else
				addMeshTri(self, uv, ut, ax, ay, az, p1[1], p1[2], p1[3], p2[1], p2[2], p2[3], 0.5, 0.5, 1, 0, 0, 1)
			end
		end
	elseif math.abs(nxDir) > 0.5 then
		local pts = {
			{ cx, cy - r, cz - r * 0.4 },
			{ cx, cy - r * 0.4, cz + r },
			{ cx, cy + r, cz + r * 0.4 },
			{ cx, cy + r * 0.4, cz - r },
		}
		for i = 1, 4 do
			local p1 = pts[i]
			local p2 = pts[(i % 4) + 1]
			if nxDir > 0 then
				addMeshTri(self, uv, ut, ax, ay, az, p2[1], p2[2], p2[3], p1[1], p1[2], p1[3], 0.5, 0.5, 1, 0, 0, 1)
			else
				addMeshTri(self, uv, ut, ax, ay, az, p1[1], p1[2], p1[3], p2[1], p2[2], p2[3], 0.5, 0.5, 1, 0, 0, 1)
			end
		end
	else
		local pts = {
			{ cx - r, cy, cz - r * 0.4 },
			{ cx + r * 0.4, cy, cz - r },
			{ cx + r, cy, cz + r * 0.4 },
			{ cx - r * 0.4, cy, cz + r },
		}
		for i = 1, 4 do
			local p1 = pts[i]
			local p2 = pts[(i % 4) + 1]
			addMeshTri(self, uv, ut, ax, ay, az, p1[1], p1[2], p1[3], p2[1], p2[2], p2[3], 0.5, 0.5, 1, 0, 0, 1)
		end
	end
end

local function finishUnit(self: LootChest, kind: number, isLid: boolean, uv: { number }, ut: { number })
	local nv = #uv
	local ntris = #ut / 3
	local cx, cy, cz = 0, 0, 0
	for _, gi in uv do
		cx += self.px[gi]
		cy += self.py[gi]
		cz += self.pz[gi]
	end
	if nv > 0 then
		cx /= nv
		cy /= nv
		cz /= nv
	end

	local vb = VertexBuffer()
	local mcuv = VertexBuffer()
	local gruv = VertexBuffer()
	for _, gi in uv do
		gruv:add(Vector.xy(self.tu[gi], self.tv[gi]))
	end

	local tb = TriangleBuffer()

	local u: Unit = {
		kind = kind,
		isLid = isLid,
		cx = cx,
		cy = cy,
		cz = cz,
		verts = uv,
		tris = ut,
		ntris = ntris,
		vb = vb,
		mcuv = mcuv,
		gruv = gruv,
		tb = tb,
		visible = true,
		depth = 0,
	}
	table.insert(self.units, u)
	table.insert(self.order, u)
end

-- Build Full 3D Treasure Chest Mesh
local function buildChestMesh(self: LootChest)
	self.nv = 0
	self.px, self.py, self.pz = {}, {}, {}
	self.nx, self.ny, self.nz = {}, {}, {}
	self.tu, self.tv = {}, {}
	self.units = {}
	self.order = {}

	-- 1. Base Chest Wood Body (3x3 subdivided tapered chest silhouette for distortion-free planks)
	do
		local uv, ut = {}, {}
		addBox(self, uv, ut, -78, 78, -88, 88, 75, 0, -52, 52, -60, 60, 1.0, 1.0, 3)
		finishUnit(self, KIND_WOOD, false, uv, ut)
	end

	-- 2. Recessed Interior Velvet Cushion Lining (visible cleanly inside collar rim when open)
	do
		local uv, ut = {}, {}
		addBox(self, uv, ut, -80, 80, -82, 82, 14, -2.5, -52, 52, -54, 54, 1.0, 1.0, 2)
		finishUnit(self, KIND_VELVET, false, uv, ut)
	end

	-- 3. Base Metal Collar Rim, Vertical Beveled Straps, Corner Brackets & Rivets
	-- Front (-Z) and Back (+Z) upper collar trim
	do
		local uv, ut = {}, {}
		addBox(self, uv, ut, -92, 92, -93, 93, 11, -1, -64.5, -58, -65, -57, 1.0, 0.25)
		finishUnit(self, KIND_METAL, false, uv, ut)
	end
	do
		local uv, ut = {}, {}
		addBox(self, uv, ut, -92, 92, -93, 93, 11, -1, 58, 64.5, 57, 65, 1.0, 0.25)
		finishUnit(self, KIND_METAL, false, uv, ut)
	end
	-- Left (-X) and Right (+X) upper collar trim
	do
		local uv, ut = {}, {}
		addBox(self, uv, ut, -93, -86, -94, -87, 11, -1, -63, 63, -64, 64, 1.0, 0.25)
		finishUnit(self, KIND_METAL, false, uv, ut)
	end
	do
		local uv, ut = {}, {}
		addBox(self, uv, ut, 86, 93, 87, 94, 11, -1, -63, 63, -64, 64, 1.0, 0.25)
		finishUnit(self, KIND_METAL, false, uv, ut)
	end

	-- Sleek low-profile corner armor L-plates hugging lower corners (y=62..76.5)
	for _, sx in { -1, 1 } do
		for _, sz in { -1, 1 } do
			local uv, ut = {}, {}
			-- Front/Back wing of L-plate (wide in X, thin in Z)
			local fx0B, fx1B = if sx < 0 then -80.0 else 64.0, if sx < 0 then -64.0 else 80.0
			local fx0T, fx1T = if sx < 0 then -81.8 else 65.5, if sx < 0 then -65.5 else 81.8
			local fz0B, fz1B = if sz < 0 then -54.0 else 50.0, if sz < 0 then -50.0 else 54.0
			local fz0T, fz1T = if sz < 0 then -55.8 else 51.5, if sz < 0 then -51.5 else 55.8
			addBox(self, uv, ut, fx0B, fx1B, fx0T, fx1T, 76.5, 62, fz0B, fz1B, fz0T, fz1T, 0.35, 0.35)
			-- Side wing of L-plate (thin in X, wide in Z)
			local sx0B, sx1B = if sx < 0 then -80.0 else 76.0, if sx < 0 then -76.0 else 80.0
			local sx0T, sx1T = if sx < 0 then -81.8 else 77.5, if sx < 0 then -77.5 else 81.8
			local sz0B, sz1B = if sz < 0 then -54.0 else 38.0, if sz < 0 then -38.0 else 54.0
			local sz0T, sz1T = if sz < 0 then -55.8 else 39.5, if sz < 0 then -39.5 else 55.8
			addBox(self, uv, ut, sx0B, sx1B, sx0T, sx1T, 76.5, 62, sz0B, sz1B, sz0T, sz1T, 0.35, 0.35)
			finishUnit(self, KIND_METAL, false, uv, ut)
		end
	end

	-- Front vertical straps (-Z) with 2x2 subdiv + domed rivets
	for _, sx in { -48.0, 48.0 } do
		local uv, ut = {}, {}
		addBox(self, uv, ut, sx - 7.5, sx + 7.5, sx - 8.5, sx + 8.5, 76, 10, -56.5, -50, -64.5, -57.5, 0.3, 1.0, 2)
		addRivet(self, uv, ut, sx, 22.0, -63.6, 3.6, 0, 0, -1)
		addRivet(self, uv, ut, sx, 46.0, -60.8, 3.6, 0, 0, -1)
		addRivet(self, uv, ut, sx, 67.0, -58.1, 3.6, 0, 0, -1)
		finishUnit(self, KIND_METAL, false, uv, ut)
	end
	-- Back vertical straps (+Z)
	for _, sx in { -48.0, 48.0 } do
		local uv, ut = {}, {}
		addBox(self, uv, ut, sx - 7.5, sx + 7.5, sx - 8.5, sx + 8.5, 76, 10, 50, 56.5, 57.5, 64.5, 0.3, 1.0, 2)
		addRivet(self, uv, ut, sx, 22.0, 63.6, 3.6, 0, 0, 1)
		addRivet(self, uv, ut, sx, 67.0, 58.1, 3.6, 0, 0, 1)
		finishUnit(self, KIND_METAL, false, uv, ut)
	end
	-- Side vertical center straps (-X and +X faces)
	do
		local uv, ut = {}, {}
		addBox(self, uv, ut, -82, -77, -91, -85, 76, 10, -8, 8, -8, 8, 0.3, 1.0)
		addRivet(self, uv, ut, -87.0, 38.0, 0, 3.2, -1, 0, 0)
		finishUnit(self, KIND_METAL, false, uv, ut)
	end
	do
		local uv, ut = {}, {}
		addBox(self, uv, ut, 77, 82, 85, 91, 76, 10, -8, 8, -8, 8, 0.3, 1.0)
		addRivet(self, uv, ut, 87.0, 38.0, 0, 3.2, 1, 0, 0)
		finishUnit(self, KIND_METAL, false, uv, ut)
	end

	-- Front metallic lock escutcheon plate (stepped shield frame on -Z front face)
	do
		local uv, ut = {}, {}
		addBox(self, uv, ut, -20, 20, -23, 23, 32, -2, -67.5, -58, -68.5, -58, 0.5, 0.5)
		addBox(self, uv, ut, -15, 15, -17, 17, 27, 2, -70.5, -67, -71.0, -67, 0.4, 0.4)
		addRivet(self, uv, ut, -16.5, 4.0, -68.8, 2.3, 0, 0, -1)
		addRivet(self, uv, ut, 16.5, 4.0, -68.8, 2.3, 0, 0, -1)
		addRivet(self, uv, ut, -14.5, 26.0, -68.2, 2.3, 0, 0, -1)
		addRivet(self, uv, ut, 14.5, 26.0, -68.2, 2.3, 0, 0, -1)
		finishUnit(self, KIND_METAL, false, uv, ut)
	end

	-- 4. Multi-Faceted 8-Cut 3D Rarity Crystal Gem inside Lock Plate (-Z face)
	do
		local uv, ut = {}, {}
		local gx, gy, gz = 0.0, 14.5, -70.8
		local rx, ry = 10.5, 12.5
		local tx, ty, tz = 5.0, 6.2, -76.5
		local N_GEM = 8
		for i = 0, N_GEM - 1 do
			local a0 = (i / N_GEM) * math.pi * 2
			local a1 = ((i + 1) / N_GEM) * math.pi * 2
			local x0, y0 = gx + math.cos(a0) * rx, gy + math.sin(a0) * ry
			local x1, y1 = gx + math.cos(a1) * rx, gy + math.sin(a1) * ry
			local ix0, iy0 = gx + math.cos(a0) * tx, gy + math.sin(a0) * ty
			local ix1, iy1 = gx + math.cos(a1) * tx, gy + math.sin(a1) * ty
			-- Beveled crown facet
			addMeshQuad(self, uv, ut, x1, y1, gz, x0, y0, gz, ix0, iy0, tz, ix1, iy1, tz, 1, 1)
			-- Center flat table facet
			addMeshTri(self, uv, ut, gx, gy, tz, ix1, iy1, tz, ix0, iy0, tz, 0.5, 0.5, 1, 0, 0, 1)
		end
		finishUnit(self, KIND_GEM, false, uv, ut)
	end

	-- 5. Hinged 3D Barrel-Vaulted Lid (Smooth Wood Arch, 14 segments + true side end-caps)
	do
		local uv, ut = {}, {}
		local N_ARCH = 14
		local hw = 88.0
		local hd = 60.0
		local archH = 44.0
		for i = 0, N_ARCH - 1 do
			local a0 = (i / N_ARCH) * math.pi
			local a1 = ((i + 1) / N_ARCH) * math.pi
			local z0 = -math.cos(a0) * hd
			local y0 = -math.sin(a0) * archH
			local z1 = -math.cos(a1) * hd
			local y1 = -math.sin(a1) * archH
			local _, ny0, nz0 = norm3(0, -math.sin(a0) * hd, -math.cos(a0) * archH)
			local _, ny1, nz1 = norm3(0, -math.sin(a1) * hd, -math.cos(a1) * archH)

			-- Smoothly shaded curved arch surface
			addSmoothQuad(
				self, uv, ut,
				-hw, y0, z0, 0, ny0, nz0,
				hw, y0, z0, 0, ny0, nz0,
				hw, y1, z1, 0, ny1, nz1,
				-hw, y1, z1, 0, ny1, nz1,
				1.5, 0.25
			)
			-- Left (-X) & Right (+X) arched end-caps with true triangles & exact normals
			addMeshTri(self, uv, ut, -hw, 0, 0, -hw, y0, z0, -hw, y1, z1, 0.5, 0.5, 0, 0.5, 1, 0)
			addMeshTri(self, uv, ut, hw, 0, 0, hw, y1, z1, hw, y0, z0, 0.5, 0.5, 1, 0, 0, 0.5)
		end
		-- Underside flat lid bottom (visible when open!)
		addMeshQuad(self, uv, ut, -hw, 0, hd, hw, 0, hd, hw, 0, -hd, -hw, 0, -hd, 1, 1)
		finishUnit(self, KIND_WOOD, true, uv, ut)
	end

	-- 6. Solid 3D Lid Metallic Vault Bands (individual Units for accurate depth sort)
	do
		local N_ARCH = 14
		local hdIn, hdOut = 60.0, 63.5
		local hIn, hOut = 44.0, 47.2
		for _, sx in { -48.0, 48.0, -88.5, 88.5 } do
			local uv, ut = {}, {}
			local sw = if math.abs(sx) > 80 then 4.5 else 7.8
			for i = 0, N_ARCH - 1 do
				local a0 = (i / N_ARCH) * math.pi
				local a1 = ((i + 1) / N_ARCH) * math.pi
				local z0, y0 = -math.cos(a0) * hdOut, -math.sin(a0) * hOut
				local z1, y1 = -math.cos(a1) * hdOut, -math.sin(a1) * hOut
				local iz0, iy0 = -math.cos(a0) * hdIn, -math.sin(a0) * hIn
				local iz1, iy1 = -math.cos(a1) * hdIn, -math.sin(a1) * hIn
				local _, ny0, nz0 = norm3(0, -math.sin(a0) * hdOut, -math.cos(a0) * hOut)
				local _, ny1, nz1 = norm3(0, -math.sin(a1) * hdOut, -math.cos(a1) * hOut)
				-- Outer smooth band surface
				addSmoothQuad(
					self, uv, ut,
					sx - sw, y0, z0, 0, ny0, nz0,
					sx + sw, y0, z0, 0, ny0, nz0,
					sx + sw, y1, z1, 0, ny1, nz1,
					sx - sw, y1, z1, 0, ny1, nz1,
					0.4, 0.25
				)
				-- Band side thickness walls (-X and +X) so straps look solid forged metal
				addMeshQuad(self, uv, ut, sx - sw, iy0, iz0, sx - sw, y0, z0, sx - sw, y1, z1, sx - sw, iy1, iz1, 0.2, 0.25)
				addMeshQuad(self, uv, ut, sx + sw, y0, z0, sx + sw, iy0, iz0, sx + sw, iy1, iz1, sx + sw, y1, z1, 0.2, 0.25)
			end
			-- Studded rivets along top bands
			if math.abs(sx) < 80 then
				for _, ang in { 0.45, 1.15, 2.0, 2.68 } do
					local ry = -math.sin(ang) * hOut
					local rz = -math.cos(ang) * hdOut
					local _, rny, rnz = norm3(0, -math.sin(ang) * hdOut, -math.cos(ang) * hOut)
					addRivet(self, uv, ut, sx, ry, rz, 2.6, 0, rny, rnz)
				end
			end
			finishUnit(self, KIND_METAL, true, uv, ut)
		end
	end

	-- Front lid lip trim & upper hasp latch (-Z face)
	do
		local uv, ut = {}, {}
		addBox(self, uv, ut, -92.5, 92.5, -92.5, 92.5, 0.5, -7.5, -64.5, -57, -64.5, -57, 1.0, 0.2)
		finishUnit(self, KIND_METAL, true, uv, ut)
	end
	do
		local uv, ut = {}, {}
		addBox(self, uv, ut, -12, 12, -14, 14, 3, -12, -68, -61, -67.5, -61, 0.3, 0.3)
		finishUnit(self, KIND_METAL, true, uv, ut)
	end

	-- Allocate working arrays
	for i = 1, self.nv do
		self.tx[i], self.ty[i], self.tz[i] = 0, 0, 0
		self.sp[i] = Vector.xy(0, 0)
		self.mc[i] = Vector.xy(0.5, 0.5)
	end
end

local function updateMaterials(self: LootChest, pal: RarityPalette)
	local preset = math.floor(clamp(self.materialPreset, 0, 2) + 0.5)
	local key = string.format('%d_%d', preset, pal.primary)
	if key == self.lastMatKey then
		return
	end
	self.lastMatKey = key

	if preset == 0 then
		-- Royal Mahogany & Forged Gold
		self.imgWood = bakeMatcap(self, 0xFF5A2512, 0.08, 0.24, 0.14, 0.18, 0.0)
		self.imgMetal = bakeMatcap(self, 0xFFC48822, 0.88, 0.35, 0.72, 0.32, 0.0)
		self.imgVelvet = bakeMatcap(self, 0xFF4A0E1B, 0.0, 0.08, 0.0, 0.25, 0.0)
	elseif preset == 1 then
		-- Volcanic Obsidian & Antique Brass
		self.imgWood = bakeMatcap(self, 0xFF202531, 0.22, 0.45, 0.50, 0.28, 0.0)
		self.imgMetal = bakeMatcap(self, 0xFFB07C38, 0.86, 0.38, 0.75, 0.32, 0.0)
		self.imgVelvet = bakeMatcap(self, 0xFF1D1138, 0.0, 0.08, 0.0, 0.25, 0.0)
	else
		-- Aerospace Titanium & Cyber
		self.imgWood = bakeMatcap(self, 0xFF3E4A5C, 0.65, 0.42, 0.65, 0.32, 0.0)
		self.imgMetal = bakeMatcap(self, 0xFFCDD8E8, 0.92, 0.45, 0.95, 0.38, 0.02)
		self.imgVelvet = bakeMatcap(self, 0xFF0B1426, 0.0, 0.10, 0.0, 0.25, 0.0)
	end

	-- Glowing Rarity Crystal Gem (saturated gem body + crisp facet glints)
	self.imgGem = bakeMatcap(self, pal.primary, 0.18, 0.55, 1.2, 0.55, 0.14)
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
		local spd = 150 + ((i * 53) % 240)
		local col = if (i % 3 == 0) then 0xFFFFFFFF elseif (i % 2 == 0) then pal.secondary else pal.primary
		table.insert(self.particles, {
			x = cx,
			y = cy - 20,
			vx = math.cos(angle) * spd,
			vy = math.sin(angle) * spd - 90,
			size = 4.5 + (i % 5) * 1.8,
			life = 0,
			maxLife = 0.8 + ((i * 17) % 60) * 0.01,
			kind = i % 2,
			color = col,
		})
	end
	self.shockRadius = 20
	self.shockAlpha = 1.0
end

function init(self: LootChest, context: Context): boolean
	self.font = context:font('Inter')
	self.maps = buildMaps()
	self.pixels = buffer.create(MC * MC * 4)
	self.texPix = buffer.create(TEX_SZ * TEX_SZ * 4)
	self.clampS = ImageSampler('clamp', 'clamp', 'bilinear')
	self.repeatS = ImageSampler('repeat', 'repeat', 'bilinear')

	bakeSurfaceTextures(self)
	buildChestMesh(self)
	updateMaterials(self, getPalette(self))
	return true
end

function update(self: LootChest)
	self.hasLocalOverride = false
end

function advance(self: LootChest, seconds: number): boolean
	local dt = math.min(seconds, 0.05)
	self.time += dt

	local pal = getPalette(self)
	updateMaterials(self, pal)

	local targetOpen = if self.hasLocalOverride then self.localOpen else self.isOpen
	local targetFlip = if self.hasLocalOverride then self.localFlipped else self.isFlipped

	if self.autoDemo and not self.hasLocalOverride then
		local cycle = self.time % 8.5
		targetOpen = cycle >= 1.2 and cycle < 7.6
		targetFlip = cycle >= 2.8 and cycle < 7.6
	end

	if targetOpen and not self.wasOpen then
		self.openTimer = 0
		self.wasOpen = true
	elseif not targetOpen and self.wasOpen then
		self.wasOpen = false
		self.openTimer = 0
	end

	-- Orbit inertia & subtle idle sway
	if not self.isDragging then
		self.yaw += self.velYaw * dt
		self.pitch = clamp(self.pitch + self.velPitch * dt, -0.18, 0.72)
		self.velYaw *= math.exp(-dt * 5.0)
		self.velPitch *= math.exp(-dt * 5.0)
		if math.abs(self.velYaw) < 0.01 then
			-- Gentle idle showcase oscillation around hero 3/4 view
			local targetYaw = 0.44 + math.sin(self.time * 0.45) * 0.22
			self.yaw += (targetYaw - self.yaw) * (1 - math.exp(-dt * 1.2))
		end
	end

	-- Smooth pointer tilt for holographic card
	local ptrEase = 1 - math.exp(-dt * 10)
	self.tiltX += (clamp(self.pointerX, -1, 1) - self.tiltX) * ptrEase
	self.tiltY += (clamp(self.pointerY, -1, 1) - self.tiltY) * ptrEase

	if self.wasOpen then
		self.openTimer += dt
		if self.openTimer < 0.55 then
			local p = self.openTimer / 0.55
			local amp = 4.0 + p * 12.0
			self.shakeX = math.sin(self.time * 58.0) * amp
			self.shakeY = math.cos(self.time * 47.0) * (amp * 0.4)
			self.shakeRot = math.sin(self.time * 42.0) * (0.03 + p * 0.06)
			self.lidAngle = p * 0.12
		else
			if self.openTimer - dt < 0.55 then
				spawnBurst(self, 500, 490, pal)
				self.lidVel = 10.5
			end
			self.shakeX *= math.exp(-dt * 14)
			self.shakeY *= math.exp(-dt * 14)
			self.shakeRot *= math.exp(-dt * 14)

			local spring = (1.75 - self.lidAngle) * 48.0
			self.lidVel = (self.lidVel + spring * dt) * math.exp(-dt * 7.0)
			self.lidAngle += self.lidVel * dt

			self.cardRise += (1.0 - self.cardRise) * (1 - math.exp(-dt * 6.5))
		end
	else
		self.shakeX = 0
		self.shakeY = math.sin(self.time * 2.2) * 5.0
		self.shakeRot = 0
		self.lidAngle += (0.0 - self.lidAngle) * (1 - math.exp(-dt * 10))
		self.cardRise += (0.0 - self.cardRise) * (1 - math.exp(-dt * 12))
	end

	local desiredFlip = if (targetFlip and self.cardRise > 0.35) then 0.0 else math.pi
	self.flipAngle += (desiredFlip - self.flipAngle) * (1 - math.exp(-dt * 9.0))

	if self.shockAlpha > 0.005 then
		self.shockRadius += dt * 520.0
		self.shockAlpha *= math.exp(-dt * 4.5)
	else
		self.shockAlpha = 0
	end

	local alive: { Particle } = {}
	for _, pt in self.particles do
		pt.life += dt
		if pt.life < pt.maxLife then
			pt.vy += 320.0 * dt
			pt.vx *= math.exp(-dt * 1.8)
			pt.x += pt.vx * dt
			pt.y += pt.vy * dt
			table.insert(alive, pt)
		end
	end
	self.particles = alive

	-- Transform 3D vertices into screen space & update VertexBuffers
	local cx, cy = 500.0 + self.shakeX, 525.0 + self.shakeY
	local scale = 1.85
	local focal = 780.0

	local cyaw, syaw = math.cos(self.yaw), math.sin(self.yaw)
	local cpitch, spitch = math.cos(self.pitch), math.sin(self.pitch)
	local clid, slid = math.cos(-self.lidAngle), math.sin(-self.lidAngle)
	local hingeZ = 60.0

	-- Transform all vertices
	for _, u in self.units do
		local isLid = u.isLid
		for _, gi in u.verts do
			local vx = self.px[gi]
			local vy = self.py[gi]
			local vz = self.pz[gi]
			local vnx = self.nx[gi]
			local vny = self.ny[gi]
			local vnz = self.nz[gi]

			-- Rotate hinged lid around back edge (y=0, z=hingeZ)
			if isLid then
				local dz = vz - hingeZ
				local ry = vy * clid - dz * slid
				local rz = vy * slid + dz * clid
				vy = ry
				vz = rz + hingeZ

				local rny = vny * clid - vnz * slid
				local rnz = vny * slid + vnz * clid
				vny = rny
				vnz = rnz
			end

			-- Yaw around Y
			local x1 = vx * cyaw + vz * syaw
			local z1 = -vx * syaw + vz * cyaw
			local nx1 = vnx * cyaw + vnz * syaw
			local nz1 = -vnx * syaw + vnz * cyaw

			-- Pitch around X
			local y2 = vy * cpitch - z1 * spitch
			local z2 = vy * spitch + z1 * cpitch
			local ny2 = vny * cpitch - nz1 * spitch
			local _nz2 = vny * spitch + nz1 * spitch

			local persp = focal / (focal + z2 * scale)
			self.tx[gi] = x1
			self.ty[gi] = y2
			self.tz[gi] = z2
			self.sp[gi] = Vector.xy(cx + x1 * scale * persp, cy + y2 * scale * persp)
			self.mc[gi] = Vector.xy(0.5 + nx1 * MC_R, 0.5 + ny2 * MC_R)
		end

		-- Sort triangles back-to-front per unit
		u.vb:reset()
		u.mcuv:reset()
		for _, gi in u.verts do
			u.vb:add(self.sp[gi])
			u.mcuv:add(self.mc[gi])
		end

		type TriSort = { idx: number, z: number }
		local zSum = 0.0
		local triOrder: { TriSort } = {}
		for t = 1, u.ntris do
			local i0 = u.tris[(t - 1) * 3 + 1]
			local i1 = u.tris[(t - 1) * 3 + 2]
			local i2 = u.tris[(t - 1) * 3 + 3]
			local g0 = u.verts[i0 + 1]
			local g1 = u.verts[i1 + 1]
			local g2 = u.verts[i2 + 1]
			local s0, s1, s2 = self.sp[g0], self.sp[g1], self.sp[g2]
			-- 2D screen-space back-face culling (front-facing triangles have negative cross product)
			local cross = (s1.x - s0.x) * (s2.y - s0.y) - (s1.y - s0.y) * (s2.x - s0.x)
			if cross < 0 then
				local tzAvg = (self.tz[g0] + self.tz[g1] + self.tz[g2]) / 3.0
				zSum += tzAvg
				table.insert(triOrder, { idx = t, z = tzAvg })
			end
		end
		u.visible = #triOrder > 0
		u.depth = if #triOrder > 0 then zSum / #triOrder else 9999

		table.sort(triOrder, function(a: TriSort, b: TriSort): boolean
			return a.z > b.z
		end)

		u.tb:reset()
		for _, item in triOrder do
			local base = (item.idx - 1) * 3
			u.tb:add(u.tris[base + 1], u.tris[base + 2], u.tris[base + 3])
		end
	end

	-- Painter's sort across units (furthest first)
	table.sort(self.order, function(a: Unit, b: Unit): boolean
		return a.depth > b.depth
	end)

	return true
end

-- Procedural Rarity Artifact Emblem inside Reward Card
local function drawArtifactEmblem(renderer: Renderer, cx: number, cy: number, rarityIdx: number, pal: RarityPalette, t: number)
	local halo = circlePath(cx, cy, 56.0, 32)
	renderer:drawPath(halo, Paint.with({ style = 'fill', color = withAlpha(pal.primary, 0.16) }))
	renderer:drawPath(halo, Paint.with({ style = 'stroke', thickness = 1.4, color = withAlpha(pal.secondary, 0.45) }))

	local bob = math.sin(t * 3.0) * 3.5
	renderer:save()
	renderer:transform(Mat2D.withTranslation(cx, cy + bob))

	if rarityIdx == 0 then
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
		local hex = circlePath(0, 0, 28.0, 6)
		renderer:drawPath(hex, Paint.with({ style = 'fill', color = pal.primary }))
		renderer:drawPath(hex, Paint.with({ style = 'stroke', thickness = 2.5, color = 0xFFFFFFFF }))
		local core = circlePath(0, 0, 12.0, 16)
		renderer:drawPath(core, Paint.with({ style = 'fill', color = 0xFFFFFFFF }))
	elseif rarityIdx == 2 then
		local cry = Path.new()
		cry:moveTo(Vector.xy(0, -40))
		cry:lineTo(Vector.xy(22, -6))
		cry:lineTo(Vector.xy(0, 38))
		cry:lineTo(Vector.xy(-22, -6))
		cry:close()
		renderer:drawPath(cry, Paint.with({ style = 'fill', color = pal.primary }))
		renderer:drawPath(cry, Paint.with({ style = 'stroke', thickness = 2.2, color = 0xFFFFFFFF }))
	elseif rarityIdx == 3 then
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
		-- Left wing (clockwise winding)
		local wingL = Path.new()
		wingL:moveTo(Vector.xy(-14, -4))
		wingL:lineTo(Vector.xy(-16, 8))
		wingL:lineTo(Vector.xy(-34, 4))
		wingL:lineTo(Vector.xy(-42, -26))
		wingL:close()
		renderer:drawPath(wingL, Paint.with({ style = 'fill', color = withAlpha(pal.primary, 0.85) }))
		-- Right wing (clockwise winding)
		local wingR = Path.new()
		wingR:moveTo(Vector.xy(14, -4))
		wingR:lineTo(Vector.xy(42, -26))
		wingR:lineTo(Vector.xy(34, 4))
		wingR:lineTo(Vector.xy(16, 8))
		wingR:close()
		renderer:drawPath(wingR, Paint.with({ style = 'fill', color = withAlpha(pal.primary, 0.85) }))
	end

	renderer:restore()
end

local function drawRewardCard(self: LootChest, renderer: Renderer, cx: number, cy: number, pal: RarityPalette)
	if self.cardRise < 0.02 then
		return
	end

	local riseEase = 1 - math.pow(1 - self.cardRise, 3)
	local cardX = cx + self.tiltX * 14.0
	local cardY = (cy + 105.0) - riseEase * 245.0 + self.tiltY * 8.0
	local cardScale = 0.25 + riseEase * 0.75

	local cosFlip = math.cos(self.flipAngle)
	local isFront = cosFlip >= 0
	local scaleX = math.max(0.04, math.abs(cosFlip)) * cardScale

	local cw, ch = 260.0, 360.0
	local hw, hh = cw * 0.5, ch * 0.5

	renderer:save()
	renderer:transform(Mat2D.withTranslation(cardX, cardY))
	renderer:transform(Mat2D.withRotation(self.tiltX * 0.045))
	renderer:transform(Mat2D.withScale(scaleX, cardScale))

	local glowCard = roundedRectPath(-hw - 8, -hh - 8, cw + 16, ch + 16, 22)
	renderer:drawPath(glowCard, Paint.with({ style = 'fill', color = withAlpha(pal.primary, 0.22 * riseEase) }))

	local base = roundedRectPath(-hw, -hh, cw, ch, 18)
	renderer:drawPath(base, Paint.with({ style = 'fill', color = 0xFF0E121D }))
	renderer:drawPath(base, Paint.with({ style = 'stroke', thickness = 3.0, color = pal.primary }))

	local innerBorder = roundedRectPath(-hw + 10, -hh + 10, cw - 20, ch - 20, 12)
	renderer:drawPath(innerBorder, Paint.with({ style = 'stroke', thickness = 1.0, color = withAlpha(pal.secondary, 0.35) }))

	if isFront then
		local sheenOffset = self.tiltX * 90.0 + math.sin(self.time * 1.6) * 35.0
		local sheen = quadPath(
			clamp(-hw + 20 + sheenOffset, -hw + 12, hw - 12), -hh + 12,
			clamp(-hw + 75 + sheenOffset, -hw + 12, hw - 12), -hh + 12,
			clamp(-hw - 25 + sheenOffset, -hw + 12, hw - 12), hh - 12,
			clamp(-hw - 80 + sheenOffset, -hw + 12, hw - 12), hh - 12
		)
		renderer:drawPath(sheen, Paint.with({ style = 'fill', color = withAlpha(0xFFFFFFFF, 0.08) }))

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

		local rIdx = math.floor(clamp(self.rarity, 0, 4) + 0.5)
		drawArtifactEmblem(renderer, 0, -25, rIdx, pal, self.time)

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
	local cs = self.clampS
	local rs = self.repeatS
	if cs == nil or rs == nil then
		return
	end

	local cx, cy = 500.0, 400.0
	local pal = getPalette(self)

	-- 1. Floor Shadow & Ambient Rarity Glow
	local chestY = 525.0 + self.shakeY
	local shOuter = circlePath(cx, 0, 210.0, 32)
	local shInner = circlePath(cx, 0, 145.0, 32)
	renderer:save()
	renderer:transform(Mat2D.withScaleAndTranslation(1.0, 0.27, 0, chestY + 138.0))
	renderer:drawPath(shOuter, Paint.with({ style = 'fill', color = 0x55000000 }))
	renderer:drawPath(shInner, Paint.with({ style = 'fill', color = 0x99000000 }))
	renderer:restore()

	local auraPulse = 0.65 + 0.35 * math.sin(self.time * 3.0)
	local auraR = if self.wasOpen then 285.0 else (200.0 + auraPulse * 16.0)
	local aura = circlePath(cx + self.shakeX, chestY - 20.0, auraR, 36)
	renderer:drawPath(aura, Paint.with({ style = 'fill', color = withAlpha(pal.primary, if self.wasOpen then 0.18 else 0.08 * auraPulse) }))

	-- 2. Spinning God-Rays on Open
	if self.lidAngle > 0.2 then
		local rayStrength = clamp((self.lidAngle - 0.2) / 1.4, 0, 1) * (1.0 - self.cardRise * 0.35)
		local nRays = 10
		for i = 0, nRays - 1 do
			local a = (i / nRays) * math.pi * 2 + self.time * 0.35
			local rLen = 380.0
			local ray = Path.new()
			ray:moveTo(Vector.xy(cx, chestY - 35.0))
			ray:lineTo(Vector.xy(cx + math.cos(a - 0.13) * rLen, chestY - 35.0 + math.sin(a - 0.13) * rLen))
			ray:lineTo(Vector.xy(cx + math.cos(a + 0.13) * rLen, chestY - 35.0 + math.sin(a + 0.13) * rLen))
			ray:close()
			renderer:drawPath(ray, Paint.with({ style = 'fill', color = withAlpha(pal.secondary, 0.09 * rayStrength) }))
		end
	end

	-- 3. Shockwave Ring
	if self.shockAlpha > 0.01 then
		local sw = circlePath(cx, chestY - 20.0, self.shockRadius, 48)
		renderer:drawPath(sw, Paint.with({ style = 'stroke', thickness = 4.0, color = withAlpha(pal.secondary, self.shockAlpha) }))
	end

	-- 4. True 3D Shaded & Textured Treasure Chest Mesh
	for _, u in self.order do
		if not u.visible or (u.kind == KIND_VELVET and self.lidAngle <= 0.03) then
			continue
		end
		local img: Image? = nil
		if u.kind == KIND_WOOD then
			img = self.imgWood
		elseif u.kind == KIND_METAL then
			img = self.imgMetal
		elseif u.kind == KIND_VELVET then
			img = self.imgVelvet
		else
			img = self.imgGem
		end

		if img ~= nil then
			renderer:drawImageMesh(img, cs, u.vb, u.mcuv, u.tb, 'srcOver', 1.0)
		end

		-- Procedural Surface Grain Overlay (Wood planks or Brushed Metal)
		if u.kind == KIND_WOOD and self.texWood ~= nil then
			renderer:drawImageMesh(self.texWood, rs, u.vb, u.gruv, u.tb, 'overlay', 0.42)
		elseif u.kind == KIND_METAL and self.texMetal ~= nil then
			renderer:drawImageMesh(self.texMetal, rs, u.vb, u.gruv, u.tb, 'overlay', 0.30)
		end
	end

	-- 5. Physics Burst Particles
	for _, pt in self.particles do
		local fade = 1.0 - clamp(pt.life / pt.maxLife, 0, 1)
		local pPath = circlePath(pt.x, pt.y, pt.size * fade, if pt.kind == 1 then 4 else 10)
		renderer:drawPath(pPath, Paint.with({ style = 'fill', color = withAlpha(pt.color, fade) }))
	end

	-- 6. 3D-Flipping Holographic Reward Card
	drawRewardCard(self, renderer, cx, cy, pal)
end

-- Interactive 3D Drag-to-Orbit + Click-to-Open
function pointerDown(self: LootChest, event: PointerEvent)
	self.isDragging = true
	self.dragDist = 0
	self.lastPtrX = event.position.x
	self.lastPtrY = event.position.y
	self.velYaw = 0
	self.velPitch = 0
	event:hit()
end

function pointerMove(self: LootChest, event: PointerEvent)
	local px, py = event.position.x, event.position.y
	self.tiltX = clamp((px - 500.0) / 350.0, -1, 1)
	self.tiltY = clamp((py - 400.0) / 300.0, -1, 1)

	if self.isDragging then
		local dx = px - self.lastPtrX
		local dy = py - self.lastPtrY
		self.dragDist += math.abs(dx) + math.abs(dy)
		self.lastPtrX = px
		self.lastPtrY = py
		self.yaw += dx * 0.008
		self.pitch = clamp(self.pitch + dy * 0.006, -0.18, 0.72)
		self.velYaw = dx * 0.22
		self.velPitch = dy * 0.16
		event:hit()
	end
end

function pointerUp(self: LootChest, event: PointerEvent)
	if self.isDragging then
		self.isDragging = false
		-- If it was a tap/click (not an orbit drag), toggle Open / Flip / Reset!
		if self.dragDist < 8.0 then
			self.hasLocalOverride = true
			if not self.localOpen then
				self.localOpen = true
				self.localFlipped = false
			elseif event.position.y < 430 and math.abs(event.position.x - 500) < 160 then
				self.localFlipped = not self.localFlipped
			else
				self.localOpen = false
				self.localFlipped = false
			end
		end
		event:hit()
	end
end

function pointerExit(self: LootChest, _event: PointerEvent)
	self.isDragging = false
	self.tiltX = 0
	self.tiltY = 0
end

return function(): Node<LootChest>
	return {
		rarity = 4,
		materialPreset = 0,
		isOpen = false,
		isFlipped = false,
		rewardName = 'ASTRAL BLADE',
		rewardStat = '+420 ATK  •  CRIT +18%',
		pointerX = 0,
		pointerY = 0,
		autoDemo = true,

		yaw = 0.44,
		pitch = 0.28,
		velYaw = 0,
		velPitch = 0,
		isDragging = false,
		dragDist = 0,
		lastPtrX = 0,
		lastPtrY = 0,

		time = 0,
		openTimer = 0,
		wasOpen = false,
		lidAngle = 0,
		lidVel = 0,
		shakeX = 0,
		shakeY = 0,
		shakeRot = 0,
		cardRise = 0,
		flipAngle = math.pi,
		shockRadius = 0,
		shockAlpha = 0,
		tiltX = 0,
		tiltY = 0,
		localOpen = false,
		localFlipped = false,
		hasLocalOverride = false,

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
		pixels = nil,
		texPix = nil,
		clampS = nil,
		repeatS = nil,
		imgWood = nil,
		imgMetal = nil,
		imgVelvet = nil,
		imgGem = nil,
		texWood = nil,
		texMetal = nil,
		lastMatKey = '',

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
