import { Mat4 } from "rive/mat4";

import * as GLTF from "gltf";
export class State {
    model: GLTF.Model? = null;
    pose: Array<f64> = new Array<f64>();
    world: Array<Mat4> = new Array<Mat4>();
    
    constructor(model: GLTF.Model? = null, pose: Array<f64> = new Array<f64>(), world: Array<Mat4> = new Array<Mat4>()) {
        this.model = model;
        this.pose = pose;
        this.world = world;
    }
}
export function new_(model: GLTF.Model): State {
    let pose: Array<f64> = model.rest.slice(0);
    let world: Array<Mat4> = new Array<Mat4>(<i32>(model.nodeCount));
    let __to0: f64 = model.nodeCount;
    for (let i: f64 = 1; i <= __to0; i += 1) {
        world[<i32>(i) - 1] = Mat4.identity();
    }
    return new State(model, pose, world);
}
export function reset(s: State): void {
    let rest: Array<f64> = s.model!.rest;
    for (let i = 0; i < rest.length; i++) {
        s.pose[i] = rest[i];
    }
}
function findKey(times: Array<f64>, t: f64): f64 {
    let lo: f64 = 1;
    let hi: f64 = <f64>(times.length);
    if (t <= times[0]) {
        return 1;
    }
    if (t >= times[<i32>(hi) - 1]) {
        return hi;
    }
    while (hi - lo > 1) {
        let mid: f64 = Math.floor((lo + hi) / 2);
        if (times[<i32>(mid) - 1] <= t) {
            lo = mid;
        } else {
            hi = mid;
        }
    }
    return lo;
}
export function apply(s: State, clip: GLTF.Clip, t: f64, weight: f64): void {
    if (weight <= 0) {
        return;
    }
    let pose: Array<f64> = s.pose;
    for (let __i1 = 0; __i1 < clip.channels.length; __i1++) {
        let ch: GLTF.Channel = clip.channels[__i1];
        let times: Array<f64> = ch.times;
        let values: Array<f64> = ch.values;
        let w: f64 = ch.width;
        let k: f64 = findKey(times, t);
        let k2: f64 = Math.min(k + 1, <f64>(times.length));
        let f: f64 = 0;
        if (k2 != k) {
            f = Math.min(Math.max((t - times[<i32>(k) - 1]) / (times[<i32>(k2) - 1] - times[<i32>(k) - 1]), 0), 1);
        }
        let a: f64 = (k - 1) * w;
        let b: f64 = (k2 - 1) * w;
        let o: f64 = (ch.node - 1) * 10;
        if (ch.path == 2) {
            let ax: f64 = values[<i32>(a + 1) - 1];
            let ay: f64 = values[<i32>(a + 2) - 1];
            let az: f64 = values[<i32>(a + 3) - 1];
            let aw: f64 = values[<i32>(a + 4) - 1];
            let bx: f64 = values[<i32>(b + 1) - 1];
            let by: f64 = values[<i32>(b + 2) - 1];
            let bz: f64 = values[<i32>(b + 3) - 1];
            let bw: f64 = values[<i32>(b + 4) - 1];
            if (ax * bx + ay * by + az * bz + aw * bw < 0) {
                let __a0: f64 = -bx;
                let __a1: f64 = -by;
                let __a2: f64 = -bz;
                let __a3: f64 = -bw;
                bx = __a0;
                by = __a1;
                bz = __a2;
                bw = __a3;
            }
            let x: f64 = ax + (bx - ax) * f;
            let y: f64 = ay + (by - ay) * f;
            let z: f64 = az + (bz - az) * f;
            let q: f64 = aw + (bw - aw) * f;
            if (weight < 1) {
                let cx: f64 = pose[<i32>(o + 4) - 1];
                let cy: f64 = pose[<i32>(o + 5) - 1];
                let cz: f64 = pose[<i32>(o + 6) - 1];
                let cw: f64 = pose[<i32>(o + 7) - 1];
                if (cx * x + cy * y + cz * z + cw * q < 0) {
                    let __a4: f64 = -x;
                    let __a5: f64 = -y;
                    let __a6: f64 = -z;
                    let __a7: f64 = -q;
                    x = __a4;
                    y = __a5;
                    z = __a6;
                    q = __a7;
                }
                let __a8: f64 = cx + (x - cx) * weight;
                let __a9: f64 = cy + (y - cy) * weight;
                let __a10: f64 = cz + (z - cz) * weight;
                let __a11: f64 = cw + (q - cw) * weight;
                x = __a8;
                y = __a9;
                z = __a10;
                q = __a11;
            }
            let len: f64 = Math.sqrt(x * x + y * y + z * z + q * q);
            if (len > 0) {
                let __a12: f64 = x / len;
                let __a13: f64 = y / len;
                let __a14: f64 = z / len;
                let __a15: f64 = q / len;
                pose[<i32>(o + 4) - 1] = __a12;
                pose[<i32>(o + 5) - 1] = __a13;
                pose[<i32>(o + 6) - 1] = __a14;
                pose[<i32>(o + 7) - 1] = __a15;
            }
        } else {
            let base: f64 = (ch.path == 1 ? o + 1 : o + 8);
            for (let c: f64 = 1; c <= 3; c += 1) {
                let v: f64 = values[<i32>(a + c) - 1] + (values[<i32>(b + c) - 1] - values[<i32>(a + c) - 1]) * f;
                pose[<i32>(base + c - 1) - 1] = pose[<i32>(base + c - 1) - 1] + (v - pose[<i32>(base + c - 1) - 1]) * weight;
            }
        }
    }
}
export function writePalette(s: State, object: Mat4, out: ArrayBuffer): void {
    let model: GLTF.Model = s.model!;
    let pose: Array<f64> = s.pose;
    let world: Array<Mat4> = s.world;
    let parents: Array<f64> = model.parents;
    for (let __i2 = 0; __i2 < model.order.length; __i2++) {
        let i: f64 = model.order[__i2];
        let o: f64 = (i - 1) * 10;
        let local_: Mat4 = GLTF.trs(pose[<i32>(o + 1) - 1], pose[<i32>(o + 2) - 1], pose[<i32>(o + 3) - 1], pose[<i32>(o + 4) - 1], pose[<i32>(o + 5) - 1], pose[<i32>(o + 6) - 1], pose[<i32>(o + 7) - 1], pose[<i32>(o + 8) - 1], pose[<i32>(o + 9) - 1], pose[<i32>(o + 10) - 1]);
        let p: f64 = parents[<i32>(i) - 1];
        if (p != 0) {
            Mat4.multiply(world[<i32>(i) - 1], world[<i32>(p) - 1], local_);
        } else {
            Mat4.multiply(world[<i32>(i) - 1], Mat4.identity(), local_);
        }
    }
    let tmp: Mat4 = Mat4.identity();
    let __to3: f64 = model.nodeCount;
    for (let i: f64 = 1; i <= __to3; i += 1) {
        Mat4.multiply(tmp, object, world[<i32>(i) - 1]);
        tmp.writeToBuffer(out, <u32>((i - 1) * 64));
    }
    let slot: f64 = model.nodeCount;
    for (let __i4 = 0; __i4 < model.skins.length; __i4++) {
        let skin: GLTF.Skin = model.skins[__i4];
        for (let __i5 = 0; __i5 < skin.joints.length; __i5++) {
            let k: f64 = __i5 + 1;
            let j: f64 = skin.joints[__i5];
            Mat4.multiply(tmp, world[<i32>(j) - 1], skin.inverseBind[<i32>(k) - 1]);
            Mat4.multiply(tmp, object, tmp);
            tmp.writeToBuffer(out, <u32>(slot * 64));
            slot += 1;
        }
    }
}
