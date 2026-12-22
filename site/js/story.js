// The story: Vesper's live scene (vesper3d.js), moved by scrolling. Seven scenes, each with its own
// camera shot and its own moment: the flower growing, the close-up of its words, the dragons, a lyric
// sung on the beat, the ride, the song's end and the new flower. What you see depends only on where
// you've scrolled, except what plays out in time once it's begun (a petal falling, a breath of fire),
// so scrolling back up restores every scene.

import * as THREE from 'three';
import { createVesper, clamp, smoothstep, mix } from './vesper3d.js';

const V3 = THREE.Vector3;
const root = document.documentElement;
const canvas = document.querySelector('.stage');
const ease = (x) => { x = clamp(x, 0, 1); return x * x * x * (x * (x * 6 - 15) + 10); };

// Reduced motion: a still view for each scene, nothing moving on its own.
const motionQuery = matchMedia('(prefers-reduced-motion: reduce)');
let still = motionQuery.matches;
const mobile = matchMedia('(pointer: coarse)').matches && Math.min(screen.width, screen.height) < 900;

function supported() {
  if (!('DecompressionStream' in window) || !HTMLCanvasElement.prototype.getContext) return false;
  try {
    const gl = document.createElement('canvas').getContext('webgl2');
    gl?.getExtension('WEBGL_lose_context')?.loseContext();
    return !!gl;
  } catch { return false; }
}

// ---------------------------------------------------------------------------------------------
// Where you are: scene i, p through its held part (0…1), b through the hand-over to scene i+1.

const sections = [...document.querySelectorAll('[data-scene]')];
const SCENE = Object.fromEntries(sections.map((s, i) => [s.dataset.scene, i]));
let layout = [], pinH = innerHeight;
function measure() {
  pinH = document.querySelector('.pin')?.offsetHeight || innerHeight;
  layout = sections.map((el) => { const r = el.getBoundingClientRect(); return { top: r.top + scrollY, height: r.height }; });
}
function where(y) {
  const n = layout.length;
  for (let i = 0; i < n; i++) {
    const s = layout[i];
    if (i === n - 1) return { i, p: clamp((y - s.top) / Math.max(s.height - pinH, 1), 0, 1), b: 0 };
    if (y < s.top + s.height) {
      const hold = Math.max(s.height - pinH, 1);
      if (y < s.top + hold) return { i, p: clamp((y - s.top) / hold, 0, 1), b: 0 };
      return { i, p: 1, b: clamp((y - s.top - hold) / pinH, 0, 1) };
    }
  }
  return { i: 0, p: 0, b: 0 };
}

// ---------------------------------------------------------------------------------------------
// The album colours: the backdrop is two colours of the cover, made rich but kept dark
// (BloomScene.backdropColors), in linear light.

function hsb(hex) {
  const r = ((hex >> 16) & 255) / 255, g = ((hex >> 8) & 255) / 255, b = (hex & 255) / 255;
  const mx = Math.max(r, g, b), mn = Math.min(r, g, b), d = mx - mn;
  let h = 0;
  if (d > 0) h = mx === r ? ((g - b) / d + 6) % 6 : mx === g ? (b - r) / d + 2 : (r - g) / d + 4;
  return [h / 6, mx === 0 ? 0 : d / mx, mx];
}
function fromHsb(h, s, v) {
  const i = Math.floor(h * 6) % 6, f = h * 6 - Math.floor(h * 6);
  const p = v * (1 - s), q = v * (1 - f * s), t = v * (1 - (1 - f) * s);
  return [[v, t, p], [q, v, p], [p, v, t], [p, q, v], [t, p, v], [v, p, q]][i];
}
function vivid(hex, v) {
  const [h, s, b] = hsb(hex);
  const depth = smoothstep(0.02, 0.9, b);
  const rgb = s < 0.12 ? fromHsb(h, s, v * 0.55 * (0.32 + 0.68 * depth))
                       : fromHsb(h, clamp(s * 1.3 + 0.15, 0.62, 1), v * (0.5 + 0.5 * depth));
  return rgb.map((c) => Math.pow(c, 2.2));
}
const backdropOf = (a, b) => [vivid(a, 0.3), vivid(b, 0.36)];
const cssHex = (h) => '#' + h.toString(16).padStart(6, '0');
// Made-up album covers for the lyric scene: the first is this flower's own.
const ALBUMS = [[0xC2185B, 0xF8BBD0], [0x0E7C86, 0x3949AB], [0xE65100, 0x8E0038], [0x6A1B9A, 0x1E88E5]];

// ---------------------------------------------------------------------------------------------
// A made-up song's lyrics, sung on an 84 bpm beat: each line over 8 beats, the quiet part over 4.

const BPM = 84, BEAT = 60 / BPM;
const LYRICS = [
  'Light me up in evening colours',
  'turn me slowly, call my name',
  null,
  'I will bloom before the chorus',
  'and fall the moment that it ends',
  null,
];
const lyricEl = document.querySelector('.lyric');
const coverEl = document.querySelector('.cover');
function lineBeats(k) { return LYRICS[k] ? 8 : 4; }
function buildLine(text) {
  lyricEl.replaceChildren();
  const letters = [];
  if (text == null) {
    for (let k = 0; k < 3; k++) {
      const d = document.createElement('span');
      d.className = 'dot';
      lyricEl.append(d);
      letters.push({ el: d, at: 0.6 + k });           // the dots light one a beat
    }
    return letters;
  }
  // Each word gets beats by its length (at least half a beat), all sung within 5.5 beats; its
  // letters light in turn across its share.
  const words = text.split(' ');
  const weight = words.map((w) => Math.max(w.length, 2.5));
  const total = weight.reduce((a, b) => a + b, 0);
  let at = 0.25;
  words.forEach((w, wi) => {
    const span = document.createElement('span');
    span.className = 'w';
    const share = 5.5 * weight[wi] / total;
    [...w].forEach((ch, ci) => {
      const l = document.createElement('span');
      l.className = 'l';
      l.textContent = ch;
      span.append(l);
      letters.push({ el: l, at: at + share * 0.8 * ci / Math.max(w.length, 1) });
    });
    lyricEl.append(span);
    if (wi < words.length - 1) lyricEl.append(' ');
    at += share;
  });
  return letters;
}
const lyric = {
  start: null, index: -1, letters: [], album: 0,
  stop() { this.start = null; this.index = -1; },
  update(time) {
    if (!lyricEl) return;
    if (this.start == null) this.start = Math.ceil(time / BEAT) * BEAT;   // begin on the next beat
    let beats = (time - this.start) / BEAT;
    const loop = LYRICS.reduce((a, _, k) => a + lineBeats(k), 0);
    const round = Math.floor(Math.max(beats, 0) / loop);
    beats -= round * loop;
    let k = 0;
    while (k < LYRICS.length - 1 && beats >= lineBeats(k)) { beats -= lineBeats(k); k++; }
    const entry = round * LYRICS.length + k;
    if (entry !== this.index) {
      this.index = entry;
      this.letters = buildLine(LYRICS[k]);
      lyricEl.classList.remove('gone');
      lyricEl.classList.add('coming');
      void lyricEl.offsetWidth;
      lyricEl.classList.remove('coming');
      // A new "album" after each quiet part.
      const album = Math.floor(entry / 3) % ALBUMS.length;
      if (album !== this.album) { this.album = album; showCover(album); }
    }
    for (const l of this.letters) l.el.classList.toggle('on', beats >= l.at);
    lyricEl.classList.toggle('gone', beats > lineBeats(k) - 0.7);
  },
  still() {
    if (!lyricEl || this.index === -2) return;
    this.index = -2;
    this.letters = buildLine(LYRICS[0]);
    this.letters.forEach((l) => l.el.classList.add('on'));
    lyricEl.classList.remove('gone', 'coming');
  },
};
function showCover(k) {
  if (!coverEl) return;
  const [a, b] = ALBUMS[k];
  coverEl.classList.add('swap');
  setTimeout(() => {
    coverEl.style.setProperty('--cover', `radial-gradient(circle at 30% 28%, ${cssHex(b)}, ${cssHex(a)} 72%)`);
    coverEl.classList.remove('swap');
  }, still ? 0 : 260);
}
showCover(0);

// ---------------------------------------------------------------------------------------------

async function main() {
  if (!supported()) { root.classList.add('still'); return; }
  let v;
  try {
    v = await createVesper(canvas, { mobile });
  } catch (err) {
    console.warn('Vesper: the live scene could not load, so the page shows pictures instead.', err);
    root.classList.add('still');
    return;
  }
  const { camera, S } = v;
  canvas.addEventListener('webglcontextlost', (e) => { e.preventDefault(); root.classList.remove('live'); root.classList.add('still'); });

  // ---- Size: sharp but quick. The pixel ratio steps down if frames run slow.
  let dpr = Math.min(devicePixelRatio || 1, mobile ? 1.5 : 2);
  const minDpr = Math.min(1, dpr);
  let width = 1, height = 1;
  function resize() {
    width = canvas.clientWidth || innerWidth;
    height = canvas.clientHeight || innerHeight;
    v.resize(width, height, dpr);
    measure();
    dirty = true;
  }
  new ResizeObserver(resize).observe(canvas);
  addEventListener('resize', measure);
  addEventListener('load', measure);

  // ---- Shots. Each says where the camera is, what it looks at, its field of view, and where on
  // screen what it looks at sits (ox, oy: -1…1), so the flower stays clear of the words: to their
  // right on a wide screen, above them on a tall one.
  const flowerAt = new V3(1.2, 0.1, 0);
  function orbit(target, dist, yaw, pitch, fov, o = {}) {
    const L = shape();
    const d = dist * (o.closeUp ? Math.sqrt(L.k) : L.k);
    if (L.portrait && o.lift) target = target.clone().add(new V3(0, o.lift, 0));
    const pos = new V3(Math.sin(yaw) * Math.cos(pitch), Math.sin(pitch), Math.cos(yaw) * Math.cos(pitch)).multiplyScalar(d).add(target);
    if (!still) pos.add(new V3(0.2 * Math.sin(S.time * 0.11), 0.08 * Math.sin(S.time * 0.15), 0).multiplyScalar(d / 7.4));
    return {
      pos, look: target.clone(), fov: fov + (L.portrait ? (o.closeUp ? 6 : 4) : 0),
      ox: L.portrait ? 0 : (o.ox ?? 0.3), oy: L.portrait ? (o.oy ?? 0.3) : 0,
      near: o.near ?? 0.1, scrim: o.scrim ?? 0.55,
    };
  }
  function shape() {
    const aspect = width / height;
    const portrait = aspect < 1 || width <= 760;
    // On a tall screen the camera backs off, but not so far that the words shrink below a pixel
    // and lose their glow: the dragons may swing past the edges.
    return { aspect, portrait, k: portrait ? clamp(0.82 / aspect, 1, 2) : 1 };
  }
  // The close-up: a point on the bloom's near side, so its rows of words fill the view.
  // From just above the near rim, looking down into the cup, its walls are rows of the title, big
  // enough to read. So many rows overlap there that the glow is turned down by half.
  function diveShot() {
    const L = shape();
    const bc = v.bloomWorld;
    const pos = new V3(-0.2, 0.76, 1.7).add(bc), look = new V3(-0.15, 0.46, 0.3).add(bc);
    if (L.portrait) pos.add(new V3(0, 0.15, 0.45));
    if (!still) pos.add(new V3(0.05 * Math.sin(S.time * 0.21), 0.03 * Math.sin(S.time * 0.17), 0));
    return { pos, look, fov: L.portrait ? 38 : 30, ox: L.portrait ? 0 : 0.3, oy: L.portrait ? 0.2 : 0, near: 0.03, scrim: 0.86, exposure: 0.5 };
  }
  // The ride (BloomScene's ride camera): beside the dragon's head, level with it, always facing the
  // bloom, zoomed so the bloom keeps one size, and springing after the dragon so it never jerks.
  const RIDER = 0;
  const ride = { pos: new V3(), vel: new V3(), fov: 50, seeded: false };
  const head = new V3();
  function rideShot(dt) {
    const d = v.dragons[RIDER];
    const bc = v.bloomWorld, br = v.bloomRadius;
    d.head.updateWorldMatrix(true, false);
    head.setFromMatrixPosition(d.head.matrixWorld);
    const out = new V3(head.x - bc.x, 0, head.z - bc.z);
    const reach = out.length();
    if (reach > 1e-3) out.divideScalar(reach); else out.set(0, 0, 1);
    const L = shape();
    const size = L.portrait ? 0.95 : 0.66;            // the bloom's share of the view's height
    const rise = clamp((head.y - bc.y) * 0.5, -0.9, 0.7) + 0.08;
    const need = br / (size * Math.tan(66 * Math.PI / 360));
    const across = Math.max(reach, Math.sqrt(Math.max(need * need - rise * rise, 0)));
    const seat = new V3(bc.x, bc.y + rise, bc.z).addScaledVector(out, across);
    if (!ride.seeded) { ride.pos.copy(seat); ride.vel.set(0, 0, 0); ride.seeded = true; }
    const w = 6;
    const pull = new V3().subVectors(seat, ride.pos).multiplyScalar(w * w).addScaledVector(ride.vel, -2 * w);
    ride.vel.addScaledVector(pull, dt);
    ride.pos.addScaledVector(ride.vel, dt);
    const dist = Math.max(ride.pos.distanceTo(bc), 0.3);
    const want = 2 * Math.atan((br / dist) / size) * 180 / Math.PI;
    ride.fov += (clamp(want, 40, 66) - ride.fov) * (still ? 1 : Math.min(dt * 3, 1));
    return { pos: ride.pos.clone(), look: bc.clone(), fov: ride.fov, ox: L.portrait ? 0 : 0.3, oy: L.portrait ? 0.24 : 0, near: 0.03, scrim: 0.62 };
  }
  const SHOTS = [
    () => orbit(flowerAt, 7.6, 0, 0.06, 36, { scrim: 0.55, lift: 0.7, oy: 0.44 }),              // grow
    () => diveShot(),                                                                             // words
    () => orbit(new V3(1.2, 0.25, 0), 6.4, -0.55, -0.16, 44, { scrim: 0.6 }),                    // dragons
    () => orbit(new V3(1.2, 0.15, 0), 7.6, 0.14, 0.05, 36, { ox: 0.33, scrim: 0.68 }),           // lyrics
    (dt) => rideShot(dt),                                                                         // ride
    () => orbit(new V3(1.2, -0.45, 0), 7.9, 0.42, 0.13, 40, { scrim: 0.6 }),                     // ending
    () => orbit(new V3(1.2, 0.05, 0), 8.2, -0.25, 0.06, 36, { ox: 0.34, scrim: 0.78 }),          // next
  ];
  function blend(a, b, w) {
    if (w <= 0) return a;
    if (w >= 1) return b;
    return {
      pos: a.pos.clone().lerp(b.pos, w), look: a.look.clone().lerp(b.look, w), fov: mix(a.fov, b.fov, w),
      ox: mix(a.ox, b.ox, w), oy: mix(a.oy, b.oy, w), near: Math.min(a.near, b.near), scrim: mix(a.scrim, b.scrim, w),
      exposure: mix(a.exposure ?? 1, b.exposure ?? 1, w),
    };
  }
  function place(sh) {
    camera.position.copy(sh.pos);
    camera.up.set(0, 1, 0);
    camera.lookAt(sh.look);
    camera.fov = sh.fov;
    camera.near = sh.near;
    camera.setViewOffset(width, height, -sh.ox * width / 2, sh.oy * height / 2, width, height);
    v.setExposure(sh.exposure ?? 1);
  }

  // ---- Turning the flower by dragging it (sideways; vertical swipes still scroll).
  let drag = null, spinVel = 0;
  canvas.addEventListener('pointerdown', (e) => {
    if (e.button !== 0) return;
    drag = { id: e.pointerId, x: e.clientX, t: e.timeStamp };
    spinVel = 0;
    canvas.setPointerCapture(e.pointerId);
    canvas.classList.add('dragging');
  });
  canvas.addEventListener('pointermove', (e) => {
    if (!drag || e.pointerId !== drag.id) return;
    const turn = (e.clientX - drag.x) * (5.5 / Math.max(width, 400));
    const dts = Math.max((e.timeStamp - drag.t) / 1000, 1 / 240);
    S.yawExtra += turn;
    spinVel = mix(spinVel, turn / dts, 0.4);
    drag.x = e.clientX; drag.t = e.timeStamp;
    dirty = true;
  });
  const release = (e) => {
    if (!drag || e.pointerId !== drag.id) return;
    if (e.timeStamp - drag.t > 90) spinVel = 0;          // held still before letting go
    drag = null;
    canvas.classList.remove('dragging');
  };
  canvas.addEventListener('pointerup', release);
  canvas.addEventListener('pointercancel', release);

  // ---- What happens, scene by scene.
  const BEAT_STRENGTH = [0.25, 0.25, 0.45, 1, 0.55, 0.6, 0.35];
  let lastBeat = Math.floor(S.time / BEAT);
  let dragons = 'gone', dragonFade = 0;
  // Each breath of fire waits at its own point in the ending, so none can go off after you've left it.
  const FIRE = [[0.62, [0]], [0.7, [1]], [0.78, [2]], [0.86, [0, 1, 2]]];
  const fireArmed = FIRE.map(() => true);
  let burstArmed = true;
  const albumNow = v.backdropColours.map((c) => c.slice());
  const albumGoal = albumNow.map((c) => c.slice());
  const N = v.petalCount;
  const shedAt = Array.from({ length: N }, (_, k) => 0.04 + 0.78 * k / Math.max(N - 1, 1));
  const clockFill = document.querySelector('.clock');
  const clockTime = document.querySelector('.clock-time');
  let shownKey = '';

  function weightOf(at, j) {
    const w = ease(at.b);
    return (at.i === j ? 1 - w : 0) + (at.i + 1 === j ? w : 0);
  }

  function happen(at, dt, rushing = false) {
    const s = at.i + at.b;

    // The beat: steady, strongest where the lyric is sung, and never during the flower's growth.
    const n = Math.floor(S.time / BEAT);
    if (n !== lastBeat) {
      lastBeat = n;
      if (!still && !v.introRunning) {
        let st = 0;
        for (let j = 0; j < BEAT_STRENGTH.length; j++) st += weightOf(at, j) * BEAT_STRENGTH[j];
        v.beat(st, n % 4 === 0);
      }
    }

    // The dragons sweep in halfway to their scene, and fade away if you scroll back above it.
    const want = s >= SCENE.words + 0.45;
    if (want) {
      if (dragons === 'gone') {
        if (still) v.settleDragons(); else v.flyIn([0, 0.5, 1.0], 3.0);
        dragonFade = 1;
      }
      dragons = 'in';
      dragonFade = Math.min(1, dragonFade + dt / 0.5);
    } else if (dragons !== 'gone') {
      dragons = 'leaving';
      dragonFade -= still ? 1 : dt / 0.6;
      if (dragonFade <= 0) { v.hideDragons(); dragons = 'gone'; dragonFade = 0; }
    }
    const rideE = weightOf(at, SCENE.ride);
    v.dragons.forEach((d, k) => {
      d.fade.value = dragonFade * (k === RIDER ? 1 - smoothstep(0.25, 0.85, rideE) : 1);
    });
    if (rideE <= 0) ride.seeded = false;
    root.style.setProperty('--ride', rideE.toFixed(3));

    // Close up, the flower turns slower, so its words can be read.
    S.turn = 1 - 0.85 * weightOf(at, SCENE.words);

    // The lyric, and the album colours behind it.
    const lyricW = weightOf(at, SCENE.lyrics);
    if (lyricW > 0) { if (still) lyric.still(); else lyric.update(S.time); } else lyric.stop();
    const pair = lyricW > 0.5 ? ALBUMS[lyric.album] : ALBUMS[0];
    const goal = backdropOf(pair[0], pair[1]);
    for (let c = 0; c < 2; c++) for (let x = 0; x < 3; x++) {
      albumGoal[c][x] = goal[c][x];
      albumNow[c][x] += (albumGoal[c][x] - albumNow[c][x]) * (still ? 1 : Math.min(dt * 1.4, 1));
    }
    v.setBackdrop(albumNow[0], albumNow[1]);

    // The ending: the song's clock runs out as you scroll, the petals fall one by one, then fire,
    // then the flare on the last second. Past it the flower grows back all at once.
    const ending = at.i === SCENE.ending && at.b < 0.45;
    const song = at.i < SCENE.ending ? 0 : at.i > SCENE.ending ? 1 : at.p;
    if (clockFill) clockFill.style.setProperty('--song', song.toFixed(4));
    if (clockTime) {
      const secs = Math.round(160 + song * 62);
      clockTime.textContent = `${Math.floor(secs / 60)}:${String(secs % 60).padStart(2, '0')}`;
    }
    const regrowing = s >= SCENE.ending + 0.45;
    for (let k = 0; k < N; k++) {
      const fall = ending && at.p > shedAt[k];
      if (fall && !v.isReleased(k)) v.releasePetal(k);
      else if (!fall && v.isReleased(k)) v.restorePetal(k, regrowing ? 1.6 : 0.7, regrowing ? 0.45 * k / N : 0);
    }
    FIRE.forEach(([from, who], j) => {
      if (!ending || at.p < from - 0.05) fireArmed[j] = true;
      else if (fireArmed[j] && at.p >= from) {
        fireArmed[j] = false;
        if (!still && !rushing) who.forEach((k) => v.breathe(k));
      }
    });
    if (!ending || at.p < 0.88) burstArmed = true;
    else if (burstArmed && at.p >= 0.93) { burstArmed = false; if (!still && !rushing) v.burst(); }
  }

  // ---- Each frame.
  let lastT = performance.now(), slow = 0, frames = 0, checkAt = performance.now() + 2500;
  let dirty = true;
  function frame(now) {
    requestAnimationFrame(frame);
    tick(now);
  }
  let eased = scrollY;
  function tick(now, forced) {
    const dt = forced ?? clamp((now - lastT) / 1000, 0, 0.1);
    lastT = now;
    // The camera follows the scroll a touch behind it, so a notched wheel still glides.
    eased = still || Math.abs(scrollY - eased) < 0.5 ? scrollY : eased + (scrollY - eased) * Math.min(dt * 9, 1);
    let at = where(eased);
    if (still) at = at.b > 0.5 ? { i: at.i + 1, p: 0, b: 0 } : { i: at.i, p: at.p, b: 0 };
    // A jump (the End key, a scrollbar drag) sweeps the camera through the scenes in between: it
    // shows them passing, but sets off no fire or flare on the way. Ordinary scrolling, even a fast
    // flick, keeps the camera well within half a screen of the page.
    happen(at, dt, Math.abs(scrollY - eased) > 0.4 * pinH);
    if (!drag && !still) {
      S.yawExtra += spinVel * dt;
      spinVel *= Math.exp(-dt * 2.2);
    }
    if (still) {
      // Nothing moves, so draw only when something changed.
      const key = `${at.i}:${Math.round(at.p * 24)}:${width}x${height}:${S.yawExtra.toFixed(3)}`;
      if (!dirty && key === shownKey) return;
      shownKey = key;
    }
    dirty = false;
    v.step(dt, still);
    const a = SHOTS[at.i](dt);
    const b = at.b > 0 && at.i + 1 < SHOTS.length ? SHOTS[at.i + 1](dt) : null;
    const sh = b ? blend(a, b, ease(at.b)) : a;
    place(sh);
    root.style.setProperty('--scrim', sh.scrim.toFixed(3));
    v.render();

    // Too slow for this many pixels? Step the pixel ratio down (never below 1).
    if (!still && dt < 0.07) {
      frames++;
      if (dt > 1 / 45) slow++;
      if (now > checkAt) {
        if (frames > 30 && slow / frames > 0.35 && dpr > minDpr) {
          dpr = Math.max(minDpr, dpr - 0.25);
          resize();
        }
        frames = 0; slow = 0; checkAt = now + 2000;
      }
    }
  }

  motionQuery.addEventListener?.('change', (e) => {
    still = e.matches;
    dirty = true;
    if (still) v.finishIntro();
  });

  resize();
  const start = where(scrollY);
  if (still || start.i + start.b > 0.6) v.finishIntro(); else v.startIntro();
  // Draw once before showing it, so a shader that won't build falls back to the pictures.
  try {
    happen(start, 0);
    v.step(0, still);
    place(SHOTS[start.i](0));
    v.render();
  } catch (err) {
    console.warn('Vesper: the live scene could not be drawn, so the page shows pictures instead.', err);
    root.classList.add('still');
    return;
  }
  root.classList.add('live');
  requestAnimationFrame(frame);

  // For checking the page by hand: ?debug exposes the scene and a way to advance it frame by frame.
  if (new URLSearchParams(location.search).has('debug')) {
    window.vesper = {
      v, where, SHOTS, SCENE,
      run(seconds, fps = 60) { for (let k = 0; k < seconds * fps; k++) tick(performance.now(), 1 / fps); },
    };
  }
}

main();
