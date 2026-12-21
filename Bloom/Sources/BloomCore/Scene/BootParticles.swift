import SceneKit
import simd

/// The launch animation's particles: glowing letters of the title that rise from below the screen,
/// swirl up, and land on the flower's surface. Each one arrives just as the reveal front reaches its
/// landing point, so the flower appears to be built from them, bottom to top.
final class BootParticles: SCNNode {
    private struct P {
        var target: SIMD3<Float>        // flower-local landing point
        var color: SIMD3<Float>
        var start: SIMD3<Float>         // world, below the screen
        var swirl: SIMD3<Float>         // world offset of the first control point
        var approach: SIMD3<Float>      // world offset from the target of the second control point
        var depart: Float
        var travel: Float
        var frame: Int
        var size: Float
    }

    private var parts: [P] = []
    private let frames: Int
    private let material = SCNMaterial()
    private let element: SCNGeometryElement
    let ends: Float

    /// - cloud: landing points and colours (flower-local); arrival(y) gives the time a point at
    ///   flower-local height y should land.
    init(cloud: [(p: SIMD3<Float>, c: SIMD3<Float>)], sheet: CGImage, frames: Int,
         toWorld: simd_float4x4, arrival: (Float) -> Float, seed: UInt64) {
        self.frames = max(frames, 1)
        var rng = SplitMix64(seed: seed)
        var latest: Float = 0
        for (p, c) in cloud {
            let w = toWorld * SIMD4(p, 1)
            let world = SIMD3(w.x, w.y, w.z)
            let travel = rng.range(1.3, 2.1)
            let arrive = arrival(p.y) + rng.range(-0.06, 0.1)
            let bright = max(c.x, max(c.y, c.z), 0.02)
            let tint = mixc(c / bright, SIMD3(1, 1, 1), 0.12) * 0.8            // the part's own hue, lifted
            parts.append(P(target: p, color: tint,
                           start: SIMD3(world.x + rng.range(-1.6, 1.6), -3.9 - rng.range(0, 0.8),
                                        world.z + rng.range(-0.8, 1.2)),
                           swirl: SIMD3(rng.range(-0.9, 0.9), rng.range(1.0, 2.0), rng.range(-0.6, 0.6)),
                           approach: SIMD3(rng.range(-0.5, 0.5), rng.range(-0.7, -0.2), rng.range(-0.4, 0.5)),
                           depart: arrive - travel, travel: travel,
                           frame: Int(rng.next() % UInt64(self.frames)), size: rng.range(0.028, 0.05)))
            latest = max(latest, arrive)
        }
        ends = latest + 0.5
        var idx: [UInt32] = []
        idx.reserveCapacity(cloud.count * 6)
        for i in 0..<UInt32(cloud.count) {
            let b = i * 4
            idx += [b, b + 1, b + 2, b, b + 2, b + 3]
        }
        element = SCNGeometryElement(indices: idx, primitiveType: .triangles)
        super.init()
        material.lightingModel = .constant
        material.diffuse.contents = sheet
        material.diffuse.mipFilter = .linear
        material.blendMode = .add
        material.writesToDepthBuffer = false
        material.readsFromDepthBuffer = false
        material.isDoubleSided = true
        material.shaderModifiers = [.fragment: "_output.color.rgb *= 1.35;"]
        renderingOrder = 50
    }

    required init?(coder: NSCoder) { fatalError() }

    /// Rebuild the particle quads for `time`. Returns false once every particle has landed.
    func update(time t: Float, toWorld: simd_float4x4, right: SIMD3<Float>, up: SIMD3<Float>) -> Bool {
        guard t < ends else { geometry = nil; return false }
        var pos: [Float] = [], col: [Float] = [], tex: [Float] = []
        pos.reserveCapacity(parts.count * 12); col.reserveCapacity(parts.count * 16); tex.reserveCapacity(parts.count * 8)
        let fw = 1 / Float(frames)
        for p in parts {
            let u = (t - p.depart) / p.travel
            var a: Float, size = p.size
            var at: SIMD3<Float>
            let w = toWorld * SIMD4(p.target, 1)
            let target = SIMD3(w.x, w.y, w.z)
            if u <= 0 {
                a = 0; at = p.start
            } else if u < 1 {
                let e = u * u * (3 - 2 * u)
                let c1 = p.start + p.swirl, c2 = target + p.approach
                let o = 1 - e
                at = o * o * o * p.start + 3 * o * o * e * c1 + 3 * o * e * e * c2 + e * e * e * target
                a = min(u * 4, 1)
            } else {
                // Landed: a quick bright pop, then gone (the word tile has appeared there).
                let k = min((u - 1) * p.travel / 0.3, 1)
                a = 1 - k
                size *= 1 + 0.8 * k
                at = target
            }
            let c = p.color * a
            let r = right * size, v = up * size
            for (dx, dy) in [(-1, -1), (1, -1), (1, 1), (-1, 1)] as [(Float, Float)] {
                let q = at + r * dx + v * dy
                pos += [q.x, q.y, q.z]
                col += [c.x, c.y, c.z, 1]
            }
            let u0 = Float(p.frame) * fw
            tex += [u0, 1, u0 + fw, 1, u0 + fw, 0, u0, 0]
        }
        func data(_ a: [Float]) -> Data { a.withUnsafeBufferPointer { Data(buffer: $0) } }
        let n = parts.count * 4
        let g = SCNGeometry(sources: [
            SCNGeometrySource(data: data(pos), semantic: .vertex, vectorCount: n, usesFloatComponents: true,
                              componentsPerVector: 3, bytesPerComponent: 4, dataOffset: 0, dataStride: 12),
            SCNGeometrySource(data: data(col), semantic: .color, vectorCount: n, usesFloatComponents: true,
                              componentsPerVector: 4, bytesPerComponent: 4, dataOffset: 0, dataStride: 16),
            SCNGeometrySource(data: data(tex), semantic: .texcoord, vectorCount: n, usesFloatComponents: true,
                              componentsPerVector: 2, bytesPerComponent: 4, dataOffset: 0, dataStride: 8),
        ], elements: [element])
        g.firstMaterial = material
        geometry = g
        return true
    }
}
