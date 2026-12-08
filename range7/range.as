import { Audio, AudioSound, AudioSource } from "rive/audio";
import { Box, Box_Vector } from "rive/box";
import { Buffer } from "rive/buffer";
import { Color } from "rive/color";
import { PropertyNumber, PropertyString, PropertyTrigger, ViewModel } from "rive/data";
import { KeyboardEvent, PointerEvent } from "rive/events";
import { formatFixed, formatInt, formatNumber } from "rive/format";
import { GPUBindGroup, GPUBindGroupLayout, GPUBindGroupUBO, GPUBlendState, GPUBuffer, GPUCanvas, GPUColorAttachment, GPUColorTargetDesc, GPUDepthStencilDesc, GPUPassDesc, GPUPipeline, GPUPipelineDesc, GPURenderPass, GPUShaderModule, GPUTexture, GPUTextureDesc, GPUTextureView, GPUVertexAttribute, GPUVertexBufferLayout } from "rive/gpu";
import { BlendFactor, BlendOp, BufferUsage, CompareFunction, CullMode, IndexFormat, LoadOp, StoreOp, TextureFormat, VertexFormat } from "rive/gpu_enums";
import { Context, Layout } from "rive/host";
import { ImageFilter, ImageSampler, ImageWrap } from "rive/image";
import { Mat2D } from "rive/mat2d";
import { Mat4 } from "rive/mat4";
import { clock } from "rive/os";
import { BlendMode, Gradient, GradientStop, Paint, PaintStyle, StrokeCap } from "rive/paint";
import { Path } from "rive/path";
import { Renderer } from "rive/renderer";
import { Vector } from "rive/vector";

function __luaMod(a: f64, b: f64): f64 {
    return a - Math.floor(a / b) * b;
}

function __luaSpace(c: i32): bool {
    return c == 32 || (c >= 9 && c <= 13);
}

function __luaDigit(c: i32): i32 {
    if (c >= 48 && c <= 57) {
        return c - 48;
    }
    c |= 32;
    return c >= 97 && c <= 122 ? c - 87 : 99;
}

// Luau's tonumber: spaces aside the whole string is one number, else nil;
// base 10 reads what strtod does and other bases what strtoull does.
function __luaToNumber(s: string, base: f64 = 10): Box<f64>? {
    let radix = <i32>base;
    let n = s.length;
    let i = 0;
    while (i < n && __luaSpace(s.charCodeAt(i))) {
        i++;
    }
    let start = i;
    let negative = i < n && s.charCodeAt(i) == 45;
    if (negative || (i < n && s.charCodeAt(i) == 43)) {
        i++;
    }
    let head = s.substring(i, i + 8).toLowerCase();
    let value: f64 = 0;
    if (radix != 10) {
        if (radix < 2 || radix > 36) {
            abort("invalid argument #2 to 'tonumber' (base out of range)");
        }
        if (radix == 16 && head.startsWith("0x")) {
            i += 2;
        }
        let from = i;
        let bits: u64 = 0;
        let overflow = false;
        for (; i < n && __luaDigit(s.charCodeAt(i)) < radix; i++) {
            let digit = <u64>__luaDigit(s.charCodeAt(i));
            overflow = overflow || bits > (u64.MAX_VALUE - digit) / <u64>radix;
            bits = bits * <u64>radix + digit;
        }
        if (i == from) {
            return null;
        }
        // strtoull saturates past 64 bits whatever the sign.
        value = overflow ? <f64>u64.MAX_VALUE : <f64>(negative ? <u64>0 - bits : bits);
    } else if (head.startsWith("0x") && __luaDigit(head.charCodeAt(2)) < 16) {
        i += 2;
        while (i < n && __luaDigit(s.charCodeAt(i)) < 16) {
            i++;
        }
        value = parseInt(s.substring(start, i), 16);
    } else if (head.startsWith("inf")) {
        i += head.startsWith("infinity") ? 8 : 3;
        value = negative ? -Infinity : Infinity;
    } else if (head.startsWith("nan")) {
        i += 3;
        // strtod also reads nan(chars) of letters, digits and _.
        if (i < n && s.charCodeAt(i) == 40) {
            let j = i + 1;
            while (j < n && (__luaDigit(s.charCodeAt(j)) < 36 || s.charCodeAt(j) == 95)) {
                j++;
            }
            if (j < n && s.charCodeAt(j) == 41) {
                i = j + 1;
            }
        }
        value = NaN;
    } else {
        let digits = 0;
        for (; i < n && __luaDigit(s.charCodeAt(i)) < 10; i++) {
            digits++;
        }
        if (i < n && s.charCodeAt(i) == 46) {
            for (i++; i < n && __luaDigit(s.charCodeAt(i)) < 10; i++) {
                digits++;
            }
        }
        if (digits == 0) {
            return null;
        }
        if (i < n && (s.charCodeAt(i) | 32) == 101) {
            let j = i + 1;
            if (j < n && (s.charCodeAt(j) == 43 || s.charCodeAt(j) == 45)) {
                j++;
            }
            if (j < n && __luaDigit(s.charCodeAt(j)) < 10) {
                while (j < n && __luaDigit(s.charCodeAt(j)) < 10) {
                    j++;
                }
                i = j;
            }
        }
        value = parseFloat(s.substring(start, i));
    }
    while (i < n && __luaSpace(s.charCodeAt(i))) {
        i++;
    }
    return i == n ? new Box<f64>(value) : null;
}

// TODO annotate: these sites need the author; __Any stands for a type the checker could not name, __Refused for a construct with no AS form, and an assumed type came from how the value is used
//   line 453: dropped field label of GPUBuffer
//   line 452: dropped field label of GPUBuffer
//   line 578: dropped field label of GPUBuffer
//   line 579: dropped field label of GPUBuffer
//   line 580: dropped field label of GPUBuffer
//   line 1290: dropped field label of GPUTextureDesc

function __luaOr<T>(a: T, b: () => T): T {
    return a != null ? a : b();
}

function __luaNilString(v: string?): string {
    return v != null ? v! : "nil";
}

function __luaMap<K, V>(keys: Array<K>, values: Array<V>): Map<K, V> {
    let map = new Map<K, V>();
    for (let i = 0; i < keys.length; i++) {
        map.set(keys[i], values[i]);
    }
    return map;
}

function __luaSplit(s: string, excluded: string): Array<string> {
    let parts = new Array<string>();
    let start = -1;
    for (let i = 0; i <= s.length; i++) {
        let boundary = i == s.length || excluded.indexOf(s.charAt(i)) >= 0;
        if (boundary) {
            if (start >= 0) {
                parts.push(s.substring(start, i));
                start = -1;
            }
        } else if (start < 0) {
            start = i;
        }
    }
    return parts;
}

function __luaRandom(m: f64, n: f64 = NaN): f64 {
    let low: f64 = isNaN(n) ? <f64>1 : m;
    let high: f64 = isNaN(n) ? m : n;
    return Math.floor(Math.random() * (high - low + 1)) + low;
}

function __mat4Vec4(m: Mat4, x: f32, y: f32, z: f32, w: f32): Tuple4_1 {
    let out = new StaticArray<f32>(4);
    m.transformVec4(out, x, y, z, w);
    return new Tuple4_1(out[0], out[1], out[2], out[3]);
}

export class Tuple4_1 {
    v0: f64 = 0;
    v1: f64 = 0;
    v2: f64 = 0;
    v3: f64 = 0;

    constructor(v0: f64, v1: f64, v2: f64, v3: f64) {
        this.v0 = v0;
        this.v1 = v1;
        this.v2 = v2;
        this.v3 = v3;
    }
}

export class Tuple2_2 {
    v0: Box_Vector? = null;
    v1: Vector = Vector();

    constructor(v0: Box_Vector?, v1: Vector) {
        this.v0 = v0;
        this.v1 = v1;
    }
}

export class Tuple2_3 {
    v0: Vector = Vector();
    v1: bool = false;

    constructor(v0: Vector, v1: bool) {
        this.v0 = v0;
        this.v1 = v1;
    }
}

import * as GLTF from "gltf";
import * as Anim from "anim";
class Mesh {
    vbuf: GPUBuffer? = null;
    ibuf: GPUBuffer? = null;
    count: f64 = 0;
    
    constructor(count: f64 = 0, ibuf: GPUBuffer? = null, vbuf: GPUBuffer? = null) {
        this.count = count;
        this.ibuf = ibuf;
        this.vbuf = vbuf;
    }
}
class Posed {
    model: GLTF.Model? = null;
    mesh: Mesh? = null;
    anim: Anim.State? = null;
    idx: Map<string, f64> = new Map<string, f64>();
    
    constructor(anim: Anim.State? = null, idx: Map<string, f64> = new Map<string, f64>(), mesh: Mesh? = null, model: GLTF.Model? = null) {
        this.anim = anim;
        this.idx = idx;
        this.mesh = mesh;
        this.model = model;
    }
}
class Target {
    n: f64 = 0;
    kind: f64 = 0;
    half: f64 = 0;
    base: f64 = 0;
    flip: f64 = 0;
    hinge: f64 = 0;
    face: f64 = 0;
    alt: f64 = 0;
    faceNode: f64 = 0;
    altNode: f64 = 0;
    home: Vector = Vector();
    raise: f64 = 0;
    raiseWant: f64 = 0;
    up: f64 = 0;
    upWant: f64 = 0;
    civilian: bool = false;
    swing: f64 = 0;
    swingVel: f64 = 0;
    phase: f64 = 0;
    hits: f64 = 0;
    timer: f64 = 0;
    shownAt: f64 = 0;
    
    constructor(alt: f64 = 0, altNode: f64 = 0, base: f64 = 0, civilian: bool = false, face: f64 = 0, faceNode: f64 = 0, flip: f64 = 0, half: f64 = 0, hinge: f64 = 0, hits: f64 = 0, home: Vector = Vector(), kind: f64 = 0, n: f64 = 0, phase: f64 = 0, raise: f64 = 0, raiseWant: f64 = 0, shownAt: f64 = 0, swing: f64 = 0, swingVel: f64 = 0, timer: f64 = 0, up: f64 = 0, upWant: f64 = 0) {
        this.alt = alt;
        this.altNode = altNode;
        this.base = base;
        this.civilian = civilian;
        this.face = face;
        this.faceNode = faceNode;
        this.flip = flip;
        this.half = half;
        this.hinge = hinge;
        this.hits = hits;
        this.home = home;
        this.kind = kind;
        this.n = n;
        this.phase = phase;
        this.raise = raise;
        this.raiseWant = raiseWant;
        this.shownAt = shownAt;
        this.swing = swing;
        this.swingVel = swingVel;
        this.timer = timer;
        this.up = up;
        this.upWant = upWant;
    }
}
class Drill {
    title: string = "";
    goal: string = "";
    tip: string = "";
    targets: Array<f64> = new Array<f64>();
    mode: string = "";
    rounds: Box<f64>? = null;
    time: Box<f64>? = null;
    count: Box<f64>? = null;
    up: Box<f64>? = null;
    stars: Array<f64> = new Array<f64>();
    
    constructor(count: Box<f64>? = null, goal: string = "", mode: string = "", rounds: Box<f64>? = null, stars: Array<f64> = new Array<f64>(), targets: Array<f64> = new Array<f64>(), time: Box<f64>? = null, tip: string = "", title: string = "", up: Box<f64>? = null) {
        this.count = count;
        this.goal = goal;
        this.mode = mode;
        this.rounds = rounds;
        this.stars = stars;
        this.targets = targets;
        this.time = time;
        this.tip = tip;
        this.title = title;
        this.up = up;
    }
}
class Diff {
    name: string = "";
    sway: f64 = 0;
    recoil: f64 = 0;
    time: f64 = 0;
    speed: f64 = 0;
    
    constructor(name: string = "", recoil: f64 = 0, speed: f64 = 0, sway: f64 = 0, time: f64 = 0) {
        this.name = name;
        this.recoil = recoil;
        this.speed = speed;
        this.sway = sway;
        this.time = time;
    }
}
class Run {
    t: f64 = 0;
    lastBeep: f64 = 0;
    score: f64 = 0;
    shots: f64 = 0;
    hits: f64 = 0;
    roundsLeft: f64 = 0;
    timeLeft: f64 = 0;
    presented: f64 = 0;
    gap: f64 = 0;
    current: Target? = null;
    last: Target? = null;
    reacts: Array<f64> = new Array<f64>();
    correct: f64 = 0;
    civHits: f64 = 0;
    missedHostiles: f64 = 0;
    offX: f64 = 0;
    offY: f64 = 0;
    offN: f64 = 0;
    offXX: f64 = 0;
    offYY: f64 = 0;
    bursts: f64 = 0;
    burstShots: f64 = 0;
    burstLen: f64 = 0;
    lastShot: f64 = 0;
    plates: f64 = 0;
    endT: f64 = 0;
    done: bool = false;
    
    constructor(burstLen: f64 = 0, burstShots: f64 = 0, bursts: f64 = 0, civHits: f64 = 0, correct: f64 = 0, current: Target? = null, done: bool = false, endT: f64 = 0, gap: f64 = 0, hits: f64 = 0, last: Target? = null, lastBeep: f64 = 0, lastShot: f64 = 0, missedHostiles: f64 = 0, offN: f64 = 0, offX: f64 = 0, offXX: f64 = 0, offY: f64 = 0, offYY: f64 = 0, plates: f64 = 0, presented: f64 = 0, reacts: Array<f64> = new Array<f64>(), roundsLeft: f64 = 0, score: f64 = 0, shots: f64 = 0, t: f64 = 0, timeLeft: f64 = 0) {
        this.burstLen = burstLen;
        this.burstShots = burstShots;
        this.bursts = bursts;
        this.civHits = civHits;
        this.correct = correct;
        this.current = current;
        this.done = done;
        this.endT = endT;
        this.gap = gap;
        this.hits = hits;
        this.last = last;
        this.lastBeep = lastBeep;
        this.lastShot = lastShot;
        this.missedHostiles = missedHostiles;
        this.offN = offN;
        this.offX = offX;
        this.offXX = offXX;
        this.offY = offY;
        this.offYY = offYY;
        this.plates = plates;
        this.presented = presented;
        this.reacts = reacts;
        this.roundsLeft = roundsLeft;
        this.score = score;
        this.shots = shots;
        this.t = t;
        this.timeLeft = timeLeft;
    }
}
class Shot {
    target: Target? = null;
    node: f64 = 0;
    x: f64 = 0;
    y: f64 = 0;
    zone: f64 = 0;
    point: Vector = Vector();
    
    constructor(node: f64 = 0, point: Vector = Vector(), target: Target? = null, x: f64 = 0, y: f64 = 0, zone: f64 = 0) {
        this.node = node;
        this.point = point;
        this.target = target;
        this.x = x;
        this.y = y;
        this.zone = zone;
    }
}
class Tracer {
    to: Vector = Vector();
    age: f64 = 0;
    
    constructor(age: f64 = 0, to: Vector = Vector()) {
        this.age = age;
        this.to = to;
    }
}
class Impact {
    p: Vector = Vector();
    age: f64 = 0;
    steel: bool = false;
    
    constructor(age: f64 = 0, p: Vector = Vector(), steel: bool = false) {
        this.age = age;
        this.p = p;
        this.steel = steel;
    }
}
let UBO_SIZE: f64 = 960;
let HOLES: f64 = 48;
let PALETTE: f64 = 192;
let DEPTH: TextureFormat = TextureFormat.depth32float;
let MATERIALS: Map<string, f64> = __luaMap<string, f64>(["Concrete", "Wall", "Steel", "Wood", "Paper", "Plate", "Hostile", "Civilian", "Lamp", "Paint", "Sign", "SignText", "Sandbag", "Backstop", "Rail", "Panel", "Body", "Polymer", "Metal", "Accent", "Glow", "Lens", "Rubber", "BotSurface", "BotJoints"], [0, 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16, 17, 18, 19, 20, 21, 22, 24, 25]);
let __gpu0 = new GPUVertexBufferLayout();
__gpu0.stride = <u32>(GLTF.STRIDE);
__gpu0.attributes = [new GPUVertexAttribute(VertexFormat.float3, 0, 0), new GPUVertexAttribute(VertexFormat.float3, 1, 12), new GPUVertexAttribute(VertexFormat.uint8x4, 2, 24), new GPUVertexAttribute(VertexFormat.float4, 3, 28), new GPUVertexAttribute(VertexFormat.float1, 4, 44), new GPUVertexAttribute(VertexFormat.float2, 5, 48)];
let LAYOUT: Array<GPUVertexBufferLayout> = [__gpu0];
let __gpu1 = new GPUBlendState();
__gpu1.srcColor = BlendFactor.one;
__gpu1.dstColor = BlendFactor.oneMinusSrcAlpha;
__gpu1.colorOp = BlendOp.add;
__gpu1.srcAlpha = BlendFactor.zero;
__gpu1.dstAlpha = BlendFactor.one;
__gpu1.alphaOp = BlendOp.add;
let PREMULT: GPUBlendState = __gpu1;
let SFX: Array<string> = ["shot", "shot_supp", "steel", "paper", "popup", "dry", "reload", "beep", "buzzer", "done", "hum"];
let BASE: Array<f64> = [58, 52, 48, 62, 60, 66];
let SLOT_KEYS: Array<string> = ["sight", "barrel", "mag", "stock"];
let SLOT_NODES: Array<string> = ["Sight", "Barrel", "Mag", "Stock"];
let MODS: Array<Array<Array<f64>>> = [[[0, 0, 0, 0, 0, 0], [0, 6, 4, -3, 0, 0], [0, 22, 6, -12, -6, 0]], [[0, 0, 0, 0, 0, 0], [-4, 8, 6, 0, -4, 0], [4, 0, 14, -5, 0, 0]], [[0, 0, 0, 0, 0, 0], [0, 0, 2, -6, -4, 4], [0, 0, 4, -14, -10, 10]], [[0, 0, 0, 0, 0, 0], [0, 0, -8, 8, 10, 0], [0, 0, 16, -6, -8, 0]]];
let MAG_SIZE: Array<f64> = [30, 45, 75];
let SKINS: Array<Array<f64>> = [[0.3, 0.34, 0.4, 0.45, 0.3, 0.34, 0.4, 0, 0.9, 0.38, 0.16, 0, 0.25, 0.85, 1, 2.2], [0.6, 0.49, 0.34, 0.15, 0.4, 0.31, 0.2, 1, 0.3, 0.33, 0.2, 0, 1, 0.66, 0.25, 2], [0.8, 0.85, 0.9, 0.1, 0.52, 0.6, 0.7, 1, 0.15, 0.62, 0.95, 0, 0.55, 0.9, 1, 2.4], [0.07, 0.065, 0.065, 0.45, 0.07, 0.065, 0.065, 0, 1, 0.42, 0.08, 1, 1, 0.45, 0.08, 3]];
let RIFLE_SCALE: f64 = 0.82;
let GRIP: Vector = Vector.xyz(-0.05, -0.085, 0);
let FORE: Vector = Vector.xyz(0.33, -0.01, 0);
let DIFFS: Array<Diff> = [new Diff("RECRUIT", 0.7, 0.75, 0.6, 1.4), new Diff("REGULAR", 1, 1, 1, 1), new Diff("VETERAN", 1.3, 1.35, 1.45, 0.7)];
let PAPER: f64 = 1;
let PLATE: f64 = 2;
let POPUP: f64 = 3;
function kindOf(n: f64): f64 {
    if ((n <= 5 || n >= 15)) {
        return PAPER;
    } else if (n <= 8) {
        return PLATE;
    }
    return POPUP;
}
function halfOf(n: f64): f64 {
    if (n >= 17) {
        return 0.22;
    } else if (n >= 15) {
        return 0.28;
    }
    return 0.33;
}
let DRILLS: Array<Drill> = [new Drill(null, "Five paper targets at 10 m. 20 rounds. Every ring scores, the bullseye is 10.", "paper", new Box<f64>(20), [80, 125, 160], [1, 2, 3, 4, 5], new Box<f64>(60), "Put the crosshair on the centre, settle, then click once. Slow is smooth, smooth is fast.", "FUNDAMENTALS", null), new Drill(null, "Three steel plates at 16 m. Ring each one 3 times. Hold to fire full auto.", "steel", null, [35, 55, 75], [6, 7, 8], new Box<f64>(45), "Every round kicks the muzzle up. Fire bursts of 2 or 3, let the crosshair settle, then go again.", "RECOIL CONTROL", null), new Drill(new Box<f64>(12), "12 hostiles pop up one at a time. Hit each before it drops.", "popup", null, [6, 9, 11], [9, 10, 11, 12, 13, 14], null, "Rest the crosshair in the middle of the lanes. The less you travel, the faster you hit.", "REACTION", new Box<f64>(1.8)), new Drill(null, "Two targets slide on rails for 25 seconds. Rings score as usual.", "track", null, [60, 110, 160], [15, 16], new Box<f64>(25), "Lead a moving target: aim a little ahead of its centre, in the direction it is going.", "TRACKING", null), new Drill(null, "Three small targets at 40 m. 10 rounds. Rings score as usual.", "paper", new Box<f64>(10), [45, 65, 80], [17, 18, 19], new Box<f64>(60), "Aim down sights (Space or AIM) and hold Shift to steady your breath. A 6x scope helps.", "PRECISION", null), new Drill(new Box<f64>(14), "14 pop-ups: shoot red hostiles, never the blue no-shoot targets.", "judge", null, [8, 11, 13], [9, 10, 11, 12, 13, 14], null, "Confirm before you fire. Blue with open hands is a no-shoot, and costs 150 points.", "JUDGEMENT", new Box<f64>(2))];
let HIP_EYE: Vector = Vector.xyz(-0.8, 2, -2.1);
let HIP_LOOK: Vector = Vector.xyz(-0.62, 1.4, 14);
let ADS_EYE: Vector = Vector.xyz(-0.52, 1.72, -0.9);
let SCOPE_EYE: Vector = Vector.xyz(-0.13, 1.5, 0.75);
let MENU_EYE: Vector = Vector.xyz(1.6, 1.55, -2.4);
let MENU_LOOK: Vector = Vector.xyz(-0.4, 1.3, 6);
let HIP_FOV: f64 = 52;
let ADS_FOV: Array<f64> = [40, 32, 9];
let UP: Vector = Vector.xyz(0, 1, 0);
function fail(msg: string): void {
    // print
}
function approach(v: f64, target: f64, rate: f64, dt: f64): f64 {
    return v + (target - v) * (1 - Math.exp(-rate * dt));
}
function qmul(ax: f64, ay: f64, az: f64, aw: f64, bx: f64, by: f64, bz: f64, bw: f64): Tuple4_1 {
    return new Tuple4_1(aw * bx + ax * bw + ay * bz - az * by, aw * by - ax * bz + ay * bw + az * bx, aw * bz + ax * by - ay * bx + az * bw, aw * bw - ax * bx - ay * by - az * bz);
}
function num(self: Range, name: string, default_: f64): f64 {
    let vm: ViewModel? = self.vm;
    if (vm == null) {
        return default_;
    }
    let p: PropertyNumber? = vm!.getNumber(name);
    return (p == null ? default_ : p!.value);
}
function pickOf(self: Range, name: string, default_: f64, top: f64): f64 {
    return Math.min(Math.max(Math.floor(num(self, name, default_) + 0.5), 0), top);
}
function setNum(self: Range, name: string, v: f64): void {
    let vm: ViewModel? = self.vm;
    if (vm == null) {
        return;
    }
    let p: PropertyNumber? = vm!.getNumber(name);
    if ((p != null && p!.value != v)) {
        p.value = v;
    }
}
function setStr(self: Range, name: string, v: string): void {
    let vm: ViewModel? = self.vm;
    if (vm == null) {
        return;
    }
    let p: PropertyString? = vm!.getString(name);
    if ((p != null && p!.value != v)) {
        p.value = v;
    }
}
function str(self: Range, name: string, default_: string): string {
    let vm: ViewModel? = self.vm;
    if (vm == null) {
        return default_;
    }
    let p: PropertyString? = vm!.getString(name);
    return (p == null ? default_ : p!.value);
}
function fireTrigger(self: Range, name: string): void {
    let vm: ViewModel? = self.vm;
    if (vm == null) {
        return;
    }
    let t: PropertyTrigger? = vm!.getTrigger(name);
    if (t != null) {
        t!.fire();
    }
}
function playSfx(self: Range, name: string, volume: f64): void {
    if (num(self, "sfxOn", 1) < 0.5) {
        return;
    }
    let src: AudioSource? = (self.sounds.has(name) ? self.sounds.get(name) : null);
    if (src == null) {
        return;
    }
    let snd: AudioSound? = Audio.play(src!);
    if (snd != null) {
        snd.volume = volume;
    }
}
function updateHum(self: Range): void {
    let src: AudioSource = self.sounds.get("hum");
    if (src == null) {
        return;
    }
    if (num(self, "sfxOn", 1) < 0.5) {
        let hum: AudioSound? = self.hum;
        if (hum != null) {
            hum!.stop(<f32>(Math.floor(Audio.sampleRate() * 0.3)));
            self.hum = null;
        }
        return;
    }
    let now: f64 = Audio.time();
    let dur: f64 = src.duration;
    if (dur < 0.5) {
        return;
    }
    if ((self.hum == null || now > self.humEnd + 0.5)) {
        let snd: AudioSound? = Audio.play(src);
        if (snd != null) {
            snd.volume = 0.35;
            self.hum = snd!;
            self.humEnd = now + dur;
        }
    } else if (now >= self.humEnd - 0.25) {
        let nxt: AudioSound? = Audio.playAtTime(src, self.humEnd);
        if (nxt != null) {
            nxt.volume = 0.35;
            self.hum = nxt!;
        }
        self.humEnd += dur;
    }
}
function loadoutPick(self: Range): Array<f64> {
    let pick: Array<f64> = new Array<f64>();
    for (let __i0 = 0; __i0 < SLOT_KEYS.length; __i0++) {
        let j: f64 = __i0 + 1;
        let key: string = SLOT_KEYS[__i0];
        pick[<i32>(j) - 1] = pickOf(self, key, 0, 2);
    }
    return pick;
}
function loadoutStats(self: Range): Array<f64> {
    let pick: Array<f64> = loadoutPick(self);
    let s: Array<f64> = BASE.slice(0);
    for (let j: f64 = 1; j <= 4; j += 1) {
        let m: Array<f64> = MODS[<i32>(j) - 1][<i32>(pick[<i32>(j) - 1] + 1) - 1];
        for (let k: f64 = 1; k <= 6; k += 1) {
            s[<i32>(k) - 1] = Math.min(Math.max(s[<i32>(k) - 1] + m[<i32>(k) - 1], 0), 100);
        }
    }
    return s;
}
function makeMesh(model: GLTF.Model): Mesh {
    let indices: ArrayBuffer = model.indices!;
    let vertices: ArrayBuffer = model.vertices!;
    return new Mesh(model.indexCount, new GPUBuffer(BufferUsage.index, <u32>(Buffer.len(indices)), indices, true), new GPUBuffer(BufferUsage.vertex, <u32>(Buffer.len(vertices)), vertices, true));
}
function loadPosed(self: Range, name: string): Posed? {
    let context: Context? = self.context;
    if (context == null) {
        return null;
    }
    let blob: ArrayBuffer? = (context!.blob(name)?.toArrayBuffer());
    if (blob == null) {
        fail("missing blob \"" + name + "\"");
        return null;
    }
    let started: f64 = clock();
    let __t0 = GLTF.load(blob!, null, null, MATERIALS);
    let model: GLTF.Model? = __t0.v0;
    let err: string? = __t0.v1;
    if (model == null) {
        fail(name + ".glb: " + __luaNilString(err));
        return null;
    }
    if (model!.paletteSize > PALETTE) {
        fail(name + ".glb needs " + formatNumber(model!.paletteSize) + " matrices, the shader holds " + formatNumber(PALETTE));
        return null;
    }
    let idx: Map<string, f64> = new Map<string, f64>();
    for (let __i1 = 0; __i1 < model!.names.length; __i1++) {
        let i: f64 = __i1 + 1;
        let n: string = model!.names[__i1];
        idx.set(n, i);
    }
    return new Posed(Anim.new_(model!), idx, makeMesh(model!), model!);
}
function loadRange(self: Range): bool {
    let ra: Posed? = loadPosed(self, "range");
    if (ra == null) {
        return false;
    }
    self.range = ra!;
    let idx: Map<string, f64> = ra!.idx;
    let r: Array<f64> = ra!.model!.rest;
    self.targets = new Array<Target>();
    for (let n: f64 = 1; n <= 19; n += 1) {
        let __entry2 = "T" + formatNumber(n);
        let base: Box<f64>? = (idx.has(__entry2) ? new Box<f64>(idx.get(__entry2)) : null);
        if (base == null) {
            fail("range.glb has no target T" + formatNumber(n));
            return false;
        }
        let kind: f64 = kindOf(n);
        let __entry3 = "T" + formatNumber(n) + "_Face_Mesh";
        let face: Box<f64>? = (idx.has(__entry3) ? new Box<f64>(idx.get(__entry3)) : null);
        let __entry4 = "T" + formatNumber(n) + "_Face";
        let faceNode: Box<f64>? = (idx.has(__entry4) ? new Box<f64>(idx.get(__entry4)) : null);
        if ((face == null || faceNode == null)) {
            fail("range.glb target T" + formatNumber(n) + " has no face");
            return false;
        }
        let __entry5 = "T" + formatNumber(n) + "_Flip";
        let flip: f64 = (idx.has(__entry5) ? idx.get(__entry5) : 0);
        let __entry6 = "T" + formatNumber(n) + "_Hinge";
        let hinge: f64 = (idx.has(__entry6) ? idx.get(__entry6) : 0);
        let __entry7 = "T" + formatNumber(n) + "_Alt_Mesh";
        let alt: f64 = (idx.has(__entry7) ? idx.get(__entry7) : 0);
        let __entry8 = "T" + formatNumber(n) + "_Alt";
        let altNode: f64 = (idx.has(__entry8) ? idx.get(__entry8) : 0);
        if ((kind == POPUP && (((flip == 0 || alt == 0) || altNode == 0)))) {
            fail("range.glb pop-up T" + formatNumber(n) + " is missing its flip or no-shoot face");
            return false;
        } else if ((kind == PLATE && hinge == 0)) {
            fail("range.glb plate T" + formatNumber(n) + " has no hinge");
            return false;
        }
        let o: f64 = (base!.value - 1) * 10;
        self.targets[<i32>(n) - 1] = new Target(alt, altNode, base!.value, false, face!.value, faceNode!.value, flip, halfOf(n), hinge, 0, Vector.xyz(<f32>(r[<i32>(o + 1) - 1]), <f32>(r[<i32>(o + 2) - 1]), <f32>(r[<i32>(o + 3) - 1])), kind, n, n * 1.3, 0, 0, -1, 0, 0, 0, 1, 1);
    }
    return true;
}
function loadSoldier(self: Range): bool {
    let so: Posed? = loadPosed(self, "soldier");
    if (so == null) {
        return false;
    }
    let __items10 = ["Idle", "Aim", "Fire", "Reload"];
    for (let __i9 = 0; __i9 < __items10.length; __i9++) {
        let c: string = __items10[__i9];
        let __entry11 = so.model!.clips;
        if (!__entry11.has(c)) {
            fail("soldier.glb has no clip " + c + " (has: " + so!.model!.clipNames.join(", ") + ")");
            return false;
        }
    }
    self.soldier = so!;
    return true;
}
function makePipelines(self: Range): bool {
    let context: Context? = self.context;
    if (context == null) {
        return false;
    }
    let shader: GPUShaderModule? = context!.shader("range7");
    if (shader == null) {
        fail("shader \"range7\" not found or failed to compile");
        return false;
    }
    let probe: GPUCanvas = context!.gpuCanvas(4, 4)!;
    let ok: bool = true;
    ((): void => {
        let __gpu2 = new GPUPipelineDesc();
        __gpu2.vertexModule = shader!;
        __gpu2.vertexEntryPoint = "vs_mesh";
        __gpu2.fragmentModule = shader!;
        __gpu2.fragmentEntryPoint = "fs_mesh";
        __gpu2.vertexBuffers = LAYOUT;
        let __gpu3 = new GPUColorTargetDesc();
        __gpu3.format = probe.format;
        __gpu2.colorTargets = [__gpu3];
        let __gpu4 = new GPUDepthStencilDesc();
        __gpu4.format = DEPTH;
        __gpu4.compare = CompareFunction.less;
        __gpu4.write = true;
        __gpu2.depthStencil = __gpu4;
        __gpu2.cullMode = CullMode.none;
        self.pipelines.set("mesh", new GPUPipeline(__gpu2));
        let __gpu5 = new GPUPipelineDesc();
        __gpu5.vertexModule = shader!;
        __gpu5.vertexEntryPoint = "vs_full";
        __gpu5.fragmentModule = shader!;
        __gpu5.fragmentEntryPoint = "fs_front";
        __gpu5.vertexBuffers = [];
        let __gpu6 = new GPUColorTargetDesc();
        __gpu6.format = probe.format;
        __gpu6.blend = PREMULT;
        __gpu5.colorTargets = [__gpu6];
        let __gpu7 = new GPUDepthStencilDesc();
        __gpu7.format = DEPTH;
        __gpu7.compare = CompareFunction.always;
        __gpu7.write = false;
        __gpu5.depthStencil = __gpu7;
        __gpu5.cullMode = CullMode.none;
        self.pipelines.set("front", new GPUPipeline(__gpu5));
    })();
    let err: string? = null;
    if (!(ok)) {
        fail("pipeline: " + __luaNilString(err));
        return false;
    }
    let ubo: GPUBuffer = new GPUBuffer(BufferUsage.uniform, <u32>(UBO_SIZE));
    let palRange: GPUBuffer = new GPUBuffer(BufferUsage.uniform, <u32>(PALETTE * 64));
    let palSoldier: GPUBuffer = new GPUBuffer(BufferUsage.uniform, <u32>(PALETTE * 64));
    self.ubo = ubo;
    self.palRange = palRange;
    self.palSoldier = palSoldier;
    let layout: GPUBindGroupLayout = self.pipelines.get("mesh").getBindGroupLayout(0);
    self.groups.set("range", new GPUBindGroup(layout, [new GPUBindGroupUBO(0, ubo), new GPUBindGroupUBO(1, palRange)]));
    self.groups.set("soldier", new GPUBindGroup(layout, [new GPUBindGroupUBO(0, ubo), new GPUBindGroupUBO(1, palSoldier)]));
    self.groups.set("front", new GPUBindGroup(self.pipelines.get("front").getBindGroupLayout(0), [new GPUBindGroupUBO(0, ubo)]));
    return true;
}
function buildWorld(st: Posed, override: ((a0: f64, a1: Mat4) => void)? = null): void {
    let model: GLTF.Model = st.model!;
    let pose: Array<f64> = st.anim!.pose;
    let world: Array<Mat4> = st.anim!.world;
    let parents: Array<f64> = model.parents;
    for (let __i12 = 0; __i12 < model.order.length; __i12++) {
        let i: f64 = model.order[__i12];
        let o: f64 = (i - 1) * 10;
        let loc: Mat4 = GLTF.trs(pose[<i32>(o + 1) - 1], pose[<i32>(o + 2) - 1], pose[<i32>(o + 3) - 1], pose[<i32>(o + 4) - 1], pose[<i32>(o + 5) - 1], pose[<i32>(o + 6) - 1], pose[<i32>(o + 7) - 1], pose[<i32>(o + 8) - 1], pose[<i32>(o + 9) - 1], pose[<i32>(o + 10) - 1]);
        let p: f64 = parents[<i32>(i) - 1];
        if (p != 0) {
            Mat4.multiply(world[<i32>(i) - 1], world[<i32>(p) - 1], loc);
        } else {
            world[<i32>(i) - 1] = loc;
        }
        if (override != null) {
            override!(i, world[<i32>(i) - 1]);
        }
    }
}
function writePalette(st: Posed, object: Mat4, out: ArrayBuffer): void {
    let model: GLTF.Model = st.model!;
    let world: Array<Mat4> = st.anim!.world;
    let tmp: Mat4 = Mat4.identity();
    let __to13: f64 = model.nodeCount;
    for (let i: f64 = 1; i <= __to13; i += 1) {
        Mat4.multiply(tmp, object, world[<i32>(i) - 1]);
        tmp.writeToBuffer(out, <u32>((i - 1) * 64));
    }
    let slot: f64 = model.nodeCount;
    for (let __i14 = 0; __i14 < model.skins.length; __i14++) {
        let skin: GLTF.Skin = model.skins[__i14];
        for (let __i15 = 0; __i15 < skin.joints.length; __i15++) {
            let k: f64 = __i15 + 1;
            let j: f64 = skin.joints[__i15];
            Mat4.multiply(tmp, world[<i32>(j) - 1], skin.inverseBind[<i32>(k) - 1]);
            Mat4.multiply(tmp, object, tmp);
            tmp.writeToBuffer(out, <u32>(slot * 64));
            slot += 1;
        }
    }
}
function translationOf(m: Mat4): Vector {
    return Vector.xyz(<f32>(m[12]), <f32>(m[13]), <f32>(m[14]));
}
function setScreen(self: Range, s: f64): void {
    self.screen = s;
    setNum(self, "screen", s);
}
function difficulty(self: Range): Diff {
    return DIFFS[<i32>(pickOf(self, "difficulty", 1, 2) + 1) - 1];
}
function stageTargets(self: Range, drill: Box<f64>? = null): void {
    let set: Map<f64, bool> = new Map<f64, bool>();
    let live: bool = false;
    if (drill != null) {
        let d: Drill = DRILLS[<i32>(drill!.value) - 1];
        for (let __i16 = 0; __i16 < d.targets.length; __i16++) {
            let n: f64 = d.targets[__i16];
            set.set(n, true);
        }
        live = d.mode == "popup" || d.mode == "judge";
    }
    for (let __i17 = 0; __i17 < self.targets.length; __i17++) {
        let n: f64 = __i17 + 1;
        let t: Target = self.targets[__i17];
        t.raiseWant = (set.has(<f64>(n)) && set.get(<f64>(n)) ? 1 : 0);
        t.hits = 0;
        t.civilian = false;
        t.timer = 0;
        t.shownAt = -1;
        if (t.kind == POPUP) {
            t.upWant = (live ? 0 : 1);
        }
    }
    for (let k: f64 = 1; k <= HOLES; k += 1) {
        self.holes[<i32>(k) - 1] = [-1, 0, 0, 0];
    }
    self.holeNext = 1;
}
function updateMeta(self: Range): void {
    let total: f64 = 0;
    let parts: Array<string> = new Array<string>();
    for (let k: f64 = 1; k <= 6; k += 1) {
        let s: f64 = self.best[<i32>(k) - 1];
        total += s;
        parts[<i32>(k) - 1] = formatNumber(s);
        setNum(self, "stars" + formatNumber(k), s);
        let locked: bool = k > 1 && (self.best[<i32>(k - 1) - 1]) < 1;
        setNum(self, "lock" + formatNumber(k), (locked ? 1 : 0));
    }
    setStr(self, "starsTotal", formatNumber(total) + " / 18");
    setStr(self, "progress", parts.join(","));
}
function readProgress(self: Range): void {
    let s: string = str(self, "progress", "");
    let k: f64 = 0;
    let __parts18 = __luaSplit(s, ",");
    for (let __i18 = 0; __i18 < __parts18.length; __i18++) {
        let v: string = __parts18[__i18];
        k += 1;
        if (k <= 6) {
            self.best[<i32>(k) - 1] = Math.min(Math.max(Math.floor(__luaOr(__luaToNumber(v), (): Box<f64>? => new Box<f64>(0))!.value), 0), 3);
        }
    }
    for (let j: f64 = 1; j <= 6; j += 1) {
        self.best[<i32>(j) - 1] = self.best[<i32>(j) - 1];
    }
    updateMeta(self);
}
function showBrief(self: Range, drill: f64): void {
    if ((drill < 1 || drill > 6)) {
        return;
    }
    if ((drill > 1 && self.best[<i32>(drill - 1) - 1] < 1)) {
        return;
    }
    self.drill = drill;
    setNum(self, "drill", drill);
    let d: Drill = DRILLS[<i32>(drill) - 1];
    setStr(self, "drillNum", ("DRILL " + formatInt(drill, 2, true)));
    setStr(self, "drillTitle", d.title);
    setStr(self, "drillGoal", d.goal);
    setStr(self, "drillTip", d.tip);
    stageTargets(self, new Box<f64>(drill));
    setScreen(self, 1);
}
function startDrill(self: Range): void {
    let d: Drill = DRILLS[<i32>(self.drill) - 1];
    self.run = new Run(0, 0, 0, 0, 0, null, false, 0, 1, 0, null, 4, -10, 0, 0, 0, 0, 0, 0, 0, 0, new Array<f64>(), (d.rounds != null ? d.rounds!.value : 0), 0, 0, -3.2, (d.time != null ? d.time!.value : 0));
    let cap: f64 = MAG_SIZE[<i32>(pickOf(self, "mag", 0, 2) + 1) - 1];
    let rounds: Box<f64>? = d.rounds;
    if (rounds != null) {
        cap = Math.min(cap, rounds!.value);
    }
    self.cap = cap;
    self.ammo = cap;
    self.reloadT = -1;
    self.adsWant = 0;
    self.trigger = false;
    self.recoil = Vector.xy(0, 0);
    self.stats = loadoutStats(self);
    stageTargets(self, new Box<f64>(self.drill));
    setNum(self, "resStars", 0);
    setStr(self, "lastText", "");
    setStr(self, "countText", "3");
    setScreen(self, 2);
}
function finishDrill(self: Range, timeUp: bool): void {
    let run: Run? = self.run;
    if ((run == null || run.done)) {
        return;
    }
    run.done = true;
    let d: Drill = DRILLS[<i32>(self.drill) - 1];
    let acc: f64 = (run!.shots > 0 ? run!.hits / run!.shots * 100 : 0);
    let measure: f64 = 0;
    if (d.mode == "steel") {
        measure = (run!.plates >= 9 ? acc : 0);
    } else if (d.mode == "popup") {
        measure = run!.hits;
    } else if (d.mode == "judge") {
        measure = run!.correct;
    } else {
        measure = run!.score;
    }
    let stars: f64 = 0;
    for (let k: f64 = 1; k <= 3; k += 1) {
        if (measure >= d.stars[<i32>(k) - 1]) {
            stars = k;
        }
    }
    if (d.mode == "judge") {
        if (run!.civHits > 1) {
            stars = Math.min(stars, 1);
        } else if (run!.civHits == 1) {
            stars = Math.min(stars, 2);
        }
    }
    setStr(self, "resTitle", (stars > 0 ? "DRILL COMPLETE" : (timeUp ? "TIME UP" : "TRY AGAIN")));
    setNum(self, "resStars", stars);
    let count: f64 = (d.count != null ? d.count!.value : 0);
    if (d.mode == "steel") {
        setStr(self, "resScore", (formatInt(run!.plates, 0, false) + " / 9 PLATES"));
    } else if (d.mode == "popup") {
        setStr(self, "resScore", (formatInt(run!.hits, 0, false) + " / " + formatInt(count, 0, false) + " HITS"));
    } else if (d.mode == "judge") {
        setStr(self, "resScore", (formatInt(run!.correct, 0, false) + " / " + formatInt(count, 0, false) + " CORRECT"));
    } else {
        setStr(self, "resScore", formatNumber(run!.score) + " POINTS");
    }
    setStr(self, "resLine1", ("ACCURACY  " + formatInt(Math.floor(acc + 0.5), 0, false) + "%  (" + formatInt(run!.hits, 0, false) + " / " + formatInt(run!.shots, 0, false) + ")"));
    let mx: f64 = (run!.offN > 0 ? run!.offX / run!.offN : 0);
    let my: f64 = (run!.offN > 0 ? run!.offY / run!.offN : 0);
    let spread: f64 = (run!.offN > 1 ? Math.sqrt(Math.max(0, run!.offXX / run!.offN - mx * mx) + Math.max(0, run!.offYY / run!.offN - my * my)) : 0);
    let avg: f64 = 0;
    if (<f64>(run!.reacts.length) > 0) {
        for (let __i19 = 0; __i19 < run!.reacts.length; __i19++) {
            let r: f64 = run!.reacts[__i19];
            avg += r;
        }
        avg /= <f64>(run!.reacts.length);
        setStr(self, "resLine2", ("AVG REACTION  " + formatFixed(avg, 2, 0, false) + " s"));
    } else if (d.mode == "steel") {
        setStr(self, "resLine2", ("TIME  " + formatFixed(((d.time != null ? d.time!.value : 0)) - Math.max(run!.timeLeft, 0), 1, 0, false) + " s"));
    } else if (run!.offN > 1) {
        setStr(self, "resLine2", ("GROUP  " + formatInt(Math.floor(spread * 200 + 0.5), 0, false) + " cm"));
    } else {
        setStr(self, "resLine2", "GROUP  —");
    }
    let tip: string = "";
    if ((d.mode == "judge" && run!.civHits > 0)) {
        tip = "You hit a no-shoot. Confirm the target first: blue with open hands means hold fire.";
    } else if ((d.mode == "steel" && run!.burstLen > 4)) {
        tip = ("Your bursts averaged " + formatInt(Math.floor(run!.burstLen + 0.5), 0, false) + " rounds. Fire 2 or 3, let the sight settle, then fire again.");
    } else if ((((d.mode == "popup" || d.mode == "judge")) && avg > 0.85)) {
        tip = "Rest the crosshair at the centre of the lanes between targets to cut your reaction time.";
    } else if (((d.mode == "track" && run!.offN > 2) && Math.abs(mx) > 0.05)) {
        tip = "Your hits trail the targets. Lead them: aim ahead of the centre in the direction they move.";
    } else if ((run!.offN >= 4 && ((Math.abs(mx) > 0.05 || Math.abs(my) > 0.05)))) {
        let v: string = (my < -0.05 ? "low" : (my > 0.05 ? "high" : ""));
        let h: string = (mx < -0.05 ? "left" : (mx > 0.05 ? "right" : ""));
        let where: string = ((v != "" && h != "") ? (v).toString() + "-" + (h).toString() : v + h);
        if (my < -0.05) {
            tip = "Your group sits " + where + ": you are jerking the trigger. Squeeze it straight back.";
        } else if (my > 0.05) {
            tip = "Your group sits " + where + ": you fire before the recoil settles. Wait a beat.";
        } else {
            tip = "Your group sits " + where + ". Centre the crosshair and let it settle before you fire.";
        }
    } else if (spread > 0.09) {
        tip = "Your group is wide. Aim down sights (Space or AIM) and hold Shift to steady before you fire.";
    } else if (stars >= 3) {
        tip = (pickOf(self, "difficulty", 1, 2) < 2 ? "Clean shooting. Try it on Veteran." : "Clean shooting. That is range-master work.");
    } else {
        tip = d.tip;
    }
    setStr(self, "resTip", tip);
    let before: f64 = self.best[<i32>(self.drill) - 1];
    if (stars > before) {
        self.best[<i32>(self.drill) - 1] = stars;
    }
    setStr(self, "resLine3", ((stars > before && before > 0) ? "NEW BEST" : ("BEST  " + formatInt(self.best[<i32>(self.drill) - 1], 0, false) + " / 3")));
    updateMeta(self);
    setNum(self, "canNext", ((self.drill < 6 && self.best[<i32>(self.drill) - 1] >= 1) ? 1 : 0));
    playSfx(self, (stars > 0 ? "done" : "buzzer"), 0.7);
    fireTrigger(self, "drillComplete");
    self.adsWant = 0;
    self.trigger = false;
    setScreen(self, 3);
}
function rayAt(self: Range, sx: f64, sy: f64): Tuple2_2 {
    let inv: Mat4? = self.invViewProj;
    if ((inv == null || self.width <= 0)) {
        return new Tuple2_2(null, UP);
    }
    let x: f64 = sx / self.width * 2 - 1;
    let y: f64 = 1 - sy / self.height * 2;
    let __t1 = __mat4Vec4(inv!, <f32>(x), <f32>(y), 0, 1);
    let ax: f64 = __t1.v0;
    let ay: f64 = __t1.v1;
    let az: f64 = __t1.v2;
    let aw: f64 = __t1.v3;
    let __t2 = __mat4Vec4(inv!, <f32>(x), <f32>(y), 1, 1);
    let bx: f64 = __t2.v0;
    let by: f64 = __t2.v1;
    let bz: f64 = __t2.v2;
    let bw: f64 = __t2.v3;
    let a: Vector = Vector.xyz(<f32>(ax / aw), <f32>(ay / aw), <f32>(az / aw));
    let b: Vector = Vector.xyz(<f32>(bx / bw), <f32>(by / bw), <f32>(bz / bw));
    return new Tuple2_2(new Box_Vector(a), Vector.normalized(b - a));
}
function toScreen(self: Range, p: Vector): Tuple2_3 {
    let vp: Mat4? = self.drawViewProj;
    if (vp == null) {
        return new Tuple2_3(Vector.xy(-100, -100), false);
    }
    let __t3 = __mat4Vec4(vp!, <f32>(p.x), <f32>(p.y), <f32>(p.z), 1);
    let x: f64 = __t3.v0;
    let y: f64 = __t3.v1;
    let _: f64 = __t3.v2;
    let w: f64 = __t3.v3;
    if (w <= 0.001) {
        return new Tuple2_3(Vector.xy(-100, -100), false);
    }
    return new Tuple2_3(Vector.xy(<f32>((x / w * 0.5 + 0.5) * self.width), <f32>((0.5 - y / w * 0.5) * self.height)), true);
}
function addHole(self: Range, node: f64, x: f64, y: f64, steel: bool): void {
    self.holes[<i32>(self.holeNext) - 1] = [node - 1, x, y, (steel ? 1 : 0)];
    self.holeNext = __luaMod(self.holeNext, HOLES) + 1;
}
function castShot(self: Range, origin: Vector, dir: Vector): Shot {
    let ra: Posed? = self.range;
    let best: Shot? = null;
    let bestT: f64 = 200;
    let inv: Mat4 = Mat4.identity();
    if (ra != null) {
        for (let __i20 = 0; __i20 < self.targets.length; __i20++) {
            let t: Target = self.targets[__i20];
            if ((t.raise > 0.9 && ((t.kind != POPUP || t.up > 0.85)))) {
                let node: f64 = ((t.kind == POPUP && t.civilian) ? t.alt : t.face);
                let W: Mat4 = ra!.anim!.world[<i32>(node) - 1];
                if (Mat4.invert(inv, W)) {
                    let o: Vector = inv.transformPoint(<f32>(origin.x), <f32>(origin.y), <f32>(origin.z));
                    let e: Vector = inv.transformPoint(<f32>(origin.x + dir.x), <f32>(origin.y + dir.y), <f32>(origin.z + dir.z));
                    let dz: f64 = e.z - o.z;
                    if (Math.abs(dz) > 1e-06) {
                        let s: f64 = -o.z / dz;
                        if (s > 0) {
                            let hx: f64 = o.x + (e.x - o.x) * s;
                            let hy: f64 = o.y + (e.y - o.y) * s;
                            let hit: bool = false;
                            let zone: f64 = 0;
                            if (t.kind == PAPER) {
                                hit = Math.abs(hx) < t.half && Math.abs(hy) < t.half;
                                let r: f64 = Math.sqrt(hx * hx + hy * hy);
                                zone = (r < 0.3 ? 10 - Math.floor(r / 0.03) : 0);
                            } else if (t.kind == PLATE) {
                                hit = hx * hx + hy * hy < 0.25 * 0.25;
                            } else {
                                let hd: f64 = Math.sqrt(hx * hx + Math.pow((hy - 0.33), 2));
                                hit = ((hd < 0.12 || (((Math.abs(hx) < 0.23 && hy > -0.41) && hy < 0.09))) || (((Math.abs(hx) < 0.18 && hy >= 0.06) && hy < 0.18))) || (((Math.abs(hx) < 0.06 && hy >= 0.15) && hy < 0.27));
                                let cd: f64 = Math.sqrt(hx * hx + Math.pow(((hy + 0.08) / 0.75), 2));
                                zone = ((hd < 0.06 || cd < 0.1) ? 5 : 3);
                            }
                            if (hit) {
                                let wp: Vector = W.transformPoint(<f32>(hx), <f32>(hy), 0);
                                let dist: f64 = Vector.length(wp - origin);
                                if (dist < bestT) {
                                    bestT = dist;
                                    let found: Shot = new Shot(node, wp, t, hx, hy, zone);
                                    best = found;
                                }
                            }
                        }
                    }
                }
            }
        }
    }
    if (best != null) {
        return best!;
    }
    let tFloor: f64 = (dir.y < -0.0001 ? -origin.y / dir.y : 999);
    let tBack: f64 = (dir.z > 0.0001 ? (46.5 - origin.z) / dir.z : 999);
    let s: f64 = Math.min(Math.min(tFloor, tBack), 80);
    return new Shot(0, origin + dir * <f32>(s), null, 0, 0, 0);
}
function shoot(self: Range): void {
    let run: Run? = self.run;
    if ((((run == null || run.done) || run!.t < 0) || self.reloadT >= 0)) {
        return;
    }
    if (self.ammo <= 0) {
        playSfx(self, "dry", 0.8);
        self.cooldown = 0.25;
        return;
    }
    let d: Drill = DRILLS[<i32>(self.drill) - 1];
    let limited: bool = d.rounds != null;
    if ((limited && run!.roundsLeft <= 0)) {
        return;
    }
    self.ammo -= 1;
    if (limited) {
        run.roundsLeft -= 1;
    }
    run.shots += 1;
    if (self.time - run!.lastShot < 0.2) {
        run.burstShots += 1;
    } else {
        if (run!.burstShots > 0) {
            run.bursts += 1;
            run.burstLen = run!.burstLen + (run!.burstShots - run!.burstLen) / run!.bursts;
        }
        run.burstShots = 1;
    }
    run.lastShot = self.time;
    let diff: Diff = difficulty(self);
    let stab: f64 = self.stats[2];
    let suppressed: bool = pickOf(self, "barrel", 0, 2) == 1;
    playSfx(self, (suppressed ? "shot_supp" : "shot"), (suppressed ? 0.8 : 0.9));
    self.flash = (suppressed ? 0.4 : 1);
    self.fireT = 0;
    self.kick = 1;
    let spreadDeg: f64 = (0.45 * (1 - self.ads) + 0.05) * (1.4 - self.stats[1] / 100);
    let a: f64 = Math.random() * Math.PI * 2;
    let r: f64 = Math.sqrt(Math.random()) * spreadDeg;
    let pxPerDeg: f64 = self.height / self.fov;
    let sx: f64 = self.aimScreen.x + Math.cos(a) * r * pxPerDeg;
    let sy: f64 = self.aimScreen.y + Math.sin(a) * r * pxPerDeg;
    let __t4 = rayAt(self, sx, sy);
    let origin: Box_Vector? = __t4.v0;
    let dir: Vector = __t4.v1;
    let kickDeg: f64 = 0.62 * (1.55 - stab / 100) * diff.recoil * (1 - 0.35 * self.ads);
    self.recoil = self.recoil + Vector.xy(<f32>((Math.random() - 0.45) * kickDeg * 0.45), <f32>(kickDeg));
    if (origin == null) {
        return;
    }
    let res: Shot = castShot(self, origin!.value, dir);
    self.tracers.push(new Tracer(0, res.point));
    let t: Target? = res.target;
    self.lastA = 1;
    if (t == null) {
        self.impacts.push(new Impact(0, res.point, false));
        setStr(self, "lastText", "MISS");
        return;
    }
    let dist: f64 = Vector.length(res.point - origin!.value);
    let vol: f64 = Math.min(Math.max(1.2 - dist / 40, 0.35), 1);
    self.marker = 1;
    self.markerCiv = false;
    if (t!.kind == PLATE) {
        t.swingVel += 4.5;
        t.hits += 1;
        addHole(self, res.node, res.x, res.y, true);
        self.impacts.push(new Impact(0, res.point, true));
        playSfx(self, "steel", vol);
        run.hits += 1;
        let plates: f64 = 0;
        for (let __i21 = 0; __i21 < d.targets.length; __i21++) {
            let n: f64 = d.targets[__i21];
            plates += Math.min(self.targets[<i32>(n) - 1].hits, 3);
        }
        run.plates = plates;
        setStr(self, "lastText", (t!.hits <= 3 ? ("PLATE " + formatInt(t!.hits, 0, false) + " / 3") : "CLEARED"));
        if (plates >= 9) {
            finishDrill(self, false);
        }
        return;
    }
    addHole(self, res.node, res.x, res.y, false);
    playSfx(self, "paper", vol);
    let cy: f64 = (t!.kind == PAPER ? 0 : -0.08);
    let ox: f64 = -res.x;
    let oy: f64 = res.y - cy;
    if (t!.kind == PAPER) {
        run.hits += 1;
        run.score += res.zone;
        run.offX += ox;
        run.offY += oy;
        run.offXX += ox * ox;
        run.offYY += oy * oy;
        run.offN += 1;
        setStr(self, "lastText", "+" + formatNumber(res.zone));
    } else if (t.civilian) {
        run.civHits += 1;
        run.score -= 150;
        self.hurt = 1;
        self.markerCiv = true;
        playSfx(self, "buzzer", 0.6);
        setStr(self, "lastText", "NO-SHOOT  -150");
        t.upWant = 0;
        if (t! == run!.current) {
            run.current = null;
            run.gap = 0.8;
        }
    } else {
        run.hits += 1;
        run.offX += ox;
        run.offY += oy;
        run.offXX += ox * ox;
        run.offYY += oy * oy;
        run.offN += 1;
        if ((t! == run!.current && t!.shownAt >= 0)) {
            let react: f64 = self.time - t!.shownAt;
            run!.reacts.push(react);
            let up: f64 = ((d.up != null ? d.up!.value : 1.8)) * diff.time;
            let bonus: f64 = Math.floor(Math.max(0, 1 - react / up) * 50 + 0.5);
            run.score += 50 + bonus + res.zone * 2;
            run.correct += 1;
            setStr(self, "lastText", (formatFixed(react, 2, 0, false) + " s"));
            t.upWant = 0;
            run.current = null;
            run.gap = 0.5 + Math.random() * 0.7;
        } else {
            setStr(self, "lastText", "HIT");
        }
    }
}
function startReload(self: Range): void {
    let run: Run? = self.run;
    if ((((run == null || run.done) || self.reloadT >= 0) || self.ammo >= self.cap)) {
        return;
    }
    let d: Drill = DRILLS[<i32>(self.drill) - 1];
    if ((d.rounds != null && run!.roundsLeft <= self.ammo)) {
        return;
    }
    self.reloadT = 0;
    self.reloadDur = 2.6 * (1.25 - self.stats[3] / 200);
    self.trigger = false;
    playSfx(self, "reload", 0.8);
}
function presentNext(self: Range, run: Run, d: Drill, diff: Diff): void {
    let count: f64 = (d.count != null ? d.count!.value : 0);
    if (run.presented >= count) {
        if (run.current == null) {
            finishDrill(self, false);
        }
        return;
    }
    let pool: Array<Target> = new Array<Target>();
    for (let __i22 = 0; __i22 < d.targets.length; __i22++) {
        let n: f64 = d.targets[__i22];
        let cand: Target = self.targets[<i32>(n) - 1];
        if (cand != run.last) {
            pool.push(cand);
        }
    }
    let t: Target = pool[<i32>(__luaRandom(1, <f64>(pool.length))) - 1];
    run.last = t;
    run.current = t;
    run.presented += 1;
    t.civilian = d.mode == "judge" && Math.random() < 0.35;
    t.upWant = 1;
    t.timer = ((d.up != null ? d.up!.value : 1.8)) * diff.time + 0.25;
    t.shownAt = -1;
    playSfx(self, "popup", 0.5);
}
function updateDrill(self: Range, dt: f64): void {
    let run: Run? = self.run;
    if ((run == null || run.done)) {
        return;
    }
    let d: Drill = DRILLS[<i32>(self.drill) - 1];
    let diff: Diff = difficulty(self);
    run.t += dt;
    if (run!.t < 0) {
        let c: f64 = Math.ceil(-run!.t);
        if ((c != run!.lastBeep && c <= 3)) {
            run.lastBeep = c;
            playSfx(self, "beep", 0.5);
        }
        setStr(self, "countText", formatNumber(c));
        setNum(self, "aCount", 1);
        return;
    }
    if (run!.lastBeep != 0) {
        run.lastBeep = 0;
        playSfx(self, "beep", 0.8);
        setStr(self, "countText", "GO");
        self.goT = 0.6;
    }
    if (self.goT > 0) {
        self.goT -= dt;
        setNum(self, "aCount", Math.min(Math.max(self.goT / 0.3, 0), 1));
    } else {
        setNum(self, "aCount", 0);
    }
    if (d.time != null) {
        run.timeLeft -= dt;
        if (run!.timeLeft <= 0) {
            finishDrill(self, true);
            return;
        }
    }
    if ((d.rounds != null && run!.roundsLeft <= 0)) {
        run.endT += dt;
        if (run!.endT > 0.8) {
            finishDrill(self, false);
            return;
        }
    }
    if ((d.mode == "popup" || d.mode == "judge")) {
        let cur: Target? = run!.current;
        if (cur != null) {
            if ((cur!.up > 0.95 && cur!.shownAt < 0)) {
                cur.shownAt = self.time;
            }
            cur.timer -= dt;
            if (cur!.timer <= 0) {
                cur.upWant = 0;
                if (!(cur.civilian)) {
                    run.missedHostiles += 1;
                    setStr(self, "lastText", "TOO SLOW");
                    self.lastA = 1;
                } else {
                    run.correct += 1;
                    run.score += 50;
                }
                run.current = null;
                run.gap = 0.5 + Math.random() * 0.8;
            }
        } else {
            run.gap -= dt;
            if (run!.gap <= 0) {
                presentNext(self, run!, d, diff);
            }
        }
    }
}
function ensureTargets(self: Range): void {
    let context: Context? = self.context;
    if (((context == null || self.pxW < 1) || self.pxH < 1)) {
        return;
    }
    let canvas: GPUCanvas? = self.canvas;
    if (canvas == null) {
        canvas = context!.gpuCanvas(<u32>(self.pxW), <u32>(self.pxH))!;
        self.canvas = canvas!;
    } else if ((canvas!.width != self.pxW || canvas!.height != self.pxH)) {
        canvas!.resize(<u32>(self.pxW), <u32>(self.pxH));
    } else if (self.depth != null) {
        return;
    }
    let __gpu8 = new GPUTextureDesc();
    __gpu8.width = <u32>(self.pxW);
    __gpu8.height = <u32>(self.pxH);
    __gpu8.format = DEPTH;
    __gpu8.renderTarget = true;
    let depth: GPUTexture = new GPUTexture(__gpu8);
    self.depth = depth;
    self.depthView = depth.view();
}
function ease(self: Range, name: string, want: f64, rate: f64, dt: f64): void {
    let v: f64 = approach((self.alpha.has(name) ? self.alpha.get(name) : 0), want, rate, dt);
    if (Math.abs(v - want) < 0.003) {
        v = want;
    }
    self.alpha.set(name, v);
    setNum(self, name, v);
}
function poseTargets(self: Range, ra: Posed, dt: f64, inDrill: bool, diff: Diff): void {
    let anim: Anim.State = ra.anim!;
    Anim.reset(anim);
    let pose: Array<f64> = anim.pose;
    let run: Run? = self.run;
    let moving: bool = (inDrill && run != null) && run!.t >= 0;
    for (let __i23 = 0; __i23 < self.targets.length; __i23++) {
        let t: Target = self.targets[__i23];
        t.raise = approach(t.raise, t.raiseWant, 4, dt);
        let o: f64 = (t.base - 1) * 10;
        let sink: f64 = 1 - t.raise;
        pose[<i32>(o + 2) - 1] = t.home.y - sink * sink * 2.6;
        if ((t.n == 15 || t.n == 16)) {
            let speed: f64 = ((t.n == 15 ? 1.5 : 2.3)) * diff.speed;
            if (moving) {
                t.phase += dt * speed / 5;
            }
            pose[<i32>(o + 1) - 1] = t.home.x + Math.sin(t.phase) * 5;
        }
        if (t.kind == POPUP) {
            let rate: f64 = (t.upWant > t.up ? 7 : 5);
            t.up = approach(t.up, t.upWant, rate, dt);
            let fo: f64 = (t.flip - 1) * 10;
            let a: f64 = (1 - t.up) * Math.PI * 0.49;
            let __t5 = qmul(pose[<i32>(fo + 4) - 1], pose[<i32>(fo + 5) - 1], pose[<i32>(fo + 6) - 1], pose[<i32>(fo + 7) - 1], Math.sin(a / 2), 0, 0, Math.cos(a / 2));
            let qx: f64 = __t5.v0;
            let qy: f64 = __t5.v1;
            let qz: f64 = __t5.v2;
            let qw: f64 = __t5.v3;
            let __a6: f64 = qx;
            let __a7: f64 = qy;
            let __a8: f64 = qz;
            let __a9: f64 = qw;
            pose[<i32>(fo + 4) - 1] = __a6;
            pose[<i32>(fo + 5) - 1] = __a7;
            pose[<i32>(fo + 6) - 1] = __a8;
            pose[<i32>(fo + 7) - 1] = __a9;
            let fn: f64 = (t.faceNode - 1) * 10;
            let an: f64 = (t.altNode - 1) * 10;
            let sf: f64 = (t.civilian ? 0 : 1);
            let __a10: f64 = sf;
            let __a11: f64 = sf;
            let __a12: f64 = sf;
            pose[<i32>(fn + 8) - 1] = __a10;
            pose[<i32>(fn + 9) - 1] = __a11;
            pose[<i32>(fn + 10) - 1] = __a12;
            let __a13: f64 = 1 - sf;
            let __a14: f64 = 1 - sf;
            let __a15: f64 = 1 - sf;
            pose[<i32>(an + 8) - 1] = __a13;
            pose[<i32>(an + 9) - 1] = __a14;
            pose[<i32>(an + 10) - 1] = __a15;
        } else if (t.kind == PLATE) {
            t.swingVel += (-t.swing * 38 - t.swingVel * 2.2) * dt;
            t.swing += t.swingVel * dt;
            let ho: f64 = (t.hinge - 1) * 10;
            let a: f64 = t.swing * 0.35;
            let __t16 = qmul(pose[<i32>(ho + 4) - 1], pose[<i32>(ho + 5) - 1], pose[<i32>(ho + 6) - 1], pose[<i32>(ho + 7) - 1], Math.sin(a / 2), 0, 0, Math.cos(a / 2));
            let qx: f64 = __t16.v0;
            let qy: f64 = __t16.v1;
            let qz: f64 = __t16.v2;
            let qw: f64 = __t16.v3;
            let __a17: f64 = qx;
            let __a18: f64 = qy;
            let __a19: f64 = qz;
            let __a20: f64 = qw;
            pose[<i32>(ho + 4) - 1] = __a17;
            pose[<i32>(ho + 5) - 1] = __a18;
            pose[<i32>(ho + 6) - 1] = __a19;
            pose[<i32>(ho + 7) - 1] = __a20;
        }
    }
    buildWorld(ra, null);
}
function poseSoldier(self: Range, so: Posed, dt: f64): void {
    let model: GLTF.Model = so.model!;
    let anim: Anim.State = so.anim!;
    let aimWant: f64 = (self.screen == 0 ? 0 : 1);
    self.aimW = approach(self.aimW, aimWant, 4, dt);
    self.idleT += dt;
    self.aimT += dt;
    Anim.reset(anim);
    let idle: GLTF.Clip = model.clips.get("Idle");
    let aim: GLTF.Clip = model.clips.get("Aim");
    Anim.apply(anim, idle, __luaMod(self.idleT, idle.duration), 1);
    Anim.apply(anim, aim, __luaMod(self.aimT, aim.duration), self.aimW);
    if (self.fireT >= 0) {
        let fc: GLTF.Clip = model.clips.get("Fire");
        self.fireT += dt * 1.6;
        let w: f64 = Math.min(Math.max(1 - self.fireT / 0.5, 0), 1) * 0.8;
        if (w > 0) {
            Anim.apply(anim, fc, Math.min(self.fireT, fc.duration), w);
        } else {
            self.fireT = -1;
        }
    }
    let rw: f64 = 0;
    if (self.reloadT >= 0) {
        let rc: GLTF.Clip = model.clips.get("Reload");
        let f: f64 = self.reloadT / self.reloadDur;
        rw = Math.min(Math.max(Math.min(f / 0.08, (1 - f) / 0.1), 0), 1);
        Anim.apply(anim, rc, f * rc.duration, rw);
    }
    let pick: Array<f64> = loadoutPick(self);
    for (let __i24 = 0; __i24 < SLOT_NODES.length; __i24++) {
        let j: f64 = __i24 + 1;
        let base: string = SLOT_NODES[__i24];
        for (let k: f64 = 0; k <= 2; k += 1) {
            let __entry25 = base + "_" + formatNumber(k);
            let node: Box<f64>? = (so.idx.has(__entry25) ? new Box<f64>(so.idx.get(__entry25)) : null);
            if (node != null) {
                let o: f64 = (node!.value - 1) * 10;
                let s: f64 = (k == pick[<i32>(j) - 1] ? 1 : 0);
                let __a21: f64 = s;
                let __a22: f64 = s;
                let __a23: f64 = s;
                anim.pose[<i32>(o + 8) - 1] = __a21;
                anim.pose[<i32>(o + 9) - 1] = __a22;
                anim.pose[<i32>(o + 10) - 1] = __a23;
            }
        }
    }
    let rifleNode: f64 = so.idx.get("Rifle");
    let rh: Box<f64>? = (so.idx.has("mixamorig:RightHand") ? new Box<f64>(so.idx.get("mixamorig:RightHand")) : null);
    let rm: Box<f64>? = (so.idx.has("mixamorig:RightHandMiddle1") ? new Box<f64>(so.idx.get("mixamorig:RightHandMiddle1")) : null);
    let lh: Box<f64>? = (so.idx.has("mixamorig:LeftHand") ? new Box<f64>(so.idx.get("mixamorig:LeftHand")) : null);
    let lm: Box<f64>? = (so.idx.has("mixamorig:LeftHandMiddle1") ? new Box<f64>(so.idx.get("mixamorig:LeftHandMiddle1")) : null);
    let palmW: f64 = (1 - self.aimW) * (1 - rw);
    let world: Array<Mat4> = anim.world;
    if (((((rh != null && rm != null) && lh != null) && lm != null) && palmW > 0.01)) {
        buildWorld(so, (i: f64, w: Mat4): void => {
            if (i != rifleNode) {
                return;
            }
            let rp: Vector = Vector.lerp(translationOf(world[<i32>(rh!.value) - 1]), translationOf(world[<i32>(rm!.value) - 1]), 0.6);
            let lp: Vector = Vector.lerp(translationOf(world[<i32>(lh!.value) - 1]), translationOf(world[<i32>(lm!.value) - 1]), 0.6);
            let f: Vector = Vector.normalized(lp - rp);
            let side: Vector = Vector.normalized(Vector.cross3(f, UP));
            let up: Vector = Vector.cross3(side, f);
            let dd: Vector = FORE - GRIP;
            let tilt: f64 = Math.atan2(dd.y, dd.x);
            let c: f64 = Math.cos(tilt);
            let s: f64 = Math.sin(tilt);
            let fx: Vector = f * <f32>(c) - up * <f32>(s);
            let fy: Vector = up * <f32>(c) + f * <f32>(s);
            let sc: f64 = RIFLE_SCALE;
            let origin: Vector = rp - fx * <f32>((GRIP.x * sc)) - fy * <f32>((GRIP.y * sc));
            let m: Mat4 = Mat4.values(<f32>(fx.x * sc), <f32>(fx.y * sc), <f32>(fx.z * sc), 0, <f32>(fy.x * sc), <f32>(fy.y * sc), <f32>(fy.z * sc), 0, <f32>(side.x * sc), <f32>(side.y * sc), <f32>(side.z * sc), 0, <f32>(origin.x), <f32>(origin.y), <f32>(origin.z), 1);
            for (let k: f64 = 1; k <= 16; k += 1) {
                w[<i32>(k) - 1] = <f32>(w[<i32>(k) - 1] + (m[<i32>(k) - 1] - w[<i32>(k) - 1]) * palmW);
            }
        });
    } else {
        buildWorld(so, null);
    }
    let __t24 = rayAt(self, self.aimScreen.x, self.aimScreen.y);
    let origin: Box_Vector? = __t24.v0;
    let dir: Vector = __t24.v1;
    if ((origin != null && self.screen != 0)) {
        let tt: f64 = (dir.z > 0.01 ? (15 - origin!.value.z) / dir.z : 15);
        let aimPt: Vector = origin!.value + dir * <f32>(tt);
        let want: f64 = Math.atan2(aimPt.x + 0.12, aimPt.z);
        self.yaw = approach(self.yaw, Math.min(Math.max(want, -0.6), 0.6), 10, dt);
    } else {
        self.yaw = approach(self.yaw, 0, 3, dt);
    }
    self.object = Mat4.fromRotationY(<f32>(self.yaw));
    let mz: f64 = so.idx.get("Muzzle");
    if (mz != null) {
        let mw: Mat4 = self.object * world[<i32>(mz) - 1];
        let barrel: f64 = pickOf(self, "barrel", 0, 2);
        let fwd: Vector = Vector.normalized(Vector.xyz(<f32>(mw[0]), <f32>(mw[1]), <f32>(mw[2])));
        let extra: f64 = (barrel == 1 ? 0.14 : (barrel == 2 ? 0.03 : 0));
        self.muzzle = new Box_Vector(translationOf(mw) + fwd * <f32>(extra));
    }
}
function updateHud(self: Range, run: Run): void {
    let d: Drill = DRILLS[<i32>(self.drill) - 1];
    if (d.mode == "steel") {
        setStr(self, "hudScore", (formatInt(run.plates, 0, false) + " / 9"));
        setStr(self, "hudInfo", "PLATES RUNG");
    } else if ((d.mode == "popup" || d.mode == "judge")) {
        setStr(self, "hudScore", formatNumber(run.score));
        setStr(self, "hudInfo", ("TARGET " + formatInt(run.presented, 0, false) + " / " + formatInt((d.count != null ? d.count!.value : 0), 0, false)));
    } else {
        setStr(self, "hudScore", formatNumber(run.score));
        setStr(self, "hudInfo", "POINTS");
    }
    let total: Box<f64>? = d.time;
    if (total != null) {
        let tl: f64 = Math.max(0, (run.t < 0 ? total!.value : run.timeLeft));
        setStr(self, "hudTime", (formatInt(Math.floor(tl / 60), 0, false) + ":" + formatInt(Math.floor(__luaMod(tl, 60)), 2, true)));
    } else {
        setStr(self, "hudTime", "—");
    }
    if (d.rounds != null) {
        setStr(self, "hudAmmo", (formatInt(self.ammo, 0, false) + " / " + formatInt(Math.max(0, run.roundsLeft), 0, false)));
    } else {
        setStr(self, "hudAmmo", (formatInt(self.ammo, 0, false) + " / " + formatInt(self.cap, 0, false)));
    }
    if (self.reloadT >= 0) {
        setStr(self, "prompt", "RELOADING");
    } else if ((self.ammo <= 0 && !(((d.rounds != null && run.roundsLeft <= 0))))) {
        setStr(self, "prompt", "PRESS R TO RELOAD");
    } else {
        setStr(self, "prompt", "");
    }
}
function line(path: Path, a: Vector, b: Vector): void {
    path.moveTo(a);
    path.lineTo(b);
}
function circle(path: Path, c: Vector, r: f64, segments: f64): void {
    let __to26: f64 = segments - 1;
    for (let k: f64 = 0; k <= __to26; k += 1) {
        let a: f64 = k / segments * Math.PI * 2;
        let pt: Vector = c + Vector.xy(<f32>(Math.cos(a) * r), <f32>(Math.sin(a) * r));
        if (k == 0) {
            path.moveTo(pt);
        } else {
            path.lineTo(pt);
        }
    }
    path.close();
}
function alpha(v: f64): f64 {
    return Math.min(Math.max(Math.floor(v + 0.5), 0), 255);
}
function drawEffects(self: Range, renderer: Renderer): void {
    let mz: Vector = Vector.xy(0, 0);
    let ok: bool = false;
    let muzzle: Box_Vector? = self.muzzle;
    if (muzzle != null) {
        let __t25 = toScreen(self, muzzle!.value);
        mz = __t25.v0;
        ok = __t25.v1;
    }
    let thirdPerson: bool = self.scope < 0.5;
    for (let __i27 = 0; __i27 < self.tracers.length; __i27++) {
        let tr: Tracer = self.tracers[__i27];
        let __t26 = toScreen(self, tr.to);
        let b: Vector = __t26.v0;
        let okb: bool = __t26.v1;
        if (((ok && okb) && thirdPerson)) {
            let a: Vector = Vector.lerp(mz, b, <f32>(Math.min(Math.max(tr.age / 0.08, 0), 0.7)));
            let path: Path = new Path();
            line(path, a, Vector.lerp(a, b, 0.35));
            renderer.drawPath(path, (new Paint()
                ..style = PaintStyle.stroke
                ..thickness = 2
                ..cap = StrokeCap.round
                ..color = <u32>(Color.rgba(255, 220, 140, <i32>(alpha(200 * (1 - tr.age / 0.08)))))));
        }
    }
    if (((self.flash > 0 && ok) && thirdPerson)) {
        let r: f64 = 26 + 22 * self.flash;
        let path: Path = new Path();
        let spikes: f64 = 7;
        let rot: f64 = self.time * 37;
        let __to28: f64 = spikes * 2 - 1;
        for (let k: f64 = 0; k <= __to28; k += 1) {
            let a: f64 = rot + k * Math.PI / spikes;
            let rr: f64 = (__luaMod(k, 2) == 0 ? r : r * 0.38);
            let pnt: Vector = mz + Vector.xy(<f32>(Math.cos(a) * rr), <f32>(Math.sin(a) * rr * 0.7));
            if (k == 0) {
                path.moveTo(pnt);
            } else {
                path.lineTo(pnt);
            }
        }
        path.close();
        renderer.drawPath(path, (new Paint()
            ..style = PaintStyle.fill
            ..blendMode = BlendMode.additive
            ..gradient = Gradient.radial(mz, <f32>(r), [GradientStop(0, <u32>(Color.rgba(255, 250, 220, <i32>(alpha(255 * self.flash))))), GradientStop(0.5, <u32>(Color.rgba(255, 170, 60, <i32>(alpha(200 * self.flash))))), GradientStop(1, <u32>(Color.rgba(255, 90, 20, 0)))])));
    }
    for (let __i29 = 0; __i29 < self.impacts.length; __i29++) {
        let im: Impact = self.impacts[__i29];
        let __t27 = toScreen(self, im.p);
        let s: Vector = __t27.v0;
        let oks: bool = __t27.v1;
        if (oks) {
            let f: f64 = im.age / 0.35;
            let path: Path = new Path();
            if (im.steel) {
                for (let k: f64 = 0; k <= 7; k += 1) {
                    let a: f64 = k * 0.8 + im.p.x * 10;
                    let r1: f64 = 4 + 30 * f;
                    line(path, s + Vector.xy(<f32>(Math.cos(a) * r1 * 0.4), <f32>(Math.sin(a) * r1 * 0.4)), s + Vector.xy(<f32>(Math.cos(a) * r1), <f32>(Math.sin(a) * r1)));
                }
                renderer.drawPath(path, (new Paint()
                    ..style = PaintStyle.stroke
                    ..thickness = 2
                    ..cap = StrokeCap.round
                    ..blendMode = BlendMode.additive
                    ..color = <u32>(Color.rgba(255, 200, 110, <i32>(alpha(255 * (1 - f)))))));
            } else {
                circle(path, s, 4 + 16 * f, 12);
                renderer.drawPath(path, (new Paint()
                    ..style = PaintStyle.fill
                    ..color = <u32>(Color.rgba(190, 180, 160, <i32>(alpha(150 * (1 - f)))))));
            }
        }
    }
}
function drawCrosshair(self: Range, renderer: Renderer): void {
    let c: Vector = self.aimScreen;
    let white: f64 = Color.rgba(255, 255, 255, 235);
    let shade: f64 = Color.rgba(0, 0, 0, 140);
    if (self.scope > 0.5) {
        let R: f64 = self.height * 0.42;
        let path: Path = new Path();
        line(path, c + Vector.xy(<f32>(-R), 0), c + Vector.xy(<f32>(R), 0));
        line(path, c + Vector.xy(0, <f32>(-R)), c + Vector.xy(0, <f32>(R)));
        renderer.drawPath(path, (new Paint()
            ..style = PaintStyle.stroke
            ..thickness = 1.5
            ..color = <u32>(Color.rgba(10, 10, 10, 230))));
        let posts: Path = new Path();
        line(posts, c + Vector.xy(<f32>(-R), 0), c + Vector.xy(<f32>(-R * 0.35), 0));
        line(posts, c + Vector.xy(<f32>(R * 0.35), 0), c + Vector.xy(<f32>(R), 0));
        line(posts, c + Vector.xy(0, <f32>(R * 0.35)), c + Vector.xy(0, <f32>(R)));
        renderer.drawPath(posts, (new Paint()
            ..style = PaintStyle.stroke
            ..thickness = 6
            ..color = <u32>(Color.rgba(10, 10, 10, 240))));
        let dot: Path = new Path();
        circle(dot, c, 2.5, 12);
        renderer.drawPath(dot, (new Paint()
            ..style = PaintStyle.fill
            ..color = <u32>(Color.rgba(255, 60, 40, 255))));
    } else if (self.ads > 0.5) {
        let dot: Path = new Path();
        circle(dot, c, 3, 16);
        renderer.drawPath(dot, (new Paint()
            ..style = PaintStyle.fill
            ..color = <u32>(Color.rgba(255, 50, 40, 255))));
        let ring: Path = new Path();
        circle(ring, c, (pickOf(self, "sight", 2, 2) == 0 ? 16 : 22), 32);
        renderer.drawPath(ring, (new Paint()
            ..style = PaintStyle.stroke
            ..thickness = 1.5
            ..color = <u32>(Color.rgba(255, 80, 60, 180))));
    } else {
        let gap: f64 = 10 + self.recoil.y * 14 + 6;
        let len: f64 = 12;
        let path: Path = new Path();
        line(path, c + Vector.xy(<f32>(-gap - len), 0), c + Vector.xy(<f32>(-gap), 0));
        line(path, c + Vector.xy(<f32>(gap), 0), c + Vector.xy(<f32>(gap + len), 0));
        line(path, c + Vector.xy(0, <f32>(-gap - len)), c + Vector.xy(0, <f32>(-gap)));
        line(path, c + Vector.xy(0, <f32>(gap)), c + Vector.xy(0, <f32>(gap + len)));
        renderer.drawPath(path, (new Paint()
            ..style = PaintStyle.stroke
            ..thickness = 4
            ..cap = StrokeCap.round
            ..color = <u32>(shade)));
        renderer.drawPath(path, (new Paint()
            ..style = PaintStyle.stroke
            ..thickness = 2
            ..cap = StrokeCap.round
            ..color = <u32>(white)));
        let dot: Path = new Path();
        circle(dot, c, 1.8, 8);
        renderer.drawPath(dot, (new Paint()
            ..style = PaintStyle.fill
            ..color = <u32>(white)));
    }
    if (self.marker > 0) {
        let m: f64 = 14 + (1 - self.marker) * 6;
        let path: Path = new Path();
        line(path, c + Vector.xy(<f32>(-m), <f32>(-m)), c + Vector.xy(<f32>(-m * 0.45), <f32>(-m * 0.45)));
        line(path, c + Vector.xy(<f32>(m), <f32>(-m)), c + Vector.xy(<f32>(m * 0.45), <f32>(-m * 0.45)));
        line(path, c + Vector.xy(<f32>(-m), <f32>(m)), c + Vector.xy(<f32>(-m * 0.45), <f32>(m * 0.45)));
        line(path, c + Vector.xy(<f32>(m), <f32>(m)), c + Vector.xy(<f32>(m * 0.45), <f32>(m * 0.45)));
        let col: f64 = (self.markerCiv ? Color.rgba(255, 70, 60, <i32>(alpha(255 * self.marker))) : Color.rgba(255, 255, 255, <i32>(alpha(255 * self.marker))));
        renderer.drawPath(path, (new Paint()
            ..style = PaintStyle.stroke
            ..thickness = 2.5
            ..cap = StrokeCap.round
            ..color = <u32>(col)));
    }
}
// The UI is a 1920x1080 frame scaled to fit the window ("contain") and
// centred; the 3D view behind it fills the window. Writes uiS/uiX/uiY, which
// the UI node binds its scale and position to.
function fitUi(self: Range): void {
    let w: f64 = Math.max(self.width, 1);
    let h: f64 = Math.max(self.height, 1);
    let k: f64 = Math.min(w / 1920, h / 1080);
    self.uiS = k;
    self.uiX = (w - 1920 * k) / 2;
    self.uiY = (h - 1080 * k) / 2;
    setNum(self, "uiS", k);
    setNum(self, "uiX", self.uiX);
    setNum(self, "uiY", self.uiY);
}

// HUD buttons, tested in the 1920x1080 UI frame.
function onButton(self: Range, pos: Vector): bool {
    let k: f64 = Math.max(self.uiS, 0.0001);
    let u: f64 = (pos.x - self.uiX) / k / 1920;
    let v: f64 = (pos.y - self.uiY) / k / 1080;
    return ((u > 0.77 && v > 0.84)) || ((u > 0.88 && v < 0.11));
}

export class Range extends Layout {
    context: Context? = null;
    vm: ViewModel? = null;
    canvas: GPUCanvas? = null;
    depth: GPUTexture? = null;
    depthView: GPUTextureView? = null;
    pipelines: Map<string, GPUPipeline> = new Map<string, GPUPipeline>();
    groups: Map<string, GPUBindGroup> = new Map<string, GPUBindGroup>();
    ubo: GPUBuffer? = null;
    palRange: GPUBuffer? = null;
    palSoldier: GPUBuffer? = null;
    data: ArrayBuffer = Buffer.create(UBO_SIZE);
    palRangeData: ArrayBuffer = Buffer.create(PALETTE * 64);
    palSoldierData: ArrayBuffer = Buffer.create(PALETTE * 64);
    range: Posed? = null;
    soldier: Posed? = null;
    targets: Array<Target> = new Array<Target>();
    ready: bool = false;
    loadStep: f64 = 0;
    width: f64 = 0;
    height: f64 = 0;
    pxW: f64 = 0;
    pxH: f64 = 0;
    time: f64 = 0;
    sounds: Map<string, AudioSource> = new Map<string, AudioSource>();
    hum: AudioSound? = null;
    humEnd: f64 = 0;
    alpha: Map<string, f64> = new Map<string, f64>();
    screen: f64 = 0;
    drill: f64 = 1;
    run: Run? = null;
    best: Array<f64> = [0, 0, 0, 0, 0, 0];
    ads: f64 = 0;
    adsWant: f64 = 0;
    trigger: bool = false;
    cooldown: f64 = 0;
    ammo: f64 = 30;
    cap: f64 = 30;
    reloadT: f64 = -1;
    reloadDur: f64 = 2.4;
    stats: Array<f64> = BASE.slice(0);
    recoil: Vector = Vector.xy(0, 0);
    kick: f64 = 0;
    flash: f64 = 0;
    marker: f64 = 0;
    markerCiv: bool = false;
    hurt: f64 = 0;
    lastA: f64 = 0;
    goT: f64 = 0;
    breath: f64 = 1;
    holdBreath: bool = false;
    swayT: f64 = 0;
    fov: f64 = HIP_FOV;
    pointer: Box_Vector? = null;
    aimScreen: Vector = Vector.xy(960, 480);
    uiS: f64 = 1;
    uiX: f64 = 0;
    uiY: f64 = 0;
    holes: Array<Array<f64>> = new Array<Array<f64>>();
    holeNext: f64 = 1;
    tracers: Array<Tracer> = new Array<Tracer>();
    impacts: Array<Impact> = new Array<Impact>();
    aimW: f64 = 0;
    idleT: f64 = 0;
    aimT: f64 = 0;
    fireT: f64 = -1;
    yaw: f64 = 0;
    object: Mat4 = Mat4.identity();
    muzzle: Box_Vector? = null;
    aMenuCam: f64 = 1;
    viewProj: Mat4? = null;
    invViewProj: Mat4? = null;
    drawViewProj: Mat4? = null;
    eye: Vector = HIP_EYE;
    scope: f64 = 0;
    
    override init(context: Context): bool {
        this.context = context;
        this.vm = context.viewModel();
        for (let __i30 = 0; __i30 < SFX.length; __i30++) {
            let name: string = SFX[__i30];
            let src: AudioSource? = context.audio(name);
            if (src != null) {
                this.sounds.set(name, src!);
            } else {
                // print
            }
        }
        let vm: ViewModel? = this.vm;
        if (vm != null) {
            let on = (name: string, fn: () => void): void => {
                let t: PropertyTrigger? = vm!.getTrigger(name);
                if (t != null) {
                    t!.addListener((): void => {
                        fn();
                        context.markNeedsUpdate();
                    });
                } else {
                    fail("view model has no trigger " + name);
                }
            };
            on("brief", (): void => {
                if ((this.screen == 0 || this.screen == 3)) {
                    showBrief(this, pickOf(this, "drill", 1, 6));
                }
            });
            on("start", (): void => {
                if (this.screen == 1) {
                    startDrill(this);
                }
            });
            on("retry", (): void => {
                if (this.screen == 3) {
                    startDrill(this);
                }
            });
            on("next", (): void => {
                if ((this.screen == 3 && this.drill < 6)) {
                    showBrief(this, this.drill + 1);
                }
            });
            on("menu", (): void => {
                if (this.screen != 0) {
                    this.run = null;
                    this.adsWant = 0;
                    this.trigger = false;
                    this.reloadT = -1;
                    stageTargets(this, null);
                    setScreen(this, 0);
                }
            });
            on("aimToggle", (): void => {
                if (this.screen == 2) {
                    this.adsWant = 1 - this.adsWant;
                }
            });
            on("reload", (): void => {
                if (this.screen == 2) {
                    startReload(this);
                }
            });
        }
        for (let k: f64 = 1; k <= HOLES; k += 1) {
            this.holes[<i32>(k) - 1] = [-1, 0, 0, 0];
        }
        this.stats = loadoutStats(this);
        readProgress(this);
        setScreen(this, 0);
        return true;
    }
    
    override resize(__width: f64, __height: f64, scale: f64): void {
        let size = Vector.xy(<f32>__width, <f32>__height);
        this.width = size.x;
        this.height = size.y;
        this.pxW = Math.max(1, Math.floor(size.x * scale + 0.5));
        this.pxH = Math.max(1, Math.floor(size.y * scale + 0.5));
        ensureTargets(this);
    }
    
    override advance(seconds: f64): bool {
        let dt: f64 = Math.min(seconds, 0.1);
        this.time += dt;
        fitUi(this);
        if (this.loadStep < 3) {
            this.loadStep += 1;
            let ok: bool = true;
            if (this.loadStep == 1) {
                ok = loadRange(this);
                if (ok) {
                    stageTargets(this, null);
                }
            } else if (this.loadStep == 2) {
                ok = loadSoldier(this);
            } else {
                ok = makePipelines(this);
                this.ready = (ok && this.range != null) && this.soldier != null;
            }
            if (!(ok)) {
                this.loadStep = 99;
            }
            return true;
        }
        updateHum(this);
        let run: Run? = this.run;
        let inDrill: bool = (this.screen == 2 && run != null) && !(run.done);
        ease(this, "aMenu", (this.screen == 0 ? 1 : 0), 9, dt);
        ease(this, "aBrief", (this.screen == 1 ? 1 : 0), 9, dt);
        ease(this, "aHud", (this.screen == 2 ? 1 : 0), 9, dt);
        ease(this, "aResults", (this.screen == 3 ? 1 : 0), 9, dt);
        this.aMenuCam = approach(this.aMenuCam, (this.screen == 0 ? 1 : 0), 2.2, dt);
        let diff: Diff = difficulty(this);
        setStr(this, "diffName", diff.name);
        if (!(inDrill)) {
            this.stats = loadoutStats(this);
        }
        this.ads = approach(this.ads, (inDrill ? this.adsWant : 0), 9 * (0.6 + this.stats[3] / 100), dt);
        setNum(this, "ads", this.ads);
        this.cooldown = Math.max(0, this.cooldown - dt);
        if (((inDrill && this.trigger) && this.cooldown <= 0)) {
            shoot(this);
            this.cooldown = Math.max(this.cooldown, 60 / (450 + this.stats[5] * 3));
            if (this.ammo <= 0) {
                this.trigger = false;
            }
        }
        if (this.reloadT >= 0) {
            this.reloadT += dt;
            setNum(this, "reloadP", Math.min(Math.max(this.reloadT / this.reloadDur, 0), 1));
            if (this.reloadT >= this.reloadDur) {
                let refill: f64 = this.cap;
                if ((run != null && DRILLS[<i32>(this.drill) - 1].rounds != null)) {
                    refill = Math.min(this.cap, run!.roundsLeft);
                }
                this.ammo = refill;
                this.reloadT = -1;
                setNum(this, "reloadP", 0);
            }
        }
        this.recoil = this.recoil * <f32>(Math.exp(-dt * 5.5));
        this.kick = Math.max(0, this.kick - dt * 9);
        this.flash = Math.max(0, this.flash - dt * 16);
        this.marker = Math.max(0, this.marker - dt * 4);
        this.hurt = Math.max(0, this.hurt - dt * 2);
        this.lastA = Math.max(0, this.lastA - dt * 0.9);
        setNum(this, "lastA", Math.min(1, this.lastA * 2));
        if ((this.holdBreath && this.breath > 0)) {
            this.breath = Math.max(0, this.breath - dt / 4);
        } else if (!(this.holdBreath)) {
            this.breath = Math.min(1, this.breath + dt / 3);
        }
        let steady: f64 = ((this.holdBreath && this.breath > 0) ? 0.25 : (this.holdBreath ? 1.8 : 1));
        this.swayT += dt;
        let amp: f64 = (0.38 * (1 - this.ads) + 0.16 * this.ads) * diff.sway * steady * (1.15 - this.stats[3] / 300);
        if (!(inDrill)) {
            amp = 0;
        }
        let st: f64 = this.swayT;
        let sway: Vector = Vector.xy(<f32>(Math.sin(st * 1.1) * 0.8 + Math.sin(st * 2.9 + 1) * 0.25), <f32>(Math.sin(st * 1.7 + 0.5) * 0.6 + Math.cos(st * 3.3) * 0.2)) * <f32>(amp);
        let sight: f64 = pickOf(this, "sight", 2, 2);
        let ads: f64 = this.ads;
        let menu: f64 = this.aMenuCam;
        let eye: Vector = Vector.lerp(HIP_EYE, (sight == 2 ? SCOPE_EYE : ADS_EYE), <f32>(ads));
        eye = Vector.lerp(eye, MENU_EYE, <f32>(menu));
        let look: Vector = Vector.lerp(HIP_LOOK, MENU_LOOK, <f32>(menu));
        let fov: f64 = HIP_FOV + (ADS_FOV[<i32>(sight + 1) - 1] - HIP_FOV) * ads;
        fov = fov + (44 - fov) * menu;
        this.fov = fov;
        this.scope = (sight == 2 ? ads : 0);
        let pxPerDeg: f64 = this.height / fov;
        let p: Vector = (this.pointer != null ? this.pointer!.value : Vector.xy(<f32>(this.width * 0.5), <f32>(this.height * 0.45)));
        this.aimScreen = Vector.xy(<f32>(p.x + (sway.x - this.recoil.x) * pxPerDeg), <f32>(p.y - (sway.y + this.recoil.y) * pxPerDeg));
        let aspect: f64 = this.pxW / Math.max(this.pxH, 1);
        let proj: Mat4 = Mat4.perspective(<f32>((fov * (Math.PI / 180))), <f32>(aspect), 0.05, 120);
        let viewProj: Mat4 = proj * Mat4.lookAtVector(eye, look, UP);
        this.viewProj = viewProj;
        this.invViewProj = viewProj.invert();
        let kick: Vector = Vector.xyz(0, <f32>(this.kick * 0.04), 0);
        this.drawViewProj = proj * Mat4.lookAtVector(eye + kick, look + kick * 6, UP);
        this.eye = eye;
        if ((run != null && this.screen == 2)) {
            updateHud(this, run!);
        }
        updateDrill(this, dt);
        let ra: Posed? = this.range;
        if (ra != null) {
            poseTargets(this, ra!, dt, inDrill, diff);
        }
        let so: Posed? = this.soldier;
        if (so != null) {
            poseSoldier(this, so!, dt);
        }
        let __step31: f64 = -1;
        for (let k: f64 = <f64>(this.tracers.length); __step31 > 0 ? k <= 1 : k >= 1; k += __step31) {
            let tr: Tracer = this.tracers[<i32>(k) - 1];
            tr.age += dt;
            if (tr.age > 0.08) {
                this.tracers.splice(<i32>(k) - 1, 1)[0];
            }
        }
        let __step32: f64 = -1;
        for (let k: f64 = <f64>(this.impacts.length); __step32 > 0 ? k <= 1 : k >= 1; k += __step32) {
            let im: Impact = this.impacts[<i32>(k) - 1];
            im.age += dt;
            if (im.age > 0.35) {
                this.impacts.splice(<i32>(k) - 1, 1)[0];
            }
        }
        return true;
    }
    
    override draw(renderer: Renderer): void {
        ensureTargets(this);
        let canvas: GPUCanvas? = this.canvas;
        let depthView: GPUTextureView? = this.depthView;
        let ubo: GPUBuffer? = this.ubo;
        let ra: Posed? = this.range;
        let so: Posed? = this.soldier;
        let palRange: GPUBuffer? = this.palRange;
        let palSoldier: GPUBuffer? = this.palSoldier;
        let dvp: Mat4? = this.drawViewProj;
        if (((((((((!(this.ready) || canvas == null) || depthView == null) || ubo == null) || ra == null) || so == null) || palRange == null) || palSoldier == null) || dvp == null)) {
            return;
        }
        writePalette(ra!, Mat4.identity(), this.palRangeData);
        palRange!.update(0, this.palRangeData);
        writePalette(so!, this.object, this.palSoldierData);
        palSoldier!.update(0, this.palSoldierData);
        let d: ArrayBuffer = this.data;
        Buffer.writef32(d, 0, this.pxW);
        Buffer.writef32(d, 4, this.pxH);
        Buffer.writef32(d, 8, this.time);
        Buffer.writef32(d, 12, this.pxW / Math.max(this.pxH, 1));
        dvp!.writeToBuffer(d, 16);
        let eye: Vector = this.eye;
        Buffer.writef32(d, 80, eye.x);
        Buffer.writef32(d, 84, eye.y);
        Buffer.writef32(d, 88, eye.z);
        Buffer.writef32(d, 92, this.ads);
        let mz: Vector = (this.muzzle != null ? this.muzzle!.value : Vector.xyz(0, 1.4, 1));
        Buffer.writef32(d, 96, mz.x);
        Buffer.writef32(d, 100, mz.y);
        Buffer.writef32(d, 104, mz.z);
        Buffer.writef32(d, 108, this.flash);
        Buffer.writef32(d, 112, this.aimScreen.x / Math.max(this.width, 1));
        Buffer.writef32(d, 116, this.aimScreen.y / Math.max(this.height, 1));
        Buffer.writef32(d, 120, (this.screen == 2 ? this.scope : 0));
        Buffer.writef32(d, 124, this.hurt);
        let skin: Array<f64> = SKINS[<i32>(pickOf(this, "skin", 0, 3) + 1) - 1];
        for (let k: f64 = 1; k <= 16; k += 1) {
            Buffer.writef32(d, 128 + (k - 1) * 4, skin[<i32>(k) - 1]);
        }
        for (let k: f64 = 1; k <= HOLES; k += 1) {
            let h: Array<f64> = this.holes[<i32>(k) - 1];
            let o: f64 = 192 + (k - 1) * 16;
            Buffer.writef32(d, o, h[0]);
            Buffer.writef32(d, o + 4, h[1]);
            Buffer.writef32(d, o + 8, h[2]);
            Buffer.writef32(d, o + 12, h[3]);
        }
        ubo!.update(0, d);
        let __gpu9 = new GPUPassDesc();
        let __gpu10 = new GPUColorAttachment();
        __gpu10.loadOp = LoadOp.clear;
        __gpu10.storeOp = StoreOp.store;
        __gpu10.clearR = 0.04;
        __gpu10.clearG = 0.045;
        __gpu10.clearB = 0.05;
        __gpu10.clearA = 1;
        __gpu9.color = [__gpu10];
        __gpu9.depthView = depthView!;
        __gpu9.depthLoadOp = LoadOp.clear;
        __gpu9.depthStoreOp = StoreOp.discard;
        __gpu9.depthClearValue = 1;
        __gpu9.label = "range";
        let pass: GPURenderPass = canvas!.beginRenderPass(__gpu9);
        pass.setPipeline(this.pipelines.get("mesh"));
        pass.setBindGroup(0, this.groups.get("range"));
        pass.setVertexBuffer(0, ra!.mesh!.vbuf!);
        pass.setIndexBuffer(ra!.mesh!.ibuf!, IndexFormat.uint32);
        pass.drawIndexed(<u32>(ra!.mesh!.count));
        if (this.scope < 0.6) {
            pass.setBindGroup(0, this.groups.get("soldier"));
            pass.setVertexBuffer(0, so!.mesh!.vbuf!);
            pass.setIndexBuffer(so!.mesh!.ibuf!, IndexFormat.uint32);
            pass.drawIndexed(<u32>(so!.mesh!.count));
        }
        pass.setPipeline(this.pipelines.get("front"));
        pass.setBindGroup(0, this.groups.get("front"));
        pass.draw(3);
        pass.finish();
        renderer.save();
        renderer.transform(Mat2D.withScale(<f32>(this.width / this.pxW), <f32>(this.height / this.pxH)));
        renderer.drawImage(canvas!.image, ImageSampler(ImageWrap.clamp, ImageWrap.clamp, ImageFilter.bilinear), BlendMode.srcOver, 1);
        renderer.restore();
        drawEffects(this, renderer);
        if ((this.screen == 2 && this.run != null)) {
            drawCrosshair(this, renderer);
        }
    }
    
    override pointerDown(event: PointerEvent): void {
        if (onButton(this, event.position)) {
            return;
        }
        this.pointer = new Box_Vector(event.position);
        if (this.screen == 2) {
            this.trigger = true;
            if (this.cooldown <= 0) {
                shoot(this);
                this.cooldown = 60 / (450 + this.stats[5] * 3);
            }
        }
    }
    
    override pointerMove(event: PointerEvent): void {
        if ((this.screen != 2 || !(onButton(this, event.position)))) {
            this.pointer = new Box_Vector(event.position);
        }
    }
    
    override pointerUp(event: PointerEvent): void {
        this.trigger = false;
    }
    
    override pointerExit(event: PointerEvent): void {
        this.trigger = false;
    }
    
    override keyboardEvent(event: KeyboardEvent): bool {
        let k: f64 = event.key;
        if ((k == 340 || k == 344)) {
            this.holdBreath = event.phase != "up";
            return true;
        }
        if ((event.phase != "down" || this.screen != 2)) {
            return false;
        }
        if ((k == 32 || k == 81)) {
            this.adsWant = 1 - this.adsWant;
        } else if (k == 82) {
            startReload(this);
        } else {
            return false;
        }
        return true;
    }
    
}
