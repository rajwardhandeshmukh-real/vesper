// Unpacks raw DEFLATE (RFC 1951), for browsers whose DecompressionStream can't: Safari before 16.4,
// Chrome before 103, Firefox before 113. Slower than theirs, but the scene unpacks well within a second.

const LEN_BASE = [3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59, 67, 83, 99, 115, 131, 163, 195, 227, 258];
const LEN_BITS = [0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4, 5, 5, 5, 5, 0];
const DIST_BASE = [1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385, 513, 769, 1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577];
const DIST_BITS = [0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10, 11, 11, 12, 12, 13, 13];
const ORDER = [16, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15];

// A code as a table: for every 15-bit window (first bit lowest), symbol << 4 | its length.
function table(lengths) {
  const count = new Uint16Array(16), next = new Uint16Array(16), t = new Uint16Array(1 << 15);
  for (const l of lengths) count[l]++;
  count[0] = 0;
  for (let l = 1, code = 0; l < 16; l++) { code = (code + count[l - 1]) << 1; next[l] = code; }
  lengths.forEach((l, sym) => {
    if (!l) return;
    let code = next[l]++, rev = 0;
    for (let k = 0; k < l; k++) { rev = (rev << 1) | (code & 1); code >>= 1; }
    for (let k = rev; k < t.length; k += 1 << l) t[k] = (sym << 4) | l;
  });
  return t;
}

export function inflateRaw(src) {
  let out = new Uint8Array(src.length * 4), n = 0, pos = 0, buf = 0, have = 0;
  // Reading a little past the end is normal (the last code is shorter than a window); more than that
  // means the download was cut short, and would never finish.
  const fill = (k) => {
    while (have < k) {
      if (pos >= src.length + 4) throw new Error('scene data cut short');
      buf |= (src[pos++] || 0) << have; have += 8;
    }
  };
  const bits = (k) => { if (!k) return 0; fill(k); const v = buf & ((1 << k) - 1); buf >>>= k; have -= k; return v; };
  const symbol = (t) => { fill(15); const e = t[buf & 32767]; if (!e) throw new Error('bad scene data'); buf >>>= e & 15; have -= e & 15; return e >> 4; };
  const room = (k) => {
    if (n + k <= out.length) return;
    const more = new Uint8Array(Math.max(out.length * 2, n + k));
    more.set(out.subarray(0, n));
    out = more;
  };
  let fixed = null;
  for (let last = 0; !last;) {
    last = bits(1);
    const kind = bits(2);
    if (kind === 0) {
      const spare = have & 7;
      bits(spare);
      const len = bits(16);
      bits(16);
      pos -= have >> 3; buf = 0; have = 0;            // hand back whole bytes read ahead
      room(len);
      out.set(src.subarray(pos, pos + len), n);
      n += len; pos += len;
      continue;
    }
    if (kind === 3) throw new Error('bad scene data');
    let lit, dist;
    if (kind === 1) {
      fixed = fixed || [
        table(Array.from({ length: 288 }, (_, i) => (i < 144 ? 8 : i < 256 ? 9 : i < 280 ? 7 : 8))),
        table(new Array(30).fill(5)),
      ];
      [lit, dist] = fixed;
    } else {
      const nl = bits(5) + 257, nd = bits(5) + 1, nc = bits(4) + 4;
      const cl = new Array(19).fill(0);
      for (let k = 0; k < nc; k++) cl[ORDER[k]] = bits(3);
      const ct = table(cl), all = [];
      while (all.length < nl + nd) {
        const s = symbol(ct);
        if (s < 16) all.push(s);
        else {
          const v = s === 16 ? all[all.length - 1] : 0;
          for (let r = s === 16 ? 3 + bits(2) : s === 17 ? 3 + bits(3) : 11 + bits(7); r > 0; r--) all.push(v);
        }
      }
      lit = table(all.slice(0, nl));
      dist = table(all.slice(nl, nl + nd));
    }
    for (;;) {
      const s = symbol(lit);
      if (s < 256) { room(1); out[n++] = s; continue; }
      if (s === 256) break;
      const len = LEN_BASE[s - 257] + bits(LEN_BITS[s - 257]);
      const d = symbol(dist);
      const back = DIST_BASE[d] + bits(DIST_BITS[d]);
      if (back > n) throw new Error('bad scene data');
      room(len);
      for (let k = 0; k < len; k++, n++) out[n] = out[n - back];
    }
  }
  return out.slice(0, n);
}
