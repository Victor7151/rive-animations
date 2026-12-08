// Range 7: the indoor warehouse range.
//
// Two meshes, one pipeline (see range.luau):
//   the range (range.glb)     concrete, corrugated walls, steel, the targets
//   the soldier (soldier.glb) Mixamo X Bot, skinned, holding the KV-7
// Both share the uniforms; each has its own matrix palette. Materials are
// numbered by range.luau's MATERIALS map and shaded procedurally here: paper
// bullseyes, steel plates, hostile and no-shoot silhouettes, bullet holes.
//   fs_front  full screen, premultiplied: the scope, vignette and grain

struct U {
    res: vec4f,        // xy px, z time, w aspect
    viewProj: mat4x4f,
    cam: vec4f,        // xyz eye, w ads 0..1
    muzzle: vec4f,     // xyz muzzle (world), w flash 0..1
    aim: vec4f,        // xy aim point (uv, y down), z scope 0..1, w hurt flash (no-shoot hit)
    bodyA: vec4f,      // rifle paint rgb, w metallic
    bodyB: vec4f,      // camo rgb, w camo amount
    accent: vec4f,     // rgb, w ember veins
    glow: vec4f,       // rgb, w intensity
    holes: array<vec4f, 48>, // x node (palette index), y u, z v (face-local), w 1 = steel splash
};

const PALETTE = 192;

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

fn fbm(p: vec3f) -> f32 {
    return noise3(p) * 0.55 + noise3(p * 2.7) * 0.3 + noise3(p * 7.1) * 0.15;
}

// ───────────────────────────── mesh ─────────────────────────────

struct VIn {
    @location(0) pos: vec3f,
    @location(1) nrm: vec3f,
    @location(2) joints: vec4<u32>,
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
    @location(4) @interpolate(flat) node: u32,
};

@vertex
fn vs_mesh(v: VIn) -> MOut {
    let m = palette[v.joints.x] * v.weights.x
        + palette[v.joints.y] * v.weights.y
        + palette[v.joints.z] * v.weights.z
        + palette[v.joints.w] * v.weights.w;
    let world = m * vec4f(v.pos, 1.0);
    var o: MOut;
    o.clip = u.viewProj * world;
    o.wpos = world.xyz;
    o.wnrm = (m * vec4f(v.nrm, 0.0)).xyz;
    o.lpos = v.pos;
    o.material = u32(v.material + 0.5);
    o.node = v.joints.x;
    return o;
}

struct Mat { albedo: vec3f, metal: f32, rough: f32, emit: vec3f, nrm: vec3f };

// Bullet holes on this face: returns (darkness, steel splash).
fn holes(node: u32, p: vec2f) -> vec2f {
    var dark = 0.0;
    var splash = 0.0;
    for (var k = 0; k < 48; k++) {
        let h = u.holes[k];
        if (u32(h.x + 0.5) != node || h.x < 0.0) { continue; }
        let d = length(p - h.yz);
        if (h.w > 0.5) {
            splash = max(splash, 1.0 - smoothstep(0.012, 0.03, d));
        } else {
            dark = max(dark, 1.0 - smoothstep(0.0045, 0.008, d));
            dark = max(dark, 0.35 * (1.0 - smoothstep(0.008, 0.016, d)));
        }
    }
    return vec2f(dark, splash);
}

fn surface(m: u32, i: MOut, nIn: vec3f) -> Mat {
    var o: Mat;
    o.albedo = vec3f(0.5);
    o.metal = 0.0;
    o.rough = 0.8;
    o.emit = vec3f(0.0);
    o.nrm = nIn;
    let w = i.wpos;
    let l = i.lpos;
    let t = u.res.z;
    switch m {
        case 0u: { // Concrete: mottled, with saw-cut joints every 4 m and tyre scuffs
            let n = fbm(w * vec3f(1.3, 1.3, 1.3));
            let fine = noise3(w * 31.0);
            o.albedo = vec3f(0.36, 0.355, 0.345) * (0.78 + 0.32 * n) * (0.94 + 0.1 * fine);
            let jx = abs(fract(w.x / 4.0 + 0.5) - 0.5) * 4.0;
            let jz = abs(fract(w.z / 4.0 + 0.5) - 0.5) * 4.0;
            let joint = 1.0 - smoothstep(0.0, 0.025, min(jx, jz));
            o.albedo *= 1.0 - joint * 0.55;
            o.rough = 0.62 - 0.12 * smoothstep(0.6, 0.85, n);
        }
        case 1u: { // Wall: corrugated cladding with grime near the floor
            let along = select(w.x, w.z, abs(nIn.x) > 0.5);
            let rib = sin(along * 21.0);
            o.albedo = vec3f(0.30, 0.32, 0.33) * (0.9 + 0.1 * rib) * (0.85 + 0.3 * fbm(w * 0.7));
            o.albedo *= mix(0.55, 1.0, smoothstep(0.0, 2.5, w.y));
            o.metal = 0.35;
            o.rough = 0.5;
            if (abs(nIn.x) > 0.5) {
                o.nrm = normalize(nIn + vec3f(0.0, 0.0, cos(along * 21.0) * 0.25));
            } else {
                o.nrm = normalize(nIn + vec3f(cos(along * 21.0) * 0.25, 0.0, 0.0));
            }
        }
        case 2u: { o.albedo = vec3f(0.12, 0.125, 0.13) * (0.85 + 0.3 * fbm(w * 3.0)); o.metal = 0.7; o.rough = 0.45; } // Steel
        case 3u: { // Wood: plywood grain
            let g = noise3(vec3f(w.x * 3.0, w.y * 40.0, w.z * 3.0) + l * 9.0);
            o.albedo = vec3f(0.48, 0.34, 0.2) * (0.8 + 0.35 * g);
            o.rough = 0.7;
        }
        case 4u: { // Paper bullseye: 10 rings, 3 cm apart, the inner six on black
            let r = length(l.xy);
            let ring = floor(r / 0.03);
            let inBlack = r < 0.12;
            var c = select(vec3f(0.9, 0.88, 0.82), vec3f(0.06, 0.06, 0.065), inBlack);
            let edge = abs(fract(r / 0.03 + 0.5) - 0.5) * 0.03;
            let lineCol = select(vec3f(0.06), vec3f(0.85), inBlack);
            c = mix(lineCol, c, smoothstep(0.0008, 0.0022, edge));
            if (r < 0.012) { c = vec3f(0.9, 0.2, 0.12); }
            if (ring > 9.0) { c = vec3f(0.92, 0.9, 0.84); }
            let h = holes(i.node, l.xy);
            o.albedo = mix(c, vec3f(0.02), h.x) * (0.92 + 0.08 * noise3(w * 40.0));
            o.rough = 0.95;
        }
        case 5u: { // Steel plate: painted white, splashed where it is hit
            let h = holes(i.node, l.xy);
            let chip = h.y * smoothstep(0.35, 0.6, noise3(vec3f(l.xy * 90.0, 3.0)) + h.y * 0.4);
            o.albedo = mix(vec3f(0.86, 0.86, 0.83), vec3f(0.55, 0.56, 0.58), chip);
            o.metal = mix(0.1, 0.9, chip);
            o.rough = mix(0.5, 0.25, chip);
        }
        case 6u: { // Hostile silhouette: dark red, scoring zones in light lines
            let p = l.xy;
            let head = length(p - vec2f(0.0, 0.33));
            let chest = length((p - vec2f(0.0, -0.08)) * vec2f(1.0, 0.75));
            var c = vec3f(0.42, 0.07, 0.06);
            let line = (1.0 - smoothstep(0.003, 0.006, abs(head - 0.06)))
                + (1.0 - smoothstep(0.003, 0.006, abs(chest - 0.1)))
                + (1.0 - smoothstep(0.003, 0.006, abs(chest - 0.18)));
            c = mix(c, vec3f(0.85, 0.6, 0.5), clamp(line, 0.0, 1.0) * 0.8);
            let h = holes(i.node, p);
            o.albedo = mix(c, vec3f(0.01), h.x);
            o.rough = 0.9;
        }
        case 7u: { // No-shoot silhouette: pale blue with open white hands and a band
            let p = l.xy;
            var c = vec3f(0.62, 0.76, 0.9);
            let band = abs(p.x + p.y * 0.6) < 0.06;
            if (band) { c = vec3f(0.95, 0.95, 0.95); }
            let handL = length(p - vec2f(-0.16, 0.06)) < 0.05;
            let handR = length(p - vec2f(0.16, 0.06)) < 0.05;
            if (handL || handR) { c = vec3f(0.98, 0.98, 0.98); }
            let h = holes(i.node, p);
            o.albedo = mix(c, vec3f(0.02), h.x);
            o.rough = 0.9;
        }
        case 8u: { o.albedo = vec3f(0.0); o.emit = vec3f(1.0, 0.96, 0.86) * 5.0; }   // Lamp
        case 9u: { o.albedo = vec3f(0.85, 0.62, 0.06) * (0.8 + 0.2 * fbm(w * 6.0)); o.rough = 0.55; } // Paint
        case 10u: { o.albedo = vec3f(0.05, 0.055, 0.06); o.rough = 0.6; }            // Sign
        case 11u: { o.albedo = vec3f(0.88, 0.88, 0.84); o.rough = 0.6; }             // SignText
        case 12u: { o.albedo = vec3f(0.42, 0.37, 0.27) * (0.75 + 0.4 * fbm(w * 5.0)); o.rough = 0.95; } // Sandbag
        case 13u: { o.albedo = vec3f(0.05, 0.05, 0.052) * (0.7 + 0.6 * fbm(w * 2.0)); o.rough = 0.95; } // Backstop
        case 14u: { o.albedo = vec3f(0.32, 0.33, 0.35); o.metal = 0.85; o.rough = 0.35; } // Rail
        case 15u: { // Acoustic panel: perforated
            let along = select(w.x, w.z, abs(nIn.x) > 0.5);
            let dots = length(fract(vec2f(along, w.y) * 14.0) - 0.5);
            o.albedo = vec3f(0.13, 0.15, 0.17) * (0.85 + 0.15 * smoothstep(0.18, 0.25, dots));
            o.rough = 0.9;
        }
        // ── the rifle (Armory's materials, recoloured by the finish) ──
        case 16u: {
            let q = floor(l * 70.0) / 70.0;
            let n = noise3(q * 11.0) * 0.65 + noise3(q * 27.0) * 0.35;
            let camo = smoothstep(0.52, 0.56, n) * u.bodyB.w;
            o.albedo = mix(u.bodyA.rgb, u.bodyB.rgb, camo);
            o.metal = u.bodyA.w;
            o.rough = mix(0.32, 0.55, camo);
            let vn = noise3(l * 22.0 + vec3f(0.0, t * 0.25, 0.0));
            let vein = 1.0 - smoothstep(0.0, 0.035, abs(vn - 0.5));
            o.emit = u.glow.rgb * vein * u.accent.w * 1.6;
        }
        case 17u: { o.albedo = vec3f(0.085, 0.092, 0.105); o.rough = 0.55; }
        case 18u: { o.albedo = vec3f(0.55, 0.57, 0.6); o.metal = 1.0; o.rough = 0.26; }
        case 19u: { o.albedo = u.accent.rgb; o.metal = 0.25; o.rough = 0.36; }
        case 20u: { o.albedo = vec3f(0.0); o.emit = u.glow.rgb * u.glow.w; }
        case 21u: { o.albedo = vec3f(0.02, 0.06, 0.09); o.rough = 0.05; o.emit = vec3f(0.05, 0.25, 0.4) * 0.4; }
        case 22u: { o.albedo = vec3f(0.055, 0.058, 0.062); o.rough = 0.85; }
        // ── the soldier ──
        case 24u: { o.albedo = vec3f(0.30, 0.33, 0.37); o.metal = 0.1; o.rough = 0.42; }  // X Bot shell
        case 25u: { o.albedo = vec3f(0.85, 0.36, 0.12); o.metal = 0.2; o.rough = 0.5; }   // joints
        default: { o.albedo = vec3f(0.5, 0.0, 0.5); }
    }
    return o;
}

// Lamps (glTF space): the six over the centre, six on the sides, all hanging,
// all shining down.
fn lampPos(k: i32) -> vec3f {
    if (k < 6) { return vec3f(0.0, 5.4, select(1.0 + f32(k) * 8.0, 1.5, k == 0)); }
    let j = k - 6;
    let side = select(-5.0, 5.0, (j % 2) == 1);
    return vec3f(side, 6.25, 5.0 + f32(j / 2) * 16.0);
}

@fragment
fn fs_mesh(i: MOut, @builtin(front_facing) ff: bool) -> @location(0) vec4f {
    var n0 = normalize(i.wnrm);
    if (!ff) { n0 = -n0; }
    let mt = surface(i.material, i, n0);
    let n = mt.nrm;
    let v = normalize(u.cam.xyz - i.wpos);
    let ndv = max(dot(n, v), 0.0);

    // Ambient: cool from above, warm bounce from the concrete.
    var diffuse = mix(vec3f(0.17, 0.16, 0.15), vec3f(0.26, 0.28, 0.31), n.y * 0.5 + 0.5);
    var spec = vec3f(0.0);
    let gloss = mix(160.0, 10.0, mt.rough);
    for (var k = 0; k < 12; k++) {
        var lp = lampPos(k);
        var col = vec3f(1.0, 0.95, 0.85) * select(15.0, 8.0, k >= 6);
        let L = lp - i.wpos;
        let d2 = dot(L, L);
        let ld = L * inverseSqrt(d2);
        let cone = 0.25 + 0.75 * pow(max(-ld.y, 0.0), 1.2);
        let att = col * cone / (1.0 + d2 * 0.09);
        diffuse += att * max(dot(n, ld), 0.0);
        let hv = normalize(ld + v);
        spec += att * pow(max(dot(n, hv), 0.0), gloss) * (1.0 - mt.rough) * 1.5;
    }
    // Muzzle flash lights the stall.
    if (u.muzzle.w > 0.0) {
        let L = u.muzzle.xyz - i.wpos;
        let d2 = dot(L, L);
        diffuse += vec3f(1.0, 0.6, 0.25) * u.muzzle.w * 3.0 * max(dot(n, normalize(L)), 0.0) / (1.0 + d2 * 2.0);
    }

    // Fake occlusion: floor darker at the walls and under the counter, a soft shadow under the shooter.
    var ao = 1.0;
    if (i.material == 0u) {
        ao *= mix(0.45, 1.0, smoothstep(7.9, 6.2, abs(i.wpos.x)));
        ao *= mix(0.5, 1.0, smoothstep(0.0, 0.9, length(i.wpos.xz - vec2f(0.0, 0.05))));
        let under = smoothstep(0.6, 1.3, i.wpos.z) * (1.0 - smoothstep(1.3, 1.6, i.wpos.z)) * (1.0 - smoothstep(4.9, 5.3, abs(i.wpos.x)));
        ao *= 1.0 - 0.5 * under;
        // Shadows of target bases: soft dark blobs in the lanes.
        ao *= mix(0.7, 1.0, smoothstep(0.0, 0.25, abs(fract(i.wpos.z / 4.0) - 0.5) + 0.25));
    }
    if (i.material >= 24u) { ao *= mix(0.6, 1.0, smoothstep(0.0, 1.2, i.wpos.y)); }

    let f0 = mix(vec3f(0.04), mt.albedo, mt.metal);
    let fres = f0 + (1.0 - f0) * pow(1.0 - ndv, 5.0);
    var col = mt.albedo * (1.0 - mt.metal * 0.85) * diffuse * ao;
    col += spec * mix(vec3f(1.0), mt.albedo + 0.2, mt.metal) * ao;
    // A dim reflection of the lit ceiling for metals and glossy floors.
    let r = reflect(-v, n);
    col += fres * mix(vec3f(0.05, 0.055, 0.06), vec3f(0.28, 0.27, 0.25), smoothstep(-0.2, 0.8, r.y)) * (1.0 - mt.rough * 0.7) * ao;
    col += mt.emit;

    // Haze: the far end of the range fades into the dark.
    let dist = length(i.wpos - u.cam.xyz);
    let haze = 1.0 - exp(-dist * 0.018);
    col = mix(col, vec3f(0.09, 0.095, 0.1), haze * 0.6);

    // Filmic tone map.
    col = 1.0 - exp(-col * 1.7);
    return vec4f(col, 1.0);
}

// ───────────────────────────── full-screen front ─────────────────────────────

struct FOut {
    @builtin(position) pos: vec4f,
    @location(0) uv: vec2f, // 0..1, y down
};

@vertex
fn vs_full(@builtin(vertex_index) vi: u32) -> FOut {
    var pts = array<vec2f, 3>(vec2f(-1.0, -1.0), vec2f(3.0, -1.0), vec2f(-1.0, 3.0));
    var o: FOut;
    o.pos = vec4f(pts[vi], 0.0, 1.0);
    o.uv = vec2f(pts[vi].x * 0.5 + 0.5, 0.5 - pts[vi].y * 0.5);
    return o;
}

@fragment
fn fs_front(i: FOut) -> @location(0) vec4f {
    let res = u.res.xy;
    let px = i.uv * res;
    // Vignette and grain.
    let c = i.uv - 0.5;
    var a = smoothstep(0.35, 0.95, length(c * vec2f(u.res.w, 1.0) * 0.85)) * 0.55;
    var rgb = vec3f(0.0);
    let g = hash31(vec3f(floor(px), floor(u.res.z * 30.0))) - 0.5;
    a = clamp(a + g * 0.03, 0.0, 1.0);

    // Scope: everything outside the lens goes black, a thin ring at the edge.
    let s = u.aim.z;
    if (s > 0.001) {
        let d = length((px - u.aim.xy * res)) / res.y;
        let lens = 0.42;
        let outside = smoothstep(lens - 0.004, lens + 0.004, d);
        let ringV = (1.0 - smoothstep(0.0, 0.012, abs(d - lens))) * 0.6;
        let inner = smoothstep(lens * 0.55, lens, d) * 0.35; // lens darkening at the rim
        let sa = max(outside, inner);
        rgb = mix(rgb, vec3f(0.02, 0.03, 0.03), s * ringV);
        a = max(a, s * max(sa, ringV));
    }
    // No-shoot hit: the edges flash red.
    if (u.aim.w > 0.0) {
        let e = smoothstep(0.25, 0.75, length(c * vec2f(u.res.w, 1.0)));
        let ha = u.aim.w * e * 0.6;
        rgb = (rgb * a + vec3f(0.8, 0.05, 0.05) * ha) / max(a + ha, 0.0001);
        a = a + ha - a * ha;
    }
    return vec4f(rgb * a, a);
}
