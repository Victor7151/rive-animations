// Armory: the weapon inspect stage.
//
// Three draws in one pass (see viewer.luau):
//   fs_back   full screen: the studio backdrop, a rarity-tinted spotlight,
//             a receding floor grid and the weapon's soft shadow
//   fs_mesh   the rifle (rifle.glb), depth tested, lit like a product shot:
//             a studio environment for reflections, key and rim lights, skins
//             with camo and ember veins, glowing strips, and the dissolve that
//             materialises a part as it is fitted
//   fs_front  full screen, premultiplied: vignette, grain and the equip flash
//
// Per-part effects ride in the palette: viewer.luau stores each node's
// "fitted" amount (0..1) in the matrix's unused bottom-left element.

struct U {
    res: vec4f,       // xy resolution (px), z time (s), w aspect
    look: vec4f,      // x rarity 0..3, y panel 0..1, z equip flash 0..1, w skin scan x (model space, < -5 off)
    bodyA: vec4f,     // rgb body paint, w metallic
    bodyB: vec4f,     // rgb camo second tone, w camo amount
    accent: vec4f,    // rgb accent, w ember veins 0..1
    glow: vec4f,      // rgb glow colour, w intensity
    rarity: vec4f,    // rgb rarity colour
    center: vec4f,    // xy weapon centre on screen (uv, y up), z zoom
    viewProj: mat4x4f,
    cam: vec4f,       // xyz camera (model space)
};

const PALETTE = 16;

@group(0) @binding(0) var<uniform> u: U;
@group(0) @binding(1) var<uniform> palette: array<mat4x4f, PALETTE>;

// ───────────────────────────── noise ─────────────────────────────

fn hash31(p: vec3f) -> f32 {
    var q = fract(p * vec3f(0.1031, 0.1030, 0.0973));
    q += dot(q, q.yxz + 33.33);
    return fract((q.x + q.y) * q.z);
}

fn noise3(p: vec3f) -> f32 {
    let i = floor(p);
    let f = fract(p);
    let w = f * f * (3.0 - 2.0 * f);
    let a = mix(hash31(i), hash31(i + vec3f(1, 0, 0)), w.x);
    let b = mix(hash31(i + vec3f(0, 1, 0)), hash31(i + vec3f(1, 1, 0)), w.x);
    let c = mix(hash31(i + vec3f(0, 0, 1)), hash31(i + vec3f(1, 0, 1)), w.x);
    let d = mix(hash31(i + vec3f(0, 1, 1)), hash31(i + vec3f(1, 1, 1)), w.x);
    return mix(mix(a, b, w.y), mix(c, d, w.y), w.z);
}

fn hash21(p: vec2f) -> f32 {
    return hash31(vec3f(p, 17.0));
}

// ───────────────────────────── full-screen ─────────────────────────────

struct VOut {
    @builtin(position) pos: vec4f,
    @location(0) uv: vec2f, // 0..1, y up
};

@vertex
fn vs_main(@builtin(vertex_index) vi: u32) -> VOut {
    let p = vec2f(f32((vi << 1u) & 2u), f32(vi & 2u)) * 2.0 - 1.0;
    var o: VOut;
    o.pos = vec4f(p, 0.0, 1.0);
    o.uv = p * 0.5 + 0.5;
    return o;
}

@fragment
fn fs_back(i: VOut) -> @location(0) vec4f {
    let uv = i.uv;
    let asp = u.res.w;
    let t = u.res.z;
    let rar = u.rarity.rgb;

    // Deep studio gradient.
    var col = mix(vec3f(0.018, 0.022, 0.028), vec3f(0.055, 0.066, 0.082), smoothstep(0.0, 1.0, uv.y));

    // Spotlight behind the weapon, tinted by its rarity.
    let d = (uv - u.center.xy) * vec2f(asp, 1.0);
    let r2 = dot(d, d);
    col += rar * 0.16 * exp(-r2 * 3.2) + vec3f(0.05, 0.06, 0.07) * exp(-r2 * 1.4);

    // A fine dot matrix up the wall.
    let g = fract(uv * vec2f(asp, 1.0) * 70.0) - 0.5;
    let dots = smoothstep(0.12, 0.05, length(g));
    col += vec3f(0.5, 0.6, 0.7) * dots * 0.018 * smoothstep(0.25, 0.8, uv.y);

    // Floor: a perspective grid below the horizon, fading into the dark.
    let horizon = 0.30;
    if (uv.y < horizon) {
        let h = horizon - uv.y;
        let z = 0.25 / max(h, 0.004);
        let x = (uv.x - u.center.x) * asp * z;
        let gp = vec2f(x, z + t * 0.15) * 1.6;
        let gl = abs(fract(gp) - 0.5);
        let line = smoothstep(0.06 * z * 0.25, 0.0, min(gl.x, gl.y) - 0.47);
        let fade = smoothstep(0.0, 0.09, h) * exp(-z * 0.12);
        col += mix(vec3f(0.2, 0.5, 0.7), rar, 0.5) * line * fade * 0.22;
        col += rar * 0.05 * smoothstep(0.08, 0.0, h);
    }
    // Horizon glow line.
    col += rar * 0.08 * exp(-abs(uv.y - horizon) * 140.0);

    // Soft contact shadow under the weapon.
    let sd = (uv - vec2f(u.center.x, horizon - 0.02)) * vec2f(asp * 0.55, 3.2);
    col *= 1.0 - 0.55 * exp(-dot(sd, sd) * 6.0);

    // Slow scan bands.
    col *= 0.97 + 0.03 * sin(uv.y * 900.0);
    col += rar * 0.025 * smoothstep(0.02, 0.0, abs(fract(uv.y * 0.5 - t * 0.06) - 0.5));
    return vec4f(col, 1.0);
}

// ───────────────────────────── the rifle ─────────────────────────────

struct MIn {
    @location(0) pos: vec3f,
    @location(1) nrm: vec3f,
    @location(2) node: vec4<u32>,
    @location(3) weights: vec4f,
    @location(4) material: f32,
    @location(5) uv: vec2f,
};

struct MOut {
    @builtin(position) clip: vec4f,
    @location(0) wpos: vec3f,
    @location(1) wnrm: vec3f,
    @location(2) lpos: vec3f,
    @location(3) @interpolate(flat) material: u32,
    @location(4) @interpolate(flat) fitted: f32,
};

@vertex
fn vs_mesh(v: MIn) -> MOut {
    var m = palette[v.node.x];
    let fitted = m[0].w;
    m[0].w = 0.0;
    let world = m * vec4f(v.pos, 1.0);
    var o: MOut;
    o.clip = u.viewProj * world;
    o.wpos = world.xyz;
    o.wnrm = (m * vec4f(v.nrm, 0.0)).xyz;
    o.lpos = v.pos;
    o.material = u32(v.material + 0.5);
    o.fitted = fitted;
    return o;
}

// The studio as seen in reflections: a dim room, a big overhead softbox,
// a cool strip light on the left and a rarity-coloured strip on the right.
fn env(r: vec3f) -> vec3f {
    var c = mix(vec3f(0.04, 0.045, 0.055), vec3f(0.26, 0.29, 0.33), smoothstep(-0.4, 0.7, r.y));
    c += vec3f(1.0, 0.98, 0.95) * 1.7 * smoothstep(0.90, 0.985, dot(r, normalize(vec3f(-0.25, 0.92, 0.3))));
    c += vec3f(0.45, 0.75, 1.0) * 0.9 * smoothstep(0.86, 0.97, dot(r, normalize(vec3f(-0.95, 0.15, -0.3))));
    c += u.rarity.rgb * 1.2 * smoothstep(0.84, 0.97, dot(r, normalize(vec3f(0.9, 0.25, -0.45))));
    // a floor bounce
    c += vec3f(0.04, 0.05, 0.06) * smoothstep(0.0, -0.8, r.y);
    return c;
}

struct Mat { albedo: vec3f, metal: f32, rough: f32, emit: vec3f };

fn surface(m: u32, p: vec3f) -> Mat {
    var o: Mat;
    o.emit = vec3f(0.0);
    let t = u.res.z;
    switch m {
        case 0u: { // Body: the skin's paint, with camo and ember veins
            let q = floor(p * 70.0) / 70.0;
            let n = noise3(q * 11.0) * 0.65 + noise3(q * 27.0) * 0.35;
            let camo = smoothstep(0.52, 0.56, n) * u.bodyB.w;
            o.albedo = mix(u.bodyA.rgb, u.bodyB.rgb, camo);
            o.metal = u.bodyA.w;
            o.rough = mix(0.32, 0.55, camo);
            let vn = noise3(p * 22.0 + vec3f(0.0, t * 0.25, 0.0));
            let vein = 1.0 - smoothstep(0.0, 0.035, abs(vn - 0.5));
            o.emit = u.glow.rgb * vein * u.accent.w * (1.4 + 0.8 * sin(t * 3.0 + p.x * 18.0));
        }
        case 1u: { o.albedo = vec3f(0.085, 0.092, 0.105); o.metal = 0.0; o.rough = 0.55; } // Polymer
        case 2u: { o.albedo = vec3f(0.55, 0.57, 0.6); o.metal = 1.0; o.rough = 0.26; }    // Metal
        case 3u: { o.albedo = u.accent.rgb; o.metal = 0.25; o.rough = 0.36; }             // Accent
        case 4u: { // Glow strips
            o.albedo = vec3f(0.0); o.metal = 0.0; o.rough = 0.4;
            o.emit = u.glow.rgb * u.glow.w * (0.85 + 0.15 * sin(t * 2.4));
        }
        case 5u: { o.albedo = vec3f(0.02, 0.06, 0.09); o.metal = 0.0; o.rough = 0.04; }   // Lens
        default: { o.albedo = vec3f(0.055, 0.058, 0.062); o.metal = 0.0; o.rough = 0.85; }  // Rubber
    }
    return o;
}

@fragment
fn fs_mesh(i: MOut, @builtin(front_facing) ff: bool) -> @location(0) vec4f {
    // Fitting a part: it dissolves in from noise, edged in rarity light.
    var edge = 0.0;
    if (i.fitted < 0.999) {
        let n = noise3(i.lpos * 75.0) * 0.8 + noise3(i.lpos * 210.0) * 0.2;
        let k = i.fitted * 1.15;
        if (n > k) { discard; }
        edge = 1.0 - smoothstep(0.0, 0.09, k - n);
    }

    var n = normalize(i.wnrm);
    if (!ff) { n = -n; }
    let v = normalize(u.cam.xyz - i.wpos);
    let mt = surface(i.material, i.lpos);
    let ndv = max(dot(n, v), 0.0);
    let r = reflect(-v, n);

    // Lights: overhead key, cool fill from the left, rarity rim from behind right.
    let keyDir = normalize(vec3f(-0.3, 0.9, 0.45));
    let fillDir = normalize(vec3f(-0.9, 0.2, 0.3));
    let rimDir = normalize(vec3f(0.8, 0.35, -0.6));
    let diffuseLight = vec3f(0.16, 0.17, 0.19)
        + vec3f(1.0, 0.97, 0.92) * 1.15 * max(dot(n, keyDir), 0.0)
        + vec3f(0.45, 0.7, 1.0) * 0.55 * max(dot(n, fillDir), 0.0)
        + u.rarity.rgb * 0.35 * max(dot(n, rimDir), 0.0);
    var col = mt.albedo * (1.0 - mt.metal) * diffuseLight;

    // Reflections: rougher surfaces see a blurrier (averaged) studio.
    let f0 = mix(vec3f(0.04), mt.albedo, mt.metal);
    let fres = f0 + (1.0 - f0) * pow(1.0 - ndv, 5.0);
    let sharp = env(r);
    let blurred = mix(vec3f(0.08, 0.09, 0.11), env(normalize(r + n * 0.6)), 0.6);
    col += mix(sharp, blurred, mt.rough) * fres * (1.0 - mt.rough * 0.5);

    // Highlights from the key light.
    let hk = normalize(keyDir + v);
    let gloss = mix(220.0, 18.0, mt.rough);
    col += vec3f(1.0, 0.97, 0.92) * pow(max(dot(n, hk), 0.0), gloss) * mix(0.25, 1.4, 1.0 - mt.rough) * mix(vec3f(1.0), mt.albedo + 0.2, mt.metal);

    // Rim that lifts the silhouette off the backdrop.
    col += u.rarity.rgb * pow(1.0 - ndv, 4.0) * 0.35;

    // Lens: deep glass with a coloured coating.
    if (i.material == 5u) {
        col = env(r) * (0.15 + 0.85 * pow(1.0 - ndv, 3.0)) + vec3f(0.05, 0.25, 0.4) * 0.35;
    }

    col += mt.emit;

    // Skin change: a bright scan line sweeps down the barrel axis.
    if (u.look.w > -5.0) {
        let s = abs(i.lpos.x - u.look.w);
        col += mix(vec3f(1.0), u.rarity.rgb, 0.5) * (1.0 - smoothstep(0.0, 0.025, s)) * 2.0;
    }
    col += u.rarity.rgb * edge * 3.0;
    col += u.rarity.rgb * u.look.z * 0.35 * (0.3 + pow(1.0 - ndv, 2.0));
    return vec4f(col, 1.0);
}

// ───────────────────────────── front ─────────────────────────────

@fragment
fn fs_front(i: VOut) -> @location(0) vec4f {
    let uv = i.uv;
    let c = (uv - 0.5) * vec2f(u.res.w, 1.0);
    let vig = smoothstep(0.55, 1.25, length(c)) * 0.75;
    let grain = (hash21(floor(uv * u.res.xy) + fract(u.res.z) * 91.0) - 0.5) * 0.035;
    // Equip: a light sweep left to right.
    let f = u.look.z;
    let sx = (uv.x - (1.2 - f * 1.4)) * 7.0;
    let sweep = exp(-sx * sx) * f;
    let add = u.rarity.rgb * (sweep * 0.25 + f * 0.06) + vec3f(grain);
    return vec4f(max(add, vec3f(0.0)), vig);
}
