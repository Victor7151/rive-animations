// Ranger Pack: drag the zip pull around the pack's front panel to open it.
//
// The scene is designed on a 1920 x 1080 stage and scaled to fit whatever box
// the layout gets (a window, a phone, a web page), centred, so nothing is cut
// off at any size.
//
// The pack is a photo (images/pack_frame.webp) whose zip runs in an arch round
// the front panel. tools/cut_pack.py measured that zip, Z(a), in the photo's
// own pixels ("pack space"), with `a` the fraction of its length: 0 at the
// bottom left, 1 at the bottom right. It also cut the panel inside the zip
// (images/pack_panel.webp) and meshed it (game/pack_geometry.as).
//
// The slider sits at `h` and moves only while the pull is dragged. Behind it
// the panel's edge pulls in off the zip to U(a) = Z(a) - n(a) * gap(a), where
// n is the zip's outward normal and the gap swells like a lens between the
// start and the slider. Every panel vertex follows the gap at the zip point it
// hangs from, by its weight, so the cloth sags rather than slides. Between Z
// and U is the inside: the bag's own canvas, darkened, deepest under the
// panel's edge. The photo's zip teeth part on their own, half on the frame,
// half on the panel.
//
// Gear waits inside. When the gap is wide enough over a piece it springs out
// to its spot beside the pack; zip it shut again and it drops back in. Hover a
// piece (or tap it) for a card describing it.
//
// Draw order, back to front: shadow, frame, inside, gear, panel, slider and
// pull, sparkles, title, card.
//
// View model "Pack": progress (0..100), isOpen, itemsOut, caption, hovered
// (the hovered gear's name, or empty), sound.

import { Layout, Context } from "rive/host";
import { Renderer } from "rive/renderer";
import { Paint, PaintStyle, StrokeCap, StrokeJoin, Gradient, GradientStop, BlendMode } from "rive/paint";
import { Path, FillRule } from "rive/path";
import { Vector } from "rive/vector";
import { Color } from "rive/color";
import { PointerEvent } from "rive/events";
import { PropertyNumber, PropertyString, PropertyBoolean } from "rive/data";
import { Audio, AudioSource, AudioSound } from "rive/audio";
import { Artboard } from "rive/artboard";
import { Mat2D } from "rive/mat2d";
import { Font, Text, TextRunStyle, TextSizing, TextAlign } from "rive/text";
import { Image, ImageSampler, ImageWrap, ImageFilter, VertexBuffer, TriangleBuffer } from "rive/image";
import {
    ZIP_N, FRAME_X, FRAME_Y, PANEL_X, PANEL_Y, PANEL_W, PANEL_H, PANEL_BOTTOM,
    zipX, zipY, meshX, meshY, meshAlong, meshWeight, meshTriangles,
} from "./pack_geometry";

// the stage the scene is designed on
const STAGE_W: f64 = 1920;
const STAGE_H: f64 = 1080;

// where the pack sits on the stage: pack space * PACK_S + (PACK_X, PACK_Y)
const PACK_S: f64 = 0.497;
const PACK_X: f64 = 451;
const PACK_Y: f64 = 26;

// pack space (photo pixels)
const MAX_GAP: f64 = 250;       // widest the panel pulls in
const PIN_BAND: f64 = 240;      // the zip's ends, near the bottom, open less
const GEAR_OUT: f64 = 110;      // the gap a piece needs to spring out
const GEAR_BACK: f64 = 85;     // and below which it drops back in
const PULL_LEN: f64 = 170;      // pull tab length, pivot to tip
const PULL_W: f64 = 54;

// the stage
const GEAR_BOX: f64 = 210;      // a piece of gear's size once out
const CARD_W: f64 = 330;

const BRASS: Color = 0xFFC39A50;
const BRASS_DARK: Color = 0xFF5C4318;
const BRASS_LIGHT: Color = 0xFFF0D898;
const LEATHER: Color = 0xFFB8743A;
const LEATHER_DARK: Color = 0xFF6E3E18;
const LEATHER_LIGHT: Color = 0xFFD99A5C;
const ACCENT: Color = 0xFFB8743A;
const INK: Color = 0xFF1B3B39;
const INK_SOFT: Color = 0xFF5E6B66;
const GOLD_TEXT: Color = 0xFFA86E2C;

function v(x: f64, y: f64): Vector {
    return Vector.xy(<f32>x, <f32>y);
}

function clamp01(x: f64): f64 {
    return x < 0 ? 0 : (x > 1 ? 1 : x);
}

class Gear {
    image: Image? = null;
    inst: Artboard? = null;     // drawn art, if the photo is missing
    name: string = "";
    a: f64 = 0;            // where on the zip it waits
    tx: f64 = 0;           // where it settles once out, on the stage
    ty: f64 = 0;
    tr: f64 = 0;
    x: f64 = 0;
    y: f64 = 0;
    vx: f64 = 0;
    vy: f64 = 0;
    r: f64 = 0;
    vr: f64 = 0;
    s: f64 = 0.4;
    vs: f64 = 0;
    out: bool = false;
    visible: bool = false;
    phase: f64 = 0;
    hover: f64 = 0;        // 0..1, eased toward 1 while hovered
    // the card
    title: Text = new Text();
    tag: Text = new Text();
    body: Text = new Text();
    specs: Text = new Text();

    constructor(name: string, a: f64, tx: f64, ty: f64, tr: f64, phase: f64) {
        this.name = name;
        this.a = a;
        this.tx = tx;
        this.ty = ty;
        this.tr = tr;
        this.phase = phase;
    }
}

class Spark {
    x: f64 = 0;
    y: f64 = 0;
    vx: f64 = 0;
    vy: f64 = 0;
    life: f64 = 1;
    size: f64 = 8;
    gold: bool = true;
}

export class Backpack extends Layout {
    @input compass: Artboard? = null;
    @input canteen: Artboard? = null;
    @input map: Artboard? = null;
    @input flashlight: Artboard? = null;
    @input binoculars: Artboard? = null;
    @input journal: Artboard? = null;

    // the stage's fit inside the layout box
    fitS: f64 = 1;
    fitX: f64 = 0;
    fitY: f64 = 0;

    // the zip, at even steps along its length (pack space)
    zx: Array<f64> = new Array<f64>();
    zy: Array<f64> = new Array<f64>();
    znx: Array<f64> = new Array<f64>();
    zny: Array<f64> = new Array<f64>();
    pin: Array<f64> = new Array<f64>();
    // the panel's edge and the gap, rebuilt every frame
    ux: Array<f64> = new Array<f64>();
    uy: Array<f64> = new Array<f64>();
    gap: Array<f64> = new Array<f64>();

    // the panel mesh
    mx: Array<f64> = new Array<f64>();
    my: Array<f64> = new Array<f64>();
    mAlong: Array<f64> = new Array<f64>();
    mWeight: Array<f64> = new Array<f64>();
    meshVerts: VertexBuffer = new VertexBuffer();
    meshUVs: VertexBuffer = new VertexBuffer();
    meshTris: TriangleBuffer = new TriangleBuffer();
    frameImage: Image? = null;
    panelImage: Image? = null;
    sampler: ImageSampler = ImageSampler(ImageWrap.clamp, ImageWrap.clamp, ImageFilter.bilinear);

    h: f64 = 0;               // slider position, 0..1 along the zip
    hTarget: f64 = 0;
    hPrev: f64 = 0;
    settle: f64 = -1;         // a short run to a stop after letting go near one
    dragging: bool = false;
    dragId: f64 = -1;
    grabX: f64 = 0;           // pack space, pointer minus slider at the grab
    grabY: f64 = 0;
    pointerX: f64 = 0;        // pack space
    pointerY: f64 = 0;
    touched: bool = false;

    pullAngle: f64 = 0;       // 0 = hanging straight down
    pullVel: f64 = 0;
    lastPivotX: f64 = 0;
    lastTooth: i32 = 0;
    tickFlip: bool = false;
    tickWait: f64 = 0;
    atStop: i32 = -1;         // -1 start, 1 end, 0 between (starts closed)
    open: bool = false;
    time: f64 = 0;

    gear: Array<Gear> = new Array<Gear>();
    hovered: i32 = -1;
    sparks: Array<Spark> = new Array<Spark>();
    seed: f64 = 0.37;

    pProgress: PropertyNumber? = null;
    pItems: PropertyNumber? = null;
    pOpen: PropertyBoolean? = null;
    pCaption: PropertyString? = null;
    pHovered: PropertyString? = null;
    pSound: PropertyBoolean? = null;
    caption: string = "";

    sTickA: AudioSource? = null;
    sTickB: AudioSource? = null;
    sPop: AudioSource? = null;
    sSnap: AudioSource? = null;
    sOpen: AudioSource? = null;
    sZip: AudioSource? = null;
    sWhoosh: AudioSource? = null;
    sFlick: AudioSource? = null;
    sThud: AudioSource? = null;
    sClosed: AudioSource? = null;
    zipSound: AudioSound? = null;   // the rasp, playing while the pull moves
    zipVol: f64 = 0;
    zipQuiet: f64 = 0;              // how long it has been near silent

    fill: Paint = new Paint();
    line: Paint = new Paint();
    shadow: Paint = new Paint();
    cardShadow: Paint = new Paint();
    path: Path = new Path();
    clip: Path = new Path();

    // text
    inkPaint: Paint = new Paint();
    softPaint: Paint = new Paint();
    goldPaint: Paint = new Paint();
    titleText: Text = new Text();
    captionText: Text = new Text();
    fontBold: Font? = null;
    fontRegular: Font? = null;
    fontMedium: Font? = null;

    override init(context: Context): bool {
        this.loadZip();
        this.loadMesh();
        this.frameImage = context.image("pack_frame");
        this.panelImage = context.image("pack_panel");

        this.path.fillRule = FillRule.nonZero;     // fill whichever way a contour runs
        this.clip.fillRule = FillRule.nonZero;
        this.line.style = PaintStyle.stroke;
        this.line.join = StrokeJoin.round;
        this.line.cap = StrokeCap.round;
        this.shadow.color = 0x55302010;
        this.shadow.feather = 60;
        this.cardShadow.color = 0x30301E0A;
        this.cardShadow.feather = 30;
        this.inkPaint.color = INK;
        this.softPaint.color = INK_SOFT;
        this.goldPaint.color = GOLD_TEXT;

        let base = context.font("Montserrat");
        if (base != null) {
            this.fontBold = this.weighted(base, 800);
            this.fontMedium = this.weighted(base, 600);
            this.fontRegular = this.weighted(base, 450);
        }

        // left of the pack, bottom to top, then right, top to bottom
        this.addGear(context, "gear_compass", this.compass, "BRASS POCKET COMPASS", "NAVIGATION",
            0.24, 520, 805, -0.08, 0.0,
            "Liquid-damped needle that settles in under a second. Sight a bearing across open sand through the slot in the lid.",
            "WEIGHT   120 g\nCASE   solid brass\nACCURACY   ±1°");
        this.addGear(context, "gear_canteen", this.canteen, "FIELD CANTEEN", "HYDRATION",
            0.34, 465, 530, 0.06, 1.3,
            "Soak the canvas cover and the wind cools the water inside, even at midday on the flats.",
            "CAPACITY   1 litre\nCOVER   waxed canvas\nCAP   chained steel");
        this.addGear(context, "gear_map", this.map, "DUNE SEA TRAIL MAP", "ROUTE",
            0.44, 555, 255, -0.05, 2.6,
            "Contours, waterholes and the old ranger post. The red line is tomorrow's patrol.",
            "SCALE   1 : 50 000\nPAPER   waterproof\nGRID   UTM");
        this.addGear(context, "gear_flashlight", this.flashlight, "TRAIL FLASHLIGHT", "LIGHT",
            0.56, 1365, 255, 0.0, 3.9,
            "Throws a tight beam two hundred metres over the dunes. The knurled grip holds through gloves.",
            "OUTPUT   800 lumens\nRUNTIME   6 hours\nBODY   aluminium");
        this.addGear(context, "gear_binoculars", this.binoculars, "FIELD BINOCULARS", "OPTICS",
            0.66, 1455, 530, 0.05, 5.2,
            "Rubber armour shrugs off sand. Spot a dust plume on the horizon long before it reaches camp.",
            "ZOOM   8 × 32\nFIELD   7.5°\nWEIGHT   520 g");
        this.addGear(context, "gear_journal", this.journal, "RANGER FIELD JOURNAL", "RECORDS",
            0.76, 1400, 805, 0.07, 0.7,
            "Every patrol, track and sighting, logged in pencil. Waxed leather keeps the pages dry.",
            "PAGES   120, numbered\nCOVER   waxed leather\nPENCIL   tucked in the strap");

        this.makeText(this.titleText, "RANGER PACK", this.fontBold, 50, 8, this.inkPaint);

        let vm = context.viewModel();
        if (vm != null) {
            this.pProgress = vm.getNumber("progress");
            this.pItems = vm.getNumber("itemsOut");
            this.pOpen = vm.getBoolean("isOpen");
            this.pCaption = vm.getString("caption");
            this.pHovered = vm.getString("hovered");
            this.pSound = vm.getBoolean("sound");
        }
        this.sTickA = context.audio("tick_a");
        this.sTickB = context.audio("tick_b");
        this.sPop = context.audio("pop");
        this.sSnap = context.audio("snap");
        this.sOpen = context.audio("open");
        this.sZip = context.audio("zip_loop");
        this.sWhoosh = context.audio("whoosh");
        this.sFlick = context.audio("flick");
        this.sThud = context.audio("thud");
        this.sClosed = context.audio("closed");
        this.rebuildEdge();
        this.setCaption("DRAG THE ZIP PULL TO OPEN THE PACK");
        return true;
    }

    weighted(font: Font, w: f32): Font {
        let axes = new Map<string, f32>();
        axes.set("wght", w);
        return font.withOptions(axes);
    }

    makeText(text: Text, s: string, font: Font?, size: f64, spacing: f64, paint: Paint): void {
        text.clear();
        if (font == null) {
            return;
        }
        let style = new TextRunStyle(font);
        style.size = <f32>size;
        style.letterSpacing = <f32>spacing;
        style.paint = paint;
        text.append(s, style);
    }

    addGear(context: Context, image: string, art: Artboard?, title: string, tag: string,
            a: f64, tx: f64, ty: f64, tr: f64, phase: f64, body: string, specs: string): void {
        let g = new Gear(title, a, tx, ty, tr, phase);
        g.image = context.image(image);
        if (g.image == null && art != null) {
            let inst = art.instance();
            inst.advance(0);
            g.inst = inst;
        }
        this.makeText(g.title, title, this.fontBold, 22, 1.5, this.inkPaint);
        g.title.sizing = TextSizing.autoHeight;
        g.title.maxWidth = <f32>(CARD_W - 56);
        g.title.align = TextAlign.left;
        this.makeText(g.tag, tag, this.fontBold, 13, 4, this.goldPaint);
        this.makeText(g.body, body, this.fontRegular, 17, 0, this.softPaint);
        g.body.sizing = TextSizing.autoHeight;     // wrap at maxWidth, as tall as the words
        g.body.maxWidth = <f32>(CARD_W - 56);
        g.body.align = TextAlign.left;
        this.makeText(g.specs, specs, this.fontMedium, 14, 1.5, this.inkPaint);
        g.specs.paragraphSpacing = 6;
        this.gear.push(g);
    }

    // ---- fitting the stage into the box --------------------------------------

    override resize(width: f64, height: f64, scale: f64): void {
        let s = Math.min(width / STAGE_W, height / STAGE_H);
        this.fitS = s > 0 ? s : 1;
        this.fitX = (width - STAGE_W * this.fitS) / 2;
        this.fitY = (height - STAGE_H * this.fitS) / 2;
    }

    stageX(x: f64): f64 {
        return (x - this.fitX) / this.fitS;
    }

    stageY(y: f64): f64 {
        return (y - this.fitY) / this.fitS;
    }

    packX(x: f64): f64 {
        return (x - PACK_X) / PACK_S;
    }

    packY(y: f64): f64 {
        return (y - PACK_Y) / PACK_S;
    }

    fromPackX(x: f64): f64 {
        return x * PACK_S + PACK_X;
    }

    fromPackY(y: f64): f64 {
        return y * PACK_S + PACK_Y;
    }

    // ---- geometry -----------------------------------------------------------

    loadZip(): void {
        this.zx = zipX();
        this.zy = zipY();
        for (let i = 0; i <= ZIP_N; i++) {
            let i0 = i > 0 ? i - 1 : 0;
            let i1 = i < ZIP_N ? i + 1 : ZIP_N;
            let tx = this.zx[i1] - this.zx[i0];
            let ty = this.zy[i1] - this.zy[i0];
            let l = Math.hypot(tx, ty);
            // outward (away from the panel): the tangent turned a quarter to the left
            this.znx.push(ty / l);
            this.zny.push(-tx / l);
            // near the bottom the zip's ends are sewn in: the gap fades there
            let p = clamp01((PANEL_BOTTOM - this.zy[i]) / PIN_BAND);
            this.pin.push(p * p * (3 - 2 * p));
            this.ux.push(this.zx[i]);
            this.uy.push(this.zy[i]);
            this.gap.push(0);
        }
    }

    loadMesh(): void {
        this.mx = meshX();
        this.my = meshY();
        this.mAlong = meshAlong();
        this.mWeight = meshWeight();
        for (let i = 0; i < this.mx.length; i++) {
            this.meshUVs.add(v((this.mx[i] - PANEL_X) / PANEL_W, (this.my[i] - PANEL_Y) / PANEL_H));
        }
        let t = meshTriangles();
        for (let i = 0; i + 2 < t.length; i += 3) {
            this.meshTris.add(<u32>t[i], <u32>t[i + 1], <u32>t[i + 2]);
        }
    }

    // the gap before the sewn-in ends are allowed for
    rawGap(a: f64): f64 {
        let h = this.h;
        if (h < 0.002 || a >= h) {
            return 0;
        }
        let amp = MAX_GAP * Math.min(1, h * 1.25);
        return amp * Math.sin(Math.PI * a / h);
    }

    rebuildEdge(): void {
        for (let i = 0; i <= ZIP_N; i++) {
            let a = <f64>i / <f64>ZIP_N;
            let g = this.rawGap(a) * this.pin[i];
            this.gap[i] = g;
            this.ux[i] = this.zx[i] - this.znx[i] * g;
            this.uy[i] = this.zy[i] - this.zny[i] * g;
        }
    }

    // linear lookup into a sampled array at fraction a
    at(arr: Array<f64>, a: f64): f64 {
        let f = clamp01(a) * <f64>ZIP_N;
        let i = <i32>Math.floor(f);
        if (i >= ZIP_N) {
            return arr[ZIP_N];
        }
        let t = f - <f64>i;
        return arr[i] + (arr[i + 1] - arr[i]) * t;
    }

    nearestOnZip(x: f64, y: f64, around: f64): f64 {
        let best: f64 = around;
        let bestD: f64 = 1e12;
        for (let i = 0; i <= ZIP_N; i++) {
            let a = <f64>i / <f64>ZIP_N;
            if (Math.abs(a - around) > 0.25) {
                continue;
            }
            let dx = this.zx[i] - x;
            let dy = this.zy[i] - y;
            let d = dx * dx + dy * dy;
            if (d < bestD) {
                bestD = d;
                best = a;
            }
        }
        return best;
    }

    pivotX(): f64 {
        return this.at(this.zx, this.h) - this.at(this.znx, this.h) * 6;
    }

    pivotY(): f64 {
        return this.at(this.zy, this.h) - this.at(this.zny, this.h) * 6;
    }

    // ---- input --------------------------------------------------------------

    gearAt(sx: f64, sy: f64): i32 {
        for (let i = this.gear.length - 1; i >= 0; i--) {
            let g = this.gear[i];
            if (g.out && Math.hypot(sx - g.x, sy - g.y) < GEAR_BOX * 0.48) {
                return i;
            }
        }
        return -1;
    }

    override pointerDown(event: PointerEvent): void {
        let sx = this.stageX(<f64>event.position.x);
        let sy = this.stageY(<f64>event.position.y);
        let px = this.packX(sx);
        let py = this.packY(sy);
        this.pointerX = px;
        this.pointerY = py;
        let hx = this.at(this.zx, this.h);
        let hy = this.at(this.zy, this.h);
        let tipX = this.pivotX() + Math.sin(this.pullAngle) * PULL_LEN * 0.6;
        let tipY = this.pivotY() + Math.cos(this.pullAngle) * PULL_LEN * 0.6;
        // only the pull (or the slider) starts a drag
        if (Math.hypot(px - tipX, py - tipY) < 130 || Math.hypot(px - hx, py - hy) < 90) {
            this.dragging = true;
            this.dragId = event.id;
            this.grabX = px - hx;
            this.grabY = py - hy;
            this.hTarget = this.h;
            this.settle = -1;
            this.touched = true;
            this.setHovered(-1);
            event.hit();
            return;
        }
        // a tap on a piece of gear makes it hop and shows its card
        let gi = this.gearAt(sx, sy);
        if (gi >= 0) {
            let g = this.gear[gi];
            g.vy -= 420;
            g.vr += (sx < g.x ? -1 : 1) * 7;
            g.vs += 2.5;
            this.sfx(this.sPop, 0.6);
            this.burst(g.x, g.y - 30, 6);
            this.setHovered(gi);
            event.hit();
            return;
        }
        this.setHovered(-1);
    }

    override pointerMove(event: PointerEvent): void {
        let sx = this.stageX(<f64>event.position.x);
        let sy = this.stageY(<f64>event.position.y);
        if (this.dragging && event.id == this.dragId) {
            this.pointerX = this.packX(sx);
            this.pointerY = this.packY(sy);
            this.hTarget = this.nearestOnZip(this.pointerX - this.grabX, this.pointerY - this.grabY, this.h);
            event.hit();
            return;
        }
        if (!this.dragging) {
            this.setHovered(this.gearAt(sx, sy));
        }
    }

    override pointerUp(event: PointerEvent): void {
        if (!this.dragging || event.id != this.dragId) {
            return;
        }
        this.dragging = false;
        this.dragId = -1;
        // a small detent at each end: let go within a hair of a stop and it clicks home
        if (this.h > 0.97) {
            this.settle = 1;
        } else if (this.h < 0.03) {
            this.settle = 0;
        }
        event.hit();
    }

    override pointerExit(event: PointerEvent): void {
        if (!this.dragging) {
            this.setHovered(-1);
        }
    }

    setHovered(i: i32): void {
        if (i == this.hovered) {
            return;
        }
        this.hovered = i;
        if (i >= 0 && !this.dragging) {
            this.sfx(this.sFlick, 0.35);
        }
        let p = this.pHovered;
        if (p != null) {
            p.value = i >= 0 ? this.gear[i].name : "";
        }
    }

    // ---- simulation -----------------------------------------------------------

    rnd(): f64 {
        this.seed = (this.seed * 9301 + 49297) % 233280;
        return this.seed / 233280;
    }

    sfx(src: AudioSource?, vol: f64): void {
        let on = this.pSound;
        if (src == null || (on != null && !on.value)) {
            return;
        }
        let snd = Audio.play(src);
        if (snd != null) {
            snd.volume = vol;
        }
    }

    setCaption(text: string): void {
        if (text == this.caption) {
            return;
        }
        this.caption = text;
        this.makeText(this.captionText, text, this.fontBold, 18, 5, this.goldPaint);
        let p = this.pCaption;
        if (p != null) {
            p.value = text;
        }
    }

    burst(x: f64, y: f64, n: i32): void {
        for (let i = 0; i < n; i++) {
            let s = new Spark();
            let ang = -Math.PI / 2 + (this.rnd() - 0.5) * 2.4;
            let sp = 260 + this.rnd() * 380;
            s.x = x;
            s.y = y;
            s.vx = Math.cos(ang) * sp;
            s.vy = Math.sin(ang) * sp;
            s.life = 0.6 + this.rnd() * 0.5;
            s.size = 5 + this.rnd() * 7;
            s.gold = this.rnd() > 0.35;
            this.sparks.push(s);
        }
    }

    override advance(seconds: f64): bool {
        let dt = Math.min(seconds, 1.0 / 30.0);
        if (dt <= 0) {
            return true;
        }
        this.time += dt;
        this.hPrev = this.h;

        // the slider moves only with the finger (plus the click home at a stop)
        if (this.dragging) {
            this.h += (this.hTarget - this.h) * Math.min(1, dt * 28);
        } else if (this.settle >= 0) {
            let d = this.settle - this.h;
            let step = dt * 0.5;
            if (Math.abs(d) <= step) {
                this.h = this.settle;
                this.settle = -1;
            } else {
                this.h += d > 0 ? step : -step;
            }
        }
        this.h = clamp01(this.h);
        this.rebuildEdge();

        // a tick for every few teeth the slider passes
        this.tickWait -= dt;
        let tooth = <i32>Math.floor(this.h * 90 + 0.5);
        if (tooth != this.lastTooth) {
            this.lastTooth = tooth;
            if (this.tickWait <= 0) {
                this.tickFlip = !this.tickFlip;
                this.sfx(this.tickFlip ? this.sTickA : this.sTickB, 0.18);
                this.tickWait = 0.03;
            }
        }
        // a clack at either stop
        let stop = this.h >= 0.999 ? 1 : (this.h <= 0.001 ? -1 : 0);
        if (stop != 0 && stop != this.atStop) {
            if (stop < 0 && this.atStop == 0) {
                this.sfx(this.sClosed, 0.7);     // zipped shut
            } else {
                this.sfx(this.sSnap, 0.6);
            }
            this.pullVel += stop * 2.5;
        }
        this.atStop = stop;

        // the pull tab swings from the slider like a pendulum
        let pvx = this.pivotX();
        let pivotVel = (pvx - this.lastPivotX) / dt;
        this.lastPivotX = pvx;
        let want: f64 = 0;
        if (this.dragging) {
            want = Math.atan2(this.pointerX - pvx, this.pointerY - this.pivotY());
            want = Math.max(-2.2, Math.min(2.2, want));
        }
        let k: f64 = this.dragging ? 120 : 55;
        this.pullVel += (k * (want - this.pullAngle) - 5.5 * this.pullVel) * dt;
        this.pullVel -= pivotVel * 0.0018;
        this.pullAngle += this.pullVel * dt;
        if (!this.dragging && !this.touched && this.h < 0.001) {
            // a little life while it waits to be found
            this.pullVel += Math.sin(this.time * 2.2) * 0.9 * dt;
        }

        this.updateZipSound(dt);
        this.updateGear(dt);
        this.updateSparks(dt);

        // tell the file
        let pp = this.pProgress;
        if (pp != null) {
            pp.value = Math.round(this.h * 100);
        }
        if (this.h > 0.97 && !this.open) {
            this.open = true;
            this.sfx(this.sOpen, 0.5);
            let po = this.pOpen;
            if (po != null) {
                po.value = true;
            }
        } else if (this.h < 0.9 && this.open) {
            this.open = false;
            let po = this.pOpen;
            if (po != null) {
                po.value = false;
            }
        }
        if (this.open) {
            this.setCaption("HOVER THE GEAR TO INSPECT IT");
        } else if (this.h > 0.02) {
            this.setCaption(this.h >= this.hPrev ? "KEEP PULLING..." : "ZIPPING UP...");
        } else {
            this.setCaption(this.touched ? "PACKED AND READY" : "DRAG THE ZIP PULL TO OPEN THE PACK");
        }
        return true;
    }

    // the rasp: a loop whose volume follows how fast the slider moves
    updateZipSound(dt: f64): void {
        let speed = Math.abs(this.h - this.hPrev) / dt;      // zip lengths a second
        let want = Math.min(1, speed * 1.6);
        let on = this.pSound;
        if (on != null && !on.value) {
            want = 0;
        }
        // quick to rise, a little slower to fall, so a jerky drag stays smooth
        let rate = want > this.zipVol ? 30 : 10;
        this.zipVol += (want - this.zipVol) * Math.min(1, dt * rate);
        let snd = this.zipSound;
        if (this.zipVol > 0.03) {
            this.zipQuiet = 0;
            if (snd == null || snd.completed()) {
                let src = this.sZip;
                if (src != null) {
                    snd = Audio.play(src);
                    if (snd != null) {
                        snd.seek(this.rnd() * 2.0);    // never the same stretch twice
                    }
                    this.zipSound = snd;
                }
            }
        } else {
            this.zipQuiet += dt;
            if (snd != null && this.zipQuiet > 0.25) {
                snd.stop(256);
                this.zipSound = null;
                snd = null;
            }
        }
        if (snd != null) {
            snd.volume = this.zipVol * 0.75;
        }
    }

    updateGear(dt: f64): void {
        let count = 0;
        for (let i = 0; i < this.gear.length; i++) {
            let g = this.gear[i];
            let gp = this.at(this.gap, g.a);
            // waiting inside, behind the panel
            let restX = this.fromPackX(this.at(this.zx, g.a) - this.at(this.znx, g.a) * 230);
            let restY = this.fromPackY(this.at(this.zy, g.a) - this.at(this.zny, g.a) * 230);
            if (!g.out && gp > GEAR_OUT) {
                // out it comes
                g.out = true;
                if (!g.visible) {
                    g.x = restX;
                    g.y = restY;
                    g.s = 0.4;
                    g.r = 0;
                }
                g.visible = true;
                g.vx = (g.tx - g.x) * 2.6;
                g.vy = (g.ty - g.y) * 2.6 - 420;
                g.vr = (g.tx < STAGE_W / 2 ? -1 : 1) * (4 + this.rnd() * 3);
                g.vs = 3;
                this.sfx(this.sPop, 0.45);
                this.sfx(this.sWhoosh, 0.5);
                let lipX = this.fromPackX(this.at(this.zx, g.a) - this.at(this.znx, g.a) * gp * 0.5);
                let lipY = this.fromPackY(this.at(this.zy, g.a) - this.at(this.zny, g.a) * gp * 0.5);
                this.burst(lipX, lipY, 10);
            } else if (g.out && gp < GEAR_BACK) {
                // the panel is closing on it: back in
                g.out = false;
                this.sfx(this.sThud, 0.55);
                if (this.hovered == i) {
                    this.setHovered(-1);
                }
            }
            let tx = g.out ? g.tx : restX;
            let ty = g.out ? g.ty : restY;
            let tr = g.out ? g.tr : 0;
            let ts: f64 = g.out ? 1 : 0.4;
            let k: f64 = g.out ? 70 : 240;
            let c: f64 = g.out ? 9 : 28;
            g.vx += (k * (tx - g.x) - c * g.vx) * dt;
            g.vy += (k * (ty - g.y) - c * g.vy) * dt;
            g.vr += (60 * (tr - g.r) - 7 * g.vr) * dt;
            g.vs += (120 * (ts - g.s) - 11 * g.vs) * dt;
            g.x += g.vx * dt;
            g.y += g.vy * dt;
            g.r += g.vr * dt;
            g.s += g.vs * dt;
            if (!g.out && g.visible && Math.hypot(g.x - restX, g.y - restY) < 14) {
                g.visible = false;
            }
            let want: f64 = this.hovered == i ? 1 : 0;
            g.hover += (want - g.hover) * Math.min(1, dt * 12);
            if (g.out) {
                count++;
            }
        }
        let pi = this.pItems;
        if (pi != null) {
            pi.value = <f64>count;
        }
    }

    updateSparks(dt: f64): void {
        let keep = new Array<Spark>();
        for (let i = 0; i < this.sparks.length; i++) {
            let s = this.sparks[i];
            s.life -= dt;
            if (s.life <= 0) {
                continue;
            }
            s.vy += 900 * dt;
            s.vx *= 1 - 1.5 * dt;
            s.x += s.vx * dt;
            s.y += s.vy * dt;
            keep.push(s);
        }
        this.sparks = keep;
    }

    // ---- drawing helpers --------------------------------------------------------

    fillPath(renderer: Renderer, color: Color): void {
        this.fill.gradient = null;
        this.fill.color = color;
        renderer.drawPath(this.path, this.fill);
    }

    gradientFill(renderer: Renderer, g: Gradient): void {
        this.fill.color = 0xFFFFFFFF;    // the colour's alpha would fade the gradient
        this.fill.gradient = g;
        renderer.drawPath(this.path, this.fill);
        this.fill.gradient = null;
        g.release();
    }

    strokePath(renderer: Renderer, color: Color, width: f64): void {
        this.line.color = color;
        this.line.thickness = <f32>width;
        renderer.drawPath(this.path, this.line);
    }

    roundRect(x: f64, y: f64, w: f64, h: f64, r: f64): void {
        let k: f64 = 0.5523 * r;
        let p = this.path;
        p.moveTo(v(x + r, y));
        p.lineTo(v(x + w - r, y));
        p.cubicTo(v(x + w - r + k, y), v(x + w, y + r - k), v(x + w, y + r));
        p.lineTo(v(x + w, y + h - r));
        p.cubicTo(v(x + w, y + h - r + k), v(x + w - r + k, y + h), v(x + w - r, y + h));
        p.lineTo(v(x + r, y + h));
        p.cubicTo(v(x + r - k, y + h), v(x, y + h - r + k), v(x, y + h - r));
        p.lineTo(v(x, y + r));
        p.cubicTo(v(x, y + r - k), v(x + r - k, y), v(x + r, y));
        p.close();
    }

    ellipse(cx: f64, cy: f64, rx: f64, ry: f64): void {
        let k: f64 = 0.5523;
        let p = this.path;
        p.moveTo(v(cx + rx, cy));
        p.cubicTo(v(cx + rx, cy + ry * k), v(cx + rx * k, cy + ry), v(cx, cy + ry));
        p.cubicTo(v(cx - rx * k, cy + ry), v(cx - rx, cy + ry * k), v(cx - rx, cy));
        p.cubicTo(v(cx - rx, cy - ry * k), v(cx - rx * k, cy - ry), v(cx, cy - ry));
        p.cubicTo(v(cx + rx * k, cy - ry), v(cx + rx, cy - ry * k), v(cx + rx, cy));
        p.close();
    }

    pushPack(renderer: Renderer): void {
        renderer.save();
        renderer.transform(Mat2D.withTranslation(<f32>PACK_X, <f32>PACK_Y));
        renderer.transform(Mat2D.withScale(<f32>PACK_S, <f32>PACK_S));
    }

    drawFrameImage(renderer: Renderer): void {
        let img = this.frameImage;
        if (img == null) {
            return;
        }
        renderer.save();
        renderer.transform(Mat2D.withTranslation(<f32>FRAME_X, <f32>FRAME_Y));
        renderer.drawImage(img, this.sampler, BlendMode.srcOver, 1);
        renderer.restore();
    }

    // ---- drawing --------------------------------------------------------------

    override draw(renderer: Renderer): void {
        renderer.save();
        renderer.transform(Mat2D.withTranslation(<f32>this.fitX, <f32>this.fitY));
        renderer.transform(Mat2D.withScale(<f32>this.fitS, <f32>this.fitS));

        this.pushPack(renderer);
        this.drawShadow(renderer);
        this.drawFrameImage(renderer);
        this.drawInside(renderer);
        renderer.restore();

        this.drawGear(renderer);

        this.pushPack(renderer);
        this.drawPanel(renderer);
        this.drawSlider(renderer);
        renderer.restore();

        this.drawSparks(renderer);
        this.drawTitle(renderer);
        this.drawCards(renderer);
        renderer.restore();
    }

    drawShadow(renderer: Renderer): void {
        // a soft contact shadow under the pack, on its own feathered paint
        this.ellipse(1030, 1885, 560, 46);
        renderer.drawPath(this.path, this.shadow);
        this.path.reset();
    }

    // the inside: the bag's own canvas seen through the gap, darkened, and
    // deepest in the shadow under the panel's edge
    drawInside(renderer: Renderer): void {
        let h = this.h;
        if (h < 0.004) {
            return;
        }
        let last = <i32>Math.ceil(h * <f64>ZIP_N);
        if (last > ZIP_N) {
            last = ZIP_N;
        }
        let c = this.clip;
        c.reset();
        for (let i = 0; i <= last; i++) {
            if (i == 0) {
                c.moveTo(v(this.zx[i], this.zy[i]));
            } else {
                c.lineTo(v(this.zx[i], this.zy[i]));
            }
        }
        for (let i = last; i >= 0; i--) {
            c.lineTo(v(this.ux[i], this.uy[i]));
        }
        c.close();

        renderer.save();
        renderer.clipPath(c);
        // the lining: the canvas texture, much darker
        renderer.setColorModulation(0xFF5A6664);
        this.drawFrameImage(renderer);
        renderer.setColorModulation(0xFFFFFFFF);
        // depth: dark under the panel's edge, lifting toward the back wall
        let mid = <i32>(<f64>last * 0.5);
        let deep = this.gap[mid];
        let nx = this.znx[mid];
        let ny = this.zny[mid];
        this.path.moveTo(v(FRAME_X, FRAME_Y));
        this.path.lineTo(v(FRAME_X + 1200, FRAME_Y));
        this.path.lineTo(v(FRAME_X + 1200, FRAME_Y + 1700));
        this.path.lineTo(v(FRAME_X, FRAME_Y + 1700));
        this.path.close();
        this.gradientFill(renderer, Gradient.linear(
            v(this.ux[mid], this.uy[mid]),
            v(this.ux[mid] + nx * deep, this.uy[mid] + ny * deep), [
            GradientStop(0, 0xD8050909),
            GradientStop(0.5, 0x700B1413),
            GradientStop(1, 0x10141C1B),
        ]));
        this.path.reset();
        renderer.restore();

        // the back wall's lip catches a little light just inside the zip
        let p = this.path;
        for (let i = 0; i <= last; i++) {
            if (i == 0) {
                p.moveTo(v(this.zx[i], this.zy[i]));
            } else {
                p.lineTo(v(this.zx[i], this.zy[i]));
            }
        }
        this.strokePath(renderer, 0x30FFFFFF, 3);
        p.reset();
    }

    drawPanel(renderer: Renderer): void {
        let img = this.panelImage;
        if (img == null) {
            return;
        }
        let vb = this.meshVerts;
        vb.reset();
        for (let i = 0; i < this.mx.length; i++) {
            let a = this.mAlong[i];
            let d = this.rawGap(a) * this.mWeight[i];
            vb.add(v(this.mx[i] - this.at(this.znx, a) * d, this.my[i] - this.at(this.zny, a) * d));
        }
        renderer.drawImageMesh(img, this.sampler, vb, this.meshUVs, this.meshTris, BlendMode.srcOver, 1);
    }

    drawGear(renderer: Renderer): void {
        for (let i = 0; i < this.gear.length; i++) {
            let g = this.gear[i];
            if (!g.visible) {
                continue;
            }
            let bob: f64 = g.out ? Math.sin(this.time * 1.7 + g.phase) * 5 : 0;
            let sway: f64 = g.out ? Math.sin(this.time * 1.3 + g.phase) * 0.03 : 0;
            let grow: f64 = 1 + 0.08 * g.hover;
            renderer.save();
            renderer.transform(Mat2D.withTranslation(<f32>g.x, <f32>(g.y + bob)));
            renderer.transform(Mat2D.withRotation(<f32>((g.r + sway) * (1 - g.hover * 0.7))));
            let img = g.image;
            if (img != null) {
                let w = <f64>img.width;
                let hgt = <f64>img.height;
                let s = g.s * grow * GEAR_BOX / Math.max(w, hgt);
                renderer.transform(Mat2D.withScale(<f32>s, <f32>s));
                renderer.transform(Mat2D.withTranslation(<f32>(-w / 2), <f32>(-hgt / 2)));
                renderer.drawImage(img, this.sampler, BlendMode.srcOver, 1);
            } else {
                let s = g.s * grow * GEAR_BOX / 200;
                renderer.transform(Mat2D.withScale(<f32>s, <f32>s));
                renderer.transform(Mat2D.withTranslation(-100, -100));
                let inst = g.inst;
                if (inst != null) {
                    inst.draw(renderer);
                }
            }
            renderer.restore();
        }
    }

    drawSlider(renderer: Renderer): void {
        let h = this.h;
        let hx = this.at(this.zx, h);
        let hy = this.at(this.zy, h);
        let nx = this.at(this.znx, h);
        let ny = this.at(this.zny, h);
        let ang = Math.atan2(nx, -ny);      // the tangent, (-ny, nx)
        let p = this.path;

        // a pulsing ring says "grab me" until the first drag
        if (!this.touched) {
            let pulse = (this.time * 0.9) % 1.0;
            let cx = this.pivotX() + Math.sin(this.pullAngle) * PULL_LEN * 0.6;
            let cy = this.pivotY() + Math.cos(this.pullAngle) * PULL_LEN * 0.6;
            this.ellipse(cx, cy, 70 + pulse * 70, 70 + pulse * 70);
            this.strokePath(renderer, Color.rgba(255, 236, 200, <i32>(230 * (1 - pulse))), 8);
            p.reset();
        }

        // the slider: a small brass body riding the zip
        renderer.save();
        renderer.transform(Mat2D.withTranslation(<f32>hx, <f32>hy));
        renderer.transform(Mat2D.withRotation(<f32>ang));
        p.moveTo(v(-28, -20));
        p.lineTo(v(28, -20));
        p.cubicTo(v(36, -20), v(34, 6), v(20, 22));
        p.lineTo(v(-20, 22));
        p.cubicTo(v(-34, 6), v(-36, -20), v(-28, -20));
        p.close();
        this.gradientFill(renderer, Gradient.linear(v(0, -20), v(0, 22), [
            GradientStop(0, BRASS_LIGHT),
            GradientStop(0.45, BRASS),
            GradientStop(1, BRASS_DARK),
        ]));
        this.strokePath(renderer, 0xFF3E2C0E, 3);
        p.reset();
        p.moveTo(v(-16, -8));
        p.lineTo(v(16, -8));
        this.strokePath(renderer, 0xAAFFF1CC, 3);
        p.reset();
        renderer.restore();

        // the pull: a leather tab like the handle's, on a brass ring
        renderer.save();
        renderer.transform(Mat2D.withTranslation(<f32>this.pivotX(), <f32>this.pivotY()));
        renderer.transform(Mat2D.withRotation(<f32>(-this.pullAngle)));
        this.ellipse(0, 14, 15, 15);
        this.strokePath(renderer, BRASS_DARK, 10);
        this.strokePath(renderer, BRASS, 6);
        p.reset();
        // a soft shadow under the tab
        this.roundRect(-PULL_W / 2 + 6, 32, PULL_W, PULL_LEN - 28, PULL_W / 2);
        this.fillPath(renderer, 0x40000000);
        p.reset();
        this.roundRect(-PULL_W / 2, 26, PULL_W, PULL_LEN - 26, PULL_W / 2);
        this.gradientFill(renderer, Gradient.linear(v(-PULL_W / 2, 0), v(PULL_W / 2, 0), [
            GradientStop(0, LEATHER_DARK),
            GradientStop(0.35, LEATHER_LIGHT),
            GradientStop(0.7, LEATHER),
            GradientStop(1, LEATHER_DARK),
        ]));
        this.strokePath(renderer, 0xFF4A2810, 3);
        p.reset();
        // stitching round the tab
        this.roundRect(-PULL_W / 2 + 8, 34, PULL_W - 16, PULL_LEN - 42, PULL_W / 2 - 8);
        this.strokePath(renderer, 0x99F4DDB8, 2);
        p.reset();
        // a brass rivet
        this.ellipse(0, 50, 8, 8);
        this.fillPath(renderer, BRASS);
        this.strokePath(renderer, BRASS_DARK, 2);
        p.reset();
        renderer.restore();
    }

    drawSparks(renderer: Renderer): void {
        let p = this.path;
        for (let i = 0; i < this.sparks.length; i++) {
            let s = this.sparks[i];
            let r = s.size * Math.min(1, s.life * 2);
            p.moveTo(v(s.x, s.y - r));
            p.lineTo(v(s.x + r * 0.3, s.y - r * 0.3));
            p.lineTo(v(s.x + r, s.y));
            p.lineTo(v(s.x + r * 0.3, s.y + r * 0.3));
            p.lineTo(v(s.x, s.y + r));
            p.lineTo(v(s.x - r * 0.3, s.y + r * 0.3));
            p.lineTo(v(s.x - r, s.y));
            p.lineTo(v(s.x - r * 0.3, s.y - r * 0.3));
            p.close();
            this.fillPath(renderer, s.gold ? 0xFFF2C66A : 0xFFFFF4DC);
            p.reset();
        }
    }

    // a text, centred on x, with its top at y
    centred(renderer: Renderer, text: Text, x: f64, y: f64): void {
        if (text.isEmpty) {
            return;
        }
        let b = text.bounds();
        let w = <f64>(b.v1.x - b.v0.x);
        renderer.save();
        renderer.transform(Mat2D.withTranslation(<f32>(x - w / 2 - <f64>b.v0.x), <f32>(y - <f64>b.v0.y)));
        text.draw(renderer);
        renderer.restore();
    }

    // a text with its top-left at (x, y); returns its height
    textAt(renderer: Renderer, text: Text, x: f64, y: f64): f64 {
        if (text.isEmpty) {
            return 0;
        }
        let b = text.bounds();
        renderer.save();
        renderer.transform(Mat2D.withTranslation(<f32>(x - <f64>b.v0.x), <f32>(y - <f64>b.v0.y)));
        text.draw(renderer);
        renderer.restore();
        return <f64>(b.v1.y - b.v0.y);
    }

    textHeight(text: Text): f64 {
        if (text.isEmpty) {
            return 0;
        }
        let b = text.bounds();
        return <f64>(b.v1.y - b.v0.y);
    }

    drawTitle(renderer: Renderer): void {
        this.centred(renderer, this.titleText, STAGE_W / 2, 40);
        this.centred(renderer, this.captionText, STAGE_W / 2, 1036);
    }

    drawCards(renderer: Renderer): void {
        for (let i = 0; i < this.gear.length; i++) {
            let g = this.gear[i];
            if (g.hover < 0.02 || !g.visible) {
                continue;
            }
            this.drawCard(renderer, g);
        }
    }

    drawCard(renderer: Renderer, g: Gear): void {
        let t = g.hover;
        let onLeft = g.tx < STAGE_W / 2;
        let pad: f64 = 28;
        let h = pad + this.textHeight(g.tag) + 12 + this.textHeight(g.title) + 16 + this.textHeight(g.body)
            + 22 + 18 + this.textHeight(g.specs) + pad;
        let slide = (1 - t) * 18;
        let x = onLeft ? g.x - GEAR_BOX * 0.52 - CARD_W - slide + 18 : g.x + GEAR_BOX * 0.52 + slide - 18;
        let y = Math.max(96, Math.min(STAGE_H - 70 - h, g.y - h / 2));
        let p = this.path;

        renderer.save();
        renderer.modulateOpacity(t);

        // shadow, card, accent edge
        this.roundRect(x + 6, y + 14, CARD_W, h, 22);
        renderer.drawPath(p, this.cardShadow);
        p.reset();
        this.roundRect(x, y, CARD_W, h, 22);
        this.fillPath(renderer, 0xFFFFFCF6);
        this.strokePath(renderer, 0xFFE8D9BE, 2);
        p.reset();
        this.roundRect(onLeft ? x + CARD_W - 6 : x, y + 26, 6, h - 52, 3);
        this.fillPath(renderer, ACCENT);
        p.reset();
        // a little pointer toward the gear
        let py = Math.max(y + 30, Math.min(y + h - 30, g.y));
        if (onLeft) {
            p.moveTo(v(x + CARD_W - 1, py - 12));
            p.lineTo(v(x + CARD_W + 14, py));
            p.lineTo(v(x + CARD_W - 1, py + 12));
        } else {
            p.moveTo(v(x + 1, py - 12));
            p.lineTo(v(x - 14, py));
            p.lineTo(v(x + 1, py + 12));
        }
        p.close();
        this.fillPath(renderer, 0xFFFFFCF6);
        p.reset();

        let cx = x + pad;
        let cy = y + pad;
        cy += this.textAt(renderer, g.tag, cx, cy) + 12;
        cy += this.textAt(renderer, g.title, cx, cy) + 16;
        cy += this.textAt(renderer, g.body, cx, cy) + 22;
        p.moveTo(v(cx, cy));
        p.lineTo(v(x + CARD_W - pad, cy));
        this.strokePath(renderer, 0xFFE8D9BE, 1.5);
        p.reset();
        cy += 18;
        this.textAt(renderer, g.specs, cx, cy);
        renderer.restore();
    }
}
