// Lanternfall: the storm-coast backdrop with a 3D lighthouse.
//
// Four draws in one render pass (see background.luau):
//   fs_back   full screen: storm sky, sea, the cliff
//   fs_mesh   the lighthouse model (lighthouse.glb), depth tested
//   fs_glass  the lantern room glass, blended over the lens
//   fs_front  full screen, premultiplied over everything: the beam and lamp
//             glow, fog banks, foreground rocks, rain, grading and the fog
//             surge used for screen changes
// The beam is not invented here: background.luau spins the model's lens and
// hands over where the lamp and each beam arm land on screen.

struct U {
    res: vec4f,       // xy resolution (px), z time (s), w aspect
    fx: vec4f,        // x lightning flash 0..1, y fog surge 0..1, z dim (submenus) 0..1, w intro 0..1
    parallax: vec4f,  // xy pointer offset -1..1 (eased), zw unused
    look: vec4f,      // x preset (0 main, 1-3 save thumbnails), y beam boost, zw unused
    lamp: vec4f,      // xy lamp on screen (view uv, y up), z facing of arm A, w facing of arm B (-1..1)
    arms: vec4f,      // xy arm A, zw arm B: screen vector of 25 m of beam (p space)
    viewProj: mat4x4f,
    cam: vec4f,       // xyz camera (model space)
    lampW: vec4f,     // xyz lens centre (model space), w lamp flicker
};

const PALETTE = 16;

@group(0) @binding(0) var<uniform> u: U;
@group(0) @binding(1) var<uniform> palette: array<mat4x4f, PALETTE>;

const AMBER = vec3f(1.0, 0.74, 0.38);
const FOG = vec3f(0.42, 0.47, 0.48);
const MOON = vec3f(0.55, 0.66, 0.78);

// ───────────────────────────── noise ─────────────────────────────

fn hash21(p: vec2f) -> f32 {
    var q = fract(p * vec2f(123.34, 456.21));
    q += dot(q, q + 45.32);
    return fract(q.x * q.y);
}

fn noise(p: vec2f) -> f32 {
    let i = floor(p);
    let f = fract(p);
    let w = f * f * (3.0 - 2.0 * f);
    return mix(mix(hash21(i), hash21(i + vec2f(1.0, 0.0)), w.x),
               mix(hash21(i + vec2f(0.0, 1.0)), hash21(i + vec2f(1.0, 1.0)), w.x), w.y);
}

fn fbm(p0: vec2f) -> f32 {
    var p = p0;
    var a = 0.5;
    var s = 0.0;
    for (var i = 0; i < 5; i++) {
        s += a * noise(p);
        p = p * 2.03 + vec2f(17.1, 9.2);
        a *= 0.5;
    }
    return s;
}

// Height of the cliff's top edge at x (screen uv). background.luau carries a
// copy of this to stand the lighthouse on it.
fn cliffTop(x: f32) -> f32 {
    let base = 0.13 + 0.35 * smoothstep(0.44, 0.72, x) + 0.04 * smoothstep(0.75, 0.98, x)
             - 0.30 * smoothstep(0.44, 0.30, x);
    let rough = (fbm(vec2f(x * 9.0, 3.1)) - 0.5) * 0.05 + (fbm(vec2f(x * 31.0, 7.0)) - 0.5) * 0.012;
    return base + rough;
}

// ───────────────────────────── shared ─────────────────────────────

struct VOut {
    @builtin(position) clip: vec4f,
    @location(0) uv: vec2f,
};

@vertex
fn vs_main(@builtin(vertex_index) vi: u32) -> VOut {
    var pts = array<vec2f, 3>(vec2f(-1.0, -1.0), vec2f(3.0, -1.0), vec2f(-1.0, 3.0));
    var o: VOut;
    o.clip = vec4f(pts[vi], 0.0, 1.0);
    o.uv = pts[vi] * 0.5 + 0.5; // 0 bottom-left .. 1 top-right
    return o;
}

// Save-slot thumbnails re-frame the same world.
fn worldUv(uv0: vec2f) -> vec2f {
    let preset = u.look.x;
    if (preset > 0.5) {
        let k = preset - 1.0;
        return uv0 * vec2f(0.55, 0.6) + vec2f(0.38 + 0.08 * k, 0.28 - 0.06 * k);
    }
    return uv0;
}

fn tint() -> vec3f {
    let preset = u.look.x;
    if (preset > 0.5) {
        return mix(vec3f(1.0), vec3f(0.85, 0.95, 1.1), (preset - 1.0) * 0.5);
    }
    return vec3f(1.0);
}

fn moonGlow(uv: vec2f) -> f32 {
    return exp(-length((uv - vec2f(0.36, 0.86)) * vec2f(u.res.w, 1.0)) * 3.2);
}

// One beam arm: a soft wedge from the lamp along `arm` (screen p space).
// `facing` > 0 means the arm points toward the camera: it foreshortens,
// widens and flares.
fn beamArm(d: vec2f, arm: vec2f, facing: f32) -> f32 {
    let len = max(length(arm), 1e-4);
    let dir = arm / len;
    let t = dot(d, dir);
    let perp = length(d - dir * t);
    let toward = clamp(facing, 0.0, 1.0);
    let spread = 0.06 + 0.22 * toward * toward + 0.02 / max(len, 0.08);
    let width = 0.006 + max(t, 0.0) * spread;
    var b = exp(-(perp * perp) / (width * width));
    b *= smoothstep(-0.01, 0.02, t);                       // only in front of the lamp
    b *= exp(-max(t, 0.0) * mix(1.1, 3.2, toward));         // fades with distance
    b *= mix(1.0, 0.65, toward);
    b *= mix(0.35, 1.0, smoothstep(-0.6, 0.4, facing));     // the far arm is dimmer
    return b;
}

// The beam, in screen p space (x scaled by aspect).
fn beamAt(p: vec2f) -> f32 {
    let lamp = vec2f(u.lamp.x * u.res.w, u.lamp.y);
    let d = p - lamp;
    let a = beamArm(d, u.arms.xy, u.lamp.z);
    let b = beamArm(d, u.arms.zw, u.lamp.w);
    return (a + b) * (1.0 + u.look.y);
}

fn facingMax() -> f32 {
    return max(max(u.lamp.z, u.lamp.w), 0.0);
}

// ───────────────────────────── back: sky, sea, cliff ─────────────────────────────

@fragment
fn fs_back(i: VOut) -> @location(0) vec4f {
    let t = u.res.z;
    let aspect = u.res.w;
    let uv = worldUv(i.uv);
    let par = u.parallax.xy;
    let p = vec2f(uv.x * aspect, uv.y);

    // Sky: dark storm gradient, drifting cloud masses.
    var col = mix(vec3f(0.16, 0.20, 0.21), vec3f(0.03, 0.045, 0.055), smoothstep(0.33, 1.0, uv.y));
    let moon = moonGlow(uv);
    col += vec3f(0.10, 0.13, 0.14) * moon;
    let cloudUv = vec2f(p.x * 1.4 + t * 0.012 + par.x * 0.02, uv.y * 3.2 + par.y * 0.02);
    let clouds = fbm(cloudUv + vec2f(fbm(cloudUv * 0.7 + t * 0.01), 0.0));
    let cloudMask = smoothstep(0.42, 0.78, clouds) * smoothstep(0.35, 0.75, uv.y);
    col = mix(col, vec3f(0.22, 0.27, 0.28) + vec3f(0.12, 0.15, 0.16) * moon, cloudMask * 0.7);
    col = mix(col, vec3f(0.01, 0.015, 0.02), smoothstep(0.55, 0.3, clouds) * smoothstep(0.5, 1.0, uv.y) * 0.5);
    // Lightning lights the cloud undersides; the beam catches them too.
    col += vec3f(0.55, 0.62, 0.75) * u.fx.x * (0.25 + 0.75 * cloudMask) * smoothstep(0.3, 0.9, uv.y);
    let beam = beamAt(p);
    col += AMBER * beam * cloudMask * 0.12;

    // Sea below the horizon.
    let horizon = 0.34;
    let lampX = u.lamp.x * aspect;
    if (uv.y < horizon) {
        let depth = (horizon - uv.y) / horizon;
        var sea = mix(vec3f(0.06, 0.09, 0.10), vec3f(0.015, 0.025, 0.03), depth);
        let waves = noise(vec2f(p.x * 18.0 / (0.3 + depth), uv.y * 140.0 - t * 1.6));
        let streak = smoothstep(0.72, 0.95, waves) * (1.0 - depth * 0.7);
        sea += vec3f(0.12, 0.15, 0.16) * streak * 0.5;
        // The lamp's reflection follows the arm that faces us.
        let armX = select(u.arms.z, u.arms.x, u.lamp.z > u.lamp.w);
        let refl = exp(-pow((p.x - lampX - armX * 0.6) * 3.0, 2.0)) * (0.25 + 0.75 * facingMax());
        sea += AMBER * refl * streak * 0.9;
        sea += vec3f(0.5, 0.58, 0.7) * u.fx.x * streak * 0.6;
        col = mix(sea, col, smoothstep(horizon - 0.004, horizon, uv.y));
    }
    // Distant headlands on the far horizon, paler with distance.
    let ridge = horizon + 0.035 * smoothstep(0.34, 0.06, uv.x) * (0.6 + 0.4 * fbm(vec2f(uv.x * 7.0, 2.0)))
              + 0.012 * fbm(vec2f(uv.x * 23.0, 5.0)) * smoothstep(0.34, 0.1, uv.x);
    if (uv.y < ridge && uv.y > horizon - 0.002 && uv.x < 0.36) {
        col = mix(vec3f(0.10, 0.13, 0.14), FOG * 0.6, 0.45);
    }
    col = mix(col, FOG * 0.55, exp(-abs(uv.y - horizon) * 22.0) * 0.45);

    // The cliff the lighthouse stands on.
    let cx = uv.x - par.x * 0.012;
    let top = cliffTop(cx);
    if (uv.y < top) {
        let strata = fbm(vec2f(p.x * 6.0, uv.y * 26.0));
        let cracks = smoothstep(0.45, 0.5, noise(vec2f(p.x * 22.0, uv.y * 3.0))) * 0.4;
        var rock = vec3f(0.028, 0.034, 0.038) + vec3f(0.07, 0.074, 0.078) * (strata - cracks * 0.3) * smoothstep(0.0, 0.48, uv.y);
        let rim = exp(-(top - uv.y) * 55.0);
        // Lamp light spills onto the cliff top near the tower.
        let near = exp(-pow((p.x - lampX) * 2.2, 2.0));
        rock += AMBER * rim * (0.05 + 0.12 * facingMax()) * near + AMBER * beam * 0.06;
        rock += vec3f(0.35, 0.4, 0.5) * u.fx.x * rim * 0.25;
        let surf = exp(-abs(uv.y - 0.34) * 70.0) * (0.5 + 0.5 * noise(vec2f(p.x * 40.0, t * 2.0)))
                 * smoothstep(0.62, 0.50, cx);
        rock = mix(rock, vec3f(0.30, 0.34, 0.35), surf * 0.35);
        col = rock;
    }
    return vec4f(max(col, vec3f(0.0)) * tint(), 1.0);
}

// ───────────────────────────── the lighthouse ─────────────────────────────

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
    @location(2) @interpolate(flat) material: u32,
};

@vertex
fn vs_mesh(v: MIn) -> MOut {
    let m = palette[v.node.x];
    let world = m * vec4f(v.pos, 1.0);
    var o: MOut;
    o.clip = u.viewProj * world;
    o.wpos = world.xyz;
    o.wnrm = (m * vec4f(v.nrm, 0.0)).xyz;
    o.material = u32(v.material + 0.5);
    return o;
}

// Material numbers come from background.luau's MATERIALS map.
fn albedo(m: u32) -> vec3f {
    switch m {
        case 0u: { return vec3f(0.165, 0.172, 0.188); }  // StoneDark
        case 1u: { return vec3f(0.79, 0.75, 0.66); }     // StoneLight
        case 2u: { return vec3f(0.55, 0.53, 0.47); }     // StoneBase
        case 3u: { return vec3f(0.11, 0.12, 0.13); }     // Iron
        case 4u: { return vec3f(0.13, 0.20, 0.23); }     // Glass
        case 5u: { return vec3f(1.0, 0.84, 0.56); }      // Lamp
        case 6u: { return vec3f(0.95, 0.72, 0.39); }     // WindowLit
        case 7u: { return vec3f(0.29, 0.20, 0.14); }     // Wood
        case 8u: { return vec3f(0.49, 0.47, 0.41); }     // Cottage
        case 9u: { return vec3f(0.22, 0.25, 0.29); }     // Slate
        case 10u: { return vec3f(0.29, 0.29, 0.27); }    // Rock
        default: { return vec3f(0.36, 0.37, 0.24); }     // Moss
    }
}

fn shade(i: MOut, ff: bool) -> vec3f {
    let m = i.material;
    var n = normalize(i.wnrm);
    if (!ff) { n = -n; }
    let v = normalize(u.cam.xyz - i.wpos);
    let base = albedo(m);
    let t = u.res.z;

    if (m == 5u) {
        // The lamp itself: hot core, brightest when an arm faces us.
        let pulse = 0.9 + 0.1 * u.lampW.w;
        return AMBER * (1.6 + 1.4 * facingMax()) * pulse + vec3f(0.4, 0.3, 0.15);
    }

    // Night: cool hemisphere fill, a moon from behind-left for the rim.
    let hemi = mix(vec3f(0.035, 0.04, 0.045), vec3f(0.11, 0.13, 0.145), n.y * 0.5 + 0.5);
    var light = hemi;
    let moonDir = normalize(vec3f(-0.75, 0.55, -0.35));
    light += MOON * 0.34 * max(dot(n, moonDir), 0.0);
    let rim = pow(1.0 - max(dot(n, v), 0.0), 3.0);
    light += MOON * 0.6 * rim * max(dot(n, moonDir) + 0.5, 0.0);

    // The lamp lights the gallery, cap and the top of the tower.
    let toLamp = u.lampW.xyz - i.wpos;
    let dl = length(toLamp);
    let lampFall = 1.0 / (1.0 + dl * dl * 0.06);
    light += AMBER * (0.9 + 0.8 * facingMax()) * lampFall * (0.35 + 0.65 * max(dot(n, toLamp / max(dl, 1e-3)), 0.0));

    // Lightning: a hard cool flash from the front-left.
    let flashDir = normalize(vec3f(-0.4, 0.7, 0.6));
    light += vec3f(0.75, 0.82, 1.0) * u.fx.x * (0.35 + 1.4 * max(dot(n, flashDir), 0.0));

    var col = base * light;

    // Iron and wet stone catch a little specular from the lamp and the moon.
    let wet = select(0.25, 0.6, m == 3u || m == 9u);
    let hLamp = normalize(toLamp / max(dl, 1e-3) + v);
    col += AMBER * pow(max(dot(n, hLamp), 0.0), 40.0) * lampFall * wet * 1.5;
    let hMoon = normalize(moonDir + v);
    col += MOON * pow(max(dot(n, hMoon), 0.0), 30.0) * wet * 0.12;

    // Lit windows, each with its own slow candle flicker.
    if (m == 6u) {
        let k = floor(i.wpos * 0.9);
        let f = noise(vec2f(dot(k, vec3f(1.7, 9.2, 3.1)), t * 1.3));
        col = base * (0.55 + 0.35 * f) + AMBER * 0.15;
    }
    // The rock base melts into the cliff it stands on.
    let ground = smoothstep(0.4, -2.2, i.wpos.y);
    col = mix(col, vec3f(0.03, 0.036, 0.04) + vec3f(0.35, 0.4, 0.5) * u.fx.x * 0.08, ground * 0.92);
    // A breath of sea haze so the tower sits in the air.
    col = mix(col, FOG * 0.22, 0.12);
    return col * tint();
}

@fragment
fn fs_mesh(i: MOut, @builtin(front_facing) ff: bool) -> @location(0) vec4f {
    if (i.material == 4u) { discard; }
    return vec4f(shade(i, ff), 1.0);
}

@fragment
fn fs_glass(i: MOut, @builtin(front_facing) ff: bool) -> @location(0) vec4f {
    if (i.material != 4u) { discard; }
    var n = normalize(i.wnrm);
    if (!ff) { n = -n; }
    let v = normalize(u.cam.xyz - i.wpos);
    let fres = pow(1.0 - abs(dot(n, v)), 2.0);
    // Warm from the lamp inside, cool sheen at grazing angles.
    let warm = AMBER * (0.25 + 0.35 * facingMax());
    let col = warm * 0.5 + MOON * fres * 0.25 + vec3f(0.75, 0.82, 1.0) * u.fx.x * 0.2;
    let a = 0.22 + 0.4 * fres;
    return vec4f(col * a * tint(), a);
}

// ───────────────────────────── front: light and weather ─────────────────────────────
// Composed as out = A + dst * B, written premultiplied: rgb = A, alpha = 1 - B.

struct Comp { a: vec3f, b: f32 };

fn cAdd(c: Comp, g: vec3f) -> Comp { return Comp(c.a + g, c.b); }
fn cMix(c: Comp, goal: vec3f, f: f32) -> Comp { return Comp(c.a * (1.0 - f) + goal * f, c.b * (1.0 - f)); }
fn cMul(c: Comp, k: f32) -> Comp { return Comp(c.a * k, c.b * k); }

@fragment
fn fs_front(i: VOut) -> @location(0) vec4f {
    let t = u.res.z;
    let aspect = u.res.w;
    let uv = worldUv(i.uv);
    let par = u.parallax.xy;
    let p = vec2f(uv.x * aspect, uv.y);
    let moon = moonGlow(uv);
    var c = Comp(vec3f(0.0), 1.0);

    // Beam through the rain-filled air, lamp halo and the flare when an arm
    // faces the camera.
    let fogBeam = 0.55 + 0.45 * fbm(p * 4.0 + vec2f(t * 0.08, 0.0));
    let beam = beamAt(p);
    let lamp = vec2f(u.lamp.x * aspect, u.lamp.y);
    let dist = length(p - lamp);
    let face = facingMax();
    c = cAdd(c, AMBER * beam * fogBeam * 0.6);
    let glow = exp(-dist * dist * 900.0) * (0.5 + 1.2 * face) + exp(-dist * 8.0) * (0.06 + 0.22 * face * face);
    c = cAdd(c, AMBER * glow);
    // Horizontal anamorphic streak at full flare.
    let streakH = exp(-abs(p.y - lamp.y) * 260.0) * exp(-abs(p.x - lamp.x) * 3.5) * pow(face, 6.0);
    c = cAdd(c, AMBER * streakH * 0.35);

    // Rolling fog banks.
    let fogA = fbm(vec2f(p.x * 1.6 - t * 0.035 + par.x * 0.04, uv.y * 5.0));
    let fogB = fbm(vec2f(p.x * 2.6 + t * 0.05, uv.y * 7.0 + 3.0));
    let low = smoothstep(0.55, 0.0, uv.y);
    let fogAmt = (smoothstep(0.35, 0.8, fogA) * 0.45 + smoothstep(0.4, 0.85, fogB) * 0.3) * (0.35 + 0.65 * low);
    c = cMix(c, FOG * (0.42 + 0.35 * beam) + vec3f(0.05) * moon, fogAmt * 0.75);

    // Foreground: rocks and grass, bottom left.
    let gx = uv.x - par.x * 0.03;
    let groundTop = 0.10 + 0.07 * smoothstep(0.45, 0.0, gx) - 0.22 * smoothstep(0.40, 0.62, gx)
                  + (fbm(vec2f(gx * 14.0, 1.0)) - 0.5) * 0.06;
    let grass = (noise(vec2f(gx * 260.0, 0.0)) - 0.5) * 0.03 * smoothstep(0.5, 0.0, gx)
              * (1.0 + 0.4 * sin(t * 1.3 + gx * 30.0));
    if (uv.y < groundTop + grass) {
        c = cMix(c, vec3f(0.012, 0.016, 0.018) + AMBER * beam * 0.04, 1.0);
    }

    // Rain.
    let rp = vec2f(p.x * 90.0 + uv.y * 18.0, uv.y * 6.0 + t * 7.0);
    let cell = floor(rp);
    let r = hash21(cell);
    let streak = step(0.93, r) * smoothstep(0.0, 0.3, fract(rp.y)) * smoothstep(1.0, 0.6, fract(rp.y))
               * (1.0 - smoothstep(0.04, 0.12, abs(fract(rp.x) - 0.5)));
    c = cAdd(c, vec3f(0.5, 0.56, 0.6) * streak * 0.07 * (1.0 + beam * 3.0));

    // Readability: darken the menu side, dim for submenus.
    let menuShade = smoothstep(0.62, 0.0, uv.x) * 0.55;
    c = cMul(c, 1.0 - menuShade * (0.6 + 0.4 * (1.0 - uv.y)));
    c = cMul(c, 1.0 - u.fx.z * 0.35);

    // Fog surge (screen transitions).
    let surge = u.fx.y;
    if (surge > 0.001) {
        let s = fbm(vec2f(p.x * 2.2 - t * 0.4, uv.y * 3.0 + t * 0.1));
        c = cMix(c, FOG * (0.55 + 0.25 * s), smoothstep(0.0, 1.0, surge * (0.75 + 0.5 * s)));
    }

    // Film: grain, vignette, intro fade.
    let grain = hash21(uv * u.res.xy + fract(t * 13.0) * 100.0) - 0.5;
    c = cMul(c, 1.0 + grain * 0.12);
    let vg = uv - vec2f(0.55, 0.5);
    c = cMul(c, 1.0 - dot(vg, vg) * 0.9);
    c = cMul(c, u.fx.w);
    return vec4f(c.a, 1.0 - c.b);
}
