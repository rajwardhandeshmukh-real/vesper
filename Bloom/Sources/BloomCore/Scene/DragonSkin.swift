import SceneKit
import simd

/// Which way a dragon's body faces at each of its segments: along the spine, and up out of its back.
/// Everything on the dragon goes by these, so skin, spikes and legs turn as one.
struct Spine {
    var at: [SIMD3<Float>] = []
    var ahead: [SIMD3<Float>] = []
    var up: [SIMD3<Float>] = []

    /// `v` with whatever of it runs along `t` taken away.
    private static func across(_ v: SIMD3<Float>, _ t: SIMD3<Float>) -> SIMD3<Float> { v - t * simd_dot(v, t) }

    /// The directions along `line` (the head first). The back is carried down the body from the head's own
    /// `crown`, turning only as much as the body bends, and eases back towards the sky wherever the body
    /// lies flat enough for "up" to mean something. Taking each segment's up straight from the sky instead
    /// makes it spin round wherever the body climbs steeply.
    init(_ line: [SIMD3<Float>], crown: SIMD3<Float>) {
        at = line
        ahead = line.indices.map { i in
            simd_normalize(line[max(i - 1, 0)] - line[min(i + 1, line.count - 1)] + SIMD3(0, 0, 1e-6))
        }
        up.reserveCapacity(line.count)
        var u = crown
        for t in ahead { u = Self.upright(Self.across(u, t), t, 0.12); up.append(u) }
    }

    /// `u` leant towards the sky by up to `share`: less the steeper `t` is.
    static func upright(_ u: SIMD3<Float>, _ t: SIMD3<Float>, _ share: Float) -> SIMD3<Float> {
        let sky = across(SIMD3(0, 1, 0), t)                          // its length: how flat the body lies
        let flat = simd_length_squared(sky)
        return simd_normalize(u + (sky - u) * (share * flat) + SIMD3(0, 1e-6, 0))
    }

    func right(_ i: Int) -> SIMD3<Float> { simd_cross(up[i], ahead[i]) }

    /// How segment `i` sits: +z ahead, +y out of its back.
    func frame(_ i: Int) -> simd_float4x4 {
        simd_float4x4(SIMD4(right(i), 0), SIMD4(up[i], 0), SIMD4(ahead[i], 0), SIMD4(at[i], 1))
    }

    /// The same spine rippling: each point moved by `offset` (its place and its directions given), the
    /// directions then following the moved line.
    func moved(_ offset: (Int, _ right: SIMD3<Float>) -> SIMD3<Float>) -> Spine {
        var s = self
        for i in at.indices { s.at[i] = at[i] + offset(i, right(i)) }
        for i in at.indices {
            let t = simd_normalize(s.at[max(i - 1, 0)] - s.at[min(i + 1, at.count - 1)] + SIMD3(0, 0, 1e-6))
            s.ahead[i] = t
            s.up[i] = simd_normalize(Self.across(up[i], t))
        }
        return s
    }
}

/// A dragon's skin: the title's words in rows round its body, laid along the spine afresh every frame. The
/// words are fixed to the skin, and there are fewer rows where it is thinner, so they keep their size from
/// the chest to the tip of the tail. They read the right way up on either flank: each has its own half of
/// the rows, counted from the top of the back down to the belly.
struct DragonSkin {
    /// Rings of skin between one segment and the next, and faces round each ring.
    static let between = 3, sides = 28
    /// Points round a ring: down the right flank, then on up the left (they meet, but don't share, at the belly).
    static let points = sides + 2
    private static let turn: [Float] = (Array(0...(sides / 2)) + Array((sides / 2)...sides)).map { Float($0) / Float(sides) }
    private static let segments = DragonNode.segmentCount

    /// One stretch of the body with the same number of rows.
    private struct Band { let from: Int, to: Int, rows: Int, row: Int, first: Int }

    /// How many rows of words fit round the body there (0 neck … 1 tail).
    static func rows(at x: Float) -> Int {
        let fit = 2 * .pi * DragonNode.radius(x) / DragonNode.lineHeight
        return [26, 22, 18, 14, 12, 10, 8, 6, 4, 2].min { abs(Float($0) / fit - 1) < abs(Float($1) / fit - 1) }!
    }

    private static let bands: [Band] = {
        var out: [Band] = [], from = 0, first = 0
        let count = (segments - 1) * between
        func x(_ ring: Int) -> Float { Float(ring) / Float(count) }
        while from < count {
            let n = rows(at: x(from))
            var to = from + 1
            while to < count, rows(at: x(to)) == n { to += 1 }
            out.append(Band(from: from, to: to, rows: n, row: (out.count * 7) % 40, first: first))
            first += (to - from + 1) * points
            from = to
        }
        return out
    }()
    private static let vertexCount = bands.reduce(0) { $0 + ($1.to - $1.from + 1) * points }

    /// The first point (the one on top of the back) of the ring at segment `i`.
    static func firstVertex(ofSegment i: Int) -> Int {
        let ring = i * between, b = bands.first { ring >= $0.from && ring < $0.to } ?? bands.last!
        return b.first + (ring - b.from) * points
    }

    private static let triangles: SCNGeometryElement = {
        var idx: [UInt32] = []
        let w = UInt32(points)
        for b in bands {
            for r in 0..<UInt32(b.to - b.from) {
                for j in 0..<UInt32(points - 1) where j != UInt32(sides / 2) {
                    let a = UInt32(b.first) + r * w + j, c = a + 1, d = a + w, f = d + 1
                    idx += [a, c, d, c, f, d]
                }
            }
        }
        return SCNGeometryElement(data: idx.withUnsafeBufferPointer { Data(buffer: $0) }, primitiveType: .triangles,
                                  primitiveCount: idx.count / 3, bytesPerIndex: 4)
    }()

    private let words: SCNGeometrySource
    private let colours: [SIMD4<Float>]
    private let calm: SCNGeometrySource
    /// The body's half-width at each ring, and the way out of it for each point round (right, up).
    private static let girth: [Float] = (0...(segments - 1) * between).map { DragonNode.radius(Float($0) / Float((segments - 1) * between)) }
    private static let round: [SIMD2<Float>] = turn.map { SIMD2(sin($0 * 2 * .pi), cos($0 * 2 * .pi)) }

    /// `segLength`: how far apart the segments are. `shade` colours the skin from where it is along the body
    /// (0 neck … 1 tail) and round it (the angle from the top of the back).
    init(segLength: Float, shade: (Float, Float) -> SIMD3<Float>) {
        var uv: [Float] = [], col: [SIMD4<Float>] = []
        uv.reserveCapacity(Self.vertexCount * 2); col.reserveCapacity(Self.vertexCount)
        let n = Float((Self.segments - 1) * Self.between), step = segLength / Float(Self.between)
        for b in Self.bands {
            let mid = Float(b.from + b.to) / 2 / n
            let tall = 2 * .pi * DragonNode.radius(mid) / Float(b.rows)           // one row's height here
            for ring in b.from...b.to {
                for (j, round) in Self.turn.enumerated() {
                    let left = j > Self.sides / 2
                    let along = Float(ring) * step / (tall * 40), down = (left ? 1 - round : round) * Float(b.rows)
                    uv += [left ? 0.37 - along : along, (Float(b.row) + down) / 40]
                    col.append(SIMD4(shade(Float(ring) / n, round * 2 * .pi), 1))
                }
            }
        }
        words = SCNGeometrySource(data: uv.withUnsafeBufferPointer { Data(buffer: $0) }, semantic: .texcoord,
                                  vectorCount: Self.vertexCount, usesFloatComponents: true, componentsPerVector: 2,
                                  bytesPerComponent: 4, dataOffset: 0, dataStride: 8)
        colours = col
        calm = Self.colourSource(col)
    }

    private static func colourSource(_ c: [SIMD4<Float>]) -> SCNGeometrySource {
        SCNGeometrySource(data: c.withUnsafeBufferPointer { Data(buffer: $0) }, semantic: .color, vectorCount: c.count,
                          usesFloatComponents: true, componentsPerVector: 4, bytesPerComponent: 4, dataOffset: 0, dataStride: 16)
    }

    /// The skin on this spine. `light`: how much brighter it is at each point down the body (0 neck … 1 tail),
    /// or nil when nothing is running down it.
    func geometry(on s: Spine, material: SCNMaterial, light: ((Float) -> Float)?) -> SCNGeometry {
        let rings = (Self.segments - 1) * Self.between + 1
        // The spine between the segments: a smooth curve through them.
        var mid = [SIMD3<Float>](), rt = mid, up = mid, fw = mid
        mid.reserveCapacity(rings); rt.reserveCapacity(rings); up.reserveCapacity(rings); fw.reserveCapacity(rings)
        let last = Self.segments - 1
        for ring in 0..<rings {
            let i = min(ring / Self.between, last - 1), f = Float(ring - i * Self.between) / Float(Self.between)
            let p0 = s.at[max(i - 1, 0)], p1 = s.at[i], p2 = s.at[i + 1], p3 = s.at[min(i + 2, last)]
            let f2 = f * f, f3 = f2 * f
            let a: SIMD3<Float> = p1 * 2 + (p2 - p0) * f
            let b: SIMD3<Float> = p0 * 2 - p1 * 5 + p2 * 4 - p3
            let c: SIMD3<Float> = p1 * 3 - p0 - p2 * 3 + p3
            mid.append((a + b * f2 + c * f3) * 0.5)
            let t = simd_normalize(s.ahead[i] + (s.ahead[i + 1] - s.ahead[i]) * f)
            var u = s.up[i] + (s.up[i + 1] - s.up[i]) * f
            u = simd_normalize(u - t * simd_dot(u, t))
            fw.append(t); up.append(u); rt.append(simd_cross(u, t))
        }
        let count = Self.vertexCount
        var pos = Data(count: count * 12), nrm = Data(count: count * 12)
        pos.withUnsafeMutableBytes { pr in
            nrm.withUnsafeMutableBytes { nr in
                let p = pr.bindMemory(to: Float.self), n = nr.bindMemory(to: Float.self)
                var k = 0
                for b in Self.bands {
                    for ring in b.from...b.to {
                        let m = mid[ring], r = Self.girth[ring], x = rt[ring], y = up[ring]
                        for j in 0..<Self.points {
                            let d = x * Self.round[j].x + y * Self.round[j].y, q = m + d * r
                            p[k] = q.x; p[k + 1] = q.y; p[k + 2] = q.z
                            n[k] = d.x; n[k + 1] = d.y; n[k + 2] = d.z
                            k += 3
                        }
                    }
                }
            }
        }
        func source(_ d: Data, _ what: SCNGeometrySource.Semantic) -> SCNGeometrySource {
            SCNGeometrySource(data: d, semantic: what, vectorCount: count, usesFloatComponents: true,
                              componentsPerVector: 3, bytesPerComponent: 4, dataOffset: 0, dataStride: 12)
        }
        var colour = calm
        if let light {
            var c = colours, k = 0
            for b in Self.bands {
                for ring in b.from...b.to {
                    let l = light(Float(ring) / Float(rings - 1))
                    for _ in 0..<Self.points { c[k].x *= l; c[k].y *= l; c[k].z *= l; k += 1 }
                }
            }
            colour = Self.colourSource(c)
        }
        let g = SCNGeometry(sources: [source(pos, .vertex), source(nrm, .normal), colour, words], elements: [Self.triangles])
        g.materials = [material]
        return g
    }
}
