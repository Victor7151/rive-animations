// Desert Ranger: Level 1, "Sandstorm Patrol" (run-and-gun, step 5).
//
// The script owns the gameplay and draws the world in front of the painted
// background: ground, pits, platforms, crates, coins, bullets, muzzle flash,
// the finish banner and the touch controls. The hero is a rigged artboard
// node; the script poses it through view model numbers (position, facing,
// spin, aim, leg and torso angles), and parallax offsets for the two painted
// background layers go out the same way. The HUD and result cards read the
// run* properties.
//
// runState: 0 countdown, 1 playing, 2 won, 3 lost, 4 idle (not in the game)
//
// Keyboard: A/D or arrows move, W/up aims up, S/down aims down or goes prone,
// K or Space jumps (down + jump drops through a platform), J fires.
// Touch: drag on the left half to move and aim; on the right, FIRE and JUMP.
//
// Step 2 adds enemies, drawn as instances of their own rigged artboards (the
// script inputs `raider` and `cannon`), their shots, damage, weapon pickups
// (spread, rapid, lance), checkpoints and a toast line in the HUD.
// Step 3 adds the Dune Crawler (charges along the ground) and the Scavenger
// Drone (hovers near the hero and fires down at her): inputs `crawler`, `drone`.
// Step 4 ends the level with the Scorpion Queen (input `queen`): the camera
// locks in an arena, she cycles claw charges, a telegraphed tail strike and
// a venom fan; the gem on her back takes triple damage. bossHealth / bossOn
// drive the HUD bar.
// Level 2, "The Lost Caravan", ends with the Sandstorm Colossus (input
// `colossus`): cannon volleys, a missile barrage with ground markers, a stomp
// that sends shockwaves along the sand, and an overheated second phase. The
// level is picked from `selectedLevel` (0 = latest unlocked) and
// `level2Unlocked`, which a Level 1 win sets.
// Saving: the file cannot write to disk, so the host keeps the save. The
// script folds progress into one JSON string, `saveData`, and rewrites it when
// something changes; the host stores it. On launch the host puts the stored
// text back into `saveData` and fires `loadSave`; nothing is written before
// that, so a fresh page never overwrites a real save with defaults.
// `resetProgress` (Settings, tapped twice) restores the defaults. Saved
// properties write the save as soon as they change, menus included.
// Step 5 is game feel: sounds and music (gated by the Settings booleans
// `soundEffects` and `music`), screen shake, hit-stop, particles, a pause
// (`paused`, also Escape or P) and the Queen's enraged second phase.

import { Node, Context } from "rive/host";
import { Renderer } from "rive/renderer";
import { Paint } from "rive/paint";
import { Path } from "rive/path";
import { Vector } from "rive/vector";
import { Color } from "rive/color";
import { KeyboardEvent, PointerEvent } from "rive/events";
import { Property, PropertyNumber, PropertyString, PropertyBoolean } from "rive/data";
import { Audio, AudioSource, AudioSound } from "rive/audio";
import { parseJson } from "rive/json";
import { Dynamic } from "rive/dynamic";
import { Artboard, Animation } from "rive/artboard";
import { Mat2D } from "rive/mat2d";

const SCREEN_W: f64 = 1920;
const GROUND_Y: f64 = 900;
const LEVEL_END: f64 = 9400;
const ARENA_X: f64 = 9500;          // camera locks here when the boss wakes
const ARENA_W: f64 = 1920;
const GRAVITY: f64 = 3000;
const MOVE_SPEED: f64 = 430;
const JUMP_V: f64 = 1260;
const PIT_DEATH_Y: f64 = 1200;
const COUNTDOWN_TIME: f64 = 3;
const HEARTS: i32 = 3;
const WIN_BONUS: i32 = 100;
const FIRE_INTERVAL: f64 = 0.12;
const BULLET_SPEED: f64 = 1750;
const BULLET_LIFE: f64 = 1.1;
const CRATE_SIZE: f64 = 74;
const CRATE_HP: i32 = 3;
const INVULN_TIME: f64 = 1.5;

// weapons
const W_RIFLE: i32 = 0;
const W_SPREAD: i32 = 1;
const W_RAPID: i32 = 2;
const W_LANCE: i32 = 3;

// enemies (their art is in half-size source pixels; see tools/enemies.py)
const RAIDER: i32 = 0;
const CANNON: i32 = 1;
const RAIDER_S: f64 = 0.27;
const RAIDER_CX: f64 = 450;
const RAIDER_FEET: f64 = 1132;
const RAIDER_HP: i32 = 2;
const RAIDER_SPEED: f64 = 150;
const RAIDER_RANGE: f64 = 520;
const RAIDER_FIRE: f64 = 2.4;
const RAIDER_MUZZLE_X: f64 = 18;
const RAIDER_MUZZLE_Y: f64 = 236;
const CANNON_S: f64 = 0.34;
const CANNON_CX: f64 = 640;
const CANNON_FEET: f64 = 765;
const CANNON_PIVOT_X: f64 = 790;
const CANNON_PIVOT_Y: f64 = 292;
const CANNON_MUZZLE_X: f64 = 128;
const CANNON_MUZZLE_Y: f64 = 262;
const CANNON_HP: i32 = 10;
const CANNON_FIRE: f64 = 2.4;
const CANNON_MIN: f64 = -0.15;
const CANNON_MAX: f64 = 0.7;
const SHOT_SPEED: f64 = 560;
const SHELL_SPEED: f64 = 520;
const CRAWLER: i32 = 2;
const DRONE: i32 = 3;
const CRAWLER_S: f64 = 0.3;
const CRAWLER_CX: f64 = 600;
const CRAWLER_FEET: f64 = 722;
const CRAWLER_HP: i32 = 4;
const CRAWLER_SPEED: f64 = 360;
const DRONE_S: f64 = 0.24;
const DRONE_CX: f64 = 640;
const DRONE_CY: f64 = 420;
const DRONE_HP: i32 = 2;
const DRONE_SPEED: f64 = 270;
const DRONE_FIRE: f64 = 3.0;
const DRONE_MUZZLE_X: f64 = 362;
const DRONE_MUZZLE_Y: f64 = 560;

// Scorpion Queen (half-size source pixels, tools/queen.py)
const QUEEN_S: f64 = 0.62;
const QUEEN_CX: f64 = 640;
const QUEEN_FEET: f64 = 796;
const QUEEN_HP: f64 = 90;
const GEM_X: f64 = 655;
const GEM_Y: f64 = 318;
const Q_IDLE: i32 = 0;
const Q_ENTER: i32 = 1;
const Q_CHARGE: i32 = 2;
const Q_RETREAT: i32 = 3;
const Q_TAIL_AIM: i32 = 4;
const Q_TAIL_HIT: i32 = 5;
const Q_SPIT: i32 = 6;
const Q_DYING: i32 = 7;

// Sandstorm Colossus (half-size source pixels, tools/colossus.py)
const COL_S: f64 = 0.72;
const COL_CX: f64 = 750;
const COL_FEET: f64 = 830;
const COL_HP: f64 = 150;
const COL_CORE_X: f64 = 528;
const COL_CORE_Y: f64 = 262;
const COL_PIVOT_X: f64 = 522;
const COL_PIVOT_Y: f64 = 285;
const COL_MUZZLE_X: f64 = 112;
const COL_MUZZLE_Y: f64 = 280;
const COL_POD_X: f64 = 800;
const COL_POD_Y: f64 = 40;
const COL_AIM_MIN: f64 = -0.5;
const COL_AIM_MAX: f64 = 0.3;
const C_AIM: i32 = 12;
const C_MISSILE: i32 = 13;
const C_STEP: i32 = 14;
const C_STOMP: i32 = 15;

// hero rig (hero space = half-size source pixels; see tools/hero_side.py)
const HERO_S: f64 = 0.28;
const RIG_CX: f64 = 437;
const RIG_CY: f64 = 585;
const RIG_FEET: f64 = 1168;
const SHOULDER_X: f64 = 445;
const SHOULDER_Y: f64 = 345;
const MUZZLE_X: f64 = 862;
const MUZZLE_Y: f64 = 252;
const HALF_W: f64 = 34;
const STAND_H: f64 = 285;
const PRONE_H: f64 = 80;
// rest local rotations of the bones the script drives
const REST_TORSO: f64 = -3.108951;
const REST_AIM: f64 = 1.319996;
const REST_ROOT_Y: f64 = 575;
const PELVIS_NEAR_WORLD: f64 = 0;
const PELVIS_FAR_WORLD: f64 = Math.PI;
const REST_THIGH_NEAR_W: f64 = 1.048962;      // world angle, = local (pelvis 0)
const REST_SHIN_NEAR: f64 = 0.482639;
const REST_THIGH_FAR_W: f64 = 1.891183;       // world angle
const REST_SHIN_FAR: f64 = 0.081935;

const COUNTDOWN: i32 = 0;
const PLAYING: i32 = 1;
const WON: i32 = 2;
const LOST: i32 = 3;
const IDLE: i32 = 4;

class Span {
    x0: f64;
    x1: f64;
    y: f64;
    constructor(x0: f64, x1: f64, y: f64) {
        this.x0 = x0;
        this.x1 = x1;
        this.y = y;
    }
}

class Crate {
    x: f64;
    y: f64;       // surface the crate sits on
    hp: i32 = CRATE_HP;
    flash: f64 = 0;
    constructor(x: f64, y: f64) {
        this.x = x;
        this.y = y;
    }
}

class Coin {
    x: f64;
    y: f64;
    taken: bool = false;
    constructor(x: f64, y: f64) {
        this.x = x;
        this.y = y;
    }
}

class Bullet {
    x: f64;
    y: f64;
    vx: f64;
    vy: f64;
    life: f64 = BULLET_LIFE;
    pierce: bool = false;
    hits: Array<i32> = new Array<i32>();
    constructor(x: f64, y: f64, vx: f64, vy: f64) {
        this.x = x;
        this.y = y;
        this.vx = vx;
        this.vy = vy;
    }
}

class Enemy {
    id: i32;
    kind: i32;
    x: f64;
    y: f64;          // the surface it stands on
    x0: f64;         // the span it may walk
    x1: f64;
    hp: i32;
    facing: f64 = -1;
    cooldown: f64 = 1.3;
    flash: f64 = 0;
    dead: bool = false;
    deathT: f64 = 0;
    angle: f64 = 0.2;
    moving: bool = false;
    shootT: f64 = 1;
    active: bool = false;
    bob: f64 = 0;
    inst: Artboard? = null;
    walk: Animation? = null;
    shoot: Animation? = null;
    aim: Animation? = null;
    constructor(id: i32, kind: i32, x: f64, y: f64, x0: f64, x1: f64) {
        this.id = id;
        this.kind = kind;
        this.x = x;
        this.y = y;
        this.x0 = x0;
        this.x1 = x1;
        this.hp = kind == CANNON ? CANNON_HP : (kind == CRAWLER ? CRAWLER_HP : (kind == DRONE ? DRONE_HP : RAIDER_HP));
    }
}

class Shot {
    x: f64;
    y: f64;
    vx: f64;
    vy: f64;
    big: bool;
    life: f64 = 4;
    constructor(x: f64, y: f64, vx: f64, vy: f64, big: bool) {
        this.x = x;
        this.y = y;
        this.vx = vx;
        this.vy = vy;
        this.big = big;
    }
}

class Particle {
    x: f64;
    y: f64;
    vx: f64;
    vy: f64;
    life: f64;
    maxLife: f64;
    size: f64;
    color: Color;
    grav: f64;
    constructor(x: f64, y: f64, vx: f64, vy: f64, life: f64, size: f64, color: Color, grav: f64) {
        this.x = x;
        this.y = y;
        this.vx = vx;
        this.vy = vy;
        this.life = life;
        this.maxLife = life;
        this.size = size;
        this.color = color;
        this.grav = grav;
    }
}

class Wave {
    x: f64;
    dir: f64;
    life: f64 = 2.2;
    constructor(x: f64, dir: f64) {
        this.x = x;
        this.dir = dir;
    }
}

class Pickup {
    x: f64;
    y: f64;
    weapon: i32;
    taken: bool = false;
    constructor(x: f64, y: f64, weapon: i32) {
        this.x = x;
        this.y = y;
        this.weapon = weapon;
    }
}

function setNumber(p: PropertyNumber?, v: f64): void {
    if (p != null && p.value != v) {
        p.value = v;
    }
}

function v(x: f64, y: f64): Vector {
    return Vector.xy(<f32>x, <f32>y);
}

function wrap(x: f64, m: f64): f64 {
    return x - Math.floor(x / m) * m;
}

function jsonString(text: string): string {
    let out = "\"";
    for (let i = 0; i < text.length; i++) {
        let c = text.charAt(i);
        if (c == "\"" || c == "\\") {
            out += "\\" + c;
        } else if (text.charCodeAt(i) >= 32) {
            out += c;
        }
    }
    return out + "\"";
}

function readNumber(root: Dynamic?, key: string, fallback: f64): f64 {
    let v = Dynamic.asNumberOrNull(Dynamic.get(root, key));
    return v != null ? v.value : fallback;
}

function readBool(root: Dynamic?, key: string, fallback: bool): bool {
    let v = Dynamic.asBoolOrNull(Dynamic.get(root, key));
    return v != null ? v.value : fallback;
}

function readString(root: Dynamic?, key: string, fallback: string): string {
    let v = Dynamic.asStringOrNull(Dynamic.get(root, key));
    return v != null ? v : fallback;
}

function weaponName(w: i32): string {
    if (w == W_SPREAD) {
        return "SPREAD";
    }
    if (w == W_RAPID) {
        return "RAPID";
    }
    if (w == W_LANCE) {
        return "LANCE";
    }
    return "RIFLE";
}

export class RunAndGun extends Node {
    @input raider: Artboard? = null;
    @input cannon: Artboard? = null;
    @input crawler: Artboard? = null;
    @input drone: Artboard? = null;
    @input queen: Artboard? = null;
    @input colossus: Artboard? = null;

    // levels
    level: i32 = 1;
    levelEnd: f64 = LEVEL_END;
    arenaX: f64 = ARENA_X;
    bossMaxHp: f64 = QUEEN_HP;
    pSelected: PropertyNumber? = null;
    pUnlocked2: PropertyBoolean? = null;
    pLevelName: PropertyString? = null;
    pBossName: PropertyString? = null;
    pResultTitle: PropertyString? = null;
    pBgSet1: PropertyNumber? = null;
    pBgSet2: PropertyNumber? = null;
    pRuinsX: PropertyNumber? = null;
    wagons: Array<f64> = new Array<f64>();

    // saving
    pSave: PropertyString? = null;
    pBest1: PropertyNumber? = null;
    pBest2: PropertyNumber? = null;
    pBest1Text: PropertyString? = null;
    pBest2Text: PropertyString? = null;
    pResetLabel: PropertyString? = null;
    pGems: PropertyNumber? = null;
    pLevelNum: PropertyNumber? = null;
    pName: PropertyString? = null;
    pRank: PropertyString? = null;
    pVibration: PropertyBoolean? = null;
    saveLoaded: bool = false;
    saveTimer: f64 = 0;
    lastSave: string = "";
    resetArmed: bool = false;

    // the colossus
    cInst: Artboard? = null;
    cWalk: Animation? = null;
    cStomp: Animation? = null;
    cAim: Animation? = null;
    cPod: Animation? = null;
    cAngle: f64 = 0;
    cFired: i32 = 0;
    cStepTarget: f64 = 0;
    cBob: f64 = 0;
    missiles: Array<f64> = new Array<f64>();
    waves: Array<Wave> = new Array<Wave>();

    // view model handles
    pState: PropertyNumber? = null;
    pCountdown: PropertyNumber? = null;
    pRunCoins: PropertyNumber? = null;
    pProgress: PropertyNumber? = null;
    pHearts: PropertyNumber? = null;
    pCoins: PropertyNumber? = null;
    pHeroX: PropertyNumber? = null;
    pHeroY: PropertyNumber? = null;
    pHeroScaleX: PropertyNumber? = null;
    pHeroSpin: PropertyNumber? = null;
    pHeroStand: PropertyNumber? = null;
    pHeroProne: PropertyNumber? = null;
    pHeroOpacity: PropertyNumber? = null;
    pAim: PropertyNumber? = null;
    pTorso: PropertyNumber? = null;
    pRootY: PropertyNumber? = null;
    pThighNear: PropertyNumber? = null;
    pShinNear: PropertyNumber? = null;
    pThighFar: PropertyNumber? = null;
    pShinFar: PropertyNumber? = null;
    pSkyX: PropertyNumber? = null;
    pForeX: PropertyNumber? = null;
    pWeapon: PropertyString? = null;
    pToastText: PropertyString? = null;
    pToast: PropertyNumber? = null;
    pBossHealth: PropertyNumber? = null;
    pBossOn: PropertyNumber? = null;

    // boss
    qInst: Artboard? = null;
    qWalk: Animation? = null;
    qSnap: Animation? = null;
    qStrike: Animation? = null;
    qState: i32 = Q_IDLE;
    qT: f64 = 0;
    qX: f64 = 0;
    qHp: f64 = QUEEN_HP;
    qFlash: f64 = 0;
    qTargetX: f64 = 0;
    qMoves: i32 = 0;
    arena: bool = false;
    enraged: bool = false;

    // feel
    pMusicOn: PropertyBoolean? = null;
    pSfxOn: PropertyBoolean? = null;
    pPaused: PropertyBoolean? = null;
    sShot: AudioSource? = null;
    sLance: AudioSource? = null;
    sHit: AudioSource? = null;
    sExplode: AudioSource? = null;
    sHurt: AudioSource? = null;
    sCoin: AudioSource? = null;
    sPickup: AudioSource? = null;
    sJump: AudioSource? = null;
    sCheckpoint: AudioSource? = null;
    sRoar: AudioSource? = null;
    sBossHit: AudioSource? = null;
    sVictory: AudioSource? = null;
    sDefeat: AudioSource? = null;
    sMusic: AudioSource? = null;
    music: AudioSound? = null;
    musicPaused: bool = false;
    lastCoinSfx: f64 = 0;
    lastBossSfx: f64 = 0;
    shakeT: f64 = 0;
    shakeDur: f64 = 1;
    shakeAmp: f64 = 0;
    shakeX: f64 = 0;
    shakeY: f64 = 0;
    hitStop: f64 = 0;
    particles: Array<Particle> = new Array<Particle>();
    seed: u32 = 12345;

    // game state
    state: i32 = IDLE;
    countdown: f64 = 0;
    elapsed: f64 = 0;
    camX: f64 = 0;
    x: f64 = 200;
    y: f64 = GROUND_Y;
    vx: f64 = 0;
    vy: f64 = 0;
    onGround: bool = true;
    facing: f64 = 1;
    prone: bool = false;
    spin: f64 = 0;
    spinning: bool = false;
    dropThrough: f64 = 0;
    runPhase: f64 = 0;
    aim: f64 = 0;
    fireCooldown: f64 = 0;
    flash: f64 = 0;
    invuln: f64 = 0;
    hearts: i32 = HEARTS;
    coinsRun: i32 = 0;
    lastSafeX: f64 = 200;
    weapon: i32 = W_RIFLE;
    checkpointX: f64 = 0;
    toastT: f64 = 0;
    nextEnemyId: i32 = 0;

    // input
    keyLeft: bool = false;
    keyRight: bool = false;
    keyUp: bool = false;
    keyDown: bool = false;
    keyFire: bool = false;
    jumpQueued: bool = false;
    stickId: f64 = -1;
    stickOX: f64 = 0;
    stickOY: f64 = 0;
    stickDX: f64 = 0;
    stickDY: f64 = 0;
    fireTouchId: f64 = -1;
    touchSeen: bool = false;

    ground: Array<Span> = new Array<Span>();
    platforms: Array<Span> = new Array<Span>();
    crates: Array<Crate> = new Array<Crate>();
    coins: Array<Coin> = new Array<Coin>();
    bullets: Array<Bullet> = new Array<Bullet>();
    enemies: Array<Enemy> = new Array<Enemy>();
    shots: Array<Shot> = new Array<Shot>();
    pickups: Array<Pickup> = new Array<Pickup>();
    checkpoints: Array<f64> = new Array<f64>();

    fill: Paint = new Paint();
    path: Path = new Path();

    override init(context: Context): bool {
        let vm = context.viewModel();
        if (vm == null) {
            return true;
        }
        this.pState = vm.getNumber("runState");
        this.pCountdown = vm.getNumber("countdown");
        this.pRunCoins = vm.getNumber("runCoins");
        this.pProgress = vm.getNumber("runProgress");
        this.pHearts = vm.getNumber("runHearts");
        this.pCoins = vm.getNumber("coins");
        this.pHeroX = vm.getNumber("heroX");
        this.pHeroY = vm.getNumber("heroY");
        this.pHeroScaleX = vm.getNumber("heroScaleX");
        this.pHeroSpin = vm.getNumber("heroSpin");
        this.pHeroStand = vm.getNumber("heroStand");
        this.pHeroProne = vm.getNumber("heroProne");
        this.pHeroOpacity = vm.getNumber("heroOpacity");
        this.pAim = vm.getNumber("heroAim");
        this.pTorso = vm.getNumber("heroTorso");
        this.pRootY = vm.getNumber("heroBob");
        this.pThighNear = vm.getNumber("heroThighNear");
        this.pShinNear = vm.getNumber("heroShinNear");
        this.pThighFar = vm.getNumber("heroThighFar");
        this.pShinFar = vm.getNumber("heroShinFar");
        this.pSkyX = vm.getNumber("bgSkyX");
        this.pForeX = vm.getNumber("bgForeX");
        this.pWeapon = vm.getString("weaponName");
        this.pToastText = vm.getString("toastText");
        this.pToast = vm.getNumber("toastOpacity");
        this.pBossHealth = vm.getNumber("bossHealth");
        this.pBossOn = vm.getNumber("bossOn");
        this.pMusicOn = vm.getBoolean("music");
        this.pSfxOn = vm.getBoolean("soundEffects");
        this.pPaused = vm.getBoolean("paused");
        this.pSelected = vm.getNumber("selectedLevel");
        this.pUnlocked2 = vm.getBoolean("level2Unlocked");
        this.pLevelName = vm.getString("levelName");
        this.pBossName = vm.getString("bossName");
        this.pResultTitle = vm.getString("resultTitle");
        this.pBgSet1 = vm.getNumber("bgSet1");
        this.pBgSet2 = vm.getNumber("bgSet2");
        this.pRuinsX = vm.getNumber("bgRuinsX");
        this.pSave = vm.getString("saveData");
        this.pBest1 = vm.getNumber("best1");
        this.pBest2 = vm.getNumber("best2");
        this.pBest1Text = vm.getString("best1Text");
        this.pBest2Text = vm.getString("best2Text");
        this.pResetLabel = vm.getString("resetLabel");
        this.pGems = vm.getNumber("gems");
        this.pLevelNum = vm.getNumber("level");
        this.pName = vm.getString("playerName");
        this.pRank = vm.getString("playerRank");
        this.pVibration = vm.getBoolean("vibration");
        let load = vm.getTrigger("loadSave");
        if (load != null) {
            load.addListenerWith(this, (self: RunAndGun): void => {
                self.applySave();
            });
        }
        let reset = vm.getTrigger("resetProgress");
        if (reset != null) {
            reset.addListenerWith(this, (self: RunAndGun): void => {
                self.pressReset();
            });
        }
        this.watchSave(vm.getNumber("coins"));
        this.watchSave(this.pGems);
        this.watchSave(this.pLevelNum);
        this.watchSave(this.pBest1);
        this.watchSave(this.pBest2);
        this.watchSave(this.pName);
        this.watchSave(this.pRank);
        this.watchSave(this.pUnlocked2);
        this.watchSave(vm.getBoolean("music"));
        this.watchSave(vm.getBoolean("soundEffects"));
        this.watchSave(this.pVibration);
        // leaving or reopening Settings disarms a half-done reset
        let back = vm.getTrigger("back");
        if (back != null) {
            back.addListenerWith(this, (self: RunAndGun): void => {
                self.disarmReset();
            });
        }
        let settings = vm.getTrigger("settings");
        if (settings != null) {
            settings.addListenerWith(this, (self: RunAndGun): void => {
                self.disarmReset();
            });
        }
        this.refreshBestText();
        this.sShot = context.audio("shot");
        this.sLance = context.audio("lance");
        this.sHit = context.audio("hit");
        this.sExplode = context.audio("explode");
        this.sHurt = context.audio("hurt");
        this.sCoin = context.audio("coin");
        this.sPickup = context.audio("pickup");
        this.sJump = context.audio("jump");
        this.sCheckpoint = context.audio("checkpoint");
        this.sRoar = context.audio("roar");
        this.sBossHit = context.audio("boss_hit");
        this.sVictory = context.audio("victory");
        this.sDefeat = context.audio("defeat");
        this.sMusic = context.audio("music");

        let play = vm.getTrigger("play");
        if (play != null) {
            play.addListenerWith(this, (self: RunAndGun): void => {
                self.start();
            });
        }
        let menu = vm.getTrigger("menu");
        if (menu != null) {
            menu.addListenerWith(this, (self: RunAndGun): void => {
                self.setState(IDLE);
            });
        }
        this.buildLevel();
        this.setState(IDLE);
        this.writeHero();
        return true;
    }

    // ---- level ----------------------------------------------------------

    buildLevel(): void {
        this.wagons = new Array<f64>();
        if (this.level == 2) {
            this.buildLevel2();
            return;
        }
        this.ground = new Array<Span>();
        this.ground.push(new Span(-400, 2600, GROUND_Y));
        this.ground.push(new Span(2860, 5300, GROUND_Y));
        this.ground.push(new Span(5560, this.arenaX + ARENA_W + 400, GROUND_Y));

        this.platforms = new Array<Span>();
        this.platforms.push(new Span(1050, 1450, 700));
        this.platforms.push(new Span(1750, 2150, 580));
        this.platforms.push(new Span(2450, 2950, 720));     // bridges the first pit
        this.platforms.push(new Span(3300, 3750, 690));
        this.platforms.push(new Span(4100, 4500, 560));
        this.platforms.push(new Span(4720, 5100, 700));
        this.platforms.push(new Span(5150, 5650, 640));     // bridges the second pit
        this.platforms.push(new Span(6050, 6500, 650));
        this.platforms.push(new Span(6820, 7220, 520));
        this.platforms.push(new Span(7420, 7900, 690));
        this.platforms.push(new Span(8300, 8700, 600));

        this.crates = new Array<Crate>();
        let crateAt: Array<f64> = [900, GROUND_Y, 1250, 700, 2300, GROUND_Y, 3500, 690, 3950, GROUND_Y,
                                   4300, 560, 6250, 650, 6600, GROUND_Y, 7650, 690, 8500, 600, 8950, GROUND_Y];
        for (let i = 0; i + 1 < crateAt.length; i += 2) {
            this.crates.push(new Crate(crateAt[i], crateAt[i + 1]));
        }

        this.coins = new Array<Coin>();
        // a row over every platform, and arcs over the pits
        for (let i = 0; i < this.platforms.length; i++) {
            let p = this.platforms[i];
            let n = <i32>((p.x1 - p.x0) / 90);
            for (let k = 1; k < n; k++) {
                this.coins.push(new Coin(p.x0 + <f64>k * 90, p.y - 70));
            }
        }
        let arcs: Array<f64> = [2730, 5430];
        for (let i = 0; i < arcs.length; i++) {
            for (let k = -2; k <= 2; k++) {
                this.coins.push(new Coin(arcs[i] + <f64>k * 70, GROUND_Y - 300 + <f64>(k * k) * 30));
            }
        }
        for (let x: f64 = 400; x < this.levelEnd - 300; x += 1300) {
            for (let k = 0; k < 4; k++) {
                this.coins.push(new Coin(x + <f64>k * 70, GROUND_Y - 60));
            }
        }

        // enemies: raiders patrol their span, cannons hold their spot
        this.enemies = new Array<Enemy>();
        this.nextEnemyId = 0;
        let raiders: Array<f64> = [1550, GROUND_Y, 2000, 580, 3600, 690, 3950, GROUND_Y, 4350, 560,
                                   4900, GROUND_Y, 6300, 650, 6750, GROUND_Y, 7050, 520, 7750, GROUND_Y,
                                   8150, GROUND_Y, 8550, 600, 9050, GROUND_Y];
        for (let i = 0; i + 1 < raiders.length; i += 2) {
            this.addEnemy(RAIDER, raiders[i], raiders[i + 1]);
        }
        let cannons: Array<f64> = [2350, GROUND_Y, 5050, GROUND_Y, 7650, 690, 9200, GROUND_Y];
        for (let i = 0; i + 1 < cannons.length; i += 2) {
            this.addEnemy(CANNON, cannons[i], cannons[i + 1]);
        }
        let crawlers: Array<f64> = [3150, 5950, 8350];
        for (let i = 0; i < crawlers.length; i++) {
            this.addEnemy(CRAWLER, crawlers[i], GROUND_Y);
        }
        // drones: x and hover height
        let drones: Array<f64> = [2250, 360, 4700, 330, 6950, 300, 8800, 360];
        for (let i = 0; i + 1 < drones.length; i += 2) {
            this.addEnemy(DRONE, drones[i], drones[i + 1]);
        }

        this.pickups = new Array<Pickup>();
        this.pickups.push(new Pickup(1250, 560, W_SPREAD));
        this.pickups.push(new Pickup(4300, 420, W_RAPID));
        this.pickups.push(new Pickup(7000, 380, W_LANCE));

        this.checkpoints = new Array<f64>();
        this.checkpoints.push(3150);
        this.checkpoints.push(6200);
        this.checkpoints.push(8000);
        this.checkpoints.push(9250);     // the arena gate: retries go straight to the queen
    }

    // Level 2, "The Lost Caravan": three pits, wrecked caravan wagons whose
    // roofs are platforms, and a heavier enemy mix.
    buildLevel2(): void {
        let G = GROUND_Y;
        let end = this.arenaX + ARENA_W + 400;
        this.ground = new Array<Span>();
        this.ground.push(new Span(-400, 2300, G));
        this.ground.push(new Span(2560, 4800, G));
        this.ground.push(new Span(5100, 7400, G));
        this.ground.push(new Span(7700, end, G));

        this.platforms = new Array<Span>();
        let plats: Array<f64> = [900, 1300, 700, 1600, 2000, 600, 2200, 2700, 690, 3000, 3400, 560,
                                 3700, 4200, 680, 4500, 5200, 620, 5500, 5900, 520, 6200, 6700, 690,
                                 7000, 7350, 600, 7300, 7900, 700, 8300, 8800, 560, 9200, 9700, 680];
        for (let i = 0; i + 2 < plats.length; i += 3) {
            this.platforms.push(new Span(plats[i], plats[i + 1], plats[i + 2]));
        }
        let wagonX: Array<f64> = [1450, 6000, 8950];
        for (let i = 0; i < wagonX.length; i++) {
            this.wagons.push(wagonX[i]);
            this.platforms.push(new Span(wagonX[i] - 130, wagonX[i] + 130, G - 150));
        }

        this.crates = new Array<Crate>();
        let crateAt: Array<f64> = [800, G, 1800, 600, 2900, G, 3200, 560, 4100, 680, 4700, 620,
                                   5400, G, 6500, 690, 7700, 700, 8600, 560, 9400, 680, 10000, G];
        for (let i = 0; i + 1 < crateAt.length; i += 2) {
            this.crates.push(new Crate(crateAt[i], crateAt[i + 1]));
        }

        this.coins = new Array<Coin>();
        for (let i = 0; i < this.platforms.length; i++) {
            let p = this.platforms[i];
            let n = <i32>((p.x1 - p.x0) / 90);
            for (let k = 1; k < n; k++) {
                this.coins.push(new Coin(p.x0 + <f64>k * 90, p.y - 70));
            }
        }
        let arcs: Array<f64> = [2430, 4950, 7550];
        for (let i = 0; i < arcs.length; i++) {
            for (let k = -2; k <= 2; k++) {
                this.coins.push(new Coin(arcs[i] + <f64>k * 70, G - 300 + <f64>(k * k) * 30));
            }
        }

        this.enemies = new Array<Enemy>();
        this.nextEnemyId = 0;
        let raiders: Array<f64> = [1200, G, 1800, 600, 2400, 690, 3200, 560, 3600, G, 4000, 680, 4600, 620,
                                   5300, G, 5700, 520, 6500, 690, 6900, G, 7600, 700, 8100, G, 8500, 560,
                                   9000, G, 9500, 680, 9900, G];
        for (let i = 0; i + 1 < raiders.length; i += 2) {
            this.addEnemy(RAIDER, raiders[i], raiders[i + 1]);
        }
        let cannons: Array<f64> = [2050, G, 4300, G, 6300, G, 7150, 600, 8650, 560, 10100, G];
        for (let i = 0; i + 1 < cannons.length; i += 2) {
            this.addEnemy(CANNON, cannons[i], cannons[i + 1]);
        }
        let crawlers: Array<f64> = [3900, 5600, 7950, 9300];
        for (let i = 0; i < crawlers.length; i++) {
            this.addEnemy(CRAWLER, crawlers[i], G);
        }
        let drones: Array<f64> = [1500, 350, 3400, 320, 5000, 300, 6800, 330, 8300, 300, 9700, 340];
        for (let i = 0; i + 1 < drones.length; i += 2) {
            this.addEnemy(DRONE, drones[i], drones[i + 1]);
        }

        this.pickups = new Array<Pickup>();
        this.pickups.push(new Pickup(1800, 460, W_SPREAD));
        this.pickups.push(new Pickup(5700, 380, W_LANCE));
        this.pickups.push(new Pickup(8550, 420, W_RAPID));

        this.checkpoints = new Array<f64>();
        this.checkpoints.push(3300);
        this.checkpoints.push(6400);
        this.checkpoints.push(8700);
        this.checkpoints.push(10250);    // the arena gate
    }

    spanAt(x: f64, y: f64): Span {
        for (let i = 0; i < this.platforms.length; i++) {
            let p = this.platforms[i];
            if (Math.abs(p.y - y) < 1 && x >= p.x0 && x <= p.x1) {
                return p;
            }
        }
        for (let i = 0; i < this.ground.length; i++) {
            let g = this.ground[i];
            if (x >= g.x0 && x <= g.x1) {
                return g;
            }
        }
        return new Span(x - 200, x + 200, y);
    }

    addEnemy(kind: i32, x: f64, y: f64): void {
        let span = this.spanAt(x, y);
        let e = new Enemy(this.nextEnemyId++, kind, x, y, span.x0 + 50, span.x1 - 50);
        let art = kind == CANNON ? this.cannon : (kind == CRAWLER ? this.crawler : (kind == DRONE ? this.drone : this.raider));
        if (art != null) {
            let inst = art.instance();
            e.inst = inst;
            if (kind == CANNON) {
                e.aim = inst.animation("Aim");
            } else if (kind == CRAWLER) {
                e.walk = inst.animation("Scuttle");
            } else if (kind == DRONE) {
                e.walk = inst.animation("Flap");
                e.bob = <f64>this.nextEnemyId;
            } else {
                e.walk = inst.animation("Walk");
                e.shoot = inst.animation("Shoot");
            }
        }
        this.enemies.push(e);
    }

    // ---- flow -------------------------------------------------------------

    setState(s: i32): void {
        this.state = s;
        setNumber(this.pState, <f64>s);
    }

    start(): void {
        // which level: selectedLevel 0 means the latest unlocked
        let sel = this.pSelected;
        let unlocked = this.pUnlocked2;
        let want: i32 = sel != null ? <i32>sel.value : 0;
        let has2 = unlocked != null && unlocked.value;
        if (want == 0) {
            want = has2 ? 2 : 1;
        }
        if (want == 2 && !has2) {
            want = 1;
        }
        let sameLevel = want == this.level;
        this.level = want;
        setNumber(this.pSelected, <f64>want);
        if (want == 2) {
            this.levelEnd = 10400;
            this.arenaX = 10500;
            this.bossMaxHp = COL_HP;
        } else {
            this.levelEnd = LEVEL_END;
            this.arenaX = ARENA_X;
            this.bossMaxHp = QUEEN_HP;
        }
        let ln = this.pLevelName;
        if (ln != null) {
            ln.value = want == 2 ? "THE LOST CARAVAN" : "SANDSTORM PATROL";
        }
        let bn = this.pBossName;
        if (bn != null) {
            bn.value = want == 2 ? "THE SANDSTORM COLOSSUS" : "THE SCORPION QUEEN";
        }
        setNumber(this.pBgSet1, want == 2 ? 0 : 1);
        setNumber(this.pBgSet2, want == 2 ? 1 : 0);
        let ca = this.colossus;
        if (ca != null && this.cInst == null) {
            let ci = ca.instance();
            this.cInst = ci;
            this.cWalk = ci.animation("Walk");
            this.cStomp = ci.animation("Stomp");
            this.cAim = ci.animation("Aim");
            this.cPod = ci.animation("Pod");
        }
        this.missiles = new Array<f64>();
        this.waves = new Array<Wave>();
        // TRY AGAIN after a loss resumes at the last checkpoint passed
        let resume = this.state == LOST && this.checkpointX > 0 && sameLevel;
        if (!resume) {
            this.checkpointX = 0;
        }
        this.buildLevel();
        this.bullets = new Array<Bullet>();
        this.shots = new Array<Shot>();
        this.weapon = W_RIFLE;
        this.toastT = 0;
        this.arena = false;
        this.enraged = false;
        this.particles = new Array<Particle>();
        this.shakeT = 0;
        this.hitStop = 0;
        this.setPaused(false);
        this.qState = Q_IDLE;
        this.qHp = this.bossMaxHp;
        this.qX = this.arenaX + ARENA_W + 500;
        setNumber(this.pBossOn, 0);
        setNumber(this.pBossHealth, 1);
        let qa = this.queen;
        if (qa != null && this.qInst == null) {
            let qi = qa.instance();
            this.qInst = qi;
            this.qWalk = qi.animation("Walk");
            this.qSnap = qi.animation("Snap");
            this.qStrike = qi.animation("Strike");
        }
        setNumber(this.pToast, 0);
        let pw = this.pWeapon;
        if (pw != null) {
            pw.value = weaponName(W_RIFLE);
        }
        this.camX = 0;
        this.x = 260;
        this.y = GROUND_Y;
        this.vx = 0;
        this.vy = 0;
        this.onGround = true;
        this.facing = 1;
        this.prone = false;
        this.spin = 0;
        this.spinning = false;
        this.aim = 0;
        this.hearts = HEARTS;
        this.coinsRun = 0;
        this.invuln = 0;
        this.lastSafeX = 260;
        if (resume) {
            this.x = this.checkpointX;
            this.lastSafeX = this.checkpointX;
            this.camX = Math.max(0, this.checkpointX - 600);
            // enemies behind the checkpoint stay cleared
            for (let i = 0; i < this.enemies.length; i++) {
                if (this.enemies[i].x < this.checkpointX + 300) {
                    this.enemies[i].dead = true;
                    this.enemies[i].deathT = 9;
                }
            }
            this.toast("CHECKPOINT");
        }
        this.countdown = COUNTDOWN_TIME;
        this.keyLeft = false;
        this.keyRight = false;
        this.keyUp = false;
        this.keyDown = false;
        this.keyFire = false;
        this.jumpQueued = false;
        this.stickId = -1;
        this.fireTouchId = -1;
        setNumber(this.pCountdown, COUNTDOWN_TIME);
        setNumber(this.pRunCoins, 0);
        setNumber(this.pProgress, 0);
        setNumber(this.pHearts, <f64>HEARTS);
        this.writeHero();
        this.setState(COUNTDOWN);
    }

    finish(won: bool): void {
        let rt = this.pResultTitle;
        if (rt != null) {
            rt.value = this.level == 2 ? "COLOSSUS DESTROYED" : "QUEEN DEFEATED";
        }
        if (won) {
            let best = this.level == 2 ? this.pBest2 : this.pBest1;
            let total = <f64>(this.coinsRun + WIN_BONUS);
            if (best != null && total > best.value) {
                best.value = total;
            }
            this.refreshBestText();
        }
        if (won && this.level == 1) {
            let u = this.pUnlocked2;
            if (u != null && !u.value) {
                u.value = true;
                this.toast("THE LOST CARAVAN UNLOCKED");
            }
        }
        if (won) {
            this.coinsRun += WIN_BONUS;
            setNumber(this.pRunCoins, <f64>this.coinsRun);
        }
        let wallet = this.pCoins;
        if (wallet != null) {
            wallet.value = wallet.value + <f64>this.coinsRun;
        }
        this.setState(won ? WON : LOST);
        this.stopMusic();
        this.sfx(won ? this.sVictory : this.sDefeat, 0.8);
    }

    // ---- saving ---------------------------------------------------------------

    numberOf(p: PropertyNumber?, fallback: f64): f64 {
        return p != null ? p.value : fallback;
    }

    boolOf(p: PropertyBoolean?, fallback: bool): bool {
        return p != null ? p.value : fallback;
    }

    stringOf(p: PropertyString?, fallback: string): string {
        return p != null ? p.value : fallback;
    }

    buildSave(): string {
        let j = "{\"v\":1";
        j += ",\"coins\":" + (<i64>Math.round(this.numberOf(this.pCoins, 0))).toString();
        j += ",\"gems\":" + (<i64>Math.round(this.numberOf(this.pGems, 0))).toString();
        j += ",\"level\":" + (<i64>Math.round(this.numberOf(this.pLevelNum, 1))).toString();
        j += ",\"name\":" + jsonString(this.stringOf(this.pName, "PLAYER ONE"));
        j += ",\"rank\":" + jsonString(this.stringOf(this.pRank, "Scout"));
        j += ",\"unlocked2\":" + (this.boolOf(this.pUnlocked2, false) ? "true" : "false");
        j += ",\"best1\":" + (<i64>Math.round(this.numberOf(this.pBest1, 0))).toString();
        j += ",\"best2\":" + (<i64>Math.round(this.numberOf(this.pBest2, 0))).toString();
        j += ",\"music\":" + (this.boolOf(this.pMusicOn, true) ? "true" : "false");
        j += ",\"sfx\":" + (this.boolOf(this.pSfxOn, true) ? "true" : "false");
        j += ",\"vibration\":" + (this.boolOf(this.pVibration, false) ? "true" : "false");
        return j + "}";
    }

    // Saved properties change on the menus too, where this script's advance
    // does not run (the game screen is collapsed there), so every saved
    // property also writes the save the moment it changes.
    watchSave(prop: Property?): void {
        if (prop != null) {
            prop.addListenerWith(this, (self: RunAndGun): void => {
                self.writeSaveNow();
            });
        }
    }

    writeSaveNow(): void {
        if (!this.saveLoaded) {
            return;
        }
        let text = this.buildSave();
        if (text != this.lastSave) {
            this.lastSave = text;
            let ps = this.pSave;
            if (ps != null) {
                ps.value = text;
            }
        }
    }

    disarmReset(): void {
        this.resetArmed = false;
        let rl = this.pResetLabel;
        if (rl != null) {
            rl.value = "RESET";
        }
    }

    updateSave(dt: f64): void {
        if (!this.saveLoaded) {
            return;
        }
        this.saveTimer -= dt;
        if (this.saveTimer > 0) {
            return;
        }
        this.saveTimer = 0.5;
        // never mid-run: coins and unlocks only change at the end of a run
        let text = this.buildSave();
        if (text != this.lastSave) {
            this.lastSave = text;
            let ps = this.pSave;
            if (ps != null) {
                ps.value = text;
            }
        }
    }

    applySave(): void {
        let ps = this.pSave;
        let text = ps != null ? ps.value : "";
        if (text.length > 0) {
            let res = parseJson(text);
            if (res.ok) {
                let root = res.value;
                setNumber(this.pCoins, readNumber(root, "coins", this.numberOf(this.pCoins, 0)));
                setNumber(this.pGems, readNumber(root, "gems", this.numberOf(this.pGems, 0)));
                setNumber(this.pLevelNum, readNumber(root, "level", this.numberOf(this.pLevelNum, 1)));
                setNumber(this.pBest1, readNumber(root, "best1", 0));
                setNumber(this.pBest2, readNumber(root, "best2", 0));
                let n = this.pName;
                if (n != null) {
                    n.value = readString(root, "name", n.value);
                }
                let r = this.pRank;
                if (r != null) {
                    r.value = readString(root, "rank", r.value);
                }
                let u = this.pUnlocked2;
                if (u != null) {
                    u.value = readBool(root, "unlocked2", false);
                }
                let m = this.pMusicOn;
                if (m != null) {
                    m.value = readBool(root, "music", true);
                }
                let f = this.pSfxOn;
                if (f != null) {
                    f.value = readBool(root, "sfx", true);
                }
                let vb = this.pVibration;
                if (vb != null) {
                    vb.value = readBool(root, "vibration", false);
                }
            } else {
                console.log("desert-ranger: save ignored, " + (res.error != null ? <string>res.error : "not JSON"));
            }
        }
        this.refreshBestText();
        this.saveLoaded = true;
        this.lastSave = text;
        this.writeSaveNow();
    }

    pressReset(): void {
        let rl = this.pResetLabel;
        if (!this.resetArmed) {
            // the first tap arms it; leaving Settings disarms it
            this.resetArmed = true;
            if (rl != null) {
                rl.value = "TAP AGAIN";
            }
            return;
        }
        this.resetArmed = false;
        if (rl != null) {
            rl.value = "DONE";
        }
        setNumber(this.pCoins, 0);
        setNumber(this.pGems, 0);
        setNumber(this.pLevelNum, 1);
        setNumber(this.pBest1, 0);
        setNumber(this.pBest2, 0);
        let u = this.pUnlocked2;
        if (u != null) {
            u.value = false;
        }
        let r = this.pRank;
        if (r != null) {
            r.value = "Recruit";
        }
        this.refreshBestText();
        this.writeSaveNow();
    }

    refreshBestText(): void {
        let b1 = this.numberOf(this.pBest1, 0);
        let b2 = this.numberOf(this.pBest2, 0);
        let t1 = this.pBest1Text;
        if (t1 != null) {
            t1.value = b1 > 0 ? "BEST " + (<i64>Math.round(b1)).toString() : "NOT CLEARED";
        }
        let t2 = this.pBest2Text;
        if (t2 != null) {
            t2.value = b2 > 0 ? "BEST " + (<i64>Math.round(b2)).toString() : "NOT CLEARED";
        }
    }

    // ---- feel ---------------------------------------------------------------

    sfx(src: AudioSource?, vol: f64): void {
        let on = this.pSfxOn;
        if (src == null || (on != null && !on.value)) {
            return;
        }
        let snd = Audio.play(src);
        if (snd != null) {
            snd.volume = vol;
        }
    }

    stopMusic(): void {
        let m = this.music;
        if (m != null) {
            m.stop(Audio.sampleRate() * 0.4);
            this.music = null;
        }
        this.musicPaused = false;
    }

    updateMusic(): void {
        let on = this.pMusicOn;
        let want = (this.state == PLAYING || this.state == COUNTDOWN) && (on == null || on.value);
        let paused = this.isPaused();
        let m = this.music;
        if (!want) {
            this.stopMusic();
            return;
        }
        if (paused) {
            if (m != null && !this.musicPaused) {
                m.pause();
                this.musicPaused = true;
            }
            return;
        }
        if (m != null && this.musicPaused) {
            m.resume();
            this.musicPaused = false;
            return;
        }
        if (m == null || m.completed()) {
            let src = this.sMusic;
            if (src != null) {
                let snd = Audio.play(src);
                if (snd != null) {
                    snd.volume = 0.45;
                }
                this.music = snd;
            }
        }
    }

    isPaused(): bool {
        let p = this.pPaused;
        return p != null && p.value;
    }

    setPaused(v: bool): void {
        let p = this.pPaused;
        if (p != null && p.value != v) {
            p.value = v;
        }
    }

    shake(dur: f64, amp: f64): void {
        if (amp >= this.shakeAmp * (this.shakeT / this.shakeDur)) {
            this.shakeT = dur;
            this.shakeDur = dur;
            this.shakeAmp = amp;
        }
    }

    rnd(): f64 {
        this.seed = this.seed * 1664525 + 1013904223;
        return <f64>this.seed / 4294967296.0;
    }

    burst(x: f64, y: f64, n: i32, speed: f64, color: Color, size: f64, grav: f64, life: f64): void {
        for (let i = 0; i < n && this.particles.length < 400; i++) {
            let a = this.rnd() * Math.PI * 2;
            let sp = speed * (0.35 + 0.65 * this.rnd());
            this.particles.push(new Particle(x, y, Math.cos(a) * sp, Math.sin(a) * sp - speed * 0.3,
                                             life * (0.6 + 0.4 * this.rnd()), size * (0.6 + 0.6 * this.rnd()), color, grav));
        }
    }

    sparks(x: f64, y: f64): void {
        this.burst(x, y, 6, 420, 0xFFFFE6A8, 4, 900, 0.22);
    }

    sandBurst(x: f64, y: f64, n: i32): void {
        this.burst(x, y, n, 520, 0xFFD9B880, 9, 1500, 0.7);
        this.burst(x, y, n / 2, 380, 0xFF7A5534, 7, 1700, 0.8);
        this.burst(x, y, n / 3, 260, 0xAAF1E6D2, 22, -60, 0.6);
    }

    dust(x: f64, y: f64): void {
        for (let i = 0; i < 6; i++) {
            let side: f64 = i % 2 == 0 ? 1 : -1;
            this.particles.push(new Particle(x + side * 18, y - 4, side * (90 + 120 * this.rnd()), -40 - 60 * this.rnd(),
                                             0.45, 12 + 8 * this.rnd(), 0x99E8D2A8, 120));
        }
    }

    updateFeel(dt: f64): void {
        for (let i = this.particles.length - 1; i >= 0; i--) {
            let pt = this.particles[i];
            pt.life -= dt;
            if (pt.life <= 0) {
                this.particles.splice(i, 1);
                continue;
            }
            pt.vy += pt.grav * dt;
            pt.x += pt.vx * dt;
            pt.y += pt.vy * dt;
            if (pt.grav > 0 && pt.y > GROUND_Y && pt.vy > 0) {
                pt.y = GROUND_Y;
                pt.vy *= -0.3;
                pt.vx *= 0.6;
            }
        }
        if (this.shakeT > 0) {
            this.shakeT -= dt;
            let k = Math.max(this.shakeT / this.shakeDur, 0);
            this.shakeX = (this.rnd() * 2 - 1) * this.shakeAmp * k;
            this.shakeY = (this.rnd() * 2 - 1) * this.shakeAmp * k * 0.7;
        } else {
            this.shakeX = 0;
            this.shakeY = 0;
        }
    }

    toast(text: string): void {
        let t = this.pToastText;
        if (t != null) {
            t.value = text;
        }
        this.toastT = 1.8;
    }

    hurt(): bool {
        // returns true when the run ended
        if (this.invuln > 0) {
            return false;
        }
        this.hearts -= 1;
        setNumber(this.pHearts, <f64>this.hearts);
        this.invuln = INVULN_TIME;
        this.sfx(this.sHurt, 0.8);
        this.shake(0.35, 14);
        this.hitStop = 0.09;
        this.burst(this.x, this.y - STAND_H * 0.55, 10, 380, 0xFFFF7A5A, 6, 900, 0.35);
        if (this.hearts <= 0) {
            this.finish(false);
            return true;
        }
        return false;
    }

    // ---- input ------------------------------------------------------------

    override keyboardEvent(event: KeyboardEvent): bool {
        if (event.phase == "repeat") {
            return this.state == PLAYING;
        }
        let down = event.phase == "down";
        let k = event.key;
        if (k == 256 || k == 80) {
            if (down && (this.state == PLAYING || this.state == COUNTDOWN)) {
                this.setPaused(!this.isPaused());
            }
            return true;
        }
        if (k == 65 || k == 263) {
            this.keyLeft = down;
        } else if (k == 68 || k == 262) {
            this.keyRight = down;
        } else if (k == 87 || k == 265) {
            this.keyUp = down;
        } else if (k == 83 || k == 264) {
            this.keyDown = down;
        } else if (k == 74 || k == 257) {
            this.keyFire = down;
        } else if (k == 75 || k == 32) {
            if (down) {
                this.jumpQueued = true;
            }
        } else {
            return false;
        }
        return this.state == PLAYING;
    }

    override pointerDown(event: PointerEvent): void {
        if (this.state != PLAYING || this.isPaused()) {
            return;
        }
        let px = <f64>event.position.x;
        let py = <f64>event.position.y;
        if (py < 140) {
            return;     // the HUD row, menu button included
        }
        this.touchSeen = true;
        if (px < SCREEN_W / 2) {
            this.stickId = event.id;
            this.stickOX = px;
            this.stickOY = py;
            this.stickDX = 0;
            this.stickDY = 0;
        } else {
            let dFire = Math.hypot(px - 1620, py - 930);
            let dJump = Math.hypot(px - 1810, py - 790);
            if (dJump < dFire) {
                this.jumpQueued = true;
            } else {
                this.fireTouchId = event.id;
            }
        }
    }

    override pointerMove(event: PointerEvent): void {
        if (event.id == this.stickId) {
            this.stickDX = <f64>event.position.x - this.stickOX;
            this.stickDY = <f64>event.position.y - this.stickOY;
        }
    }

    override pointerUp(event: PointerEvent): void {
        if (event.id == this.stickId) {
            this.stickId = -1;
            this.stickDX = 0;
            this.stickDY = 0;
        }
        if (event.id == this.fireTouchId) {
            this.fireTouchId = -1;
        }
    }

    // ---- simulation -------------------------------------------------------

    surfaceUnder(x: f64, prevY: f64, y: f64): f64 {
        // the highest surface the feet crossed this frame, or -1
        let best: f64 = -1;
        for (let i = 0; i < this.ground.length; i++) {
            let g = this.ground[i];
            if (x >= g.x0 && x <= g.x1 && prevY <= g.y + 0.5 && y >= g.y) {
                if (best < 0 || g.y < best) {
                    best = g.y;
                }
            }
        }
        if (this.dropThrough <= 0) {
            for (let i = 0; i < this.platforms.length; i++) {
                let p = this.platforms[i];
                if (x >= p.x0 && x <= p.x1 && prevY <= p.y + 0.5 && y >= p.y) {
                    if (best < 0 || p.y < best) {
                        best = p.y;
                    }
                }
            }
        }
        return best;
    }

    onGroundSpan(x: f64): bool {
        for (let i = 0; i < this.ground.length; i++) {
            let g = this.ground[i];
            if (x >= g.x0 + 40 && x <= g.x1 - 40) {
                return true;
            }
        }
        return false;
    }

    override advance(seconds: f64): bool {
        let dt = Math.min(seconds, 1.0 / 30.0);
        this.updateSave(dt);
        this.updateMusic();
        if (this.isPaused() && (this.state == PLAYING || this.state == COUNTDOWN)) {
            // frozen: nothing moves, input is held off
            this.jumpQueued = false;
            return true;
        }
        this.elapsed += dt;
        this.updateFeel(dt);
        if (this.flash > 0) {
            this.flash -= dt;
        }
        if (this.hitStop > 0) {
            this.hitStop -= dt;
            this.writeHero();
            return true;
        }

        if (this.state == COUNTDOWN) {
            this.countdown -= dt;
            setNumber(this.pCountdown, Math.max(1, Math.ceil(this.countdown)));
            if (this.countdown <= 0) {
                this.setState(PLAYING);
            }
            this.writeHero();
            return true;
        }
        if (this.state != PLAYING) {
            this.writeHero();
            return true;
        }

        // combined keyboard + touch stick
        let left = this.keyLeft || this.stickDX < -40;
        let right = this.keyRight || this.stickDX > 40;
        let up = this.keyUp || this.stickDY < -55;
        let down = this.keyDown || this.stickDY > 55;
        let fire = this.keyFire || this.fireTouchId >= 0;
        let move: f64 = (right ? 1 : 0) - (left ? 1 : 0);

        // prone: down on the ground without moving
        this.prone = down && this.onGround && move == 0 && !up;

        // jump, or drop through a platform with down + jump
        if (this.jumpQueued) {
            this.jumpQueued = false;
            if (this.onGround) {
                if (down && !this.onGroundSpan(this.x) && this.y < GROUND_Y - 1) {
                    this.dropThrough = 0.3;
                    this.onGround = false;
                    this.vy = 120;
                } else {
                    this.vy = -JUMP_V;
                    this.sfx(this.sJump, 0.5);
                    this.onGround = false;
                    this.spinning = true;
                    this.prone = false;
                }
            }
        }
        if (this.dropThrough > 0) {
            this.dropThrough -= dt;
        }

        if (move != 0) {
            this.facing = move;
        }
        this.vx = this.prone ? 0 : move * MOVE_SPEED;

        let prevY = this.y;
        this.vy += GRAVITY * dt;
        this.y += this.vy * dt;
        this.x += this.vx * dt;
        this.x = Math.max(this.x, this.camX + 40);
        this.x = Math.min(this.x, this.arenaX + ARENA_W - 40);

        let wasGround = this.onGround;
        this.onGround = false;
        if (this.vy >= 0) {
            let s = this.surfaceUnder(this.x, prevY, this.y);
            if (s >= 0) {
                this.y = s;
                this.vy = 0;
                this.onGround = true;
                this.spinning = false;
                this.spin = 0;
            }
        }
        if (this.onGround && this.onGroundSpan(this.x)) {
            this.lastSafeX = this.x;
        }
        if (!wasGround && this.onGround) {
            this.runPhase = 0;
            this.dust(this.x, this.y);
        }

        // fell into a pit
        if (this.y > PIT_DEATH_Y) {
            this.invuln = 0;
            if (this.hurt()) {
                return true;
            }
            this.x = Math.max(this.lastSafeX - 120, this.camX + 80);
            this.y = GROUND_Y - 300;
            this.vy = 0;
            this.spinning = false;
        }
        if (this.invuln > 0) {
            this.invuln -= dt;
        }

        // aim, as a rotation from straight ahead (negative is up)
        let aim: f64 = 0;
        if (up) {
            aim = move != 0 ? -Math.PI / 4 : -Math.PI / 2;
        } else if (down && !this.prone) {
            aim = (move != 0 || this.onGround) ? Math.PI / 4 : Math.PI / 2;
        }
        this.aim = aim;

        // camera only moves forward
        if (!this.arena && this.x >= this.levelEnd) {
            this.arena = true;
            this.startBoss();
        }
        if (this.arena) {
            this.camX += (this.arenaX - this.camX) * Math.min(1, dt * 3);
            this.x = Math.min(Math.max(this.x, this.arenaX + 40), this.arenaX + ARENA_W - 40);
            // the queen is a wall: no walking through or over her
            if (this.qState != Q_IDLE && this.qState != Q_DYING) {
                this.x = Math.min(this.x, this.qX - 260 - HALF_W);
            }
        } else {
            this.camX = Math.max(this.camX, Math.min(this.x - 700, this.arenaX));
        }

        // fire
        if (this.fireCooldown > 0) {
            this.fireCooldown -= dt;
        }
        if (fire && this.fireCooldown <= 0) {
            let w = this.weapon;
            this.fireCooldown = w == W_RAPID ? 0.07 : (w == W_SPREAD ? 0.2 : (w == W_LANCE ? 0.16 : FIRE_INTERVAL));
            this.shoot();
        }

        // bullets: move, hit crates, expire
        for (let i = this.bullets.length - 1; i >= 0; i--) {
            let b = this.bullets[i];
            b.x += b.vx * dt;
            b.y += b.vy * dt;
            b.life -= dt;
            let dead = b.life <= 0 || b.y > 1100 || b.y < -50;
            for (let c = 0; c < this.crates.length && !dead; c++) {
                let cr = this.crates[c];
                if (cr.hp <= 0) {
                    continue;
                }
                let h = CRATE_SIZE / 2;
                if (b.x > cr.x - h && b.x < cr.x + h && b.y > cr.y - CRATE_SIZE && b.y < cr.y) {
                    cr.hp -= 1;
                    cr.flash = 0.08;
                    dead = true;
                    this.sparks(b.x, b.y);
                    this.sfx(this.sHit, 0.4);
                    if (cr.hp <= 0) {
                        this.burst(cr.x, cr.y - CRATE_SIZE / 2, 14, 460, 0xFFB98451, 9, 1600, 0.7);
                        this.sfx(this.sExplode, 0.5);
                        this.shake(0.15, 5);
                        for (let k = -1; k <= 1; k++) {
                            this.coins.push(new Coin(cr.x + <f64>k * 46, cr.y - 46));
                        }
                    }
                }
            }
            for (let k = 0; k < this.enemies.length && !dead; k++) {
                let e = this.enemies[k];
                if (e.dead || !this.enemyHit(e, b.x, b.y)) {
                    continue;
                }
                if (b.pierce) {
                    if (b.hits.includes(e.id)) {
                        continue;
                    }
                    b.hits.push(e.id);
                }
                e.hp -= b.pierce ? 2 : 1;
                e.flash = 0.08;
                this.sparks(b.x, b.y);
                this.sfx(this.sHit, 0.45);
                if (e.hp <= 0) {
                    e.dead = true;
                    e.deathT = 0;
                    this.sandBurst(e.x, e.kind == DRONE ? e.y : e.y - 60, e.kind == CANNON ? 30 : 18);
                    this.sfx(this.sExplode, 0.7);
                    this.shake(0.25, e.kind == CANNON ? 16.0 : 9.0);
                    this.hitStop = 0.045;
                    let n = e.kind == CANNON ? 5 : (e.kind == CRAWLER ? 3 : 2);
                    for (let c = 0; c < n; c++) {
                        this.coins.push(new Coin(e.x + <f64>(c - n / 2) * 42, e.y - 50));
                    }
                }
                if (!b.pierce) {
                    dead = true;
                }
            }
            if (!dead && this.qState != Q_IDLE && this.qState != Q_DYING) {
                let dmg = this.level == 2 ? this.colossusHit(b.x, b.y) : this.queenHit(b.x, b.y);
                if (dmg > 0) {
                    this.qHp -= dmg * (b.pierce ? 2.0 : 1.0);
                    this.qFlash = 0.08;
                    this.sparks(b.x, b.y);
                    if (dmg >= 3) {
                        this.burst(b.x, b.y, 8, 360, 0xFF6FFFF0, 6, 400, 0.4);
                    }
                    if (this.elapsed - this.lastBossSfx > 0.07) {
                        this.lastBossSfx = this.elapsed;
                        this.sfx(this.sBossHit, dmg >= 3 ? 0.8 : 0.5);
                    }
                    if (!this.enraged && this.qHp < this.bossMaxHp / 2 && this.qHp > 0) {
                        this.enraged = true;
                        this.toast(this.level == 2 ? "THE COLOSSUS OVERHEATS" : "THE QUEEN IS ENRAGED");
                        this.sfx(this.sRoar, 0.9);
                        this.shake(0.8, 12);
                    }
                    setNumber(this.pBossHealth, Math.max(this.qHp / this.bossMaxHp, 0));
                    if (this.qHp <= 0) {
                        this.qState = Q_DYING;
                        this.qT = 0;
                        this.shots = new Array<Shot>();
                        this.missiles = new Array<f64>();
                        this.waves = new Array<Wave>();
                        this.sfx(this.sRoar, 1.0);
                        this.sfx(this.sExplode, 1.0);
                        this.shake(1.2, 24);
                        this.hitStop = 0.14;
                        this.sandBurst(this.qX, GROUND_Y - 200, 60);
                        // the bounty is paid at once; the burst is for show
                        this.coinsRun += 25;
                        setNumber(this.pRunCoins, <f64>this.coinsRun);
                        this.toast("BOUNTY  +25");
                        for (let c = 0; c < 14; c++) {
                            this.coins.push(new Coin(this.qX - 300 + <f64>c * 46, GROUND_Y - 60 - <f64>((c * 7) % 3) * 50));
                        }
                    }
                    if (!b.pierce) {
                        dead = true;
                    }
                }
            }
            if (dead) {
                this.bullets.splice(i, 1);
            }
        }
        for (let c = 0; c < this.crates.length; c++) {
            if (this.crates[c].flash > 0) {
                this.crates[c].flash -= dt;
            }
        }

        if (this.updateEnemies(dt)) {
            return true;
        }

        // pickups
        for (let i = 0; i < this.pickups.length; i++) {
            let pk = this.pickups[i];
            if (pk.taken) {
                continue;
            }
            let py = pk.y + Math.sin(this.elapsed * 3 + pk.x) * 10;
            let hh = this.prone ? PRONE_H : STAND_H;
            if (Math.abs(pk.x - this.x) < HALF_W + 34 && py > this.y - hh - 34 && py < this.y + 20) {
                pk.taken = true;
                this.weapon = pk.weapon;
                this.sfx(this.sPickup, 0.7);
                this.burst(pk.x, py, 16, 300, 0xFFFFF4C8, 6, 200, 0.5);
                let pw = this.pWeapon;
                if (pw != null) {
                    pw.value = weaponName(pk.weapon);
                }
                this.toast(weaponName(pk.weapon) + " GUN");
            }
        }

        // checkpoints
        for (let i = 0; i < this.checkpoints.length; i++) {
            let cx = this.checkpoints[i];
            if (this.x >= cx && this.checkpointX < cx) {
                this.checkpointX = cx;
                this.hearts = HEARTS;
                setNumber(this.pHearts, <f64>HEARTS);
                this.toast("CHECKPOINT  ·  HEARTS RESTORED");
                this.sfx(this.sCheckpoint, 0.7);
            }
        }

        // toast fades out over its last half second
        if (this.toastT > 0) {
            this.toastT -= dt;
        }
        setNumber(this.pToast, Math.min(Math.max(this.toastT / 0.5, 0), 1));

        // coins
        let h = this.prone ? PRONE_H : STAND_H;
        for (let i = 0; i < this.coins.length; i++) {
            let c = this.coins[i];
            if (c.taken) {
                continue;
            }
            if (Math.abs(c.x - this.x) < HALF_W + 22 && c.y > this.y - h - 22 && c.y < this.y + 22) {
                c.taken = true;
                this.coinsRun += 1;
                setNumber(this.pRunCoins, <f64>this.coinsRun);
                this.burst(c.x, c.y, 4, 180, 0xFFFFE08A, 4, 0, 0.25);
                if (this.elapsed - this.lastCoinSfx > 0.05) {
                    this.lastCoinSfx = this.elapsed;
                    this.sfx(this.sCoin, 0.35);
                }
            }
        }

        // legs and spin
        if (this.onGround && move != 0) {
            this.runPhase += dt * 2.7;
        }
        if (this.spinning) {
            this.spin += dt * 13.0 * this.facing;
        }

        setNumber(this.pProgress, Math.min(Math.max(this.x / this.levelEnd, 0), 1));
        if (this.updateBoss(dt)) {
            return true;
        }
        this.writeHero();
        return true;
    }

    enemyBox(e: Enemy, out: Array<f64>): void {
        // x0, y0, x1, y1 in world space
        if (e.kind == CANNON) {
            out[0] = e.x - 150;
            out[1] = e.y - 200;
            out[2] = e.x + 160;
            out[3] = e.y;
        } else if (e.kind == CRAWLER) {
            out[0] = e.x - 135;
            out[1] = e.y - 165;
            out[2] = e.x + 135;
            out[3] = e.y;
        } else if (e.kind == DRONE) {
            out[0] = e.x - 110;
            out[1] = e.y - 70;
            out[2] = e.x + 110;
            out[3] = e.y + 75;
        } else {
            out[0] = e.x - 38;
            out[1] = e.y - 280;
            out[2] = e.x + 38;
            out[3] = e.y;
        }
    }

    enemyHit(e: Enemy, x: f64, y: f64): bool {
        let b: Array<f64> = [0, 0, 0, 0];
        this.enemyBox(e, b);
        return x > b[0] && x < b[2] && y > b[1] && y < b[3];
    }

    cannonPivot(e: Enemy, out: Array<f64>): void {
        out[0] = e.x + (CANNON_PIVOT_X - CANNON_CX) * CANNON_S;
        out[1] = e.y + (CANNON_PIVOT_Y - CANNON_FEET) * CANNON_S;
    }

    updateEnemies(dt: f64): bool {
        let heroChest = this.y - (this.prone ? 40 : STAND_H * 0.62);
        for (let i = 0; i < this.enemies.length; i++) {
            let e = this.enemies[i];
            if (e.dead) {
                e.deathT += dt;
                continue;
            }
            if (e.flash > 0) {
                e.flash -= dt;
            }
            let sx = e.x - this.camX;
            let onScreen = sx > -60 && sx < SCREEN_W + 60;
            if (!onScreen) {
                continue;
            }
            e.cooldown -= dt;
            let dx = this.x - e.x;
            if (e.kind == CRAWLER || e.kind == DRONE) {
                if (!e.active) {
                    e.active = true;
                    e.facing = dx < 0 ? -1 : 1;
                }
                if (e.kind == CRAWLER) {
                    e.x += e.facing * CRAWLER_SPEED * dt;
                    if (e.x < e.x0 || e.x > e.x1) {
                        e.x = Math.min(Math.max(e.x, e.x0), e.x1);
                        e.facing = -e.facing;
                    }
                } else {
                    // hover off the hero's shoulder, bobbing, and shoot down at her
                    e.bob += dt;
                    let side: f64 = dx < 0 ? 1 : -1;
                    let tx = this.x + side * 330;
                    let ty = 330 + Math.sin(e.bob * 2.1) * 60;
                    let mv = DRONE_SPEED * dt;
                    e.x += Math.min(Math.max(tx - e.x, -mv), mv);
                    e.y += Math.min(Math.max(ty - e.y, -mv * 0.7), mv * 0.7);
                    e.facing = dx < 0 ? -1 : 1;
                    if (e.cooldown <= 0 && Math.abs(dx) < 750) {
                        e.cooldown = DRONE_FIRE;
                        let mx = e.x + (DRONE_MUZZLE_X - DRONE_CX) * DRONE_S * -e.facing;
                        let my = e.y + (DRONE_MUZZLE_Y - DRONE_CY) * DRONE_S;
                        let ang = Math.atan2(heroChest - my, this.x - mx);
                        this.shots.push(new Shot(mx, my, Math.cos(ang) * SHOT_SPEED, Math.sin(ang) * SHOT_SPEED, false));
                    }
                }
                // contact hurts
                let bx: Array<f64> = [0, 0, 0, 0];
                this.enemyBox(e, bx);
                let hh2 = this.prone ? PRONE_H : STAND_H;
                if (this.x + HALF_W > bx[0] && this.x - HALF_W < bx[2] && this.y > bx[1] && this.y - hh2 < bx[3]) {
                    if (this.hurt()) {
                        return true;
                    }
                }
                continue;
            }
            if (e.kind == RAIDER) {
                e.facing = dx < 0 ? -1 : 1;
                e.moving = Math.abs(dx) > RAIDER_RANGE;
                if (e.moving) {
                    e.x += e.facing * RAIDER_SPEED * dt;
                    if (e.x < e.x0 || e.x > e.x1) {
                        e.x = Math.min(Math.max(e.x, e.x0), e.x1);
                        e.moving = false;
                    }
                }
                e.shootT += dt;
                if (e.cooldown <= 0 && Math.abs(dx) < 1100) {
                    e.cooldown = RAIDER_FIRE;
                    e.shootT = 0;
                    let shoot = e.shoot;
                    if (shoot != null) {
                        shoot.setTime(0);
                    }
                    let mx = e.x + (RAIDER_MUZZLE_X - RAIDER_CX) * RAIDER_S * -e.facing;
                    let my = e.y + (RAIDER_MUZZLE_Y - RAIDER_FEET) * RAIDER_S;
                    let ang = Math.atan2(heroChest - my, this.x - mx);
                    // a raider holds his rifle level: no steeper than 25 degrees
                    let base = e.facing < 0 ? Math.PI : 0.0;
                    let rel = Math.atan2(Math.sin(ang - base), Math.cos(ang - base));
                    rel = Math.min(Math.max(rel, -0.44), 0.44);
                    let a2 = base + rel;
                    this.shots.push(new Shot(mx, my, Math.cos(a2) * SHOT_SPEED, Math.sin(a2) * SHOT_SPEED, false));
                }
            } else {
                let pv: Array<f64> = [0, 0];
                this.cannonPivot(e, pv);
                let target = Math.atan2(-(heroChest - pv[1]), -(this.x - pv[0]));
                target = Math.min(Math.max(target, CANNON_MIN), CANNON_MAX);
                let step = 1.2 * dt;
                e.angle += Math.min(Math.max(target - e.angle, -step), step);
                if (e.cooldown <= 0 && dx < -150 && Math.abs(dx) < 1500) {
                    e.cooldown = CANNON_FIRE;
                    let ox = (CANNON_MUZZLE_X - CANNON_PIVOT_X) * CANNON_S;
                    let oy = (CANNON_MUZZLE_Y - CANNON_PIVOT_Y) * CANNON_S;
                    let c = Math.cos(e.angle);
                    let s2 = Math.sin(e.angle);
                    let mx = pv[0] + ox * c - oy * s2;
                    let my = pv[1] + ox * s2 + oy * c;
                    this.shots.push(new Shot(mx, my, -Math.cos(e.angle) * SHELL_SPEED, -Math.sin(e.angle) * SHELL_SPEED, true));
                }
            }
            // touching a raider hurts
            if (e.kind == RAIDER) {
                let hh = this.prone ? PRONE_H : STAND_H;
                if (Math.abs(e.x - this.x) < 60 && this.y > e.y - 280 && this.y - hh < e.y) {
                    if (this.hurt()) {
                        return true;
                    }
                }
            }
        }

        // enemy shots
        let hh = this.prone ? PRONE_H : STAND_H;
        for (let i = this.shots.length - 1; i >= 0; i--) {
            let sh = this.shots[i];
            sh.x += sh.vx * dt;
            sh.y += sh.vy * dt;
            sh.life -= dt;
            let r: f64 = sh.big ? 16.0 : 9.0;
            let gone = sh.life <= 0 || sh.y > GROUND_Y + 40 || sh.x < this.camX - 100 || sh.x > this.camX + SCREEN_W + 100;
            if (!gone && Math.abs(sh.x - this.x) < HALF_W + r && sh.y > this.y - hh - r && sh.y < this.y + r) {
                gone = true;
                if (this.hurt()) {
                    return true;
                }
            }
            if (gone) {
                this.shots.splice(i, 1);
            }
        }
        return false;
    }

    // ---- boss ---------------------------------------------------------------

    startBoss(): void {
        if (this.level == 2) {
            this.startColossus();
            return;
        }
        this.qState = Q_ENTER;
        this.qT = 0;
        this.qX = this.arenaX + ARENA_W + 400;
        this.qMoves = 0;
        let keep = new Array<Enemy>();
        for (let i = 0; i < this.enemies.length; i++) {
            if (this.enemies[i].x < this.levelEnd - 200) {
                keep.push(this.enemies[i]);
            }
        }
        this.enemies = keep;
        setNumber(this.pBossOn, 1);
        setNumber(this.pBossHealth, 1);
        this.toast("THE SCORPION QUEEN");
        this.sfx(this.sRoar, 0.9);
        this.shake(0.7, 7);
    }

    queenHit(x: f64, y: f64): f64 {
        // 3 for the gem, 1 for the body or tail, 0 for a miss
        let gx = this.qX + (GEM_X - QUEEN_CX) * QUEEN_S;
        let gy = GROUND_Y + (GEM_Y - QUEEN_FEET) * QUEEN_S;
        if (Math.hypot(x - gx, y - gy) < 46) {
            return 3;
        }
        if (x > this.qX - 300 && x < this.qX + 320 && y > GROUND_Y - 420 && y < GROUND_Y - 60) {
            return 1;
        }
        return 0;
    }

    stingerPos(out: Array<f64>): void {
        // where the stinger is in world space: tracks the strike pose
        let t: f64 = 0;
        if (this.qState == Q_TAIL_AIM) {
            t = Math.min(this.qT / 1.0, 1) * 0.15;
        } else if (this.qState == Q_TAIL_HIT) {
            t = Math.min(this.qT / 0.18, 1);
        }
        // rest stinger (640,215) -> strike reaches down-forward to the target
        out[0] = this.qX + (640 - QUEEN_CX) * QUEEN_S + (this.qTargetX - (this.qX - 60)) * t;
        out[1] = GROUND_Y + (215 - QUEEN_FEET) * QUEEN_S + (GROUND_Y - 30 - (GROUND_Y + (215 - QUEEN_FEET) * QUEEN_S)) * t;
    }

    updateBoss(dt: f64): bool {
        if (this.qState == Q_IDLE) {
            return false;
        }
        if (this.level == 2) {
            return this.updateColossus(dt);
        }
        if (this.qFlash > 0) {
            this.qFlash -= dt;
        }
        this.qT += dt;
        let home = this.arenaX + ARENA_W - 380;
        let heroH = this.prone ? PRONE_H : STAND_H;
        let st = this.qState;
        // enraged below half health: faster moves, quicker tail, wider fans
        let rage: f64 = this.enraged ? 1.35 : 1.0;
        let lockT: f64 = this.enraged ? 0.5 : 0.7;
        let hitT: f64 = this.enraged ? 0.85 : 1.15;
        if (st == Q_ENTER) {
            this.qX -= 380 * dt;
            if (this.qX <= home) {
                this.qX = home;
                this.qState = Q_TAIL_AIM;
                this.qT = 0;
                this.qTargetX = this.x;
            }
        } else if (st == Q_CHARGE) {
            // wind-up crouch, then a charge to the left wall
            if (this.qT > 0.7 / rage) {
                this.qX -= 900 * rage * dt;
                // she stops short of the left wall: retreating there is the dodge
                if (this.qX < this.arenaX + 560) {
                    this.qX = this.arenaX + 560;
                    this.shake(0.4, 16);
                    this.dust(this.qX - 280, GROUND_Y);
                    this.sfx(this.sExplode, 0.6);
                    this.qState = Q_RETREAT;
                    this.qT = 0;
                }
            }
        } else if (st == Q_RETREAT) {
            this.qX += 420 * rage * dt;
            if (this.qX >= home) {
                this.qX = home;
                this.nextMove();
            }
        } else if (st == Q_TAIL_AIM) {
            // the target marker follows her for the first 0.7 s, then locks
            if (this.qT < lockT) {
                this.qTargetX = this.x;
            }
            if (this.qT > hitT) {
                this.qState = Q_TAIL_HIT;
                this.qT = 0;
                let strike = this.qStrike;
                if (strike != null) {
                    strike.setTime(0);
                }
            }
        } else if (st == Q_TAIL_HIT) {
            if (this.qT > 0.15 && this.qT - dt <= 0.15) {
                this.shake(0.3, 13);
                this.sandBurst(this.qTargetX, GROUND_Y - 10, 12);
                this.sfx(this.sBossHit, 0.9);
            }
            if (this.qT > 0.15 && this.qT < 0.35) {
                if (Math.abs(this.x - this.qTargetX) < 90 && this.y > GROUND_Y - 160) {
                    if (this.hurt()) {
                        return true;
                    }
                }
            }
            if (this.qT > 0.9) {
                this.nextMove();
            }
        } else if (st == Q_SPIT) {
            // three volleys of a five-shot venom fan from the mouth
            let mouthX = this.qX + (430 - QUEEN_CX) * QUEEN_S;
            let mouthY = GROUND_Y + (470 - QUEEN_FEET) * QUEEN_S;
            let gap: f64 = this.enraged ? 0.45 : 0.55;
            let volleys: i32 = this.enraged ? 4 : 3;
            let half: i32 = this.enraged ? 3 : 2;
            let volley = <i32>Math.floor(this.qT / gap);
            let prev = <i32>Math.floor((this.qT - dt) / gap);
            if (volley != prev && volley >= 1 && volley <= volleys) {
                let snap = this.qSnap;
                if (snap != null) {
                    snap.setTime(0);
                }
                for (let k = -half; k <= half; k++) {
                    let a = Math.PI + 0.12 + <f64>k * 0.17 + (volley % 2 == 0 ? 0.08 : 0.0);
                    this.shots.push(new Shot(mouthX, mouthY, Math.cos(a) * 470, Math.sin(a) * 470 - 60, false));
                }
            }
            if (this.qT > gap * <f64>(volleys + 1)) {
                this.nextMove();
            }
        } else if (st == Q_DYING) {
            if (this.qT > 2.2) {
                setNumber(this.pBossOn, 0);
                this.finish(true);
                return true;
            }
            return false;
        }
        // touching her body hurts (not while she is entering off screen)
        if (st != Q_ENTER) {
            if (this.x + HALF_W > this.qX - 230 && this.x - HALF_W < this.qX + 260 && this.y > GROUND_Y - 330 && this.y - heroH < GROUND_Y) {
                if (this.hurt()) {
                    return true;
                }
            }
        }
        return false;
    }

    nextMove(): void {
        this.qMoves++;
        this.qT = 0;
        // faster and nastier below half health: no gap between patterns
        let order = this.qMoves % 3;
        if (order == 1) {
            this.qState = Q_SPIT;
        } else if (order == 2) {
            this.qState = Q_CHARGE;
        } else {
            this.qState = Q_TAIL_AIM;
            this.qTargetX = this.x;
        }
    }

    drawBoss(renderer: Renderer): void {
        if (this.qState == Q_IDLE) {
            return;
        }
        if (this.level == 2) {
            this.drawColossus(renderer);
            return;
        }
        let inst = this.qInst;
        let sx = this.qX - this.camX;
        let dt: f64 = 1.0 / 60.0;
        // tail strike target marker on the sand
        if (this.qState == Q_TAIL_AIM) {
            let tx = this.qTargetX - this.camX;
            let pulse = 0.5 + 0.5 * Math.sin(this.elapsed * 18);
            this.ellipse(tx, GROUND_Y + 2, 80, 14);
            this.paint(renderer, Color.rgba(220, 60, 40, <i32>(90 + 100 * pulse)));
            this.ellipse(tx, GROUND_Y + 2, 40, 7);
            this.paint(renderer, 0xCCFFD0A0);
        }
        // shadow
        this.ellipse(sx, GROUND_Y + 4, 330, 20);
        this.paint(renderer, 0x50402A15);
        if (inst == null) {
            this.rect(sx - 300, GROUND_Y - 300, 600, 300);
            this.paint(renderer, 0xFF8A6A45);
            return;
        }
        let walk = this.qWalk;
        let moving = this.qState == Q_ENTER || this.qState == Q_RETREAT || (this.qState == Q_CHARGE && this.qT > 0.7);
        if (walk != null && moving) {
            let r: f64 = this.enraged ? 1.35 : 1.0;
            walk.advance(this.qState == Q_CHARGE ? dt * 2.2 * r : dt * r);
        }
        let snap = this.qSnap;
        if (snap != null) {
            snap.advance(dt);
        }
        let strike = this.qStrike;
        if (strike != null) {
            if (this.qState == Q_TAIL_HIT) {
                strike.advance(dt);
            } else if (this.qState == Q_TAIL_AIM) {
                strike.setTime(0);
            }
        }
        inst.advance(0);
        renderer.save();
        let crouch: f64 = 0;
        if (this.qState == Q_CHARGE && this.qT < 0.7) {
            crouch = Math.sin(this.qT / 0.7 * Math.PI) * 18;   // wind-up tell
        }
        if (this.qState == Q_DYING) {
            let t = Math.min(this.qT / 2.0, 1);
            renderer.modulateOpacity(1 - t * t);
            crouch = t * 60;
        }
        if (this.qFlash > 0) {
            renderer.setColorModulation(0xFFFFD0C0);
        } else if (this.enraged && this.qState != Q_DYING) {
            let g = <i32>(205 + 40 * Math.sin(this.elapsed * 6));
            renderer.setColorModulation(Color.rgba(255, g, g, 255));
        }
        let s = QUEEN_S;
        renderer.transform(Mat2D.withScaleAndTranslation(<f32>s, <f32>s, <f32>sx, <f32>(GROUND_Y + crouch)));
        renderer.transform(Mat2D.withTranslation(<f32>-QUEEN_CX, <f32>-QUEEN_FEET));
        inst.draw(renderer);
        renderer.restore();
        // gem glow, so the weak point reads
        if (this.qState != Q_DYING) {
            let gx = sx + (GEM_X - QUEEN_CX) * QUEEN_S;
            let gy = GROUND_Y + crouch + (GEM_Y - QUEEN_FEET) * QUEEN_S;
            let pulse = 0.5 + 0.5 * Math.sin(this.elapsed * 4);
            this.ellipse(gx, gy, 52 + 8 * pulse, 30 + 5 * pulse);
            this.paint(renderer, Color.rgba(80, 255, 230, <i32>(40 + 50 * pulse)));
        }
    }

    // ---- the Sandstorm Colossus ------------------------------------------------

    startColossus(): void {
        this.qState = Q_ENTER;
        this.qT = 0;
        this.qX = this.arenaX + ARENA_W + 420;
        this.qMoves = 0;
        this.cAngle = 0;
        let keep = new Array<Enemy>();
        for (let i = 0; i < this.enemies.length; i++) {
            if (this.enemies[i].x < this.levelEnd - 200) {
                keep.push(this.enemies[i]);
            }
        }
        this.enemies = keep;
        setNumber(this.pBossOn, 1);
        setNumber(this.pBossHealth, 1);
        this.toast("THE SANDSTORM COLOSSUS");
        this.sfx(this.sRoar, 0.9);
        this.shake(0.9, 9);
    }

    colossusHit(x: f64, y: f64): f64 {
        let cx = this.qX + (COL_CORE_X - COL_CX) * COL_S;
        let cy = GROUND_Y + this.cBob + (COL_CORE_Y - COL_FEET) * COL_S;
        if (Math.hypot(x - cx, y - cy) < 40) {
            return 3;
        }
        if (x > this.qX - 260 && x < this.qX + 260 && y > GROUND_Y - 560 && y < GROUND_Y - 20) {
            return 1;
        }
        return 0;
    }

    colPivot(out: Array<f64>): void {
        out[0] = this.qX + (COL_PIVOT_X - COL_CX) * COL_S;
        out[1] = GROUND_Y + this.cBob + (COL_PIVOT_Y - COL_FEET) * COL_S;
    }

    nextColossusMove(): void {
        this.qMoves++;
        this.qT = 0;
        this.cFired = 0;
        let m = this.qMoves % 4;
        if (m == 1) {
            this.qState = C_MISSILE;
            this.missiles = new Array<f64>();
        } else if (m == 2) {
            this.qState = C_STEP;
            let home = this.arenaX + ARENA_W - 330;
            this.cStepTarget = this.qX > home - 100 ? home - 380 : home;
        } else if (m == 3) {
            this.qState = C_STOMP;
            let st = this.cStomp;
            if (st != null) {
                st.setTime(0);
            }
        } else {
            this.qState = C_AIM;
        }
    }

    updateColossus(dt: f64): bool {
        if (this.qFlash > 0) {
            this.qFlash -= dt;
        }
        this.qT += dt;
        let heat: f64 = this.enraged ? 1.35 : 1.0;
        let home = this.arenaX + ARENA_W - 330;
        let st = this.qState;
        let heroChest = this.y - (this.prone ? 40 : STAND_H * 0.62);
        this.cBob = 0;

        if (st == Q_ENTER) {
            this.qX -= 240 * dt;
            if (this.qX <= home) {
                this.qX = home;
                this.nextColossusMove();
                this.qState = C_AIM;
            }
        } else if (st == C_STEP) {
            let dir: f64 = this.cStepTarget < this.qX ? -1 : 1;
            this.qX += dir * 170 * heat * dt;
            if ((dir < 0 && this.qX <= this.cStepTarget) || (dir > 0 && this.qX >= this.cStepTarget)) {
                this.qX = this.cStepTarget;
                this.nextColossusMove();
            }
        } else if (st == C_AIM) {
            // track the hero for 0.8 s, then fire a volley of shells
            let pv: Array<f64> = [0, 0];
            this.colPivot(pv);
            let target = Math.atan2(-(heroChest - pv[1]), -(this.x - pv[0]));
            target = Math.min(Math.max(target, COL_AIM_MIN), COL_AIM_MAX);
            let step = 1.6 * dt;
            this.cAngle += Math.min(Math.max(target - this.cAngle, -step), step);
            let shots: i32 = this.enraged ? 5 : 3;
            let gap: f64 = this.enraged ? 0.22 : 0.32;
            let due = <i32>Math.floor((this.qT - 0.8) / gap) + 1;
            if (this.qT >= 0.8 && this.cFired < shots && due > this.cFired) {
                this.cFired++;
                let ox = (COL_MUZZLE_X - COL_PIVOT_X) * COL_S;
                let oy = (COL_MUZZLE_Y - COL_PIVOT_Y) * COL_S;
                let c = Math.cos(this.cAngle);
                let s2 = Math.sin(this.cAngle);
                let mx = pv[0] + ox * c - oy * s2;
                let my = pv[1] + ox * s2 + oy * c;
                this.shots.push(new Shot(mx, my, -Math.cos(this.cAngle) * 600, -Math.sin(this.cAngle) * 600, true));
                this.burst(mx, my, 6, 260, 0xFFFFC070, 8, 0, 0.25);
                this.sfx(this.sExplode, 0.45);
                this.shake(0.12, 5);
            }
            if (this.qT > 0.8 + gap * <f64>shots + 0.5) {
                this.nextColossusMove();
            }
        } else if (st == C_MISSILE) {
            // launch, mark the sand, then the missiles fall on the marks
            let n: i32 = this.enraged ? 6 : 4;
            if (this.qT > 0.4 && this.missiles.length == 0) {
                let pod = this.cPod;
                if (pod != null) {
                    pod.setTime(0);
                }
                let spread: f64 = 190;
                let base = this.x - spread * <f64>(n - 1) / 2;
                for (let i = 0; i < n; i++) {
                    let tx = base + <f64>i * spread + (this.rnd() - 0.5) * 60;
                    tx = Math.min(Math.max(tx, this.arenaX + 60), this.qX - 300);
                    this.missiles.push(tx);
                }
                this.sfx(this.sLance, 0.6);
            }
            if (this.qT > 2.25 && this.qT - dt <= 2.25) {
                for (let i = 0; i < this.missiles.length; i++) {
                    let tx = this.missiles[i];
                    this.sandBurst(tx, GROUND_Y - 10, 10);
                    if (Math.abs(this.x - tx) < 75 && this.y > GROUND_Y - 200) {
                        if (this.hurt()) {
                            return true;
                        }
                    }
                }
                this.sfx(this.sExplode, 0.9);
                this.shake(0.45, 16);
            }
            if (this.qT > 2.9) {
                this.missiles = new Array<f64>();
                this.nextColossusMove();
            }
        } else if (st == C_STOMP) {
            // lift (the tell), slam, and shockwaves run along the sand
            if (this.qT < 0.7) {
                this.cBob = -Math.sin(this.qT / 0.7 * Math.PI * 0.5) * 26;
            }
            let slams: i32 = this.enraged ? 2 : 1;
            for (let k = 0; k < slams; k++) {
                let at = 0.7 + <f64>k * 0.7;
                if (this.qT > at && this.qT - dt <= at) {
                    let footX = this.qX - 200;
                    this.waves.push(new Wave(footX, -1));
                    this.dust(footX, GROUND_Y);
                    this.sandBurst(footX, GROUND_Y - 10, 12);
                    this.sfx(this.sBossHit, 1.0);
                    this.shake(0.4, 18);
                    let stomp = this.cStomp;
                    if (stomp != null) {
                        stomp.setTime(0);
                    }
                }
            }
            if (this.qT > 0.7 + <f64>slams * 0.7 + 0.6) {
                this.nextColossusMove();
            }
        } else if (st == Q_DYING) {
            this.cBob = Math.min(this.qT / 2.0, 1) * 70;
            if (this.rnd() < 0.25) {
                this.sandBurst(this.qX + (this.rnd() - 0.5) * 400, GROUND_Y - 150 - this.rnd() * 300, 6);
            }
            if (this.qT > 2.4) {
                setNumber(this.pBossOn, 0);
                this.finish(true);
                return true;
            }
            return false;
        }

        // shockwaves travel along the ground; jump them
        for (let i = this.waves.length - 1; i >= 0; i--) {
            let w = this.waves[i];
            w.x += w.dir * 700 * heat * dt;
            w.life -= dt;
            if (w.life <= 0 || w.x < this.arenaX - 100) {
                this.waves.splice(i, 1);
                continue;
            }
            if (Math.abs(this.x - w.x) < 45 && this.y > GROUND_Y - 60) {
                if (this.hurt()) {
                    return true;
                }
            }
        }
        // touching the machine hurts
        if (st != Q_ENTER) {
            let heroH = this.prone ? PRONE_H : STAND_H;
            if (this.x + HALF_W > this.qX - 260 && this.x - HALF_W < this.qX + 260 && this.y > GROUND_Y - 560 && this.y - heroH < GROUND_Y) {
                if (this.hurt()) {
                    return true;
                }
            }
        }
        return false;
    }

    drawColossus(renderer: Renderer): void {
        let inst = this.cInst;
        let sx = this.qX - this.camX;
        let dt: f64 = 1.0 / 60.0;
        let cam = this.camX;

        // missile marks and the falling missiles
        if (this.qState == C_MISSILE && this.missiles.length > 0) {
            for (let i = 0; i < this.missiles.length; i++) {
                let tx = this.missiles[i] - cam;
                if (this.qT > 1.0 && this.qT < 2.25) {
                    let pulse = 0.5 + 0.5 * Math.sin(this.elapsed * 16 + <f64>i);
                    this.ellipse(tx, GROUND_Y + 2, 74, 13);
                    this.paint(renderer, Color.rgba(230, 70, 40, <i32>(90 + 110 * pulse)));
                    this.ellipse(tx, GROUND_Y + 2, 30, 6);
                    this.paint(renderer, 0xCCFFD0A0);
                }
                let mx: f64 = 0;
                let my: f64 = -100;
                let visible = false;
                if (this.qT > 0.4 && this.qT < 1.0) {
                    // rising from the pod
                    let k = (this.qT - 0.4) / 0.6;
                    mx = this.qX + (COL_POD_X - COL_CX) * COL_S - cam + <f64>(i - 2) * 18;
                    my = GROUND_Y + (COL_POD_Y - COL_FEET) * COL_S - k * 520;
                    visible = true;
                } else if (this.qT > 1.9 && this.qT < 2.25) {
                    let k = (this.qT - 1.9) / 0.35;
                    mx = tx;
                    my = -80 + k * (GROUND_Y + 80);
                    visible = true;
                }
                if (visible) {
                    this.capsule(mx, my, 0, 1, 22, 9);
                    this.paint(renderer, 0xFF5A4A42);
                    this.ellipse(mx, my + (this.qT < 1.0 ? 34.0 : -34.0), 10, 16);
                    this.paint(renderer, 0xCCFFB040);
                }
            }
        }
        // shockwaves: a sand wedge rolling along the ground
        for (let i = 0; i < this.waves.length; i++) {
            let w = this.waves[i];
            let wx = w.x - cam;
            this.ellipse(wx, GROUND_Y - 18, 46, 34);
            this.paint(renderer, 0xCCD9B880);
            this.ellipse(wx + 18, GROUND_Y - 10, 30, 18);
            this.paint(renderer, 0xAAF1E6D2);
        }

        this.ellipse(sx, GROUND_Y + 4, 300, 20);
        this.paint(renderer, 0x55402A15);
        if (inst == null) {
            this.rect(sx - 260, GROUND_Y - 560, 520, 560);
            this.paint(renderer, 0xFF8A4B33);
            return;
        }
        let walk = this.cWalk;
        let moving = this.qState == Q_ENTER || this.qState == C_STEP;
        if (walk != null && moving) {
            walk.advance(dt * (this.enraged ? 1.35 : 1.0));
        }
        let stomp = this.cStomp;
        if (stomp != null) {
            stomp.advance(dt);
        }
        let pod = this.cPod;
        if (pod != null) {
            pod.advance(dt);
        }
        let aim = this.cAim;
        if (aim != null) {
            aim.setTimePercentage((this.cAngle - COL_AIM_MIN) / (COL_AIM_MAX - COL_AIM_MIN));
        }
        inst.advance(0);
        renderer.save();
        if (this.qState == Q_DYING) {
            let t = Math.min(this.qT / 2.2, 1);
            renderer.modulateOpacity(1 - t * t);
        }
        if (this.qFlash > 0) {
            renderer.setColorModulation(0xFFFFD0C0);
        } else if (this.enraged && this.qState != Q_DYING) {
            let g = <i32>(200 + 40 * Math.sin(this.elapsed * 7));
            renderer.setColorModulation(Color.rgba(255, g, <i32>(g * 0.85), 255));
        }
        renderer.transform(Mat2D.withScaleAndTranslation(<f32>COL_S, <f32>COL_S, <f32>sx, <f32>(GROUND_Y + this.cBob)));
        renderer.transform(Mat2D.withTranslation(<f32>-COL_CX, <f32>-COL_FEET));
        inst.draw(renderer);
        renderer.restore();
        // the core glows: the weak point
        if (this.qState != Q_DYING) {
            let cx = sx + (COL_CORE_X - COL_CX) * COL_S;
            let cy = GROUND_Y + this.cBob + (COL_CORE_Y - COL_FEET) * COL_S;
            let pulse = 0.5 + 0.5 * Math.sin(this.elapsed * (this.enraged ? 9.0 : 4.0));
            this.ellipse(cx, cy, 30 + 8 * pulse, 46 + 8 * pulse);
            this.paint(renderer, Color.rgba(255, 170, 60, <i32>(50 + 70 * pulse)));
        }
        // overheated: steam puffs off the hull
        if (this.enraged && this.qState != Q_DYING && this.rnd() < 0.3) {
            this.particles.push(new Particle(this.qX + (this.rnd() - 0.3) * 300, GROUND_Y - 420 - this.rnd() * 120,
                                             (this.rnd() - 0.5) * 40, -70, 0.9, 16, 0x88F1E6D2, -40));
        }
    }

    drawWagon(renderer: Renderer, x: f64): void {
        // a wrecked caravan wagon: a plank bed, a torn teal canvas, two wheels
        let G = GROUND_Y;
        this.ellipse(x, G + 3, 150, 10);
        this.paint(renderer, 0x40402A15);
        this.ellipse(x - 80, G - 34, 34, 34);
        this.ellipse(x + 80, G - 34, 34, 34);
        this.paint(renderer, 0xFF5A3A22);
        this.ellipse(x - 80, G - 34, 22, 22);
        this.ellipse(x + 80, G - 34, 22, 22);
        this.paint(renderer, 0xFF8A6A45);
        this.rect(x - 140, G - 96, 280, 46);
        this.paint(renderer, 0xFF7A5230);
        for (let k = 0; k < 4; k++) {
            this.rect(x - 140, G - 92 + <f64>k * 11, 280, 3);
        }
        this.paint(renderer, 0x55301A0A);
        this.path.moveTo(v(x - 130, G - 96));
        this.path.cubicTo(v(x - 120, G - 190), v(x + 120, G - 190), v(x + 130, G - 96));
        this.path.close();
        this.paint(renderer, 0xFF1B5C5A);
        this.path.moveTo(v(x - 40, G - 150));
        this.path.lineTo(v(x + 10, G - 96));
        this.path.lineTo(v(x + 60, G - 150));
        this.path.close();
        this.paint(renderer, 0xFF7A5230);
        this.rect(x - 135, G - 152, 270, 6);
        this.paint(renderer, 0xFFE2C08A);
    }

    shoot(): void {
        let a = this.aim;
        let dx = Math.cos(a) * this.facing;
        let dy = Math.sin(a);
        let mx: f64 = 0;
        let my: f64 = 0;
        if (this.prone) {
            mx = this.x + this.facing * 150;
            my = this.y - 52;
        } else {
            // muzzle = shoulder + rotated (muzzle - shoulder), in hero space,
            // then scaled, mirrored for facing and placed at the hero
            let ox = MUZZLE_X - SHOULDER_X;
            let oy = MUZZLE_Y - SHOULDER_Y;
            let rx = ox * Math.cos(a) - oy * Math.sin(a);
            let ry = ox * Math.sin(a) + oy * Math.cos(a);
            let sx = (SHOULDER_X - RIG_CX) + rx;
            let sy = (SHOULDER_Y - RIG_FEET) + ry;
            mx = this.x + sx * HERO_S * this.facing;
            my = this.y + sy * HERO_S;
            if (this.spinning) {
                mx = this.x + dx * 60;
                my = this.y - STAND_H * 0.55 + dy * 60;
            }
        }
        if (this.weapon == W_SPREAD) {
            for (let k = -2; k <= 2; k++) {
                let a2 = Math.atan2(dy, dx) + <f64>k * 0.16;
                this.bullets.push(new Bullet(mx, my, Math.cos(a2) * BULLET_SPEED, Math.sin(a2) * BULLET_SPEED));
            }
        } else {
            let speed = this.weapon == W_LANCE ? BULLET_SPEED * 1.35 : BULLET_SPEED;
            let b = new Bullet(mx, my, dx * speed, dy * speed);
            b.pierce = this.weapon == W_LANCE;
            this.bullets.push(b);
        }
        this.flash = 0.05;
        this.sfx(this.weapon == W_LANCE ? this.sLance : this.sShot, this.weapon == W_RAPID ? 0.28 : 0.38);
    }

    writeHero(): void {
        let sx = this.x - this.camX;
        // the rig's node origin is RIG_CY in hero space; feet are below it
        let cy = this.y - (RIG_FEET - RIG_CY) * HERO_S;
        setNumber(this.pHeroX, sx + this.shakeX);
        setNumber(this.pHeroY, cy + this.shakeY);
        setNumber(this.pHeroScaleX, HERO_S * this.facing);
        setNumber(this.pHeroSpin, this.spinning ? this.spin : 0);
        setNumber(this.pHeroStand, this.prone ? 0 : 1);
        setNumber(this.pHeroProne, this.prone ? 1 : 0);
        let blink = this.invuln > 0 && Math.sin(this.elapsed * 40) > 0;
        setNumber(this.pHeroOpacity, blink ? 0.35 : 1);

        // legs
        let thighN = REST_THIGH_NEAR_W;
        let thighF = REST_THIGH_FAR_W;
        let flexN = REST_SHIN_NEAR;
        let flexF = REST_SHIN_FAR;
        let bob: f64 = 0;
        let lean: f64 = 0;
        let moving = this.state == PLAYING && Math.abs(this.vx) > 1;
        if (!this.onGround && this.state == PLAYING) {
            thighN = 0.35;
            thighF = 0.75;
            flexN = 1.65;
            flexF = 1.55;
        } else if (moving) {
            let ph = this.runPhase * Math.PI * 2;
            let s = Math.sin(ph);
            let c = Math.cos(ph);
            let mid: f64 = 1.47;
            thighN = mid + 0.55 * s;
            thighF = mid - 0.55 * s;
            flexN = 0.15 + 1.15 * Math.max(0, -c);
            flexF = 0.15 + 1.15 * Math.max(0, c);
            bob = -14 * Math.abs(c);
            lean = 0.12;
        } else {
            bob = 3 * Math.sin(this.elapsed * 2.2);
        }
        setNumber(this.pThighNear, thighN - PELVIS_NEAR_WORLD);
        setNumber(this.pThighFar, thighF - PELVIS_FAR_WORLD);
        setNumber(this.pShinNear, flexN);
        setNumber(this.pShinFar, flexF);
        setNumber(this.pRootY, REST_ROOT_Y + bob);
        setNumber(this.pTorso, REST_TORSO + lean);
        setNumber(this.pAim, REST_AIM + this.aim - lean);

        // parallax
        let skyW: f64 = 4354;
        let foreW: f64 = 3875;
        setNumber(this.pSkyX, -wrap(this.camX * 0.12, skyW * 2));
        setNumber(this.pForeX, -wrap(this.camX * 0.4, foreW * 2));
        setNumber(this.pRuinsX, -wrap(this.camX * 0.22, 4354 * 2));
    }

    // ---- drawing ----------------------------------------------------------

    rect(x: f64, y: f64, w: f64, h: f64): void {
        let p = this.path;
        p.moveTo(v(x, y));
        p.lineTo(v(x + w, y));
        p.lineTo(v(x + w, y + h));
        p.lineTo(v(x, y + h));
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

    paint(renderer: Renderer, color: Color): void {
        this.fill.color = color;
        renderer.drawPath(this.path, this.fill);
        this.path.reset();
    }

    slab(renderer: Renderer, x0: f64, x1: f64, y: f64, depth: f64): void {
        // sandstone: body, darker underside, light top lip, a few seams
        this.rect(x0, y, x1 - x0, depth);
        this.paint(renderer, 0xFFB08350);
        this.rect(x0, y + 22, x1 - x0, depth - 22);
        this.paint(renderer, 0xFF9A6E42);
        this.rect(x0, y + depth - 16, x1 - x0, 16);
        this.paint(renderer, 0xFF7A5534);
        this.rect(x0, y, x1 - x0, 10);
        this.paint(renderer, 0xFFE2C08A);
        // seams and pebbles, fixed to the world so they scroll with it
        let w0 = x0 + this.camX;
        let first = Math.floor(w0 / 150) * 150 + 75;
        for (let wx = first; wx < x1 + this.camX - 20; wx += 150) {
            let sx = wx - this.camX;
            this.rect(sx, y + 16, 3, Math.min(depth - 34, 90));
            this.ellipse(sx + 46, y + 44 + wrap(wx * 0.37, 60), 7, 3);
        }
        this.paint(renderer, 0x40502F14);
    }

    override draw(renderer: Renderer): void {
        if (this.state == IDLE) {
            return;
        }
        let cam = this.camX;
        renderer.save();
        renderer.transform(Mat2D.withTranslation(<f32>this.shakeX, <f32>this.shakeY));

        // ground and pits
        for (let i = 0; i < this.ground.length; i++) {
            let g = this.ground[i];
            let x0 = g.x0 - cam;
            let x1 = g.x1 - cam;
            if (x1 < -50 || x0 > SCREEN_W + 50) {
                continue;
            }
            this.slab(renderer, Math.max(x0, -20), Math.min(x1, SCREEN_W + 20), g.y, 1080 - g.y + 10);
        }
        // platforms
        for (let i = 0; i < this.platforms.length; i++) {
            let p = this.platforms[i];
            let x0 = p.x0 - cam;
            let x1 = p.x1 - cam;
            if (x1 < -50 || x0 > SCREEN_W + 50) {
                continue;
            }
            this.ellipse((x0 + x1) / 2, p.y + 64, (x1 - x0) * 0.42, 10);
            this.paint(renderer, 0x22503A20);
            this.slab(renderer, x0, x1, p.y, 38);
        }

        // caravan wagons (level 2)
        for (let i = 0; i < this.wagons.length; i++) {
            let wx = this.wagons[i] - cam;
            if (wx > -200 && wx < SCREEN_W + 200) {
                this.drawWagon(renderer, wx);
            }
        }

        // crates
        for (let i = 0; i < this.crates.length; i++) {
            let c = this.crates[i];
            if (c.hp <= 0) {
                continue;
            }
            let cx = c.x - cam;
            if (cx < -100 || cx > SCREEN_W + 100) {
                continue;
            }
            let h = CRATE_SIZE;
            let x0 = cx - h / 2;
            let y0 = c.y - h;
            this.rect(x0, y0, h, h);
            this.paint(renderer, c.flash > 0 ? 0xFFFFF4DC : 0xFF9A6A3E);
            this.rect(x0 + 6, y0 + 6, h - 12, h - 12);
            this.paint(renderer, c.flash > 0 ? 0xFFFFF4DC : 0xFFB98451);
            this.rect(x0, y0 + h / 2 - 7, h, 14);
            this.paint(renderer, 0xFF1B5C5A);
            this.rect(x0 + 6, y0 + 6, 8, h - 12);
            this.rect(x0 + h - 14, y0 + 6, 8, h - 12);
            this.paint(renderer, 0xFF7A5230);
        }

        // coins
        for (let i = 0; i < this.coins.length; i++) {
            let c = this.coins[i];
            if (c.taken) {
                continue;
            }
            let cx = c.x - cam;
            if (cx < -40 || cx > SCREEN_W + 40) {
                continue;
            }
            let spin = Math.abs(Math.cos(this.elapsed * 4 + c.x * 0.01));
            let rx = Math.max(17 * spin, 4);
            this.ellipse(cx, c.y, rx + 3, 20);
            this.paint(renderer, 0xFFB57A26);
            this.ellipse(cx, c.y, rx, 17);
            this.paint(renderer, 0xFFE0A645);
        }

        // hero ground shadow
        if (this.state == PLAYING || this.state == COUNTDOWN) {
            let s = this.surfaceUnder(this.x, this.y - 1, 2000);
            if (s >= 0) {
                let lift = Math.min((s - this.y) / 400, 0.7);
                this.ellipse(this.x - cam, s + 3, 52 * (1 - lift), 9 * (1 - lift));
                this.paint(renderer, 0x40402A15);
            }
        }

        // checkpoint flags
        for (let i = 0; i < this.checkpoints.length; i++) {
            let cx = this.checkpoints[i] - cam;
            if (cx < -100 || cx > SCREEN_W + 100) {
                continue;
            }
            this.rect(cx - 5, GROUND_Y - 220, 10, 220);
            this.paint(renderer, 0xFF8A6A45);
            let reached = this.checkpointX >= this.checkpoints[i];
            let wave = Math.sin(this.elapsed * 5) * 6;
            this.path.moveTo(v(cx + 5, GROUND_Y - 218));
            this.path.lineTo(v(cx + 95, GROUND_Y - 196 + wave));
            this.path.lineTo(v(cx + 5, GROUND_Y - 160));
            this.path.close();
            this.paint(renderer, reached ? 0xFF1B5C5A : 0xFFC08A3E);
        }

        // enemies
        for (let i = 0; i < this.enemies.length; i++) {
            this.drawEnemy(renderer, this.enemies[i]);
        }
        this.drawBoss(renderer);

        // pickups: a capsule, colour coded, with a mark per weapon
        for (let i = 0; i < this.pickups.length; i++) {
            let pk = this.pickups[i];
            if (pk.taken) {
                continue;
            }
            let px = pk.x - cam;
            if (px < -60 || px > SCREEN_W + 60) {
                continue;
            }
            let py = pk.y + Math.sin(this.elapsed * 3 + pk.x) * 10;
            let pulse = 1 + 0.12 * Math.sin(this.elapsed * 6);
            this.ellipse(px, py, 58 * pulse, 58 * pulse);
            this.paint(renderer, 0x55FFF4C8);
            this.capsule(px, py, 1, 0, 26, 25);
            this.paint(renderer, 0xFF2A2420);
            this.capsule(px, py, 1, 0, 24, 22);
            this.paint(renderer, 0xFFFFFCF6);
            this.capsule(px, py, 1, 0, 22, 18);
            if (pk.weapon == W_SPREAD) {
                this.paint(renderer, 0xFFE0A645);
            } else if (pk.weapon == W_RAPID) {
                this.paint(renderer, 0xFF46C8E0);
            } else {
                this.paint(renderer, 0xFFE05A8C);
            }
            if (pk.weapon == W_SPREAD) {
                for (let k = -1; k <= 1; k++) {
                    this.ellipse(px + <f64>k * 11, py, 4, 4);
                }
            } else if (pk.weapon == W_RAPID) {
                this.rect(px - 10, py - 7, 6, 14);
                this.rect(px + 4, py - 7, 6, 14);
            } else {
                this.rect(px - 18, py - 3, 36, 6);
            }
            this.paint(renderer, 0xFF2A2420);
        }

        // enemy shots
        for (let i = 0; i < this.shots.length; i++) {
            let sh = this.shots[i];
            let sx = sh.x - cam;
            let r: f64 = sh.big ? 16.0 : 8.0;
            this.ellipse(sx, sh.y, r * 1.8, r * 1.8);
            this.paint(renderer, 0x44FF5A2A);
            this.ellipse(sx, sh.y, r, r);
            this.paint(renderer, sh.big ? 0xFFFF8A3A : 0xFFFF5A3A);
            this.ellipse(sx, sh.y, r * 0.45, r * 0.45);
            this.paint(renderer, 0xFFFFE8C8);
        }

        // bullets
        for (let i = 0; i < this.bullets.length; i++) {
            let b = this.bullets[i];
            let bx = b.x - cam;
            let ang = Math.atan2(b.vy, b.vx);
            let ux = Math.cos(ang);
            let uy = Math.sin(ang);
            // glow then core, as two stretched capsules along the travel
            this.capsule(bx, b.y, ux, uy, 22, 9);
            this.paint(renderer, 0x5546E0D0);
            this.capsule(bx, b.y, ux, uy, 15, 4);
            this.paint(renderer, 0xFFE9FFFB);
        }

        // muzzle flash
        if (this.flash > 0 && this.bullets.length > 0) {
            let b = this.bullets[this.bullets.length - 1];
            let age = BULLET_LIFE - b.life;
            if (age < 0.06) {
                let fx2 = b.x - b.vx * age - cam;
                let fy2 = b.y - b.vy * age;
                this.ellipse(fx2, fy2, 26, 26);
                this.paint(renderer, 0x66FFD27A);
                this.ellipse(fx2, fy2, 13, 13);
                this.paint(renderer, 0xFFFFF4C8);
            }
        }

        // particles
        for (let i = 0; i < this.particles.length; i++) {
            let pt = this.particles[i];
            let px = pt.x - cam;
            if (px < -40 || px > SCREEN_W + 40) {
                continue;
            }
            let k = pt.life / pt.maxLife;
            let r = pt.size * (pt.grav < 0 ? (1.6 - k * 0.6) : (0.5 + 0.5 * k));
            this.ellipse(px, pt.y, r, r);
            let a = <i32>((<u32>pt.color >> 24) & 0xFF);
            let c = (<u32>pt.color & 0x00FFFFFF) | (<u32>(<f64>a * Math.min(1, k * 1.5)) << 24);
            this.paint(renderer, <Color>c);
        }
        renderer.restore();

        // touch controls, once a touch has been seen
        if (this.touchSeen && this.state == PLAYING) {
            this.ellipse(200, 900, 110, 110);
            this.paint(renderer, 0x22000000);
            if (this.stickId >= 0) {
                let d = Math.hypot(this.stickDX, this.stickDY);
                let k = d > 80 ? 80 / d : 1;
                this.ellipse(200 + this.stickDX * k, 900 + this.stickDY * k, 46, 46);
            } else {
                this.ellipse(200, 900, 46, 46);
            }
            this.paint(renderer, 0x55FFFFFF);
            this.ellipse(1620, 930, 88, 88);
            this.paint(renderer, this.fireTouchId >= 0 ? 0x88E0A645 : 0x44E0A645);
            this.ellipse(1810, 790, 72, 72);
            this.paint(renderer, 0x441B5C5A);
        }
    }

    drawEnemy(renderer: Renderer, e: Enemy): void {
        if (e.dead && e.deathT > 0.6) {
            return;
        }
        let sx = e.x - this.camX;
        if (sx < -300 || sx > SCREEN_W + 300) {
            return;
        }
        let inst = e.inst;
        let dt: f64 = 1.0 / 60.0;
        if (e.kind == DRONE) {
            this.ellipse(sx, GROUND_Y + 3, 60, 7);
            this.paint(renderer, 0x22402A15);
        } else {
            let rx: f64 = e.kind == CANNON ? 160.0 : (e.kind == CRAWLER ? 140.0 : 46.0);
            this.ellipse(sx, e.y + 3, rx, e.kind == RAIDER ? 8.0 : 12.0);
            this.paint(renderer, 0x40402A15);
        }
        if (inst == null) {
            this.rect(sx - 35, e.y - 260, 70, 260);
            this.paint(renderer, 0xFF8A4B33);
            return;
        }
        if (e.kind == CRAWLER || e.kind == DRONE) {
            let anim = e.walk;
            if (anim != null && !e.dead) {
                anim.advance(dt);
            }
        } else if (e.kind == RAIDER) {
            let walk = e.walk;
            if (walk != null && e.moving && !e.dead) {
                walk.advance(dt);
            }
            let shoot = e.shoot;
            if (shoot != null && e.shootT < 0.4) {
                shoot.advance(dt);
            }
        } else {
            let aim = e.aim;
            if (aim != null) {
                aim.setTimePercentage((e.angle - CANNON_MIN) / (CANNON_MAX - CANNON_MIN));
            }
        }
        inst.advance(0);

        renderer.save();
        if (e.dead) {
            // fall back and fade
            let t = e.deathT / 0.6;
            renderer.modulateOpacity(1 - t);
            renderer.transform(Mat2D.withTranslation(<f32>sx, <f32>(e.y - 20 * t)));
            renderer.transform(Mat2D.withRotation(<f32>(-e.facing * t * 0.9)));
            renderer.transform(Mat2D.withTranslation(<f32>-sx, <f32>-e.y));
        }
        if (e.flash > 0) {
            renderer.setColorModulation(0xFFFFD0C0);
        }
        if (e.kind == RAIDER) {
            let s = RAIDER_S;
            renderer.transform(Mat2D.withScaleAndTranslation(<f32>(s * -e.facing), <f32>s, <f32>sx, <f32>e.y));
            renderer.transform(Mat2D.withTranslation(<f32>-RAIDER_CX, <f32>-RAIDER_FEET));
        } else if (e.kind == CRAWLER) {
            let s = CRAWLER_S;
            renderer.transform(Mat2D.withScaleAndTranslation(<f32>(s * -e.facing), <f32>s, <f32>sx, <f32>e.y));
            renderer.transform(Mat2D.withTranslation(<f32>-CRAWLER_CX, <f32>-CRAWLER_FEET));
        } else if (e.kind == DRONE) {
            let s = DRONE_S;
            renderer.transform(Mat2D.withScaleAndTranslation(<f32>(s * -e.facing), <f32>s, <f32>sx, <f32>e.y));
            renderer.transform(Mat2D.withTranslation(<f32>-DRONE_CX, <f32>-DRONE_CY));
        } else {
            let s = CANNON_S;
            renderer.transform(Mat2D.withScaleAndTranslation(<f32>s, <f32>s, <f32>sx, <f32>e.y));
            renderer.transform(Mat2D.withTranslation(<f32>-CANNON_CX, <f32>-CANNON_FEET));
        }
        inst.draw(renderer);
        renderer.restore();
    }

    capsule(cx: f64, cy: f64, ux: f64, uy: f64, len: f64, r: f64): void {
        // a rounded bar centred on (cx, cy) along (ux, uy): a rotated
        // rectangle and a disc at each end, all wound the same way
        let nx = -uy * r;
        let ny = ux * r;
        let ax = cx - ux * len;
        let ay = cy - uy * len;
        let bx = cx + ux * len;
        let by = cy + uy * len;
        let p = this.path;
        p.moveTo(v(ax + nx, ay + ny));
        p.lineTo(v(ax - nx, ay - ny));
        p.lineTo(v(bx - nx, by - ny));
        p.lineTo(v(bx + nx, by + ny));
        p.close();
        this.ellipse(ax, ay, r, r);
        this.ellipse(bx, by, r, r);
    }
}
