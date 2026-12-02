// Hero Select: background, floor, the textured skinned character, and the
// magic VFX. The uniform block is laid out by main.luau (304 bytes).

struct U {
    viewProj: mat4x4f,
    cam: vec4f,      // xyz camera position, w time (s)
    mainA: vec4f,    // current skin: main colour (tops, rims, pedestal)
    accA: vec4f,     // current skin: accent colour (bottoms, shoes)
    fxA: vec4f,      // current skin: x emissive, y iridescent, z hologram (locked), w recolour 0..1
    mainB: vec4f,    // previous skin (shown above the swap line)
    accB: vec4f,
    fxB: vec4f,
    swap: vec4f,     // x swap line height, y swap active, z burst age (s, <0 none), w power
    res: vec4f,      // xy resolution (px), z mode, w selection pulse
    camRight: vec4f,
    camUp: vec4f,
    handL: vec4f,    // xyz left hand (world), w orb size
    handR: vec4f,    // xyz right hand (world), w orb size
    magic: vec4f,    // x charge 0..1, y impact age (s, <0 none), z rune circle 0..1, w time since cast
    vfxCol: vec4f,   // rgb spell colour
};

const PALETTE = 160;

@group(0) @binding(0) var<uniform> u: U;
@group(0) @binding(1) var<uniform> palette: array<mat4x4f, PALETTE>;
@group(0) @binding(2) var samp: sampler;
@group(0) @binding(3) var texBody: texture_2d<f32>;
@group(0) @binding(4) var texTop: texture_2d<f32>;
@group(0) @binding(5) var texBottom: texture_2d<f32>;
@group(0) @binding(6) var texShoes: texture_2d<f32>;
@group(0) @binding(7) var texHair: texture_2d<f32>;

// Material numbers (set per vertex by main.luau)
const M_BODY = 0u;
const M_TOP = 1u;
const M_BOTTOM = 2u;
const M_SHOES = 3u;
const M_HAIR = 4u;
const M_PEDESTAL = 5u;

const KEY_DIR = vec3f(-0.45, 0.85, 0.55);
const RIM_DIR = vec3f(0.55, 0.35, -0.8);
const PEDESTAL_TOP = 0.075;

fn hash11(n: f32) -> f32 {
    return fract(sin(n * 127.1) * 43758.5453);
}

fn hash21(p: vec2f) -> f32 {
    return fract(sin(dot(p, vec2f(127.1, 311.7))) * 43758.5453);
}

fn hue(h: f32) -> vec3f {
    return clamp(abs(fract(h + vec3f(0.0, 2.0 / 3.0, 1.0 / 3.0)) * 6.0 - 3.0) - 1.0, vec3f(0.0), vec3f(1.0));
}

fn luma(c: vec3f) -> f32 {
    return dot(c, vec3f(0.299, 0.587, 0.114));
}

// ---------------------------------------------------------------------------
// Character + pedestal
// ---------------------------------------------------------------------------

struct VIn {
    @location(0) pos: vec3f,
    @location(1) nrm: vec3f,
    @location(2) joints: vec4<u32>,
    @location(3) weights: vec4f,
    @location(4) material: f32,
    @location(5) uv: vec2f,
};

struct VOut {
    @builtin(position) clip: vec4f,
    @location(0) wpos: vec3f,
    @location(1) wnrm: vec3f,
    @location(2) lpos: vec3f,
    @location(3) uv: vec2f,
    @location(4) @interpolate(flat) material: u32,
};

@vertex
fn vs_char(v: VIn) -> VOut {
    let m = palette[v.joints.x] * v.weights.x
        + palette[v.joints.y] * v.weights.y
        + palette[v.joints.z] * v.weights.z
        + palette[v.joints.w] * v.weights.w;
    let world = m * vec4f(v.pos, 1.0);
    var o: VOut;
    o.clip = u.viewProj * world;
    o.wpos = world.xyz;
    o.wnrm = (m * vec4f(v.nrm, 0.0)).xyz;
    o.lpos = v.pos;
    o.uv = v.uv;
    o.material = u32(v.material + 0.5);
    return o;
}

struct Skin {
    main: vec3f,
    acc: vec3f,
    emissive: f32,
    iridescent: f32,
    holo: f32,
    recolor: f32,
};

fn skinA() -> Skin {
    return Skin(u.mainA.rgb, u.accA.rgb, u.fxA.x, u.fxA.y, u.fxA.z, u.fxA.w);
}

fn skinB() -> Skin {
    return Skin(u.mainB.rgb, u.accB.rgb, u.fxB.x, u.fxB.y, u.fxB.z, u.fxB.w);
}

// Returns premultiplied colour.
fn shadeHero(sk: Skin, mat: u32, tex: vec3f, n: vec3f, v: vec3f, p: vec3f) -> vec4f {
    let t = u.cam.w;
    var main = sk.main;
    if (sk.iridescent > 0.5) {
        main = mix(main, hue(fract(t * 0.08 + p.y * 0.35 + dot(n, v) * 0.4)), 0.8);
    }
    // Rarity skins recolour the clothes from the texture's brightness.
    var albedo = tex;
    let l = luma(tex);
    if (mat == M_TOP) {
        albedo = mix(tex, main * (0.35 + 1.5 * l), sk.recolor);
    } else if (mat == M_BOTTOM) {
        albedo = mix(tex, sk.acc * (0.3 + 1.4 * l), sk.recolor);
    } else if (mat == M_SHOES) {
        albedo = mix(tex, mix(sk.acc, main, 0.35) * (0.3 + 1.5 * l), sk.recolor);
    }

    let key = normalize(KEY_DIR);
    let ndl = dot(n, key);
    let wrap = clamp(ndl * 0.6 + 0.4, 0.0, 1.0);
    let band = smoothstep(0.15, 0.55, wrap) * 0.65 + wrap * 0.35;
    var c = albedo * (0.28 + 0.85 * band);
    let h = normalize(key + v);
    c += vec3f(1.0) * pow(max(dot(n, h), 0.0), 40.0) * 0.12;
    let fres = pow(1.0 - max(dot(n, v), 0.0), 3.0);
    c += mix(vec3f(0.5, 0.75, 1.0), main, 0.7) * fres * (0.3 + 0.7 * max(dot(n, normalize(RIM_DIR)) + 0.5, 0.0));
    c += main * sk.emissive * fres * 0.5;
    // Spell light: the hands' orbs light the hero while charging.
    let glow = u.magic.x * 0.9 + select(0.0, exp(-u.magic.y * 3.0) * 1.5, u.magic.y >= 0.0);
    c += u.vfxCol.rgb * glow * 0.35 * (0.4 + 0.6 * max(n.y, 0.0));

    if (sk.holo > 0.5) {
        let scan = 0.6 + 0.4 * sin(p.y * 140.0 - t * 9.0);
        let flick = 0.85 + 0.15 * sin(t * 37.0) * sin(t * 13.0);
        let holo = mix(main, vec3f(0.6, 0.95, 1.0), 0.4) * (0.45 + 1.6 * fres) * scan * flick * (0.4 + 0.6 * l);
        let a = clamp(0.25 + 0.55 * fres, 0.0, 1.0) * flick;
        return vec4f(holo * 0.85, a);
    }
    return vec4f(c, 1.0);
}

fn shadePedestal(i: VOut, n: vec3f, v: vec3f) -> vec4f {
    let key = normalize(KEY_DIR);
    let albedo = vec3f(0.17, 0.18, 0.21);
    var c = albedo * (0.25 + 0.8 * max(dot(n, key), 0.0));
    c += vec3f(1.0) * pow(max(dot(n, normalize(key + v)), 0.0), 40.0) * 0.25;
    let glowCol = mix(u.mainA.rgb, vec3f(0.6, 0.95, 1.0), 0.25);
    let r = length(i.lpos.xz);
    let ang = atan2(i.lpos.z, i.lpos.x);
    let t = u.cam.w;
    var glow = 0.0;
    if (i.lpos.y > 0.06) {
        glow += (1.0 - smoothstep(0.0, 0.02, abs(r - 1.0))) * 1.3;
        glow += (1.0 - smoothstep(0.0, 0.012, abs(r - 0.62))) * 0.6;
        let seg = step(0.5, fract(ang * 16.0 / 6.2831853 + t * 0.15));
        glow += seg * (1.0 - smoothstep(0.0, 0.03, abs(r - 0.82))) * 0.7;
    } else if (abs(n.y) < 0.5) {
        glow += (1.0 - smoothstep(0.0, 0.012, abs(i.lpos.y))) * step(0.3, fract(ang * 12.0 / 6.2831853)) * 1.2;
    }
    var b = 0.0;
    if (u.swap.z >= 0.0) {
        b = exp(-u.swap.z * 2.5);
    }
    c += glowCol * glow * (0.25 + 0.75 * u.swap.w) * (1.0 + 2.0 * b + 0.4 * u.res.w);
    c += u.vfxCol.rgb * glow * u.magic.z * 1.2;
    return vec4f(c, 1.0);
}

@fragment
fn fs_char(i: VOut, @builtin(front_facing) ff: bool) -> @location(0) vec4f {
    // Sample every texture up front: sampling must stay in uniform control flow.
    let sBody = textureSample(texBody, samp, i.uv);
    let sTop = textureSample(texTop, samp, i.uv);
    let sBottom = textureSample(texBottom, samp, i.uv);
    let sShoes = textureSample(texShoes, samp, i.uv);
    let sHair = textureSample(texHair, samp, i.uv);

    var n = normalize(i.wnrm);
    if (!ff) { n = -n; }
    let v = normalize(u.cam.xyz - i.wpos);
    if (i.material == M_PEDESTAL) {
        return shadePedestal(i, n, v);
    }
    var tex = sBody.rgb;
    if (i.material == M_TOP) { tex = sTop.rgb; }
    if (i.material == M_BOTTOM) { tex = sBottom.rgb; }
    if (i.material == M_SHOES) { tex = sShoes.rgb; }
    if (i.material == M_HAIR) {
        // Hair cards: alpha-tested; images are premultiplied.
        if (sHair.a < 0.45) { discard; }
        tex = sHair.rgb / max(sHair.a, 0.001);
    }

    var col: vec4f;
    var seam = 0.0;
    if (u.swap.y > 0.5) {
        let d = i.wpos.y - u.swap.x;
        if (d > 0.0) {
            col = shadeHero(skinB(), i.material, tex, n, v, i.wpos);
        } else {
            col = shadeHero(skinA(), i.material, tex, n, v, i.wpos);
        }
        seam = exp(-abs(d) * 90.0);
    } else {
        col = shadeHero(skinA(), i.material, tex, n, v, i.wpos);
    }
    let seamCol = mix(u.mainA.rgb, vec3f(1.0), 0.6) * seam * 2.5;
    return vec4f(col.rgb + seamCol, clamp(col.a + seam, 0.0, 1.0));
}

// ---------------------------------------------------------------------------
// Background
// ---------------------------------------------------------------------------

struct BOut {
    @builtin(position) clip: vec4f,
    @location(0) uv: vec2f,
};

@vertex
fn vs_bg(@builtin(vertex_index) vi: u32) -> BOut {
    var pts = array<vec2f, 3>(vec2f(-1.0, -1.0), vec2f(3.0, -1.0), vec2f(-1.0, 3.0));
    var o: BOut;
    o.clip = vec4f(pts[vi], 0.0, 1.0);
    o.uv = pts[vi] * 0.5 + 0.5;
    return o;
}

@fragment
fn fs_bg(i: BOut) -> @location(0) vec4f {
    let res = u.res.xy;
    let px = i.uv * res;
    let aspect = res.x / max(res.y, 1.0);
    var c = mix(vec3f(0.008, 0.010, 0.020), vec3f(0.030, 0.035, 0.065), i.uv.y);
    let x = (i.uv.x - 0.5) * aspect;
    let beamW = mix(0.16, 0.42, 1.0 - i.uv.y);
    let beam = exp(-pow(x / beamW, 2.0)) * smoothstep(0.05, 0.9, i.uv.y);
    c += mix(u.mainA.rgb, vec3f(0.7, 0.85, 1.0), 0.6) * beam * 0.05 * (0.4 + 0.6 * u.swap.w);
    // The spell tints the whole stage while it charges and lands.
    let spell = u.magic.x * 0.06 + select(0.0, exp(-u.magic.y * 2.0) * 0.18, u.magic.y >= 0.0);
    c += u.vfxCol.rgb * spell * (0.3 + 0.7 * beam);
    let cell = floor(px / 3.0);
    let h = hash21(cell);
    if (h > 0.997) {
        let tw = 0.5 + 0.5 * sin(u.cam.w * (0.7 + h * 2.0) + h * 30.0);
        c += vec3f(0.6, 0.75, 1.0) * tw * (0.15 + beam * 0.8);
    }
    c *= 0.95 + 0.05 * sin(px.y * 1.6);
    let vg = vec2f(x, i.uv.y - 0.5);
    c *= 1.0 - 0.6 * dot(vg, vg);
    return vec4f(c, 1.0);
}

// ---------------------------------------------------------------------------
// Floor grid and the burst rings
// ---------------------------------------------------------------------------

struct FOut {
    @builtin(position) clip: vec4f,
    @location(0) wpos: vec3f,
};

@vertex
fn vs_floor(@builtin(vertex_index) vi: u32) -> FOut {
    var corners = array<vec2f, 6>(
        vec2f(-1.0, -1.0), vec2f(1.0, -1.0), vec2f(1.0, 1.0),
        vec2f(-1.0, -1.0), vec2f(1.0, 1.0), vec2f(-1.0, 1.0));
    let c = corners[vi] * 8.0;
    let p = vec3f(c.x, -0.076, c.y);
    var o: FOut;
    o.clip = u.viewProj * vec4f(p, 1.0);
    o.wpos = p;
    return o;
}

@fragment
fn fs_floor(i: FOut) -> @location(0) vec4f {
    let p = i.wpos.xz;
    let r = length(p);
    let g = abs(fract(p * 2.0 + 0.5) - 0.5) / fwidth(p * 2.0);
    let line = 1.0 - clamp(min(g.x, g.y), 0.0, 1.0);
    let glowCol = mix(u.mainA.rgb, vec3f(0.6, 0.9, 1.0), 0.35);
    var c = vec3f(0.12, 0.2, 0.32) * line * exp(-r * 0.45) * 0.6;
    c += glowCol * exp(-max(r - 1.0, 0.0) * 2.5) * 0.18 * step(1.0, r) * u.swap.w;
    let burst = u.swap.z;
    if (burst >= 0.0) {
        let radius = burst * 3.2;
        let ring = exp(-pow((r - radius) * 4.0, 2.0)) * exp(-burst * 1.2);
        c += mix(glowCol, vec3f(1.0), 0.4) * ring * 1.4;
    }
    // Spell shockwave: a faster, brighter ring that lights the grid as it passes.
    if (u.magic.y >= 0.0) {
        let age = u.magic.y;
        let ring = exp(-pow((r - age * 5.0) * 3.0, 2.0)) * exp(-age * 1.5);
        c += mix(u.vfxCol.rgb, vec3f(1.0), 0.3) * (ring * 2.0 + line * exp(-age * 2.0) * exp(-r * 0.6) * 0.8);
    }
    let a = clamp(max(c.r, max(c.g, c.b)) * 1.5, 0.0, 1.0);
    return vec4f(c, a);
}

// ---------------------------------------------------------------------------
// Magic VFX (additive): rune circle, hand orbs, sparks, light pillar
// ---------------------------------------------------------------------------

struct XOut {
    @builtin(position) clip: vec4f,
    @location(0) local: vec2f,
    @location(1) energy: f32,
};

fn quadCorner(vi: u32) -> vec2f {
    var corners = array<vec2f, 6>(
        vec2f(-1.0, -1.0), vec2f(1.0, -1.0), vec2f(1.0, 1.0),
        vec2f(-1.0, -1.0), vec2f(1.0, 1.0), vec2f(-1.0, 1.0));
    return corners[vi];
}

fn billboard(center: vec3f, c: vec2f, size: f32) -> vec4f {
    let p = center + (u.camRight.xyz * c.x + u.camUp.xyz * c.y) * size;
    return u.viewProj * vec4f(p, 1.0);
}

// Rune circle lying on the pedestal.
@vertex
fn vs_circle(@builtin(vertex_index) vi: u32) -> XOut {
    let c = quadCorner(vi);
    let radius = 1.25;
    let p = vec3f(c.x * radius, PEDESTAL_TOP + 0.004, c.y * radius);
    var o: XOut;
    o.clip = u.viewProj * vec4f(p, 1.0);
    o.local = c * radius;
    o.energy = u.magic.z;
    return o;
}

@fragment
fn fs_circle(i: XOut) -> @location(0) vec4f {
    let p = i.local;
    let r = length(p);
    let t = u.cam.w;
    let ang = atan2(p.y, p.x);
    let tau = 6.2831853;
    var g = 0.0;
    // Rings
    g += 1.0 - smoothstep(0.0, 0.018, abs(r - 1.18));
    g += (1.0 - smoothstep(0.0, 0.012, abs(r - 1.05))) * 0.8;
    g += (1.0 - smoothstep(0.0, 0.01, abs(r - 0.55))) * 0.7;
    // Rune band: blocky glyphs between the outer rings, turning.
    let a1 = fract((ang / tau) + t * 0.05);
    let cell = floor(a1 * 36.0);
    let fa = fract(a1 * 36.0);
    let band = step(1.065, r) * step(r, 1.165);
    let glyph = step(0.25, hash11(cell)) * step(0.15, fa) * step(fa, 0.85)
        * step(0.3, fract((r - 1.065) / 0.1 * 2.0 + hash11(cell * 3.1) * 0.6));
    g += band * glyph * 0.9;
    // Hexagram: two triangles turning the other way.
    let a2 = ang - t * 0.25;
    let sector = tau / 3.0;
    for (var k = 0; k < 2; k++) {
        let off = f32(k) * tau / 6.0;
        let aa = ((a2 + off) % sector + sector) % sector - sector * 0.5;
        let d = r * cos(aa) - 0.5;
        g += (1.0 - smoothstep(0.0, 0.012, abs(d))) * step(r, 1.02) * 0.9;
    }
    // Inner spokes.
    let spokes = abs(fract((ang / tau) * 8.0 + t * 0.1) - 0.5);
    g += (1.0 - smoothstep(0.0, 0.025, spokes)) * step(0.15, r) * step(r, 0.55) * 0.35;
    let fade = 1.0 - smoothstep(1.18, 1.25, r);
    let e = i.energy;
    let col = mix(u.vfxCol.rgb, vec3f(1.0), 0.25);
    return vec4f(col * g * fade * e * 1.4 + u.vfxCol.rgb * exp(-r * 2.5) * e * 0.25, 0.0);
}

// Hand orbs (instance 0 left, 1 right).
@vertex
fn vs_orb(@builtin(vertex_index) vi: u32, @builtin(instance_index) ii: u32) -> XOut {
    let c = quadCorner(vi);
    var hand = u.handL;
    if (ii == 1u) { hand = u.handR; }
    var o: XOut;
    o.clip = billboard(hand.xyz, c, hand.w);
    o.local = c;
    o.energy = select(0.0, 1.0, hand.w > 0.001);
    return o;
}

@fragment
fn fs_orb(i: XOut) -> @location(0) vec4f {
    let d2 = dot(i.local, i.local);
    let t = u.cam.w;
    let flick = 0.85 + 0.15 * sin(t * 31.0 + i.local.x * 3.0);
    let core = exp(-d2 * 18.0) * 1.6;
    let halo = exp(-d2 * 4.0) * 0.6;
    let col = mix(u.vfxCol.rgb, vec3f(1.0), exp(-d2 * 20.0));
    let a = (core + halo) * flick * (1.0 - smoothstep(0.8, 1.0, d2)) * i.energy;
    return vec4f(col * a, 0.0);
}

// Sparks: 0..119 spiral into the hands while charging, 120..279 burst on impact.
const CHARGE_SPARKS = 120u;

@vertex
fn vs_spark(@builtin(vertex_index) vi: u32, @builtin(instance_index) ii: u32) -> XOut {
    let c = quadCorner(vi);
    let id = f32(ii);
    let r1 = hash11(id + 0.13);
    let r2 = hash11(id + 7.7);
    let r3 = hash11(id + 19.3);
    let t = u.cam.w;
    var pos = vec3f(0.0, -100.0, 0.0);
    var size = 0.0;
    var energy = 0.0;
    if (ii < CHARGE_SPARKS) {
        let charge = u.magic.x;
        if (charge > 0.001) {
            var hand = u.handL.xyz;
            if (ii % 2u == 1u) { hand = u.handR.xyz; }
            let life = fract(t * (0.9 + r1 * 0.8) + r2);
            let rad = (1.0 - life) * (0.55 + r3 * 0.45);
            let ang = r2 * 6.2831853 + life * 7.0;
            let tilt = (r1 - 0.5) * 2.0;
            pos = hand + vec3f(cos(ang) * rad, tilt * rad * 0.8, sin(ang) * rad);
            size = 0.012 + 0.018 * life;
            energy = charge * smoothstep(0.0, 0.25, life);
        }
    } else {
        let age = u.magic.y;
        if (age >= 0.0 && age < 2.0) {
            let ang = r1 * 6.2831853;
            let speed = 1.2 + r2 * 2.6;
            let up = 1.0 + r3 * 3.2;
            let d = vec3f(cos(ang), 0.0, sin(ang));
            pos = vec3f(0.0, PEDESTAL_TOP + 0.05, 0.0) + d * speed * age * 0.85
                + vec3f(0.0, up * age - 3.2 * age * age, 0.0);
            pos.y = max(pos.y, PEDESTAL_TOP);
            size = 0.016 + 0.02 * r3;
            energy = exp(-age * (1.2 + r1)) * 1.4;
        }
    }
    var o: XOut;
    o.clip = billboard(pos, c, size);
    o.local = c;
    o.energy = energy;
    return o;
}

@fragment
fn fs_spark(i: XOut) -> @location(0) vec4f {
    let d2 = dot(i.local, i.local);
    let a = exp(-d2 * 5.0) * (1.0 - smoothstep(0.7, 1.0, d2)) * i.energy;
    let col = mix(u.vfxCol.rgb, vec3f(1.0), exp(-d2 * 12.0) * 0.8);
    return vec4f(col * a * 1.6, 0.0);
}

// Light pillar at the impact: a camera-facing vertical strip.
@vertex
fn vs_pillar(@builtin(vertex_index) vi: u32) -> XOut {
    let c = quadCorner(vi);
    let age = u.magic.y;
    var energy = 0.0;
    if (age >= 0.0) {
        energy = exp(-age * 2.2);
    }
    let width = 0.55 * (0.4 + 0.6 * energy);
    let height = 3.2;
    let right = normalize(vec3f(u.camRight.x, 0.0, u.camRight.z));
    let p = vec3f(0.0, PEDESTAL_TOP + (c.y * 0.5 + 0.5) * height, 0.0) + right * c.x * width;
    var o: XOut;
    o.clip = u.viewProj * vec4f(p, 1.0);
    o.local = c;
    o.energy = energy;
    return o;
}

@fragment
fn fs_pillar(i: XOut) -> @location(0) vec4f {
    let x = i.local.x;
    let y = i.local.y * 0.5 + 0.5;
    let core = exp(-x * x * 30.0);
    let soft = exp(-x * x * 4.0) * 0.35;
    let fadeUp = pow(1.0 - y, 1.5);
    let col = mix(u.vfxCol.rgb, vec3f(1.0), core * 0.7);
    return vec4f(col * (core + soft) * fadeUp * i.energy * 1.6, 0.0);
}
