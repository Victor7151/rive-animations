// glTF 2.0 binary (.glb) loader for animated characters (AnimaScript).
//
// Every primitive of every mesh node is merged into ONE vertex buffer and ONE
// index buffer so a whole model draws in a single call. Each vertex carries
// up to four indices into a matrix palette:
//   palette[0 .. nodeCount-1]           node world matrices (rigid parts)
//   palette[nodeCount + s*J + j]        skin s, joint j: world(joint) * inverseBind
// A rigid part points at its own node with weight 1; a skinned part points at
// its skin's joints. The renderer fills the palette each frame (see anim.as).
//
// Vertex layout, 56 bytes:
//   0  position  float32x3
//   12 normal    float32x3
//   24 palette   uint8x4
//   28 weights   float32x4
//   44 material  float32   (glTF material index, `materialMap[name]`, or `materialOverride`)
//   48 uv        float32x2
//
// Node, joint and skin indices in the returned Model are 1-based, as the Luau
// original's were, so anim.as and range.as index arrays with `i - 1`.
import { Box } from "rive/box";
import { Buffer } from "rive/buffer";
import { Dynamic } from "rive/dynamic";
import { formatNumber } from "rive/format";
import { parseJson as decodeJson } from "rive/json";
import { Mat4 } from "rive/mat4";

export let STRIDE: f64 = 56;

export class Channel {
    node: f64 = 0; // 1-based node index
    path: f64 = 0; // 1 translation, 2 rotation, 3 scale
    times: Array<f64> = new Array<f64>();
    values: Array<f64> = new Array<f64>(); // flat, `width` per key
    width: f64 = 0;
}

export class Clip {
    name: string = "";
    duration: f64 = 0;
    channels: Array<Channel> = new Array<Channel>();
}

export class Skin {
    joints: Array<f64> = new Array<f64>(); // 1-based node indices
    inverseBind: Array<Mat4> = new Array<Mat4>();
}

export class Model {
    vertices: ArrayBuffer? = null;
    vertexCount: f64 = 0;
    indices: ArrayBuffer? = null; // uint32
    indexCount: f64 = 0;
    nodeCount: f64 = 0;
    paletteSize: f64 = 0;
    names: Array<string> = new Array<string>();
    parents: Array<f64> = new Array<f64>(); // 0 for roots
    order: Array<f64> = new Array<f64>(); // parents before children
    rest: Array<f64> = new Array<f64>(); // 10 per node: tx ty tz qx qy qz qw sx sy sz
    skins: Array<Skin> = new Array<Skin>();
    clips: Map<string, Clip> = new Map<string, Clip>();
    clipNames: Array<string> = new Array<string>();
    materials: Array<string> = new Array<string>();
    minY: f64 = 0;
    maxY: f64 = 0;
}

// What `load` returns: the model, or why it failed.
export class Tuple2_4 {
    v0: Model? = null;
    v1: string? = null;

    constructor(v0: Model?, v1: string?) {
        this.v0 = v0;
        this.v1 = v1;
    }
}

// ---------------------------------------------------------------- JSON helpers

function num(d: Dynamic?, key: string, fallback: f64): f64 {
    let v = Dynamic.get(d, key);
    return v == null ? fallback : Dynamic.asNumber(v);
}

function has(d: Dynamic?, key: string): bool {
    return Dynamic.get(d, key) != null;
}

function str(d: Dynamic?, key: string, fallback: string): string {
    let v = Dynamic.get(d, key);
    return v == null ? fallback : Dynamic.asString(v);
}

function list(d: Dynamic?, key: string): Array<Dynamic?> {
    let v = Dynamic.get(d, key);
    return v == null ? new Array<Dynamic?>() : Dynamic.asArray(v);
}

function numbers(d: Dynamic?, key: string, fallback: Array<f64>): Array<f64> {
    let v = Dynamic.get(d, key);
    return v == null ? fallback : Dynamic.asNumbers(v);
}

// ---------------------------------------------------------------- accessors

function components(type: string): f64 {
    if (type == "SCALAR") return 1;
    if (type == "VEC2") return 2;
    if (type == "VEC3") return 3;
    if (type == "VEC4") return 4;
    if (type == "MAT4") return 16;
    return 1;
}

function componentBytes(ctype: f64): f64 {
    if (ctype == 5120 || ctype == 5121) return 1;
    if (ctype == 5122 || ctype == 5123) return 2;
    return 4;
}

class Ctx {
    gltf: Dynamic? = null;
    data: ArrayBuffer;
    src: DataView;
    bin: f64 = 0;
    accessors: Array<Dynamic?>;
    bufferViews: Array<Dynamic?>;

    constructor(gltf: Dynamic?, data: ArrayBuffer, bin: f64) {
        this.gltf = gltf;
        this.data = data;
        this.src = new DataView(data);
        this.bin = bin;
        this.accessors = list(gltf, "accessors");
        this.bufferViews = list(gltf, "bufferViews");
    }
}

class View {
    offset: f64 = 0;
    stride: f64 = 0;
    count: f64 = 0;
    ctype: f64 = 0;
    comps: f64 = 0;
}

function view(ctx: Ctx, index: f64): View {
    let i = <i32>index;
    if (i < 0 || i >= ctx.accessors.length) {
        abort("glb: missing accessor " + formatNumber(index));
    }
    let acc = ctx.accessors[i];
    if (has(acc, "sparse")) {
        abort("glb: sparse accessors are not supported");
    }
    let bv = ctx.bufferViews[<i32>num(acc, "bufferView", 0)];
    let v = new View();
    v.comps = components(str(acc, "type", "SCALAR"));
    v.ctype = num(acc, "componentType", 5126);
    v.count = num(acc, "count", 0);
    v.offset = ctx.bin + num(bv, "byteOffset", 0) + num(acc, "byteOffset", 0);
    v.stride = num(bv, "byteStride", v.comps * componentBytes(v.ctype));
    return v;
}

// Component c (0-based) of element i, as a number (normalized ints are not
// rescaled: only joints and indices are integers here).
function read(ctx: Ctx, v: View, i: f64, c: f64): f64 {
    let o = <i32>(v.offset + i * v.stride);
    let k = <i32>c;
    let t = v.ctype;
    let d = ctx.src;
    if (t == 5126) return <f64>d.getFloat32(o + k * 4, true);
    if (t == 5123) return <f64>d.getUint16(o + k * 2, true);
    if (t == 5125) return <f64>d.getUint32(o + k * 4, true);
    if (t == 5121) return <f64>d.getUint8(o + k);
    if (t == 5122) return <f64>d.getInt16(o + k * 2, true);
    return <f64>d.getInt8(o + k);
}

function floats(ctx: Ctx, index: f64): Array<f64> {
    let v = view(ctx, index);
    let comps = <i32>v.comps;
    let count = <i32>v.count;
    let out = new Array<f64>(count * comps);
    let n = 0;
    if (v.ctype == 5126) {
        // Fast path: float32, read directly (animation data is almost all this).
        let d = ctx.src;
        let base = <i32>v.offset;
        let stride = <i32>v.stride;
        for (let i = 0; i < count; i++) {
            let o = base + i * stride;
            for (let c = 0; c < comps; c++) {
                out[n++] = <f64>d.getFloat32(o + c * 4, true);
            }
        }
        return out;
    }
    for (let i = 0; i < count; i++) {
        for (let c = 0; c < comps; c++) {
            out[n++] = read(ctx, v, <f64>i, <f64>c);
        }
    }
    return out;
}

// ---------------------------------------------------------------- matrices

// Column-major TRS matrix.
export function trs(tx: f64, ty: f64, tz: f64, qx: f64, qy: f64, qz: f64, qw: f64, sx: f64, sy: f64, sz: f64): Mat4 {
    let xx = qx * qx, yy = qy * qy, zz = qz * qz;
    let xy = qx * qy, xz = qx * qz, yz = qy * qz;
    let wx = qw * qx, wy = qw * qy, wz = qw * qz;
    return Mat4.values(
        <f32>((1 - 2 * (yy + zz)) * sx), <f32>((2 * (xy + wz)) * sx), <f32>((2 * (xz - wy)) * sx), 0,
        <f32>((2 * (xy - wz)) * sy), <f32>((1 - 2 * (xx + zz)) * sy), <f32>((2 * (yz + wx)) * sy), 0,
        <f32>((2 * (xz + wy)) * sz), <f32>((2 * (yz - wx)) * sz), <f32>((1 - 2 * (xx + yy)) * sz), 0,
        <f32>tx, <f32>ty, <f32>tz, 1);
}

function matrixAt(f: Array<f64>, b: i32): Mat4 {
    return Mat4.values(
        <f32>f[b], <f32>f[b + 1], <f32>f[b + 2], <f32>f[b + 3],
        <f32>f[b + 4], <f32>f[b + 5], <f32>f[b + 6], <f32>f[b + 7],
        <f32>f[b + 8], <f32>f[b + 9], <f32>f[b + 10], <f32>f[b + 11],
        <f32>f[b + 12], <f32>f[b + 13], <f32>f[b + 14], <f32>f[b + 15]);
}

function nodeMatrix(n: Dynamic?): Mat4 {
    if (has(n, "matrix")) {
        return matrixAt(Dynamic.asNumbers(Dynamic.get(n, "matrix")), 0);
    }
    let t = numbers(n, "translation", [0, 0, 0]);
    let r = numbers(n, "rotation", [0, 0, 0, 1]);
    let s = numbers(n, "scale", [1, 1, 1]);
    return trs(t[0], t[1], t[2], r[0], r[1], r[2], r[3], s[0], s[1], s[2]);
}

// ---------------------------------------------------------------- load

let failure: string? = null;

function fail(message: string): Model? {
    failure = message;
    return null;
}

function build(data: ArrayBuffer, materialOverride: Box<f64>?, onlyNode: string?, materialMap: Map<string, f64>?): Model? {
    let size = Buffer.len(data);
    if (size < 20 || Buffer.readu32(data, 0) != 0x46546C67) {
        return fail("glb: not a binary glTF file");
    }
    if (Buffer.readu32(data, 4) != 2) {
        return fail("glb: unsupported version " + formatNumber(Buffer.readu32(data, 4)));
    }
    let jsonLen = Buffer.readu32(data, 12);
    let parsed = decodeJson(Buffer.readstring(data, 20, jsonLen));
    if (!parsed.ok) {
        return fail("glb: bad JSON chunk: " + (parsed.error != null ? parsed.error! : "?"));
    }
    let gltf = parsed.value;
    let binHeader = 20 + jsonLen;
    if (binHeader + 8 > size || Buffer.readu32(data, binHeader + 4) != 0x004E4942) {
        return fail("glb: missing BIN chunk");
    }
    let ctx = new Ctx(gltf, data, binHeader + 8);
    let required = list(gltf, "extensionsRequired");
    if (required.length > 0) {
        return fail("glb: requires unsupported extension " + Dynamic.toText(required[0]));
    }

    let nodes = list(gltf, "nodes");
    let meshes = list(gltf, "meshes");
    let gltfMaterials = list(gltf, "materials");
    let nodeCount = nodes.length;

    // Hierarchy and rest pose.
    let parents = new Array<f64>(nodeCount).fill(0);
    let names = new Array<string>(nodeCount).fill("");
    let rest = new Array<f64>(nodeCount * 10).fill(0);
    for (let k = 0; k < nodeCount; k++) {
        let n = nodes[k];
        let i = k + 1;
        names[k] = str(n, "name", "node" + i.toString());
        let children = list(n, "children");
        for (let c = 0; c < children.length; c++) {
            parents[<i32>Dynamic.asNumber(children[c])] = <f64>i;
        }
        let t = numbers(n, "translation", [0, 0, 0]);
        let r = numbers(n, "rotation", [0, 0, 0, 1]);
        let s = numbers(n, "scale", [1, 1, 1]);
        let o = k * 10;
        rest[o] = t[0]; rest[o + 1] = t[1]; rest[o + 2] = t[2];
        rest[o + 3] = r[0]; rest[o + 4] = r[1]; rest[o + 5] = r[2]; rest[o + 6] = r[3];
        rest[o + 7] = s[0]; rest[o + 8] = s[1]; rest[o + 9] = s[2];
    }
    // Parents before children (iterative: walk up to the first placed ancestor).
    let order = new Array<f64>();
    let placed = new Array<bool>(nodeCount).fill(false);
    let chain = new Array<i32>();
    for (let k = 1; k <= nodeCount; k++) {
        let i = k;
        chain.length = 0;
        while (i != 0 && !placed[i - 1]) {
            chain.push(i);
            i = <i32>parents[i - 1];
        }
        for (let c = chain.length - 1; c >= 0; c--) {
            placed[chain[c] - 1] = true;
            order.push(<f64>chain[c]);
        }
    }

    // Rest-pose world matrices, for bounds.
    let world = new Array<Mat4>(nodeCount);
    for (let k = 0; k < order.length; k++) {
        let i = <i32>order[k];
        let local = nodeMatrix(nodes[i - 1]);
        let p = <i32>parents[i - 1];
        world[i - 1] = p != 0 ? world[p - 1] * local : local;
    }

    // Skins.
    let skins = new Array<Skin>();
    let paletteSize = <f64>nodeCount;
    let gltfSkins = list(gltf, "skins");
    for (let k = 0; k < gltfSkins.length; k++) {
        let s = gltfSkins[k];
        let skin = new Skin();
        let joints = list(s, "joints");
        for (let j = 0; j < joints.length; j++) {
            skin.joints.push(Dynamic.asNumber(joints[j]) + 1);
        }
        if (has(s, "inverseBindMatrices")) {
            let f = floats(ctx, num(s, "inverseBindMatrices", 0));
            for (let j = 0; j < joints.length; j++) {
                skin.inverseBind.push(matrixAt(f, j * 16));
            }
        } else {
            for (let j = 0; j < joints.length; j++) {
                skin.inverseBind.push(Mat4.identity());
            }
        }
        skins.push(skin);
        paletteSize += <f64>joints.length;
    }
    if (paletteSize > 255) {
        return fail("glb: palette of " + formatNumber(paletteSize) + " matrices does not fit uint8 indices");
    }

    // Which nodes draw.
    let drawn = new Array<bool>(nodeCount).fill(false);
    for (let k = 0; k < nodeCount; k++) {
        let n = nodes[k];
        drawn[k] = has(n, "mesh") && (onlyNode == null || str(n, "name", "") == onlyNode!);
    }

    // Count geometry.
    let vertexCount: f64 = 0;
    let indexCount: f64 = 0;
    for (let k = 0; k < nodeCount; k++) {
        if (!drawn[k]) continue;
        let prims = list(meshes[<i32>num(nodes[k], "mesh", 0)], "primitives");
        for (let p = 0; p < prims.length; p++) {
            let prim = prims[p];
            if (num(prim, "mode", 4) != 4) {
                return fail("glb: only triangle lists are supported");
            }
            let attrs = Dynamic.get(prim, "attributes");
            let positions = view(ctx, num(attrs, "POSITION", 0)).count;
            vertexCount += positions;
            indexCount += has(prim, "indices") ? view(ctx, num(prim, "indices", 0)).count : positions;
        }
    }

    let vb = Buffer.create(vertexCount * STRIDE);
    let ib = Buffer.create(indexCount * 4);
    let dst = new DataView(vb);
    let dstI = new DataView(ib);
    let vBase: f64 = 0;
    let iBase: f64 = 0;
    let minY = Infinity;
    let maxY = -Infinity;

    // Skin palette offsets.
    let skinOffset = new Array<f64>();
    let off = <f64>nodeCount;
    for (let s = 0; s < skins.length; s++) {
        skinOffset.push(off);
        off += <f64>skins[s].joints.length;
    }

    for (let k = 0; k < nodeCount; k++) {
        if (!drawn[k]) continue;
        let n = nodes[k];
        let skinned = has(n, "skin");
        let skinBase = skinned ? skinOffset[<i32>num(n, "skin", 0)] : 0;
        let rigid = world[k];
        let prims = list(meshes[<i32>num(n, "mesh", 0)], "primitives");
        for (let p = 0; p < prims.length; p++) {
            let prim = prims[p];
            let attrs = Dynamic.get(prim, "attributes");
            let pos = view(ctx, num(attrs, "POSITION", 0));
            if (pos.ctype != 5126) {
                return fail("glb: POSITION must be float32");
            }
            let nrm: View? = has(attrs, "NORMAL") ? view(ctx, num(attrs, "NORMAL", 0)) : null;
            let jnt: View? = skinned && has(attrs, "JOINTS_0") ? view(ctx, num(attrs, "JOINTS_0", 0)) : null;
            let wgt: View? = skinned && has(attrs, "WEIGHTS_0") ? view(ctx, num(attrs, "WEIGHTS_0", 0)) : null;
            let uv: View? = has(attrs, "TEXCOORD_0") ? view(ctx, num(attrs, "TEXCOORD_0", 0)) : null;
            let material = materialOverride != null ? materialOverride!.value : num(prim, "material", 0);
            if (materialOverride == null && materialMap != null && has(prim, "material")) {
                let m = gltfMaterials[<i32>num(prim, "material", 0)];
                let key = str(m, "name", "");
                if (materialMap!.has(key)) {
                    material = materialMap!.get(key);
                }
            }
            let count = <i32>pos.count;
            let src = ctx.src;
            let mat = <f32>material;
            let pOff = <i32>pos.offset, pStride = <i32>pos.stride;
            for (let v = 0; v < count; v++) {
                let o = (<i32>vBase + v) * 56;
                let po = pOff + v * pStride;
                let x = src.getFloat32(po, true);
                let y = src.getFloat32(po + 4, true);
                let z = src.getFloat32(po + 8, true);
                dst.setFloat32(o, x, true);
                dst.setFloat32(o + 4, y, true);
                dst.setFloat32(o + 8, z, true);
                if (nrm != null) {
                    let no = <i32>nrm.offset + v * <i32>nrm.stride;
                    dst.setFloat32(o + 12, src.getFloat32(no, true), true);
                    dst.setFloat32(o + 16, src.getFloat32(no + 4, true), true);
                    dst.setFloat32(o + 20, src.getFloat32(no + 8, true), true);
                } else {
                    dst.setFloat32(o + 16, 1, true);
                }
                if (jnt != null && wgt != null) {
                    let wo = <i32>wgt.offset + v * <i32>wgt.stride;
                    let fv = <f64>v;
                    for (let c = 0; c < 4; c++) {
                        dst.setUint8(o + 24 + c, <u8>(<i32>skinBase + <i32>read(ctx, jnt, fv, <f64>c)));
                        let w = wgt.ctype == 5126 ? src.getFloat32(wo + c * 4, true) : <f32>read(ctx, wgt, fv, <f64>c);
                        dst.setFloat32(o + 28 + c * 4, w, true);
                    }
                } else {
                    dst.setUint8(o + 24, <u8>k);
                    dst.setFloat32(o + 28, 1, true);
                }
                // Rest bounds; every 5th vertex is plenty. glTF ignores a skinned
                // mesh's node transform: its bind-pose positions are already in
                // model space.
                if (v % 5 == 0) {
                    let py = skinned ? <f64>y : <f64>rigid.transformPoint(x, y, z).y;
                    if (py < minY) minY = py;
                    if (py > maxY) maxY = py;
                }
                dst.setFloat32(o + 44, mat, true);
                if (uv != null) {
                    if (uv.ctype == 5126) {
                        let uo = <i32>uv.offset + v * <i32>uv.stride;
                        dst.setFloat32(o + 48, src.getFloat32(uo, true), true);
                        dst.setFloat32(o + 52, src.getFloat32(uo + 4, true), true);
                    } else {
                        dst.setFloat32(o + 48, <f32>read(ctx, uv, <f64>v, 0), true);
                        dst.setFloat32(o + 52, <f32>read(ctx, uv, <f64>v, 1), true);
                    }
                }
            }
            if (has(prim, "indices")) {
                let idx = view(ctx, num(prim, "indices", 0));
                let ic = <i32>idx.count;
                let ib0 = <i32>iBase, vb0 = <u32>vBase;
                for (let j = 0; j < ic; j++) {
                    dstI.setUint32((ib0 + j) * 4, vb0 + <u32>read(ctx, idx, <f64>j, 0), true);
                }
                iBase += idx.count;
            } else {
                let ib0 = <i32>iBase, vb0 = <u32>vBase;
                for (let j = 0; j < count; j++) {
                    dstI.setUint32((ib0 + j) * 4, vb0 + <u32>j, true);
                }
                iBase += pos.count;
            }
            vBase += pos.count;
        }
    }

    // Animation clips.
    let clips = new Map<string, Clip>();
    let clipNames = new Array<string>();
    let animations = list(gltf, "animations");
    for (let a = 0; a < animations.length; a++) {
        let anim = animations[a];
        let clip = new Clip();
        clip.name = str(anim, "name", "clip" + (a + 1).toString());
        let samplers = list(anim, "samplers");
        let channels = list(anim, "channels");
        for (let c = 0; c < channels.length; c++) {
            let ch = channels[c];
            let target = Dynamic.get(ch, "target");
            let pathName = str(target, "path", "");
            let path: f64 = pathName == "translation" ? 1 : pathName == "rotation" ? 2 : pathName == "scale" ? 3 : 0;
            if (path == 0 || !has(target, "node")) {
                continue; // morph weights and pointer targets are skipped
            }
            let sampler = samplers[<i32>num(ch, "sampler", 0)];
            let times = floats(ctx, num(sampler, "input", 0));
            let outView = view(ctx, num(sampler, "output", 0));
            let width = outView.comps;
            let values = floats(ctx, num(sampler, "output", 0));
            if (str(sampler, "interpolation", "LINEAR") == "CUBICSPLINE") {
                // Keep only the value of each in/value/out triple.
                let stripped = new Array<f64>();
                let w = <i32>width;
                for (let k = 0; k < times.length; k++) {
                    for (let e = 0; e < w; e++) {
                        stripped.push(values[(k * 3 + 1) * w + e]);
                    }
                }
                values = stripped;
            }
            if (times.length > 0 && times[times.length - 1] > clip.duration) {
                clip.duration = times[times.length - 1];
            }
            let channel = new Channel();
            channel.node = num(target, "node", 0) + 1;
            channel.path = path;
            channel.times = times;
            channel.values = values;
            channel.width = width;
            clip.channels.push(channel);
        }
        clips.set(clip.name, clip);
        clipNames.push(clip.name);
    }

    let materials = new Array<string>();
    for (let m = 0; m < gltfMaterials.length; m++) {
        materials.push(str(gltfMaterials[m], "name", "?"));
    }

    let model = new Model();
    model.vertices = vb;
    model.vertexCount = vertexCount;
    model.indices = ib;
    model.indexCount = indexCount;
    model.nodeCount = <f64>nodeCount;
    model.paletteSize = paletteSize;
    model.names = names;
    model.parents = parents;
    model.order = order;
    model.rest = rest;
    model.skins = skins;
    model.clips = clips;
    model.clipNames = clipNames;
    model.materials = materials;
    model.minY = minY;
    model.maxY = maxY;
    return model;
}

// Parses a .glb. Returns the model, or null and an error message.
// `onlyNode` keeps just the mesh node with that name.
// `materialMap` turns glTF material names into the material number the shader sees.
export function load(data: ArrayBuffer, materialOverride: Box<f64>? = null, onlyNode: string? = null, materialMap: Map<string, f64>? = null): Tuple2_4 {
    failure = null;
    let model = build(data, materialOverride, onlyNode, materialMap);
    if (model == null) {
        return new Tuple2_4(null, failure != null ? failure! : "glb: load failed");
    }
    return new Tuple2_4(model, null);
}
