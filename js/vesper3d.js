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
varying vec3 vView;
void main() {
  vColor = vcol;
  vNormal = normalMatrix * normal;
  vUv = uv * texScale;
  vec4 w = modelMatrix * vec4(position, 1.0);
  vWorld = w.xyz;
  vec4 seen = viewMatrix * w;
  vView = seen.xyz;
  gl_Position = projectionMatrix * seen;
}`;

// WordTexture.glowMaterial's fragment modifier. The texture is premultiplied on upload, so its red
// channel is brightness × coverage, as SceneKit's was.
const WORDS_FRAG = /* glsl */`
#define KNEE 0.9
#define ROOM 0.9
uniform sampler2D map;
uniform float gain, hot, pulse, reveal, wave, waveY, fade, tube, rim, midZ, deep;
uniform vec3 tintMul;
varying vec4 vColor;
varying vec2 vUv;
varying vec3 vWorld;
varying vec3 vNormal;
varying vec3 vView;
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
  float burn = smoothstep(0.93, 1.0, lum / max(t.a, 0.001)) * smoothstep(0.45, 0.85, a);
  float dy = (vWorld.y - waveY) / 0.3;               // squared by hand: pow() of a negative is undefined
  float band = wave * exp(-dy * dy);
  float g = gain * (1.0 + pulse + band * 1.4);
  if (tube > 0.0) {                                  // the stem: lit from the upper left, so it looks round
    float key = max(dot(normalize(vNormal), vec3(-0.6, 0.45, 0.66)), 0.0);
    g *= mix(1.0, 0.5 + 1.1 * key * key, tube);
  }
  if (rim != 0.0) {                                  // more light (below 0: less) where it turns edge on
    float turned = 1.0 - min(abs(dot(normalize(vNormal), normalize(vView))), 1.0);
    turned *= turned;
    g *= 1.0 + rim * (rim > 0.0 ? turned : turned * turned);
  }
  if (deep > 0.0) {                                  // the front petals stand out from the ones behind
    float near = clamp((vView.z - midZ) / deep, -1.0, 1.0);
    g *= 1.0 + (near > 0.0 ? 0.35 : 0.95) * near;
  }
  vec3 col = tint * lum * g + mix(tint, vec3(1.0), 0.6) * burn * hot * (1.0 + 1.6 * pulse + band) * a;
  col += mix(tint, vec3(1.0), 0.45) * lum * (0.55 * pulse + 0.8 * band);
  col += mix(normalize(tint + 0.001) * 1.7, vec3(1.0), 0.55) * flash * 2.4 * a;
  // The brightest words level off, so the page's bloom pass draws a halo round them and never a white blaze.
  float top = max(max(col.r, col.g), col.b);
  if (top > KNEE) col *= (KNEE + (top - KNEE) / (1.0 + (top - KNEE) / ROOM)) / top;
  gl_FragColor = vec4(col * fade, a * fade);
}`;

const SOLID_VERT = /* glsl */`
attribute vec4 vcol;
varying vec3 vTone;
void main() { vTone = vcol.rgb; gl_Position = projectionMatrix * modelViewMatrix * vec4(position, 1.0); }`;
const SOLID_FRAG = /* glsl */`
varying vec3 vTone;
uniform vec3 tintMul;
uniform float gain, pulse, fade;
void main() {
  if (fade < 0.02) discard;
  gl_FragColor = vec4(vTone * tintMul * gain * (1.0 + pulse) * fade, fade);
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
const SCENE_VERSION = '?v=6';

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
    pulse: { value: 0 }, stemPulse: { value: 0 }, dragonPulse: { value: 0 }, wave: { value: 0 }, waveY: { value: -100 },
    reveal: { value: 1000 }, solidPulse: { value: 0 },
    petalPulse: { value: 0 }, petalWave: { value: 0 }, petalZ: { value: 0 }, petalReach: { value: 0 },
    budPulse: { value: 0 }, budWave: { value: 0 }, budZ: { value: 0 }, budReach: { value: 0 }, budGain: { value: 3.3 },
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
          tube: { value: m.tube ?? 0 }, rim: { value: m.rim ?? 0 }, midZ: { value: 0 }, deep: { value: 0 },
        },
        transparent: true, premultipliedAlpha: true, blending: THREE.NormalBlending,
        depthWrite: m.depthWrite, side: m.doubleSided ? THREE.DoubleSide : THREE.FrontSide,
      });
    }
    return new THREE.ShaderMaterial({
      vertexShader: SOLID_VERT, fragmentShader: SOLID_FRAG,
      uniforms: { tintMul: { value: new V3(...(m.tint ?? [1, 1, 1])) }, gain: { value: (m.gain ?? 1) * 0.72 },
                  pulse: { value: 0 }, fade: { value: 1 } },
      transparent: true, premultipliedAlpha: true, blending: THREE.NormalBlending,
      depthWrite: m.depthWrite, side: m.doubleSided ? THREE.DoubleSide : THREE.FrontSide,
    });
  });
  const isWords = (m) => !!m.uniforms.reveal;
  // How bright the words glow, all at once: turned down for close-ups, where many rows overlap.
  const wordGains = proto.filter(isWords).map((m) => ({ u: m.uniforms.gain, base: m.uniforms.gain.value }));
  let exposure = 1;
  // The page's bloom pass is stronger than the app's, and weighs green far above pink: everything is drawn
  // dimmer here, and the dragons, the stem and the leaves, which would blur into a neon haze, lift less on the beat.
  const SHARE = { stem: 0.62, petal: 0.6, flower: 0.6, bud: 0.95, dragon: 0.7 }, LIFT = { stem: 0.34, dragon: 0.32 };
  const gains = new Map();
  function gainOf(i, part) {
    const key = `${part} ${i}`;
    if (!gains.has(key)) {
      const base = proto[i].uniforms.gain.value * (SHARE[part] ?? 1), u = { value: base };
      wordGains.push({ u, base });
      gains.set(key, u);
    }
    return gains.get(key);
  }
  /** A copy of material `i` with its own fade (and, for the flower, the shared reveal). */
  function instance(i, fade, reveal, part = '') {
    const m = proto[i].clone();
    m.uniforms = { ...proto[i].uniforms, fade };
    if (isWords(m)) {
      m.uniforms.pulse = U.pulse; m.uniforms.wave = U.wave; m.uniforms.waveY = U.waveY;
      m.uniforms.reveal = reveal ?? { value: 1000 };
      m.uniforms.gain = gainOf(i, part);
      if (part === 'stem') m.uniforms.pulse = U.stemPulse;
      if (part === 'dragon') m.uniforms.pulse = U.dragonPulse;
      if (part === 'petal' || part === 'flower') {
        m.uniforms.pulse = U.petalPulse; m.uniforms.wave = U.petalWave;
        m.uniforms.midZ = U.petalZ; m.uniforms.deep = U.petalReach;
      }
      if (part === 'bud') {
        m.uniforms.gain = U.budGain; m.uniforms.pulse = U.budPulse; m.uniforms.wave = U.budWave;
        m.uniforms.midZ = U.budZ; m.uniforms.deep = U.budReach;
      }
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
    const index = new THREE.BufferAttribute(m.i16 ? new Uint16Array(bin, m.idx, m.ic) : new Uint32Array(bin, m.idx, m.ic), 1);
    g.setIndex(index);
    if (m.nrm < 0 && json.materials[m.mat]?.rim) g.computeVertexNormals();   // lit by which way it faces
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
  mark(fl.bud.petals.node, { kind: 'bud', fade: flowerFade });
  fl.petals.forEach((p, k) => mark(p.node, { kind: 'petal', k, fade: { value: 1 } }));
  json.dragons.forEach((d, k) => mark(d.node, { kind: 'dragon', k, fade: { value: 1 } }));
  const solidsByDragon = json.dragons.map(() => []);
  json.nodes.forEach((n, i) => {
    if (!n.g) return;
    const tag = owner[i] ?? { kind: 'flower', fade: flowerFade };
    for (const id of n.g) {
      const mi = json.meshes[id].mat;
      const mat = instance(mi, tag.fade, tag.kind === 'dragon' ? null : reveal, tag.kind);
      if (tag.kind === 'dragon' && !isWords(mat)) solidsByDragon[tag.k].push({ mat, base: json.materials[mi] });
      const mesh = new THREE.Mesh(geometries[id], mat);
      mesh.matrixAutoUpdate = false;
      if (tag.kind === 'stem') mesh.renderOrder = 2;         // after the small flower's veil (below)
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

  // ---- The bud beside it (LittleBloom): exported at even steps of its opening, and drawn between them.
  const bud = { ...fl.bud, open: 0, exact: 0, goal: 0 };
  const budTip = new V3(...bud.tip), budAxis = new V3(0, 1, 0);
  const budParts = [];
  for (const [part, what, key, size] of [['petals', 'position', 'pos', 3], ['petals', 'uv', 'uv', 2], ['shoot', 'position', 'pos', 3],
                                         ['shoot', 'normal', 'nrm', 3], ['sepals', 'position', 'pos', 3]]) {
    const d = bud[part][key], mesh = nodes[bud[part].node].children.find((c) => c.isMesh);
    if (!d || !mesh || mesh.geometry.attributes[what].array.length !== d.count) continue;
    mesh.frustumCulled = false;
    const attr = new THREE.BufferAttribute(new Float32Array(d.count), size).setUsage(THREE.DynamicDrawUsage);
    mesh.geometry.setAttribute(what, attr);
    budParts.push({ attr, d, from: new Uint16Array(bin, d.at, d.count * bud.steps), geometry: part === 'petals' && what === 'position' ? mesh.geometry : null });
  }
  // Its petals again, unseen: they hide the stem and the leaves behind it, which would shine through its words.
  {
    const mesh = nodes[bud.petals.node].children.find((c) => c.isMesh);
    const veil = new THREE.Mesh(mesh.geometry, new THREE.MeshBasicMaterial({ colorWrite: false, side: THREE.DoubleSide }));
    veil.material.transparent = true;                        // drawn among the words, in the order set here
    veil.renderOrder = 1;
    veil.frustumCulled = false;
    veil.matrixAutoUpdate = false;
    nodes[bud.petals.node].add(veil);
    bud.veil = veil;
  }
  function shapeBud(open) {
    bud.open = open;
    const x = open * (bud.steps - 1), i = Math.min(Math.floor(x), bud.steps - 2), f = x - i, f2 = f * f, f3 = f2 * f;
    // A smooth curve through the steps, so nothing jerks as it passes one.
    const at = (k) => clamp(k, 0, bud.steps - 1);
    const w = [(-f3 + 2 * f2 - f) / 2, (3 * f3 - 5 * f2 + 2) / 2, (-3 * f3 + 4 * f2 + f) / 2, (f3 - f2) / 2];
    const k = [at(i - 1), i, i + 1, at(i + 2)];
    for (const { attr, d, from, geometry } of budParts) {
      const n = d.count, s = d.room / 65535, out = attr.array, a = k[0] * n, b = k[1] * n, c = k[2] * n, e = k[3] * n;
      for (let v = 0; v < n; v++) out[v] = d.low + s * (w[0] * from[a + v] + w[1] * from[b + v] + w[2] * from[c + v] + w[3] * from[e + v]);
      attr.needsUpdate = true;
      if (geometry) geometry.computeVertexNormals();
    }
    budAxis.set(...bud.axes[i]).lerp(new V3(...bud.axes[i + 1]), f).normalize();
  }
  shapeBud(0);
  /** Moves on towards `bud.goal`: gently, wherever the page has been scrolled to. (LittleBloom.open) */
  function openBud(dt, instant) {
    if (instant) { if (bud.open !== bud.goal) shapeBud(bud.exact = bud.goal); return; }
    if (bud.goal === bud.open) return;
    bud.exact += (bud.goal - bud.exact) * Math.min(dt * 1.6, 1);
    if (Math.abs(bud.goal - bud.exact) < 0.0015) shapeBud(bud.exact = bud.goal);
    else if (Math.abs(bud.exact - bud.open) > 0.0015) shapeBud(bud.exact);
  }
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
  const dorsal = new V3(...DC.dorsal), flank = new V3(...DC.flank), belly = new V3(...DC.belly), ember = new V3(...DC.ember);
  function bodyRadius(x) {
    const b = x < 0.12 ? 0.052 + 0.03 * smoothstep(0, 0.12, x) : 0.006 + 0.076 * Math.pow(1 - (x - 0.12) / 0.88, 0.8);
    return b + 0.014 * Math.exp(-Math.pow((x - 0.19) / 0.07, 2)) + 0.008 * Math.exp(-Math.pow((x - 0.5) / 0.05, 2));
  }
  // Rings of skin between one segment and the next, and faces round each ring: down the right flank, then on up
  // the left. The words are fixed to the skin, with fewer rows where it is thinner, and read the right way up
  // on either side. (DragonSkin)
  const BETWEEN = mobile ? 2 : 3, SIDES = mobile ? 20 : 28, ROUND = SIDES + 2, RINGS = (N - 1) * BETWEEN + 1;
  const turns = Array.from({ length: ROUND }, (_, j) => (j <= SIDES / 2 ? j : j - 1) / SIDES);
  const roundX = turns.map((a) => Math.sin(a * 2 * Math.PI)), roundY = turns.map((a) => Math.cos(a * 2 * Math.PI));
  const girth = Array.from({ length: RINGS }, (_, r) => bodyRadius(r / (RINGS - 1)));
  const rowsAt = (x) => {
    const fit = 2 * Math.PI * bodyRadius(x) / DC.lineHeight;
    return [26, 22, 18, 14, 12, 10, 8, 6, 4, 2].reduce((a, b) => (Math.abs(b / fit - 1) < Math.abs(a / fit - 1) ? b : a));
  };
  const bands = [];
  for (let from = 0; from < RINGS - 1;) {
    const rows = rowsAt(from / (RINGS - 1));
    let to = from + 1;
    while (to < RINGS - 1 && rowsAt(to / (RINGS - 1)) === rows) to++;
    bands.push({ from, to, rows, row: (bands.length * 7) % 40 });
    from = to;
  }
  const skinVerts = bands.reduce((a, b) => a + (b.to - b.from + 1) * ROUND, 0);
  const skinIndex = [], skinRing = new Uint16Array(skinVerts), skinColour = new Float32Array(skinVerts * 4);
  // Big overlapping scales, deep green along the spine, emerald on the sides, and gold plates underneath that
  // burn like a furnace at the throat and chest. (DragonNode.bodyShade)
  function bodyShade(s, angle) {
    const up = Math.cos(angle), round = angle / (2 * Math.PI) * 10, row = Math.floor(round);
    const f = s * 34 + (row % 2 === 0 ? 0 : 0.5), edge = f - Math.floor(f), side = Math.abs(round - row - 0.5) * 2;
    const c = new V3().lerpVectors(flank, dorsal, smoothstep(0.2, 0.95, up))
      .multiplyScalar(0.62 + 0.62 * smoothstep(0.1, 0.95, edge) * (1 - 0.35 * side));
    const plate = belly.clone().lerp(ember.clone().multiplyScalar(1.25), Math.exp(-(((s - 0.1) / 0.13) ** 2)))
      .multiplyScalar(Math.round(s * (N - 1)) % 2 === 0 ? 1.1 : 0.7);
    return c.lerp(plate, 1 - smoothstep(-0.7, -0.25, up));
  }
  {
    let first = 0;
    for (const b of bands) {
      for (let ring = b.from; ring <= b.to; ring++) for (let j = 0; j < ROUND; j++) {
        const v = first + (ring - b.from) * ROUND + j;
        skinRing[v] = ring;
        const c = bodyShade(ring / (RINGS - 1), turns[j] * 2 * Math.PI);
        skinColour.set([c.x, c.y, c.z, 1], v * 4);
        if (ring < b.to && j < ROUND - 1 && j !== SIDES / 2) {
          const c1 = v + 1, d1 = v + ROUND, f1 = d1 + 1;
          skinIndex.push(v, c1, d1, c1, f1, d1);
        }
      }
      first += (b.to - b.from + 1) * ROUND;
    }
  }
  function skinWords(segLength) {
    const uv = new Float32Array(skinVerts * 2), step = segLength / BETWEEN;
    let v = 0;
    for (const b of bands) {
      const tall = 2 * Math.PI * bodyRadius((b.from + b.to) / 2 / (RINGS - 1)) / b.rows;    // one row's height here
      for (let ring = b.from; ring <= b.to; ring++) for (let j = 0; j < ROUND; j++) {
        const left = j > SIDES / 2, along = ring * step / (tall * 40), down = (left ? 1 - turns[j] : turns[j]) * b.rows;
        uv[v++] = left ? 0.37 - along : along;
        uv[v++] = (b.row + down) / 40;
      }
    }
    return uv;
  }
  const LUNGE_EVERY = 6.5, RUN_FOR = 1.1;
  const dragons = json.dragons.map((d, k) => {
    const root = nodes[d.node];
    const bodyMat = instance(d.scales, owner[d.node].fade, null, 'dragon');
    const geo = new THREE.BufferGeometry(), segLength = 0.056 * d.size;
    const posA = new Float32Array(skinVerts * 3), nrmA = new Float32Array(skinVerts * 3), colA = skinColour.slice();
    geo.setAttribute('position', new THREE.BufferAttribute(posA, 3).setUsage(THREE.DynamicDrawUsage));
    geo.setAttribute('normal', new THREE.BufferAttribute(nrmA, 3).setUsage(THREE.DynamicDrawUsage));
    geo.setAttribute('vcol', new THREE.BufferAttribute(colA, 4).setUsage(THREE.DynamicDrawUsage));
    geo.setAttribute('uv', new THREE.BufferAttribute(skinWords(segLength), 2));
    geo.setIndex(skinIndex);
    const body = new THREE.Mesh(geo, bodyMat);
    body.frustumCulled = false;
    body.matrixAutoUpdate = false;
    nodes[d.body].add(body);
    const jawNode = nodes[d.jaw];
    const jawPos = new V3().setFromMatrixPosition(jawNode.matrix);
    const trail = [];
    for (let i = 0; i + 2 < d.trail.length; i += 3) trail.push(new V3(d.trail[i], d.trail[i + 1], d.trail[i + 2]));
    return {
      k, root, body, geo, posA, nrmA, colA,
      segments: d.segments.map((i) => nodes[i]), head: nodes[d.head], jaw: jawNode, jawPos, mouth: nodes[d.mouth],
      phase: d.phase, size: d.size, headS: d.headS, ripple: d.ripple, calm: d.calm, trail,
      legs: d.legs.map((l) => ({ node: nodes[l.node], phase: l.phase, at: new V3().setFromMatrixPosition(nodes[l.node].matrix) })),
      crown: new V3(0, 1, 0), sway: 0, sinceLunge: (d.phase * 2.3) % LUNGE_EVERY, runners: [], lit: false,
      segLength, surgeOut: 0, entry: null, hidden: !!d.hidden, fade: owner[d.node].fade,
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
  const UP = new V3(0, 1, 0);
  /** `u` without whatever of it runs along `t`. */
  const across = (u, t) => u.addScaledVector(t, -u.dot(t));
  /** `u` leant towards the sky by up to `share`: less the steeper `t` is. (Spine.upright) */
  function upright(u, t, share) {
    const sky = across(UP.clone(), t), flat = sky.lengthSq();
    return u.addScaledVector(sky.sub(u), share * flat).add(new V3(0, 1e-6, 0)).normalize();
  }
  const heading = (line, i) => new V3().subVectors(line[Math.max(i - 1, 0)], line[Math.min(i + 1, line.length - 1)]).add(new V3(0, 0, 1e-6)).normalize();
  function buildBody(d, s) {
    // The skin round the spine, on a smooth curve through its segments. (DragonSkin.geometry)
    const last = N - 1, mid = [], right = [], up = [];
    for (let ring = 0; ring < RINGS; ring++) {
      const i = Math.min(Math.floor(ring / BETWEEN), last - 1), f = (ring - i * BETWEEN) / BETWEEN, f2 = f * f, f3 = f2 * f;
      const p0 = s.at[Math.max(i - 1, 0)], p1 = s.at[i], p2 = s.at[i + 1], p3 = s.at[Math.min(i + 2, last)];
      const on = (a) => 0.5 * (2 * p1[a] + (p2[a] - p0[a]) * f + (2 * p0[a] - 5 * p1[a] + 4 * p2[a] - p3[a]) * f2 + (3 * p1[a] - p0[a] - 3 * p2[a] + p3[a]) * f3);
      mid.push(new V3(on('x'), on('y'), on('z')));
      const t = new V3().lerpVectors(s.ahead[i], s.ahead[i + 1], f).normalize();
      const u = across(new V3().lerpVectors(s.up[i], s.up[i + 1], f), t).normalize();
      up.push(u);
      right.push(new V3().crossVectors(u, t));
    }
    const P = d.posA, Q = d.nrmA;
    for (let v = 0, j = 0; v < skinVerts; v++, j = j + 1 === ROUND ? 0 : j + 1) {
      const ring = skinRing[v], m = mid[ring], x = right[ring], y = up[ring], r = girth[ring], a = roundX[j], b = roundY[j], k = v * 3;
      const nx = x.x * a + y.x * b, ny = x.y * a + y.y * b, nz = x.z * a + y.z * b;
      Q[k] = nx; Q[k + 1] = ny; Q[k + 2] = nz;
      P[k] = m.x + nx * r; P[k + 1] = m.y + ny * r; P[k + 2] = m.z + nz * r;
    }
    d.geo.attributes.position.needsUpdate = true;
    d.geo.attributes.normal.needsUpdate = true;
    // A light running down it from the head on the first beat of each bar.
    if (d.runners.length || d.lit) {
      const light = girth.map((_, ring) => d.runners.reduce((sum, l) => {
        const far = (ring / (RINGS - 1) - (l.age / RUN_FOR * 1.3 - 0.12)) / 0.085;
        return sum + l.light * Math.exp(-far * far);
      }, 1));
      for (let v = 0; v < skinVerts; v++) {
        const l = light[skinRing[v]], k = v * 4;
        d.colA[k] = skinColour[k] * l; d.colA[k + 1] = skinColour[k + 1] * l; d.colA[k + 2] = skinColour[k + 2] * l;
      }
      d.geo.attributes.vcol.needsUpdate = true;
      d.lit = d.runners.length > 0;
    }
  }
  const SPEED = DC.speed, headSize = new V3(DC.headScale, DC.headScale, DC.headScale);
  const e3 = new THREE.Euler(), tmpM = new THREE.Matrix4();
  function updateDragon(d, t, dt, surge, jawOpen, build = true) {
    d.headS += dt * SPEED * (1 + 0.6 * surge);
    d.ripple += dt * (3.6 + 1.6 * surge);
    d.sway += dt;
    d.sinceLunge = (d.sinceLunge + dt) % LUNGE_EVERY;
    let p = pathPoint(d, d.headS, d.sway);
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
    if (!d.trail.length) fillTrail(d, p, new V3().subVectors(p, pathPoint(d, d.headS + 0.05, d.sway)).normalize());
    advanceTrail(d, p);
    d.calm = d.entry == null ? Math.min(d.calm + dt / 1.5, 1) : 0;
    const u = d.sinceLunge / 1.5, calm = d.calm;
    const strike = u < 1 ? Math.pow(Math.sin(Math.PI * u), 2) * calm * calm * (3 - 2 * calm) : 0;
    d.strike = strike;
    // The line it has swum, with any sudden bend spread over its neighbours.
    let line = bodyPoints(d, N + 1);
    for (let pass = 0; pass < 3; pass++) {
      const was = line;
      line = was.map((q, i) => (i === 0 || i === was.length - 1 ? q : q.clone().multiplyScalar(2).add(was[i - 1]).add(was[i + 1]).multiplyScalar(0.25)));
    }
    // Which way each part of it faces, carried down the body from the back of its neck so that nothing spins
    // where it climbs; then the ripple, from side to side and gently up and down. (Spine)
    const neck = new V3().subVectors(line[0], line[1]).normalize();
    d.crown = upright(across(d.crown, neck).normalize(), neck, Math.min(dt * 3, 1));
    const s = { at: line, ahead: line.map((_, i) => heading(line, i)), up: [] };
    let back = d.crown.clone();
    for (const along of s.ahead) { back = upright(across(back.clone(), along), along, 0.12); s.up.push(back); }
    s.at = line.map((q, i) => {
      const x = i / N, right = new V3().crossVectors(s.up[i], s.ahead[i]);
      const o = q.clone().addScaledVector(right, -0.08 * Math.sin(i * 0.3 - d.ripple) * smoothstep(0, 0.15, x));
      o.y += 0.045 * Math.cos(i * 0.22 - d.sway * 2.6) * smoothstep(0, 0.2, x);
      return o;
    });
    s.ahead = s.at.map((_, i) => heading(s.at, i));
    s.up = s.up.map((q, i) => across(q.clone(), s.ahead[i]).normalize());
    d.points = s.at;
    for (const l of d.runners) l.age += dt;
    d.runners = d.runners.filter((l) => l.age <= RUN_FOR);
    if (build && d.fade.value > 0.001 && !d.hidden) buildBody(d, s);
    const right = new V3();
    d.segments.forEach((seg, i) => {
      seg.matrix.makeBasis(right.crossVectors(s.up[i], s.ahead[i]), s.up[i], s.ahead[i]).setPosition(s.at[i]);
    });
    for (const l of d.legs) {                         // an unhurried paddle, in step with the ripple
      const a = d.ripple * 0.5 + l.phase;
      l.node.matrix.makeRotationFromEuler(e3.set(0.17 * Math.sin(a), 0, 0.05 * Math.cos(a), 'XYZ')).setPosition(l.at);
    }
    const forward = s.ahead[0], top = s.up[0], c = clearance.centre;
    const toRose = new V3(c.x, s.at[0].y, c.z).sub(s.at[0]).normalize();
    const aim = forward.clone().addScaledVector(toRose, 0.5 * strike)
      .addScaledVector(top, 0.06 * Math.sin(d.sway * 1.3 + d.phase) - 0.12 * strike).normalize();
    const headUp = across(top.clone(), aim).normalize();
    const hp = s.at[0].clone().addScaledVector(forward, 0.08).addScaledVector(toRose, 0.04 * strike);
    d.head.matrix.makeBasis(right.crossVectors(headUp, aim), headUp, aim).scale(headSize).setPosition(hp);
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
  const bloom = new UnrealBloomPass(new THREE.Vector2(256, 256), 0.9, 0, 0.5);
  composer.addPass(bloom);
  // As in the app, the halo hugs the flower: its five widths, narrow to wide, weigh most in the middle, and the
  // widest hardly count (they only fogged the backdrop). It can only grow so bright (`most`): it swells round the
  // petals, but where they crowd it doesn't pile up into white and drown their words.
  const halo = bloom.compositeMaterial, most = { value: 1 };
  halo.uniforms.bloomFactors.value = [0.45, 0.9, 1.3, 0.35, 0.05];
  halo.uniforms.most = most;
  halo.fragmentShader = halo.fragmentShader.replace('void main()', 'uniform float most;\nvoid main()')
    .replace(/\}\s*$/, `  gl_FragColor.rgb /= 1.0 + max(max(gl_FragColor.r, gl_FragColor.g), gl_FragColor.b) / most;\n}`);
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

  // The page's bloom is stronger than the app's: a gentler lift keeps the petals' words readable on the beat.
  // Only the burst on the last second lets go of all that (S.blaze).
  const BEAT_LIFT = 0.86, HALO = { base: 0.87, beat: 0.72, blaze: 0.45, most: 0.95, burst: 1.7 };

  // ---- State the story drives
  const S = {
    time: json.time, flow: 0,
    yaw: 0, spin: 0, yawExtra: 0,
    pulse: 0, kick: 0, sure: 0.8, waveStart: -10, waveStrength: 0, lastBar: -10, ripple: 0,
    surge: 0, surgeGoal: 0, surgeVel: 0, blaze: 0, turn: 1,
    bloomBase: json.bloom.base * HALO.base, bloomBeat: json.bloom.beat * HALO.beat, haloMost: HALO.most,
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
  const hm = new THREE.Matrix4(), rm = new THREE.Matrix4(), q = new THREE.Quaternion();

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

  const sendLight = (light) => dragons.forEach((d) => { if (!d.hidden) d.runners.push({ age: 0, light }); });
  /** Glow on the beat: `strength` 0…1, `bar` on the first of four. (BloomScene.applyBeat) */
  function beat(strength, bar) {
    const st = clamp(strength, 0, 1);
    S.kick = Math.min(1, Math.max(S.kick, json.beat.softest + (1 - json.beat.softest) * st));
    if (bar) { S.waveStart = S.time; S.waveStrength = 0.6 + 0.4 * st; S.lastBar = S.time; S.ripple = 0.55 + 0.45 * st; sendLight(0.5 + 0.7 * st); }
  }
  /** The burst: everything flares, light sweeps up, a big ripple, the dragons surge. (applyDrop) */
  function burst() {
    S.kick = 1; S.waveStart = S.time; S.waveStrength = 1.3; S.lastBar = S.time; S.ripple = 1.4; S.surgeGoal = 1; S.blaze = 1; sendLight(1.6);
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
    for (const d of dragons) { d.entry = null; d.hidden = false; d.trail = []; d.crown = new V3(0, 1, 0); d.calm = 1; d.fade.value = 1; }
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
      const arrive = pathPoint(d, d.headS + ahead * SPEED, d.sway + ahead);
      const rel = arrive.x - holderPos.x;
      let from;
      if (rel < -0.5) from = new V3(-6.8, arrive.y + r.range(-1.2, 1.2), r.range(-0.5, 1.6));
      else if (rel > 0.5) from = new V3(6.8, arrive.y + r.range(-1.2, 1.2), r.range(-0.5, 1.6));
      else {
        const top = r.next() < 0.5, left = r.next() < 0.5;
        from = new V3(left ? -6.8 : 6.8, arrive.y + (top ? 3.4 : -3.0), Math.max(arrive.z, 0) + 1.6);
      }
      d.trail = [];
      d.crown = new V3(0, 1, 0);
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
    S.blaze -= S.blaze * Math.min(dt * 1.7, 1);
    const blaze = smoothstep(0, 0.8, S.blaze);
    const glow = Math.max(S.pulse, blaze) * json.beat.gain * mix(BEAT_LIFT, 1.25, blaze);
    S.flow += dt * (0.12 + 0.7 * S.pulse);
    // The band of light: from below the screen up past the top of the flower in 0.75 s.
    let wave = 0, waveY = -100;
    const wu = (t - S.waveStart) / 0.75;
    if (wu >= 0 && wu < 1 && !bootParts) {
      const hi = holderPos.y + flowerTop * holderScale.x + 0.6;
      waveY = -2.5 + (hi + 2.5) * (1 - (1 - wu) * (1 - wu));
      wave = 0.8 * S.waveStrength * (1 - wu) * Math.min(1, wu * 10);
    }
    U.pulse.value = glow; U.stemPulse.value = glow * mix(LIFT.stem, 0.62, blaze); U.dragonPulse.value = glow * mix(LIFT.dragon, 0.6, blaze); U.wave.value = wave;
    U.petalPulse.value = glow * fl.lift; U.petalWave.value = wave * (1 - 0.4 * fl.crowd);
    const L = bud.light;                                // LittleBloom.setGlow: left alone at the end, it keeps a glow of its own
    U.budPulse.value = glow * L.lift * (1 + 1.6 * blaze) + 0.3 * smoothstep(0.8, 1, bud.open) * Math.max(1 - glow, 0) * (1 - 0.6 * L.crowd);
    U.budWave.value = wave * (1 - 0.4 * L.crowd);
    U.budGain.value = mix(L.shutGain, L.gain, smoothstep(0.1, 0.7, bud.open)) * SHARE.bud * exposure;
    U.waveY.value = waveY;
    S.spin += dt * 0.06 * S.turn;
    S.yaw += dt * 0.11 * S.turn;
    updateFlower(dt, frozen);
    updateIntro();
    openBud(dt, frozen);
    bud.veil.visible = !bootParts;
    for (const d of dragons) {
      d.surgeOut = 0.18 * Math.max(S.surge, 0);
      d.jawOpen -= d.jawOpen * Math.min(dt * 1.4, 1);
      updateDragon(d, t, dt, S.surge, d.jawOpen);
      d.root.visible = !d.hidden;
      // DragonNode.setGlow: the eyes flare most on the beat, the nostrils glow, the teeth a little.
      for (const s of d.solids) {
        const k = s.base.gain > 1.7 ? 2.2 : s.base.gain < 1.3 ? 0.6 : 2;
        s.mat.uniforms.pulse.value = glow * k;
      }
    }
    updateFire(dt);
    const bu = backdrop.material.uniforms;
    bu.beat.value = S.pulse; bu.flow.value = S.flow; bu.ring.value = Math.min(t - S.lastBar, 5); bu.ripple.value = S.ripple;
    most.value = mix(S.haloMost, HALO.burst, blaze);
    bloom.strength = bloomStrength(S.bloomBase + S.bloomBeat * (S.pulse + HALO.blaze * blaze)) * exposure;
  }
  // SceneKit's bloom intensity → UnrealBloomPass strength (matched by eye against the app).
  let bloomGain = 0.9;
  const bloomStrength = (intensity) => intensity * bloomGain;

  const budMid = new V3(), pivotAt = new V3();
  /** Where the bloom and the small flower are from here: their front petals stand out. (FlowerNode.setDepth) */
  function setDepth() {
    const pivot = nodes[fl.pivot].matrixWorld, L = bud.light;
    U.petalZ.value = pivotAt.setFromMatrixPosition(pivot).applyMatrix4(camera.matrixWorldInverse).z;
    U.petalReach.value = (2 - 1.4 * fl.crowd) * holderScale.x;
    budMid.copy(budTip).addScaledVector(budAxis, 0.5 * L.length * (1 - 0.6 * bud.open));
    U.budZ.value = nodes[fl.flower].localToWorld(budMid).applyMatrix4(camera.matrixWorldInverse).z;
    U.budReach.value = mix(L.radius, (2 - 1.4 * L.crowd) * L.size, bud.open) * holderScale.x;
  }
  const projected = new V3();
  /** Render with the camera where the story put it. */
  function render() {
    camera.updateMatrixWorld();
    scene.updateMatrixWorld();
    setDepth();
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
    /** How far the bud beside the flower should be open (0…1); it gets there in its own time. */
    setBud(goal) { bud.goal = goal; },
    get budOpen() { return bud.open; },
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
