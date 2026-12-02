// Energy shield dome: translucent cyan, hexagon cells, fresnel edge glow,
// impact flash and ripples, cracks and a red shift when damaged.
// The uniform block matches scene.wgsl and main.luau.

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
const DOME_CENTER = vec3f(0.0, 0.0737, 0.0);
const HEX_SCALE = 7.0;
const RIPPLE_LIFE = 1.6;
const RIPPLE_SPEED = 1.9; // radians of arc per second on the unit dome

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
fn vs_shield(v: VIn) -> VOut {
    var o: VOut;
    let world = u.model * vec4f(v.pos, 1.0);
    o.clip = u.viewProj * world;
    o.wpos = world.xyz;
    o.wnrm = (u.model * vec4f(v.nrm, 0.0)).xyz;
    o.opos = v.pos;
    o.onrm = v.nrm;
    return o;
}

fn fmod2(x: vec2f, y: vec2f) -> vec2f {
    return x - y * floor(x / y);
}

fn hash21(p: vec2f) -> f32 {
    return fract(sin(dot(p, vec2f(127.1, 311.7))) * 43758.5453);
}

fn hash33(p: vec3f) -> vec3f {
    let q = vec3f(
        dot(p, vec3f(127.1, 311.7, 74.7)),
        dot(p, vec3f(269.5, 183.3, 246.1)),
        dot(p, vec3f(113.5, 271.9, 124.6)));
    return fract(sin(q) * 43758.5453);
}

// x: distance to the cell edge (0 on the edge, ~0.5 at the centre)
// yz: cell id
fn hexCell(uv: vec2f) -> vec3f {
    let r = vec2f(1.0, 1.7320508);
    let h = r * 0.5;
    let a = fmod2(uv, r) - h;
    let b = fmod2(uv - h, r) - h;
    var gv = a;
    if (dot(b, b) < dot(a, a)) { gv = b; }
    let q = abs(gv);
    let d = max(dot(q, normalize(r)), q.x);
    return vec3f(0.5 - d, uv - gv);
}

// Cellular noise: x = F2 - F1 (small on cell borders), y = hash of nearest cell.
fn cracks(p: vec3f) -> vec2f {
    let cell = floor(p);
    let f = fract(p);
    var f1 = 8.0;
    var f2 = 8.0;
    var id = 0.0;
    for (var z = -1; z <= 1; z++) {
        for (var y = -1; y <= 1; y++) {
            for (var x = -1; x <= 1; x++) {
                let o = vec3f(f32(x), f32(y), f32(z));
                let h = hash33(cell + o);
                let d = length(o + h - f);
                if (d < f1) {
                    f2 = f1;
                    f1 = d;
                    id = h.x;
                } else if (d < f2) {
                    f2 = d;
                }
            }
        }
    }
    return vec2f(f2 - f1, id);
}

@fragment
fn fs_shield(i: VOut, @builtin(front_facing) ff: bool) -> @location(0) vec4f {
    let t = u.cam.w;
    let power = u.params.x;
    let damage = clamp(u.params.y, 0.0, 1.0);
    let flash = u.params.z;
    let health = u.params.w;

    let n = normalize(i.wnrm);
    let v = normalize(u.cam.xyz - i.wpos);
    let fres = pow(1.0 - abs(dot(n, v)), 2.6);

    // Hexagon cells, projected three ways and blended by the normal.
    let on = normalize(i.onrm);
    var w = pow(abs(on), vec3f(4.0));
    w = w / (w.x + w.y + w.z);
    let hx = hexCell(i.opos.zy * HEX_SCALE);
    let hy = hexCell(i.opos.xz * HEX_SCALE);
    let hz = hexCell(i.opos.xy * HEX_SCALE);
    let edge = hx.x * w.x + hy.x * w.y + hz.x * w.z;
    var cellId = hz.yz;
    if (w.x > w.y && w.x > w.z) { cellId = hx.yz; }
    if (w.y > w.x && w.y > w.z) { cellId = hy.yz; }
    let line = 1.0 - smoothstep(0.015, 0.07, edge);
    let cellRand = hash21(cellId);
    let cellPulse = 0.5 + 0.5 * sin(t * 1.7 + cellRand * 6.2831853);

    // Impact flash and ripple rings, measured as arc length on the dome.
    let dir = normalize(i.opos - DOME_CENTER);
    var ripple = 0.0;
    var impact = 0.0;
    for (var k = 0; k < 4; k++) {
        let hit = u.hits[k];
        if (hit.w < 0.0 || hit.w > RIPPLE_LIFE) { continue; }
        let hdir = normalize(hit.xyz - DOME_CENTER);
        let arc = acos(clamp(dot(dir, hdir), -1.0, 1.0));
        let radius = hit.w * RIPPLE_SPEED;
        let life = 1.0 - hit.w / RIPPLE_LIFE;
        let ring = exp(-pow((arc - radius) * 7.0, 2.0));
        let ring2 = exp(-pow((arc - radius * 0.62) * 11.0, 2.0)) * 0.55;
        ripple += (ring + ring2) * life * life;
        impact += exp(-arc * arc * 30.0) * exp(-hit.w * 3.5);
    }

    // Cracks grow as health drops below 40%.
    let low = clamp((0.4 - health) / 0.4, 0.0, 1.0);
    let coverage = damage * (0.35 + 0.65 * low);
    let cr = cracks(i.opos * 3.2 + vec3f(0.0, 7.0, 0.0));
    let crackMask = step(cr.y, coverage);
    let crackLine = (1.0 - smoothstep(0.0, 0.045, cr.x)) * crackMask;
    let crackHalo = (1.0 - smoothstep(0.0, 0.16, cr.x)) * crackMask;
    let crackFlicker = 0.75 + 0.25 * sin(t * 23.0 + cr.y * 50.0);

    let col = mix(CYAN, RED, damage);
    // Glow bands near the ground ring.
    let baseGlow = exp(-max(i.opos.y - DOME_CENTER.y, 0.0) * 18.0);

    var glow = 0.0;
    glow += fres * 1.15;
    glow += line * (0.22 + 0.55 * fres) * (0.7 + 0.3 * cellPulse);
    glow += ripple * (0.8 + 1.8 * line);
    glow += baseGlow * 0.6;
    glow += flash * (0.35 + 0.8 * line);
    var rgb = col * glow;
    rgb += vec3f(1.0, 0.95, 0.9) * impact * 1.6;
    rgb += mix(col, vec3f(1.0), 0.5) * ripple * line * 0.9;
    rgb += mix(vec3f(1.0, 0.55, 0.3), vec3f(1.0, 0.9, 0.8), crackLine) * (crackLine * 1.6 + crackHalo * 0.35) * crackFlicker;

    var alpha = 0.05 + 0.035 * cellPulse + glow * 0.35 + crackLine * 0.5 + impact * 0.5;
    var faceGain = 1.0;
    if (!ff) { faceGain = 0.45; }
    alpha = clamp(alpha, 0.0, 0.92) * power * faceGain;
    rgb = rgb * power * faceGain;
    // Premultiplied output: colour adds light on top of what alpha darkens.
    return vec4f(rgb, alpha);
}
