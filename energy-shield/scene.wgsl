// Background, floor grid, base, core and core glow for the energy shield.
// The uniform block is shared with shield.wgsl and laid out by main.luau.

struct U {
    viewProj: mat4x4f,
    model: mat4x4f,
    cam: vec4f,      // xyz camera position, w time (s)
    params: vec4f,   // x power, y damage, z flash, w health (0..1)
    misc: vec4f,     // xy resolution (px), z core pulse (0..1), w mode
    camRight: vec4f,
    camUp: vec4f,
    hits: array<vec4f, 4>, // xyz impact point (model space), w age (s), <0 unused
};

@group(0) @binding(0) var<uniform> u: U;

const CYAN = vec3f(0.10, 0.90, 1.00);
const RED = vec3f(1.00, 0.16, 0.10);
const CORE_CENTER = vec3f(0.0, 0.30, 0.0);

fn tint() -> vec3f {
    return mix(CYAN, RED, clamp(u.params.y, 0.0, 1.0));
}

fn hash21(p: vec2f) -> f32 {
    return fract(sin(dot(p, vec2f(127.1, 311.7))) * 43758.5453);
}

// ---------------------------------------------------------------------------
// Mesh vertex stage (base, core)
// ---------------------------------------------------------------------------

struct VIn {
    @location(0) pos: vec3f,
    @location(1) nrm: vec3f,
    @location(2) uv: vec2f,
};

struct VOut {
    @builtin(position) clip: vec4f,
    @location(0) wpos: vec3f,
    @location(1) wnrm: vec3f,
    @location(2) opos: vec3f,
    @location(3) onrm: vec3f,
};

@vertex
fn vs_mesh(v: VIn) -> VOut {
    var o: VOut;
    let world = u.model * vec4f(v.pos, 1.0);
    o.clip = u.viewProj * world;
    o.wpos = world.xyz;
    o.wnrm = (u.model * vec4f(v.nrm, 0.0)).xyz;
    o.opos = v.pos;
    o.onrm = v.nrm;
    return o;
}

// Key light, rim light, ambient and the core as a point light.
fn lighting(albedo: vec3f, n: vec3f, p: vec3f, gloss: f32) -> vec3f {
    let v = normalize(u.cam.xyz - p);
    let keyDir = normalize(vec3f(-0.5, 0.9, 0.6));
    let rimDir = normalize(vec3f(0.6, 0.3, -0.9));
    let keyCol = vec3f(0.85, 0.88, 1.0);
    let rimCol = vec3f(0.25, 0.55, 0.9);

    var c = albedo * vec3f(0.10, 0.12, 0.16); // ambient
    let nk = max(dot(n, keyDir), 0.0);
    c += albedo * keyCol * nk;
    let h = normalize(keyDir + v);
    c += keyCol * pow(max(dot(n, h), 0.0), gloss) * 0.35;
    c += rimCol * pow(1.0 - max(dot(n, v), 0.0), 3.0) * max(dot(n, rimDir) + 0.4, 0.0) * 0.6;

    // The core lights the base.
    let corePos = (u.model * vec4f(CORE_CENTER, 1.0)).xyz;
    let toCore = corePos - p;
    let d2 = dot(toCore, toCore);
    let coreI = (0.35 + 0.65 * u.misc.z) * mix(0.25, 1.0, u.params.x);
    c += albedo * tint() * max(dot(n, normalize(toCore)), 0.0) * coreI * 0.9 / (1.0 + d2 * 10.0);
    return c;
}

@fragment
fn fs_base(i: VOut, @builtin(front_facing) ff: bool) -> @location(0) vec4f {
    var n = normalize(i.wnrm);
    if (!ff) { n = -n; }
    let albedo = vec3f(0.23, 0.24, 0.27);
    var c = lighting(albedo, n, i.wpos, 48.0);

    // Emitters: a ring on the top face and segmented lights on the rim.
    let r = length(i.opos.xz);
    let ang = atan2(i.opos.z, i.opos.x);
    let seg = step(0.35, fract(ang * 12.0 / 6.2831853));
    let power = u.params.x;
    let on = mix(0.15, 1.0, power);
    if (i.onrm.y > 0.6) {
        let ring = 1.0 - smoothstep(0.0, 0.018, abs(r - 1.0));
        let inner = 1.0 - smoothstep(0.0, 0.012, abs(r - 0.38));
        let ticks = seg * (1.0 - smoothstep(0.0, 0.03, abs(r - 0.86)));
        c += tint() * (ring * 1.4 + inner * 0.9 + ticks * 0.6) * on;
    } else if (abs(i.onrm.y) < 0.5) {
        let band = 1.0 - smoothstep(0.0, 0.012, abs(i.opos.y));
        c += tint() * band * seg * 1.2 * on;
    }
    return vec4f(c, 1.0);
}

@fragment
fn fs_core(i: VOut) -> @location(0) vec4f {
    let n = normalize(i.wnrm);
    let v = normalize(u.cam.xyz - i.wpos);
    let fres = pow(1.0 - abs(dot(n, v)), 2.0);
    let pulse = u.misc.z;
    let t = u.cam.w;
    let intensity = (0.45 + 0.55 * pulse) * mix(0.3, 1.0, u.params.x);
    // Swirling energy bands across the surface.
    let p = normalize(i.opos - CORE_CENTER);
    let swirl = sin(p.y * 9.0 + sin(atan2(p.z, p.x) * 3.0 + t * 1.3) * 1.6 - t * 2.4);
    let bands = 0.5 + 0.5 * swirl;
    let facing = abs(dot(n, v));
    // Hot centre, coloured body, bright rim; flashes white on a hit.
    var c = tint() * (0.35 + 0.45 * bands) * intensity;
    c += vec3f(0.85, 0.95, 1.0) * pow(facing, 6.0) * intensity * 0.9;
    c += tint() * fres * 1.3 * intensity;
    c += vec3f(u.params.z * 0.5);
    return vec4f(c, 1.0);
}

// ---------------------------------------------------------------------------
// Core glow: a camera-facing quad, additive
// ---------------------------------------------------------------------------

struct GOut {
    @builtin(position) clip: vec4f,
    @location(0) local: vec2f,
};

@vertex
fn vs_glow(@builtin(vertex_index) vi: u32) -> GOut {
    var corners = array<vec2f, 6>(
        vec2f(-1.0, -1.0), vec2f(1.0, -1.0), vec2f(1.0, 1.0),
        vec2f(-1.0, -1.0), vec2f(1.0, 1.0), vec2f(-1.0, 1.0));
    let c = corners[vi];
    let center = (u.model * vec4f(CORE_CENTER, 1.0)).xyz;
    let size = 0.55 + 0.2 * u.misc.z;
    let p = center + (u.camRight.xyz * c.x + u.camUp.xyz * c.y) * size;
    var o: GOut;
    o.clip = u.viewProj * vec4f(p, 1.0);
    o.local = c;
    return o;
}

@fragment
fn fs_glow(i: GOut) -> @location(0) vec4f {
    let d2 = dot(i.local, i.local);
    let pulse = u.misc.z;
    let strength = (0.35 + 0.65 * pulse) * mix(0.25, 1.0, u.params.x) + u.params.z * 0.5;
    // A ring of glow around the orb (radius ~0.26 of the quad) fading outwards,
    // kept dim over the orb itself so its shading stays readable.
    let r = sqrt(d2);
    let halo = exp(-pow(max(r - 0.22, 0.0) * 5.0, 1.4)) * smoothstep(0.12, 0.26, r);
    let a = (halo * 0.55 + exp(-d2 * 3.0) * 0.12) * strength * (1.0 - smoothstep(0.8, 1.0, d2));
    return vec4f(tint() * a, 0.0);
}

// ---------------------------------------------------------------------------
// Fullscreen background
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
    o.uv = pts[vi] * 0.5 + 0.5; // 0 bottom .. 1 top
    return o;
}

@fragment
fn fs_bg(i: BOut) -> @location(0) vec4f {
    let res = u.misc.xy;
    let px = i.uv * res;
    let aspect = res.x / max(res.y, 1.0);
    var c = mix(vec3f(0.006, 0.010, 0.020), vec3f(0.020, 0.040, 0.070), i.uv.y);

    // Soft glow behind the shield.
    let q = vec2f((i.uv.x - 0.5) * aspect, i.uv.y - 0.52);
    c += tint() * exp(-dot(q, q) * 6.0) * 0.07 * mix(0.3, 1.0, u.params.x);

    // Sparse stars, twinkling.
    let cell = floor(px / 3.0);
    let h = hash21(cell);
    if (h > 0.9965) {
        let tw = 0.5 + 0.5 * sin(u.cam.w * (1.0 + h * 3.0) + h * 40.0);
        c += vec3f(0.55, 0.7, 0.9) * (0.25 + 0.5 * tw) * smoothstep(0.35, 0.9, i.uv.y);
    }

    // Faint scanlines and a vignette.
    c *= 0.94 + 0.06 * sin(px.y * 1.6);
    let vg = vec2f((i.uv.x - 0.5) * aspect, i.uv.y - 0.5);
    c *= 1.0 - 0.55 * dot(vg, vg);
    return vec4f(c, 1.0);
}

// ---------------------------------------------------------------------------
// Floor grid (world space, does not rotate with the model)
// ---------------------------------------------------------------------------

struct FOut {
    @builtin(position) clip: vec4f,
    @location(0) wpos: vec3f,
};

const FLOOR_Y = -0.076;
const FLOOR_EXTENT = 7.0;

@vertex
fn vs_floor(@builtin(vertex_index) vi: u32) -> FOut {
    var corners = array<vec2f, 6>(
        vec2f(-1.0, -1.0), vec2f(1.0, -1.0), vec2f(1.0, 1.0),
        vec2f(-1.0, -1.0), vec2f(1.0, 1.0), vec2f(-1.0, 1.0));
    let c = corners[vi] * FLOOR_EXTENT;
    let p = vec3f(c.x, FLOOR_Y, c.y);
    var o: FOut;
    o.clip = u.viewProj * vec4f(p, 1.0);
    o.wpos = p;
    return o;
}

@fragment
fn fs_floor(i: FOut) -> @location(0) vec4f {
    let p = i.wpos.xz;
    let r = length(p);
    let g = abs(fract(p * 2.5 + 0.5) - 0.5) / fwidth(p * 2.5);
    let line = 1.0 - clamp(min(g.x, g.y), 0.0, 1.0);
    let fade = exp(-r * 0.55);
    var c = vec3f(0.10, 0.35, 0.50) * line * fade * 0.55;
    // Light pool cast by the shield.
    let power = u.params.x;
    c += tint() * exp(-max(r - 1.0, 0.0) * 3.0) * 0.22 * power * step(1.0, r);
    let a = clamp(max(c.r, max(c.g, c.b)) * 1.5, 0.0, 1.0);
    return vec4f(c, a);
}
