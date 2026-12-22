// Vesper's scene, live in the browser: the app's own flower and dragons (exported by
// `BloomPreview --webexport` into ../scene), drawn with three.js. The glow and backdrop shaders and the
// dragons' swim are ported from the app (WordTexture.glowMaterial, BloomScene, DragonNode), so it
// looks and moves the way the app does.

import * as THREE from '../vendor/three-r188/build/three.module.js';
import { EffectComposer } from '../vendor/three-r188/examples/jsm/postprocessing/EffectComposer.js';
import { RenderPass } from '../vendor/three-r188/examples/jsm/postprocessing/RenderPass.js';
import { UnrealBloomPass } from '../vendor/three-r188/examples/jsm/postprocessing/UnrealBloomPass.js';
import { ShaderPass } from '../vendor/three-r188/examples/jsm/postprocessing/ShaderPass.js';
import { OutputPass } from '../vendor/three-r188/examples/jsm/postprocessing/OutputPass.js';
import { inflateRaw } from './inflate.js';

const V3 = THREE.Vector3;
export const clamp = (x, a, b) => Math.min(Math.max(x, a), b);
export const smoothstep = (a, b, x) => { const t = clamp((x - a) / (b - a), 0, 1); return t * t * (3 - 2 * t); };
export const mix = (a, b, t) => a + (b - a) * t;
const easeOutCubic = (x) => 1 - Math.pow(1 - clamp(x, 0, 1), 3);
const easeOutBack = (x) => { const c1 = 1.4, c3 = c1 + 1; return 1 + c3 * Math.pow(x - 1, 3) + c1 * Math.pow(x - 1, 2); };

/** A small seeded random source (the page's own; the app's SplitMix64 isn't needed here). */
export function random(seed) {
  let a = seed >>> 0;
  const next = () => {
    a = (a + 0x6D2B79F5) >>> 0;
    let t = a;
    t = Math.imul(t ^ (t >>> 15), t | 1);
    t ^= t + Math.imul(t ^ (t >>> 7), t | 61);
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
  return { next, range: (lo, hi) => lo + (hi - lo) * next() };
}

// ---------------------------------------------------------------------------------------------
// Shaders

const WORDS_VERT = /* glsl */`
uniform vec2 texScale;
attribute vec4 vcol;
varying vec4 vColor;
varying vec2 vUv;
varying vec3 vWorld;
varying vec3 vNormal;
void main() {
  vColor = vcol;
  vNormal = normalMatrix * normal;                   // only the stem's meshes come with normals
  vUv = uv * texScale;
  vec4 w = modelMatrix * vec4(position, 1.0);
  vWorld = w.xyz;
  gl_Position = projectionMatrix * viewMatrix * w;
}`;

// WordTexture.glowMaterial's fragment modifier. The texture is premultiplied on upload, so its red
// channel is brightness × coverage, as SceneKit's was.
const WORDS_FRAG = /* glsl */`
uniform sampler2D map;
uniform float gain, hot, pulse, reveal, wave, waveY, fade, tube;
uniform vec3 tintMul;
varying vec4 vColor;
varying vec2 vUv;
varying vec3 vWorld;
varying vec3 vNormal;
void main() {
  vec4 t = texture2D(map, vUv);
  float a = t.a * vColor.a;
  if (a * fade < 0.1) discard;
  float flash = 0.0;
  if (reveal < 500.0) {
    vec2 cell = floor(vUv * vec2(30.0, 40.0));
    float h = fract(sin(dot(cell, vec2(12.9898, 78.233))) * 43758.5453);
    float edge = reveal - h * 0.28;
    if (vWorld.y > edge) discard;
    flash = 1.0 - smoothstep(0.0, 0.18, edge - vWorld.y);
  }
  float lum = max(t.r, 0.0005);
  vec3 tint = vColor.rgb * tintMul;
  float burn = smoothstep(0.93, 1.0, lum / max(a, 0.001)) * smoothstep(0.45, 0.85, a);
  float dy = (vWorld.y - waveY) / 0.3;               // squared by hand: pow() of a negative is undefined
  float band = wave * exp(-dy * dy);
  float g = gain * (1.0 + pulse + band * 1.4);
  if (tube > 0.0) {                                  // the stem: lit from the upper left, so it looks round
    float key = max(dot(normalize(vNormal), vec3(-0.6, 0.45, 0.66)), 0.0);
    g *= mix(1.0, 0.5 + 1.1 * key * key, tube);
  }
  vec3 col = tint * lum * g + mix(tint, vec3(1.0), 0.6) * burn * hot * (1.0 + 1.6 * pulse + band) * a;
  col += mix(tint, vec3(1.0), 0.45) * lum * (0.55 * pulse + 0.8 * band);
  col += mix(normalize(tint + 0.001) * 1.7, vec3(1.0), 0.55) * flash * 2.4 * a;
  gl_FragColor = vec4(col * fade, a * fade);
}`;

const SOLID_VERT = /* glsl */`
void main() { gl_Position = projectionMatrix * modelViewMatrix * vec4(position, 1.0); }`;
const SOLID_FRAG = /* glsl */`
uniform vec3 tintMul;
uniform float gain, pulse, fade;
void main() {
  if (fade < 0.02) discard;
  gl_FragColor = vec4(tintMul * gain * (1.0 + pulse) * fade, fade);
}`;

// BloomScene.setupBackdrop: the album's two colours swirling like slow smoke, a pool of light behind
// the flower, the bar's ripple, the edges falling away, and a fine grain against banding.
const BACKDROP_VERT = /* glsl */`
varying vec2 vNdc;
void main() { vNdc = position.xy; gl_Position = vec4(position.xy, 0.9999, 1.0); }`;
const BACKDROP_FRAG = /* glsl */`
uniform vec3 c0, c1;
uniform float beat, heading, flow, ring, ripple, aspect;
uniform vec2 focus;
varying vec2 vNdc;
void main() {
  vec2 p = vec2(vNdc.x * aspect, vNdc.y);
  float f = flow;
  float az = heading + p.x * 0.55;
  vec2 q = p * 0.8;
  float w1 = sin(q.x * 1.1 + f * 0.83 + 1.7 * sin(q.y * 0.9 - f * 0.51 + heading));
  float w2 = sin(q.y * 1.35 - f * 0.67 + 1.4 * sin(q.x * 0.75 + f * 0.43));
  float g = 0.5 + 0.26 * sin(az + 0.9 * sin(f * 0.19)) + 0.26 * w1 * w2 + 0.12 * w1 - 0.12 * p.y;
  g = smoothstep(0.0, 1.0, clamp(g, 0.0, 1.0));
  vec3 a = sqrt(max(c0, vec3(0.0)));
  vec3 b = sqrt(max(c1, vec3(0.0)));
  vec3 col = mix(a, b, g);
  col *= col;
  vec2 d = (p - focus) * vec2(0.75, 1.0);
  float r = length(d);
  col *= 0.72 + (0.62 + 0.4 * beat) * exp(-r * r * 0.9);
  float front = 0.3 + ring * 2.6;
  float width = 0.22 + ring * 0.45;
  float dr = (r - front) / width;                     // squared by hand: pow() of a negative is undefined
  float wv = exp(-dr * dr) * ripple * max(0.0, 1.0 - ring / 1.2);
  col *= 1.0 + 0.35 * wv;
  col *= 0.5 + 0.5 * (1.0 - smoothstep(0.25, 1.8, length(p * vec2(0.62, 1.0))));
  col *= 1.0 + 0.32 * beat;
  vec2 fc = floor(gl_FragCoord.xy);
  float n = fract(sin(dot(fc, vec2(12.9898, 78.233))) * 43758.5453) + fract(sin(dot(fc, vec2(39.3468, 11.1353))) * 24634.6345) - 1.0;
  col += n * 0.0086 * pow(max(col, vec3(1e-4)), vec3(0.545));
  gl_FragColor = vec4(max(col, vec3(0.0)), 1.0);
}`;

// Letters of the title as glowing sprites (the launch particles and the fire).
const SPRITE_VERT = /* glsl */`
attribute float size;
attribute vec4 tint;
attribute float frame;
attribute float spin;
uniform float scale;
varying vec4 vTint;
varying float vFrame;
varying float vSpin;
void main() {
  vTint = tint; vFrame = frame; vSpin = spin;
  vec4 mv = modelViewMatrix * vec4(position, 1.0);
  gl_PointSize = size * scale / max(-mv.z, 0.01);
  gl_Position = projectionMatrix * mv;
}`;
const SPRITE_FRAG = /* glsl */`
uniform sampler2D map;
uniform float frames, boost;
varying vec4 vTint;
varying float vFrame;
varying float vSpin;
void main() {
  vec2 pc = gl_PointCoord - 0.5;
  float c = cos(vSpin), s = sin(vSpin);
  pc = vec2(c * pc.x - s * pc.y, s * pc.x + c * pc.y) + 0.5;
  if (pc.x < 0.0 || pc.x > 1.0 || pc.y < 0.0 || pc.y > 1.0) discard;
  vec4 t = vFrame < 0.0 ? vec4(1.0 - smoothstep(0.0, 1.0, length(pc - 0.5) * 2.0)) : texture2D(map, vec2((vFrame + pc.x) / frames, pc.y));
  gl_FragColor = vec4(vTint.rgb * t.a * vTint.a * boost, 0.0);
}`;

// After the bloom: SceneKit's vignette, in linear light before the sRGB output.
const VIGNETTE = {
  uniforms: { tDiffuse: { value: null }, amount: { value: 0.35 }, power: { value: 0.8 }, aspect: { value: 1.6 } },
  vertexShader: /* glsl */`varying vec2 vUv; void main() { vUv = uv; gl_Position = projectionMatrix * modelViewMatrix * vec4(position, 1.0); }`,
  fragmentShader: /* glsl */`
uniform sampler2D tDiffuse;
uniform float amount, power, aspect;
varying vec2 vUv;
void main() {
  vec4 c = texture2D(tDiffuse, vUv);
  vec2 p = (vUv - 0.5) * 2.0;
  float r = length(p * vec2(1.0, 1.0 / max(aspect, 0.4))) / 1.2;
  c.rgb *= 1.0 - amount * pow(smoothstep(0.35, 1.25, r), power);
  gl_FragColor = c;
}`,
};

// ---------------------------------------------------------------------------------------------
// Loading

async function loadBin(url) {
  const res = await fetch(url);
  if (!res.ok) throw new Error(`could not load ${url}`);
  let unpack = null;
  try { unpack = res.body && new DecompressionStream('deflate-raw'); } catch { /* an older browser */ }
  if (unpack) return new Response(res.body.pipeThrough(unpack)).arrayBuffer();
  return inflateRaw(new Uint8Array(await res.arrayBuffer())).buffer;
}

function loadTexture(url, renderer, repeat) {
  return new Promise((resolve, reject) => {
    new THREE.TextureLoader().load(url, (t) => {
      // As SceneKit had them: premultiplied sRGB, decoded to linear light when sampled (so a word's
      // brightness 0.7 glows as 0.46), and the mipmaps average correctly.
      t.colorSpace = THREE.SRGBColorSpace;
      t.premultiplyAlpha = true;
      t.flipY = false;                        // SceneKit's texture coordinates start at the top
      t.wrapS = t.wrapT = repeat ? THREE.RepeatWrapping : THREE.ClampToEdgeWrapping;
      t.minFilter = THREE.LinearMipmapLinearFilter;
      t.magFilter = THREE.LinearFilter;
      t.anisotropy = Math.min(8, renderer.capabilities.getMaxAnisotropy());
      resolve(t);
    }, undefined, () => reject(new Error(`could not load ${url}`)));
  });
}

// ---------------------------------------------------------------------------------------------
// The scene

// Raise this with every new export (and the preloads in index.html), so a browser never pairs an old
// scene.json with a new scene.bin.
const SCENE_VERSION = '?v=4';

/**
 * Builds the scene into `canvas`. Resolves to a controller the story drives every frame.
 * opts: { base: 'scene/', mobile: bool }
 */
export async function createVesper(canvas, opts = {}) {
  const base = opts.base ?? 'scene/';
  const mobile = !!opts.mobile;
  const renderer = new THREE.WebGLRenderer({ canvas, antialias: false, alpha: false, powerPreference: 'high-performance' });
  renderer.toneMapping = THREE.NoToneMapping;
  renderer.outputColorSpace = THREE.SRGBColorSpace;
  renderer.setClearColor(0x000000, 1);

  const [json, bin] = await Promise.all([
    fetch(base + 'scene.json' + SCENE_VERSION).then((r) => { if (!r.ok) throw new Error('scene.json'); return r.json(); }),
    loadBin(base + 'scene.bin' + SCENE_VERSION),
  ]);
  const textures = await Promise.all(json.textures.map((t, i) =>
    loadTexture(base + t.file, renderer, i !== json.fire.sheet)));

  // Shared uniforms: the beat's glow and the band of light reach everything at once.
  const U = {
    pulse: { value: 0 }, stemPulse: { value: 0 }, wave: { value: 0 }, waveY: { value: -100 },
    reveal: { value: 1000 }, solidPulse: { value: 0 },
  };

  // Materials, as exported. `uniq(mat, fade)` gives a copy with its own fade (a dragon, a petal).
  const proto = json.materials.map((m) => {
    if (m.kind === 'words') {
      return new THREE.ShaderMaterial({
        vertexShader: WORDS_VERT, fragmentShader: WORDS_FRAG,
        uniforms: {
          map: { value: textures[m.tex] }, texScale: { value: new THREE.Vector2(m.texScale[0], m.texScale[1]) },
          gain: { value: m.gain }, hot: { value: m.hot }, tintMul: { value: new V3(...m.tint) },
          pulse: U.pulse, wave: U.wave, waveY: U.waveY, reveal: { value: 1000 }, fade: { value: 1 },
          tube: { value: m.tube ?? 0 },
        },
        transparent: true, premultipliedAlpha: true, blending: THREE.NormalBlending,
        depthWrite: m.depthWrite, side: m.doubleSided ? THREE.DoubleSide : THREE.FrontSide,
      });
    }
    return new THREE.ShaderMaterial({
      vertexShader: SOLID_VERT, fragmentShader: SOLID_FRAG,
      uniforms: { tintMul: { value: new V3(...(m.tint ?? [1, 1, 1])) }, gain: { value: m.gain ?? 1 },
                  pulse: { value: 0 }, fade: { value: 1 } },
      transparent: true, premultipliedAlpha: true, blending: THREE.NormalBlending,
      depthWrite: m.depthWrite, side: m.doubleSided ? THREE.DoubleSide : THREE.FrontSide,
    });
  });
  const isWords = (m) => !!m.uniforms.reveal;
  // How bright the words glow, all at once: turned down for close-ups, where many rows overlap.
  const wordGains = proto.filter(isWords).map((m) => ({ u: m.uniforms.gain, base: m.uniforms.gain.value }));
  let exposure = 1;
  // The page's bloom pass weighs green far above pink, so at the petals' brightness the stem and leaves
  // would blur into a neon haze: they are drawn dimmer here, and lift less on the beat.
  const STEM = { gain: 0.62, pulse: 0.55 };
  const stemGains = new Map();
  function stemGain(i) {
    if (!stemGains.has(i)) {
      const base = proto[i].uniforms.gain.value * STEM.gain, u = { value: base };
      wordGains.push({ u, base });
      stemGains.set(i, u);
    }
    return stemGains.get(i);
  }
  /** A copy of material `i` with its own fade (and, for the flower, the shared reveal). */
  function instance(i, fade, reveal, stem = false) {
    const m = proto[i].clone();
    m.uniforms = { ...proto[i].uniforms, fade };
    if (isWords(m)) {
      m.uniforms.pulse = U.pulse; m.uniforms.wave = U.wave; m.uniforms.waveY = U.waveY;
      m.uniforms.reveal = reveal ?? { value: 1000 };
      if (stem) { m.uniforms.gain = stemGain(i); m.uniforms.pulse = U.stemPulse; }
    }
    return m;
  }

  // Geometry, straight from the exported buffers.
  const geometries = json.meshes.map((m) => {
    const g = new THREE.BufferGeometry();
    g.setAttribute('position', new THREE.BufferAttribute(new Float32Array(bin, m.pos, m.vc * 3), 3));
    g.setAttribute('vcol', m.col >= 0 ? new THREE.BufferAttribute(new Float32Array(bin, m.col, m.vc * 4), 4)
                                       : new THREE.BufferAttribute(new Float32Array(m.vc * 4).fill(1), 4));
    g.setAttribute('uv', m.uv >= 0 ? new THREE.BufferAttribute(new Float32Array(bin, m.uv, m.vc * 2), 2)
                                    : new THREE.BufferAttribute(new Float32Array(m.vc * 2), 2));
    if (m.nrm >= 0) g.setAttribute('normal', new THREE.BufferAttribute(new Float32Array(bin, m.nrm, m.vc * 3), 3));
    g.setIndex(new THREE.BufferAttribute(m.i16 ? new Uint16Array(bin, m.idx, m.ic) : new Uint32Array(bin, m.idx, m.ic), 1));
    g.computeBoundingSphere();
    return g;
  });

  const scene = new THREE.Scene();
  const camera = new THREE.PerspectiveCamera(json.camera.fov, 1, 0.1, 80);

  // The node tree. Every node keeps the exported local matrix; the moving ones are set each frame.
  const nodes = json.nodes.map((n) => {
    const o = new THREE.Object3D();
    o.matrixAutoUpdate = false;
    o.matrix.fromArray(n.m);
    o.visible = !n.h;
    return o;
  });
  json.nodes.forEach((n, i) => { (n.p >= 0 ? nodes[n.p] : scene).add(nodes[i]); });

  // Who owns which node: each dragon's subtree gets its own materials (so the ridden one can fade),
  // each petal its own (so a falling one can fade), the rest of the flower shares.
  const owner = new Array(nodes.length).fill(null);
  const flowerFade = { value: 1 };
  const reveal = { value: 1000 };
  const mark = (i, tag) => { owner[i] = tag; json.nodes.forEach((n, k) => { if (n.p === i) mark(k, tag); }); };
  const fl = json.flower;
  mark(fl.holder, { kind: 'stem', fade: flowerFade });
  mark(fl.pivot, { kind: 'flower', fade: flowerFade });
  fl.petals.forEach((p, k) => mark(p.node, { kind: 'petal', k, fade: { value: 1 } }));
  json.dragons.forEach((d, k) => mark(d.node, { kind: 'dragon', k, fade: { value: 1 } }));
  const solidsByDragon = json.dragons.map(() => []);
  json.nodes.forEach((n, i) => {
    if (!n.g) return;
    const tag = owner[i] ?? { kind: 'flower', fade: flowerFade };
    for (const id of n.g) {
      const mi = json.meshes[id].mat;
      const mat = instance(mi, tag.fade, tag.kind === 'dragon' ? null : reveal, tag.kind === 'stem');
      if (tag.kind === 'dragon' && !isWords(mat)) solidsByDragon[tag.k].push({ mat, base: json.materials[mi] });
      const mesh = new THREE.Mesh(geometries[id], mat);
      mesh.matrixAutoUpdate = false;
      nodes[i].add(mesh);
    }
  });

  // Backdrop: a full-screen quad drawn first.
  const backdrop = new THREE.Mesh(new THREE.PlaneGeometry(2, 2), new THREE.ShaderMaterial({
    vertexShader: BACKDROP_VERT, fragmentShader: BACKDROP_FRAG, depthTest: false, depthWrite: false,
    uniforms: {
      c0: { value: new V3(...json.backdrop.c0) }, c1: { value: new V3(...json.backdrop.c1) },
      beat: { value: 0 }, heading: { value: 0 }, flow: { value: 0 }, ring: { value: 5 }, ripple: { value: 0 },
      aspect: { value: 1.6 }, focus: { value: new THREE.Vector2(0.4, 0.2) },
    },
  }));
  backdrop.frustumCulled = false;
  backdrop.renderOrder = -1000;
  scene.add(backdrop);

  // ---- Flower
  const holder = nodes[fl.holder];
  const holderPos = new V3(), holderQuat = new THREE.Quaternion(), holderScale = new V3();
  holder.matrix.decompose(holderPos, holderQuat, holderScale);
  const spinNode = nodes[fl.spin];
  const petals = fl.petals.map((p) => {
    const node = nodes[p.node], hinge = nodes[p.hinge];
    const rest = node.matrix.clone();
    const pos = new V3(), q = new THREE.Quaternion(), s = new V3();
    rest.decompose(pos, q, s);
    const fade = owner[p.node].fade;
    return { ...p, node, hinge, rest, pos, q, fade };
  });
  const flowerTop = fl.top;
  const bloomLocal = new V3(...fl.bloomCentre);

  // ---- Dragons (DragonNode.update, ported)
  const DC = json.dragon;
  const clr = json.clearance;
  const clearance = { radius: clr.radius.slice(), low: clr.low, high: clr.high, centre: new V3(...clr.centre) };
  const BINS = clr.radius.length;
  function clearanceAt(y) {
    const f = (y - clr.yMin) / (clr.yMax - clr.yMin) * (BINS - 1);
    const i = Math.floor(f), w = f - i;
    const r = (k) => clearance.radius[clamp(k, 0, BINS - 1)];
    const p0 = r(i - 1), p1 = r(i), p2 = r(i + 1), p3 = r(i + 2);
    const w2 = w * w, w3 = w2 * w;
    return 0.5 * (2 * p1 + (p2 - p0) * w + (2 * p0 - 5 * p1 + 4 * p2 - p3) * w2 + (3 * p1 - p0 - 3 * p2 + p3) * w3);
  }
  const N = DC.segmentCount;
  const K_BODY = 1 / (DC.lineHeight * DC.rows);
  const dorsal = new V3(...DC.dorsal), flank = new V3(...DC.flank), belly = new V3(...DC.belly);
  function bodyRadius(x) {
    const b = x < 0.12 ? 0.052 + 0.03 * smoothstep(0, 0.12, x) : 0.006 + 0.076 * Math.pow(1 - (x - 0.12) / 0.88, 0.8);
    return b + 0.014 * Math.exp(-Math.pow((x - 0.19) / 0.07, 2)) + 0.008 * Math.exp(-Math.pow((x - 0.5) / 0.05, 2));
  }
  const SIDES = mobile ? 14 : 20;
  const lookM = new THREE.Matrix4(), tmpM = new THREE.Matrix4(), sM = new THREE.Matrix4();
  /** SceneKit's simdLook(at:up:localFront: +z): the node's +z points at `at`, its +y towards `up`. */
  function lookMatrix(out, pos, at, up, scale = 1) {
    const z = new V3().subVectors(at, pos).normalize();
    const x = new V3().crossVectors(up, z);
    if (x.lengthSq() < 1e-10) x.set(1, 0, 0); else x.normalize();
    const y = new V3().crossVectors(z, x);
    out.set(x.x * scale, y.x * scale, z.x * scale, pos.x,
            x.y * scale, y.y * scale, z.y * scale, pos.y,
            x.z * scale, y.z * scale, z.z * scale, pos.z,
            0, 0, 0, 1);
    return out;
  }

  const dragons = json.dragons.map((d, k) => {
    const root = nodes[d.node];
    const bodyMat = instance(d.scales, owner[d.node].fade, null);
    const verts = N * (SIDES + 1);
    const geo = new THREE.BufferGeometry();
    const posA = new Float32Array(verts * 3), colA = new Float32Array(verts * 4), uvA = new Float32Array(verts * 2);
    geo.setAttribute('position', new THREE.BufferAttribute(posA, 3).setUsage(THREE.DynamicDrawUsage));
    geo.setAttribute('vcol', new THREE.BufferAttribute(colA, 4).setUsage(THREE.DynamicDrawUsage));
    geo.setAttribute('uv', new THREE.BufferAttribute(uvA, 2).setUsage(THREE.DynamicDrawUsage));
    const idx = [];
    const w = SIDES + 1;
    for (let i = 0; i < N - 1; i++) for (let j = 0; j < SIDES; j++) {
      const a = i * w + j, b = a + 1, dd = a + w, f = dd + 1;
      idx.push(a, b, dd, b, f, dd);
    }
    geo.setIndex(idx);
    const body = new THREE.Mesh(geo, bodyMat);
    body.frustumCulled = false;
    body.matrixAutoUpdate = false;
    nodes[d.body].add(body);
    const jawNode = nodes[d.jaw];
    const jawPos = new V3().setFromMatrixPosition(jawNode.matrix);
    const trail = [];
    for (let i = 0; i + 2 < d.trail.length; i += 3) trail.push(new V3(d.trail[i], d.trail[i + 1], d.trail[i + 2]));
    return {
      k, root, body, geo, posA, colA, uvA,
      segments: d.segments.map((i) => nodes[i]), head: nodes[d.head], jaw: jawNode, jawPos, mouth: nodes[d.mouth],
      phase: d.phase, size: d.size, headS: d.headS, ripple: d.ripple, calm: d.calm, trail,
      segLength: 0.056 * d.size, surgeOut: 0, entry: null, hidden: !!d.hidden, fade: owner[d.node].fade,
      solids: solidsByDragon[k], points: [], strike: 0, jawOpen: 0,
    };
  });

  function pathPoint(d, s, t) {
    const c = clearance;
    const mid = (c.high + c.low) / 2, span = (c.high - c.low) / 2;
    const y = mid + span * 0.9 * Math.sin(0.5 * s + d.phase) + 0.06 * Math.sin(3.1 * s + t * 0.4 + d.phase);
    const r = (clearanceAt(y) + 0.12 * d.size) * (1 + 0.035 * Math.sin(2 * s + d.phase)) + d.surgeOut;
    return new V3(c.centre.x + r * Math.cos(s), y, c.centre.z + r * Math.sin(s));
  }
  function advanceTrail(d, p) {
    if (!d.trail.length || d.trail[0].distanceTo(p) > 0.004) d.trail.unshift(p.clone()); else d.trail[0].copy(p);
    const need = (N + 2) * d.segLength + 0.3;
    let total = 0;
    for (let i = 1; i < d.trail.length; i++) {
      total += d.trail[i - 1].distanceTo(d.trail[i]);
      if (total > need) { d.trail.length = i + 1; break; }
    }
  }
  function fillTrail(d, p, back) {
    const len = (N + 2) * d.segLength + 0.3;
    d.trail = [];
    for (let s = 0; s <= len; s += 0.03) d.trail.push(p.clone().addScaledVector(back, s));
  }
  function bodyPoints(d, count) {
    const out = [d.trail[0].clone()];
    let want = d.segLength, have = 0, i = 1;
    while (out.length < count && i < d.trail.length) {
      const a = d.trail[i - 1], b = d.trail[i];
      const dist = a.distanceTo(b);
      if (have + dist >= want) {
        const f = (want - have) / Math.max(dist, 1e-5);
        out.push(new V3().lerpVectors(a, b, f));
        want += d.segLength;
      } else { have += dist; i += 1; }
    }
    while (out.length < count) {
      const n = out.length;
      const dir = n > 1 ? new V3().subVectors(out[n - 1], out[n - 2]).normalize() : new V3(0, 0, -1);
      out.push(out[n - 1].clone().addScaledVector(dir, d.segLength));
    }
    return out;
  }
  const UP = new V3(0, 1, 0), ZUP = new V3(0, 0, 1);
  function buildBody(d, points, t) {
    // MeshBuilder.tube with the dragon's radius and its dark back, emerald flanks and gold belly.
    const n = N, path = points.slice(0, n);
    const tang = path.map((_, i) => new V3().subVectors(path[Math.min(i + 1, n - 1)], path[Math.max(i - 1, 0)]).normalize());
    let normal = new V3().crossVectors(tang[0], Math.abs(tang[0].y) < 0.9 ? UP : new V3(1, 0, 0)).normalize();
    let arc = 0, v = 0;
    const along = K_BODY, around = 24 / DC.rows, offset = -t * 0.1;
    const dir = new V3(), binormal = new V3();
    for (let i = 0; i < n; i++) {
      if (i > 0) arc += path[i].distanceTo(path[i - 1]);
      const tt = tang[i];
      normal.addScaledVector(tt, -normal.dot(tt)).normalize();
      binormal.crossVectors(tt, normal);
      const s = i / (n - 1), r = bodyRadius(s);
      const plate = (Math.round(s * (N - 1)) % 2 === 0) ? 1 : 0.68;
      for (let j = 0; j <= SIDES; j++) {
        const th = j / SIDES * 2 * Math.PI;
        dir.copy(normal).multiplyScalar(Math.cos(th)).addScaledVector(binormal, Math.sin(th));
        d.posA[v * 3] = path[i].x + dir.x * r; d.posA[v * 3 + 1] = path[i].y + dir.y * r; d.posA[v * 3 + 2] = path[i].z + dir.z * r;
        // bodyShade
        let k = smoothstep(0.3, 0.92, dir.y);
        let cr = mix(flank.x, dorsal.x, k), cg = mix(flank.y, dorsal.y, k), cb = mix(flank.z, dorsal.z, k);
        k = smoothstep(-0.3, -0.72, dir.y);
        cr = mix(cr, belly.x * plate, k); cg = mix(cg, belly.y * plate, k); cb = mix(cb, belly.z * plate, k);
        d.colA[v * 4] = cr; d.colA[v * 4 + 1] = cg; d.colA[v * 4 + 2] = cb; d.colA[v * 4 + 3] = 1;
        d.uvA[v * 2] = arc * along + offset; d.uvA[v * 2 + 1] = j / SIDES * around;
        v++;
      }
    }
    d.geo.attributes.position.needsUpdate = true;
    d.geo.attributes.vcol.needsUpdate = true;
    d.geo.attributes.uv.needsUpdate = true;
  }
  const SPEED = DC.speed;
  function updateDragon(d, t, dt, surge, jawOpen, build = true) {
    d.headS += dt * SPEED * (1 + 0.6 * surge);
    d.ripple += dt * (3.6 + 1.6 * surge);
    let p = pathPoint(d, d.headS, t);
    if (d.entry) {
      const e = d.entry;
      if (t < e.start) { d.hidden = true; return; }
      if (!e.offset) {
        e.offset = new V3().subVectors(e.from, p);
        fillTrail(d, e.from, e.offset.clone().normalize());
        d.hidden = false;
      }
      const u = Math.min((t - e.start) / e.duration, 1);
      const ease = u * u * u * (u * (u * 6 - 15) + 10);
      p.addScaledVector(e.offset, 1 - ease);
      if (u >= 1) d.entry = null;
    }
    if (!d.trail.length) fillTrail(d, p, new V3().subVectors(p, pathPoint(d, d.headS + 0.05, t)).normalize());
    advanceTrail(d, p);
    d.calm = d.entry == null ? Math.min(d.calm + dt / 1.5, 1) : 0;
    const cycle = ((t + d.phase * 2.3) % 6.5 + 6.5) % 6.5;
    const u = cycle / 1.5;
    const calm = d.calm;
    const strike = u < 1 ? Math.pow(Math.sin(Math.PI * u), 2) * calm * calm * (3 - 2 * calm) : 0;
    d.strike = strike;
    const points = bodyPoints(d, N + 1);
    const lateral = new V3(), fwd = new V3();
    for (let i = 0; i < points.length; i++) {
      fwd.subVectors(points[Math.max(i - 1, 0)], points[Math.min(i + 1, points.length - 1)]).add(new V3(0, 1e-5, 0)).normalize();
      lateral.crossVectors(fwd, UP);
      if (lateral.length() < 0.2) lateral.crossVectors(fwd, new V3(1, 0, 0));
      lateral.normalize();
      const x = i / N;
      const wave = Math.sin(i * 0.3 - d.ripple);
      points[i].addScaledVector(lateral, 0.08 * wave * smoothstep(0, 0.15, x));
      points[i].y += 0.045 * Math.cos(i * 0.22 - t * 2.6) * smoothstep(0, 0.2, x);
    }
    d.points = points;
    if (build && d.fade.value > 0.001 && !d.hidden) buildBody(d, points, t);
    for (let i = 0; i < d.segments.length; i++) {
      const ahead = i === 0 ? new V3().subVectors(points[0], points[1]).add(points[0]) : points[i - 1];
      const dir = new V3().subVectors(ahead, points[i]).normalize();
      const up = Math.abs(dir.y) > 0.95 ? ZUP : UP;
      lookMatrix(d.segments[i].matrix, points[i], ahead, up);
    }
    const forward = new V3().subVectors(points[0], points[1]).normalize();
    const c = clearance.centre;
    const toRose = new V3(c.x, points[0].y, c.z).sub(points[0]).normalize();
    const aim = forward.clone().addScaledVector(toRose, 0.5 * strike).normalize();
    const up = Math.abs(aim.y) > 0.95 ? ZUP : UP;
    const hp = points[0].clone().addScaledVector(forward, 0.08).addScaledVector(toRose, 0.04 * strike);
    const at = hp.clone().add(aim).addScaledVector(up, 0.06 * Math.sin(t * 1.3 + d.phase) - 0.12 * strike);
    lookMatrix(d.head.matrix, hp, at, up, DC.headScale);
    d.headPos = hp;
    tmpM.makeRotationX(0.2 + 0.4 * Math.max(jawOpen, strike));
    d.jaw.matrix.makeTranslation(d.jawPos.x, d.jawPos.y, d.jawPos.z).multiply(tmpM);
  }

  // ---- Launch particles (BootParticles, ported): letters rise from below and land on the flower
  const sheet = textures[json.fire.sheet];
  const frames = json.fire.frames;
  const cloud = fl.cloud;
  const bootCount = cloud.length / 6;
  function spriteMaterial(boost) {
    return new THREE.ShaderMaterial({
      vertexShader: SPRITE_VERT, fragmentShader: SPRITE_FRAG,
      uniforms: { map: { value: sheet }, frames: { value: frames }, boost: { value: boost }, scale: { value: 500 } },
      transparent: true, depthWrite: false, depthTest: true,
      blending: THREE.CustomBlending, blendSrc: THREE.OneFactor, blendDst: THREE.OneFactor,
    });
  }
  function spriteGeometry(n) {
    const g = new THREE.BufferGeometry();
    const attrs = { position: 3, size: 1, tint: 4, frame: 1, spin: 1 };
    for (const [k, s] of Object.entries(attrs)) g.setAttribute(k, new THREE.BufferAttribute(new Float32Array(n * s), s).setUsage(THREE.DynamicDrawUsage));
    g.setDrawRange(0, 0);
    return g;
  }
  const boot = new THREE.Points(spriteGeometry(bootCount), spriteMaterial(1.35));
  boot.material.depthTest = false;
  boot.frustumCulled = false;
  boot.renderOrder = 50;
  scene.add(boot);
  let bootParts = null;

  // ---- Fire (DragonNode.fire, ported): a stream of the title's letters and a glow of embers
  const FIRE_MAX = mobile ? 1400 : 2600;
  const fire = new THREE.Points(spriteGeometry(FIRE_MAX), spriteMaterial(1));
  fire.frustumCulled = false;
  fire.renderOrder = 60;
  scene.add(fire);
  const flames = [];   // live particles
  const breaths = [];  // emitting: { d, until, acc: [letters, glow] }
  const fireStops = [[0, 1, 0.97, 0.7, 1], [0.3, 1, 0.62, 0.12, 1], [0.7, 0.9, 0.2, 0.04, 0.8], [1, 0.3, 0.02, 0, 0]];
  const srgbToLinear = (x) => Math.pow(x, 2.2);
  function fireColour(u, alpha) {
    let i = 0;
    while (i < fireStops.length - 2 && u > fireStops[i + 1][0]) i++;
    const a = fireStops[i], b = fireStops[i + 1];
    const f = clamp((u - a[0]) / (b[0] - a[0]), 0, 1);
    return [srgbToLinear(mix(a[1], b[1], f)), srgbToLinear(mix(a[2], b[2], f)), srgbToLinear(mix(a[3], b[3], f)), mix(a[4], b[4], f) * alpha];
  }
  const rnd = random(0xF12E);
  function emit(d, letters) {
    if (flames.length >= FIRE_MAX) return;
    d.mouth.updateWorldMatrix(true, false);
    const m = d.mouth.matrixWorld;
    const o = new V3().setFromMatrixPosition(m);
    const fwd = new V3(0, 0, 1).transformDirection(m);
    const spread = (letters ? 16 : 10) * Math.PI / 180;
    // A direction within the cone round the mouth's +z.
    const a = rnd.next() * 2 * Math.PI, c = mix(Math.cos(spread), 1, rnd.next());
    const s = Math.sqrt(1 - c * c);
    const ref = Math.abs(fwd.y) < 0.9 ? UP : new V3(1, 0, 0);
    const x = new V3().crossVectors(ref, fwd).normalize(), y = new V3().crossVectors(fwd, x);
    const dir = fwd.clone().multiplyScalar(c).addScaledVector(x, s * Math.cos(a)).addScaledVector(y, s * Math.sin(a));
    const speed = letters ? 3.0 + (rnd.next() * 2 - 1) * 0.7 : 2.6;
    flames.push({
      p: o, v: dir.multiplyScalar(speed), age: 0,
      life: letters ? 1.0 + (rnd.next() * 2 - 1) * 0.3 : 0.7,
      letters, frame: letters ? Math.floor(rnd.next() * frames) : -1,
      angle: (rnd.next() * 2 - 1) * 50 * Math.PI / 180, spin: (rnd.next() * 2 - 1) * 160 * Math.PI / 180,
    });
  }
  function updateFire(dt) {
    for (let b = breaths.length - 1; b >= 0; b--) {
      const br = breaths[b];
      br.left -= dt;
      if (br.left <= 0 || br.d.hidden) { breaths.splice(b, 1); continue; }
      // Fewer than the app's 300 a second, so the letters stay readable in the flame.
      br.acc[0] += dt * 120; br.acc[1] += dt * 90;
      while (br.acc[0] >= 1) { emit(br.d, true); br.acc[0] -= 1; }
      while (br.acc[1] >= 1) { emit(br.d, false); br.acc[1] -= 1; }
    }
    const g = fire.geometry;
    const P = g.attributes.position.array, S = g.attributes.size.array, T = g.attributes.tint.array,
          F = g.attributes.frame.array, R = g.attributes.spin.array;
    let n = 0;
    for (let i = flames.length - 1; i >= 0; i--) {
      const f = flames[i];
      f.age += dt;
      if (f.age >= f.life) { flames.splice(i, 1); continue; }
      f.v.y += (f.letters ? 0.6 : 0.5) * dt;
      if (f.letters) f.v.multiplyScalar(Math.max(0, 1 - 0.6 * dt));
      f.p.addScaledVector(f.v, dt);
      f.angle += f.spin * dt;
      const u = f.age / f.life;
      const col = fireColour(u, f.letters ? 1 : 0.16);
      P[n * 3] = f.p.x; P[n * 3 + 1] = f.p.y; P[n * 3 + 2] = f.p.z;
      S[n] = f.letters ? mix(0.12, 0.38, u) : mix(0.1, 0.42, u);
      T[n * 4] = col[0]; T[n * 4 + 1] = col[1]; T[n * 4 + 2] = col[2]; T[n * 4 + 3] = col[3];
      F[n] = f.frame; R[n] = f.angle;
      n++;
    }
    g.setDrawRange(0, n);
    for (const k of Object.keys(g.attributes)) g.attributes[k].needsUpdate = true;
  }

  // ---- Rendering
  const composer = new EffectComposer(renderer, new THREE.WebGLRenderTarget(4, 4, {
    type: THREE.HalfFloatType, samples: 0,
  }));
  composer.addPass(new RenderPass(scene, camera));
  const bloom = new UnrealBloomPass(new THREE.Vector2(256, 256), 0.9, 0.55, 0.5);
  composer.addPass(bloom);
  const vignette = new ShaderPass(VIGNETTE);
  composer.addPass(vignette);
  composer.addPass(new OutputPass());

  let width = 1, height = 1, pixelRatio = 1;
  function resize(w, h, dpr) {
    width = Math.max(1, w); height = Math.max(1, h); pixelRatio = dpr;
    // Multisampling only on low-density screens: on sharp ones the extra pixels already smooth the
    // edges, and multisampling a full-size half-float buffer costs more than everything else together.
    const samples = mobile || dpr >= 1.5 ? 0 : 4;
    if (composer.renderTarget1.samples !== samples) {
      for (const rt of [composer.renderTarget1, composer.renderTarget2]) { rt.samples = samples; rt.dispose(); }
    }
    renderer.setPixelRatio(dpr);
    renderer.setSize(width, height, false);
    composer.setPixelRatio(dpr);
    composer.setSize(width, height);
    camera.aspect = width / height;
    camera.updateProjectionMatrix();
    backdrop.material.uniforms.aspect.value = camera.aspect;
    vignette.uniforms.aspect.value = camera.aspect;
  }

  // The page's bloom spreads wider than the app's: a gentler lift keeps the petals' words readable on the beat.
  const BEAT_LIFT = 0.86;

  // ---- State the story drives
  const S = {
    time: json.time, flow: 0,
    yaw: 0, spin: 0, yawExtra: 0,
    pulse: 0, kick: 0, sure: 0.8, waveStart: -10, waveStrength: 0, lastBar: -10, ripple: 0,
    surge: 0, surgeGoal: 0, surgeVel: 0, turn: 1,
    bloomBase: json.bloom.base, bloomBeat: json.bloom.beat * BEAT_LIFT,
  };
  // The holder's yaw and the bloom's spin at export time, so the first frame matches the app.
  {
    const e = new THREE.Euler().setFromQuaternion(holderQuat, 'XYZ');
    S.yaw = e.y;
    const q = new THREE.Quaternion(), p = new V3(), s = new V3();
    spinNode.matrix.decompose(p, q, s);
    S.spin = new THREE.Euler().setFromQuaternion(q, 'XYZ').y;
  }

  // Petals: on the flower, let go and falling (through the world, so the flower's turn doesn't carry
  // them along), or growing back.
  const FALL = 4.2;
  const fallRnd = random(0xFA11);
  const petalState = petals.map(() => ({
    released: false, age: 0, world: new THREE.Matrix4(), growAge: 1, growDur: 1,
    drift: new V3(fallRnd.range(-0.9, 0.9), 0, fallRnd.range(-0.3, 0.9)),
    sink: fallRnd.range(0.7, 1.3), sway: fallRnd.range(0.12, 0.3),
    spin: new V3(fallRnd.range(-1, 1), fallRnd.range(-0.7, 0.7), fallRnd.range(-1.2, 1.2)),
    phase: fallRnd.range(0, 6),
  }));
  function releasePetal(k) {
    const st = petalState[k];
    if (!st || st.released) return;
    petals[k].node.updateWorldMatrix(true, false);
    st.world.copy(petals[k].node.matrixWorld);
    st.released = true;
    st.age = 0;
  }
  function restorePetal(k, duration = 0.7, delay = 0) {
    const st = petalState[k];
    if (!st || !st.released) return;
    st.released = false;
    st.growAge = -delay;
    st.growDur = duration;
  }

  const bloomWorld = new V3();
  const bloomRadius = fl.bloomRadius * holderScale.x;
  const hm = new THREE.Matrix4(), rm = new THREE.Matrix4(), q = new THREE.Quaternion(), e3 = new THREE.Euler();

  const growScale = new V3(), tumble = new THREE.Matrix4(), fallM = new THREE.Matrix4(), parentInv = new THREE.Matrix4();
  function updateFlower(dt, instant) {
    const t = S.time;
    e3.set(0.025 * Math.sin(t * 0.31), S.yaw + S.yawExtra, 0.03 * Math.sin(t * 0.4), 'XYZ');
    q.setFromEuler(e3);
    holder.matrix.compose(holderPos, q, holderScale);
    spinNode.matrix.makeRotationY(S.spin);
    holder.updateMatrixWorld(true);
    petals.forEach((p, k) => {
      const st = petalState[k];
      p.hinge.matrix.makeRotationX(0.012 * Math.sin(t * 0.7 + p.phase));   // breathing
      if (!st.released) {
        st.growAge = instant ? st.growDur : st.growAge + dt;
        const g = clamp(st.growAge / st.growDur, 0, 1);
        const s = g >= 1 ? 1 : Math.max(easeOutBack(g), 0.001);
        p.node.matrix.compose(p.pos, p.q, growScale.set(s, s, s));
        p.fade.value = 1;
        p.node.visible = st.growAge >= 0;
        return;
      }
      // Let go: drifting down from where it was, turning over, fading out below the flower.
      st.age = instant ? FALL * 2 : st.age + dt;
      const f = clamp(st.age * st.sink / FALL, 0, 1);
      if (f >= 1) { p.node.visible = false; return; }
      e3.set(st.spin.x * f * 2.6, st.spin.y * f * 2.6, st.spin.z * f * 2.6, 'XYZ');
      tumble.makeRotationFromEuler(e3);
      fallM.multiplyMatrices(st.world, tumble);
      const el = fallM.elements;
      // It drifts out from the flower as it sinks, swaying like a leaf.
      const out = Math.sqrt(f);
      el[12] += st.drift.x * out * 1.5 + Math.sin(st.age * 1.7 + st.phase) * st.sway * f;
      el[13] -= 3.6 * (0.45 * f + 0.55 * f * f);
      el[14] += st.drift.z * out * 1.5 + Math.cos(st.age * 1.3 + st.phase) * st.sway * 0.7 * f;
      parentInv.copy(p.node.parent.matrixWorld).invert();
      p.node.matrix.multiplyMatrices(parentInv, fallM);
      p.fade.value = 1 - smoothstep(0.6, 1, f);
      p.node.visible = true;
    });
    holder.updateMatrixWorld(true);
    nodes[fl.flower].localToWorld(bloomWorld.copy(bloomLocal));
  }

  /** Glow on the beat: `strength` 0…1, `bar` on the first of four. (BloomScene.applyBeat) */
  function beat(strength, bar) {
    const st = clamp(strength, 0, 1);
    S.kick = Math.min(1, Math.max(S.kick, json.beat.softest + (1 - json.beat.softest) * st));
    if (bar) { S.waveStart = S.time; S.waveStrength = 0.6 + 0.4 * st; S.lastBar = S.time; S.ripple = 0.55 + 0.45 * st; }
  }
  /** The burst: everything flares, light sweeps up, a big ripple, the dragons surge. (applyDrop) */
  function burst() {
    S.kick = 1; S.waveStart = S.time; S.waveStrength = 1.3; S.lastBar = S.time; S.ripple = 1.4; S.surgeGoal = 1;
  }
  function breathe(k) {
    const d = dragons[k];
    if (!d || d.hidden) return;
    d.jawOpen = 1;
    breaths.push({ d, left: 1.3, acc: [0, 0] });
  }
  /** Put the dragons straight onto their paths, already swimming (no fly-in). */
  function settleDragons(seconds = 4) {
    const n = Math.round(seconds * 30);
    for (const d of dragons) { d.entry = null; d.hidden = false; d.trail = []; d.calm = 1; d.fade.value = 1; }
    for (let i = 0; i < n; i++) {
      S.time += 1 / 30;
      for (const d of dragons) updateDragon(d, S.time, 1 / 30, 0, 0, i === n - 1);
    }
  }

  /** Bring the dragons in from the edges of the view (BloomScene.startIntro's fly-in). */
  function flyIn(delays = [0, 0.6, 1.2], duration = 3.2) {
    const r = random((performance.now() * 1000) >>> 0);
    const turn = r.range(0, 2 * Math.PI);
    dragons.forEach((d, i) => {
      d.headS = turn + i * 2 * Math.PI / 3;
      const ahead = delays[i] + duration;
      const arrive = pathPoint(d, d.headS + ahead * SPEED, S.time + ahead);
      const rel = arrive.x - holderPos.x;
      let from;
      if (rel < -0.5) from = new V3(-6.8, arrive.y + r.range(-1.2, 1.2), r.range(-0.5, 1.6));
      else if (rel > 0.5) from = new V3(6.8, arrive.y + r.range(-1.2, 1.2), r.range(-0.5, 1.6));
      else {
        const top = r.next() < 0.5, left = r.next() < 0.5;
        from = new V3(left ? -6.8 : 6.8, arrive.y + (top ? 3.4 : -3.0), Math.max(arrive.z, 0) + 1.6);
      }
      d.trail = [];
      d.hidden = true;
      d.calm = 0;
      d.entry = { start: S.time + delays[i], duration, from, offset: null };
      d.fade.value = 1;
    });
  }
  function hideDragons() { dragons.forEach((d) => { d.hidden = true; d.entry = null; d.trail = []; }); }

  /** Rising letters for the launch: they land as the reveal front passes. (BloomScene.startIntro) */
  function startIntro(duration = 3.8) {
    const start = S.time + 0.35;
    const low = -2.7, high = holderPos.y + flowerTop * holderScale.x + 0.35;
    const front = (t) => { const x = clamp((t - start) / duration, 0, 1); return low + (high - low) * x * x * (3 - 2 * x); };
    const fw = nodes[fl.flower].matrixWorld;
    const arrival = (worldY) => {
      const want = clamp(worldY + 0.14, low, high);
      let a = start, z = start + duration;
      for (let i = 0; i < 24; i++) { const m = (a + z) / 2; if (front(m) < want) a = m; else z = m; }
      return (a + z) / 2;
    };
    const r = random(0xB007);
    const parts = [];
    let latest = 0;
    for (let i = 0; i < bootCount; i++) {
      const local = new V3(cloud[i * 6], cloud[i * 6 + 1], cloud[i * 6 + 2]);
      const c = [cloud[i * 6 + 3], cloud[i * 6 + 4], cloud[i * 6 + 5]];
      const world = local.clone().applyMatrix4(fw);
      const travel = r.range(1.3, 2.1);
      const arrive = arrival(world.y) + r.range(-0.06, 0.1);
      const bright = Math.max(c[0], c[1], c[2], 0.02);
      const tint = c.map((x) => mix(x / bright, 1, 0.12) * 0.8);
      parts.push({
        local, tint,
        start: new V3(world.x + r.range(-1.6, 1.6), -3.9 - r.range(0, 0.8), world.z + r.range(-0.8, 1.2)),
        swirl: new V3(r.range(-0.9, 0.9), r.range(1.0, 2.0), r.range(-0.6, 0.6)),
        approach: new V3(r.range(-0.5, 0.5), r.range(-0.7, -0.2), r.range(-0.4, 0.5)),
        depart: arrive - travel, travel, frame: Math.floor(r.next() * frames), size: r.range(0.028, 0.05),
      });
      latest = Math.max(latest, arrive);
    }
    bootParts = { parts, front, ends: latest + 0.5, start, duration };
    reveal.value = low;
  }
  function updateIntro() {
    if (!bootParts) return;
    const t = S.time;
    reveal.value = bootParts.front(t);
    const g = boot.geometry;
    const P = g.attributes.position.array, Sz = g.attributes.size.array, T = g.attributes.tint.array, F = g.attributes.frame.array;
    const fw = nodes[fl.flower].matrixWorld;
    const target = new V3(), c1 = new V3(), c2 = new V3(), at = new V3();
    let n = 0;
    for (const p of bootParts.parts) {
      const u = (t - p.depart) / p.travel;
      let a, size = p.size;
      target.copy(p.local).applyMatrix4(fw);
      if (u <= 0) { a = 0; at.copy(p.start); }
      else if (u < 1) {
        const e = u * u * (3 - 2 * u), o = 1 - e;
        c1.copy(p.start).add(p.swirl); c2.copy(target).add(p.approach);
        at.copy(p.start).multiplyScalar(o * o * o).addScaledVector(c1, 3 * o * o * e).addScaledVector(c2, 3 * o * e * e).addScaledVector(target, e * e * e);
        a = Math.min(u * 4, 1);
      } else {
        const k = Math.min((u - 1) * p.travel / 0.3, 1);
        a = 1 - k; size *= 1 + 0.8 * k; at.copy(target);
      }
      if (a <= 0.001) continue;
      P[n * 3] = at.x; P[n * 3 + 1] = at.y; P[n * 3 + 2] = at.z;
      Sz[n] = size * 2;
      T[n * 4] = p.tint[0] * a; T[n * 4 + 1] = p.tint[1] * a; T[n * 4 + 2] = p.tint[2] * a; T[n * 4 + 3] = 1;
      F[n] = p.frame;
      n++;
    }
    g.setDrawRange(0, n);
    for (const k of Object.keys(g.attributes)) g.attributes[k].needsUpdate = true;
    if (t > bootParts.ends && t > bootParts.start + bootParts.duration + 0.4) {
      bootParts = null; reveal.value = 1000; g.setDrawRange(0, 0);
    }
  }
  function finishIntro() { bootParts = null; reveal.value = 1000; boot.geometry.setDrawRange(0, 0); }

  /** Advance everything by dt (seconds). `frozen` keeps the scene still (reduced motion). */
  function step(dt, frozen = false) {
    dt = frozen ? 0 : clamp(dt, 0, 0.05);
    S.time += dt;
    const t = S.time;
    S.surgeGoal -= S.surgeGoal * Math.min(dt * 0.5, 1);
    const sw = 3.2;
    S.surgeVel += ((S.surgeGoal - S.surge) * sw * sw - 2 * sw * S.surgeVel) * dt;
    S.surge += S.surgeVel * dt;
    S.pulse += (S.kick - S.pulse) * Math.min(dt * (12 + 18 * S.sure), 1);
    S.kick -= S.kick * Math.min(dt * 3.0, 1);
    const glow = S.pulse * json.beat.gain * BEAT_LIFT;
    S.flow += dt * (0.12 + 0.7 * S.pulse);
    // The band of light: from below the screen up past the top of the flower in 0.75 s.
    let wave = 0, waveY = -100;
    const wu = (t - S.waveStart) / 0.75;
    if (wu >= 0 && wu < 1 && !bootParts) {
      const hi = holderPos.y + flowerTop * holderScale.x + 0.6;
      waveY = -2.5 + (hi + 2.5) * (1 - (1 - wu) * (1 - wu));
      wave = 0.8 * S.waveStrength * (1 - wu) * Math.min(1, wu * 10);
    }
    U.pulse.value = glow; U.stemPulse.value = glow * STEM.pulse; U.wave.value = wave; U.waveY.value = waveY;
    S.spin += dt * 0.06 * S.turn;
    S.yaw += dt * 0.11 * S.turn;
    updateFlower(dt, frozen);
    updateIntro();
    for (const d of dragons) {
      d.surgeOut = 0.18 * Math.max(S.surge, 0);
      d.jawOpen -= d.jawOpen * Math.min(dt * 1.4, 1);
      updateDragon(d, t, dt, S.surge, d.jawOpen);
      d.root.visible = !d.hidden;
      // DragonNode.setGlow: the eyes flare most on the beat, the nostrils glow, the teeth a little.
      for (const s of d.solids) {
        const k = s.base.gain > 2 ? 2.2 : s.base.gain > 1.12 ? 0.6 : 2;
        s.mat.uniforms.pulse.value = glow * k;
      }
    }
    updateFire(dt);
    const bu = backdrop.material.uniforms;
    bu.beat.value = S.pulse; bu.flow.value = S.flow; bu.ring.value = Math.min(t - S.lastBar, 5); bu.ripple.value = S.ripple;
    bloom.strength = bloomStrength(S.bloomBase + S.bloomBeat * S.pulse) * exposure;
  }
  // SceneKit's bloom intensity → UnrealBloomPass strength (matched by eye against the app).
  let bloomGain = 0.9;
  const bloomStrength = (intensity) => intensity * bloomGain;

  const projected = new V3();
  /** Render with the camera where the story put it. */
  function render() {
    camera.updateMatrixWorld();
    scene.updateMatrixWorld();
    // The backdrop knows which way the camera faces and where the bloom is on screen.
    const front = new V3(0, 0, -1).transformDirection(camera.matrixWorld);
    backdrop.material.uniforms.heading.value = Math.atan2(front.x, -front.z);
    projected.copy(bloomWorld).applyMatrix4(camera.matrixWorldInverse);
    if (projected.z < -0.05) {
      projected.copy(bloomWorld).project(camera);
      backdrop.material.uniforms.focus.value.set(projected.x * camera.aspect, projected.y);
    }
    const ps = (height * pixelRatio) / (2 * Math.tan(camera.fov * Math.PI / 360));
    boot.material.uniforms.scale.value = ps;
    fire.material.uniforms.scale.value = ps;
    composer.render();
  }

  // Start where the app was when exported.
  camera.matrixAutoUpdate = true;
  {
    const m = new THREE.Matrix4().fromArray(json.camera.matrix);
    m.decompose(camera.position, camera.quaternion, new V3());
  }
  step(0);

  return {
    THREE, renderer, scene, camera, composer, bloom, json, S, U, dragons, petals, nodes,
    resize, step, render, beat, burst, breathe, flyIn, hideDragons, settleDragons, startIntro, finishIntro,
    get introRunning() { return !!bootParts; },
    releasePetal, restorePetal,
    isReleased: (k) => petalState[k].released,
    get petalCount() { return petals.length; },
    setBackdrop(c0, c1) { backdrop.material.uniforms.c0.value.set(...c0); backdrop.material.uniforms.c1.value.set(...c1); },
    get backdropColours() { const u = backdrop.material.uniforms; return [u.c0.value.toArray(), u.c1.value.toArray()]; },
    setBloomGain(g) { bloomGain = g; },
    setExposure(k) {
      if (Math.abs(k - exposure) < 1e-4) return;
      exposure = k;
      for (const w of wordGains) w.u.value = w.base * k;
    },
    setVignette(a, p) { vignette.uniforms.amount.value = a; vignette.uniforms.power.value = p; },
    bloomWorld, bloomRadius, holderPos, holderScale, flowerTop,
    /** The bloom's own frame in the world (for a petal close-up that turns with the flower). */
    flowerMatrix: () => nodes[fl.flower].matrixWorld,
    petalPoint(k, s = 0.75, a = 0) {
      // A point on petal k's surface in the world, roughly s along it from the base (0) to the rim (1).
      const p = petals[k];
      const g = p.hinge.children[0]?.geometry;
      if (!g) return new V3();
      g.computeBoundingBox();
      const bb = g.boundingBox, c = new V3();
      bb.getCenter(c);
      const tip = new V3(mix(bb.min.x, bb.max.x, 0.5 + a * 0.5), mix(bb.min.y, bb.max.y, s), c.z);
      p.hinge.updateWorldMatrix(true, false);
      return tip.applyMatrix4(p.hinge.matrixWorld);
    },
  };
}
