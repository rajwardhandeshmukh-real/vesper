import SceneKit
import AppKit
import simd

/// Builds triangle meshes (with per-vertex colour) from maths, so nothing is loaded from files.
public struct MeshBuilder {
    var pos: [Float] = [], nrm: [Float] = [], col: [Float] = [], tex: [Float] = []
    var idx: [UInt32] = []
    var vertexCount: UInt32 { UInt32(pos.count / 3) }

    public init() {}

    mutating func vertex(_ p: SIMD3<Float>, _ n: SIMD3<Float>, _ c: SIMD4<Float>, _ t: SIMD2<Float> = .zero) {
        let nn = simd_length(n) > 1e-9 ? simd_normalize(n) : SIMD3(0, 1, 0)
        pos += [p.x, p.y, p.z]; nrm += [nn.x, nn.y, nn.z]; col += [c.x, c.y, c.z, c.w]; tex += [t.x, t.y]
    }

    /// A surface over u ∈ 0…1 (rows) and v ∈ −1…1 (columns). `twoSided` adds a properly lit back face.
    mutating func surface(rows: Int, cols: Int, twoSided: Bool = true, thickness: Float = 0.006,
                          position: (Float, Float) -> SIMD3<Float>,
                          color: (Float, Float) -> SIMD4<Float>,
                          uv: ((Float, Float, SIMD3<Float>) -> SIMD2<Float>)? = nil) {
        let e: Float = 0.002
        for side: Float in twoSided ? [1, -1] : [1] {
            let base = vertexCount
            for r in 0...rows {
                let u = Float(r) / Float(rows)
                let un = min(max(u, 0.01), 0.985)          // avoid the pinched tip/base for normals
                for c in 0...cols {
                    let v = Float(c) / Float(cols) * 2 - 1
                    let vn = min(max(v, -0.985), 0.985)
                    let pu = position(un + e, vn) - position(un - e, vn)
                    let pv = position(un, vn + e) - position(un, vn - e)
                    let n = simd_normalize(simd_cross(pu, pv)) * side
                    let p = position(u, v)
                    vertex(p + n * thickness * 0.5, n, color(u, v), uv?(u, v, p) ?? SIMD2(v * 0.5 + 0.5, u))
                }
            }
            let w = UInt32(cols + 1)
            for r in 0..<UInt32(rows) {
                for c in 0..<UInt32(cols) {
                    let a = base + r * w + c, b = a + 1, d = a + w, f = d + 1
                    if side > 0 { idx += [a, d, b, b, d, f] } else { idx += [a, b, d, b, f, d] }
                }
            }
        }
    }

    /// A tube along a path; `radius` and `color` get t ∈ 0…1 along the path. `shade`, if given, colours
    /// each vertex from t and the direction it faces (for a dark back and a pale belly).
    /// Texture: x runs along the path (`alongScale` per scene unit), y wraps round once per `aroundRepeat`;
    /// `twist` moves the rows round the tube as they go along it. `even`: a tube's rows are wider where it is
    /// thicker; this makes the words longer there by as much, so the letters keep their shape.
    /// `from`: which side the rows start on, for a tube that is made again and again as it moves.
    mutating func tube(path: [SIMD3<Float>], sides: Int = 10,
                       radius: (Float) -> Float, color: (Float) -> SIMD4<Float>,
                       alongScale: Float = 1, aroundRepeat: Float = 1, alongOffset: Float = 0,
                       aroundOffset: Float = 0, twist: Float = 0, even: Bool = false, from: SIMD3<Float>? = nil,
                       shade: ((Float, SIMD3<Float>) -> SIMD4<Float>)? = nil) {
        guard path.count >= 2 else { return }
        let n = path.count
        var tangents: [SIMD3<Float>] = []
        for i in 0..<n {
            let a = path[max(i - 1, 0)], b = path[min(i + 1, n - 1)]
            tangents.append(simd_normalize(b - a))
        }
        // Parallel-transport frames so the tube doesn't twist.
        var normal = from ?? simd_cross(tangents[0], abs(tangents[0].y) < 0.9 ? SIMD3(0, 1, 0) : SIMD3(1, 0, 0))
        normal = simd_normalize(normal)
        let base = vertexCount
        var arc: Float = 0
        let mean = even ? (0..<n).reduce(Float(0)) { $0 + radius(Float($1) / Float(n - 1)) } / Float(n) : 0
        for i in 0..<n {
            if i > 0 {
                let r = even ? radius((Float(i) - 0.5) / Float(n - 1)) : 1
                arc += simd_distance(path[i], path[i - 1]) * (even ? mean / max(r, mean * 0.5) : 1)
            }
            let t = tangents[i]
            normal = simd_normalize(normal - t * simd_dot(normal, t))
            let binormal = simd_cross(t, normal)
            let s = Float(i) / Float(n - 1)
            let r = radius(s), c = color(s)
            for j in 0...sides {
                let th = Float(j) / Float(sides) * 2 * .pi
                let dir = normal * cos(th) + binormal * sin(th)
                vertex(path[i] + dir * r, dir, shade?(s, dir) ?? c,
                       SIMD2(arc * alongScale + alongOffset, Float(j) / Float(sides) * aroundRepeat + aroundOffset + arc * twist))
            }
        }
        let w = UInt32(sides + 1)
        for i in 0..<UInt32(n - 1) {
            for j in 0..<UInt32(sides) {
                let a = base + i * w + j, b = a + 1, d = a + w, f = d + 1
                idx += [a, b, d, b, f, d]
            }
        }
    }

    /// A flat strip along `path` that carries exactly one line of title text (texture row `row`).
    /// `normal(i)` is the way the strip faces at point i; `width` is the text height.
    mutating func ribbon(path: [SIMD3<Float>], normal: (Int) -> SIMD3<Float>, width: (Float) -> Float,
                         color: (Float) -> SIMD4<Float>, row: Int, alongOffset: Float = 0, rows: Int = 40) {
        let n = path.count
        guard n >= 2 else { return }
        let base = vertexCount
        var arc: Float = 0
        let w0 = width(0)
        let alongScale = 1 / (max(w0, 1e-4) * Float(rows))
        let v0 = Float(row % rows) / Float(rows), v1 = Float(row % rows + 1) / Float(rows)
        for i in 0..<n {
            if i > 0 { arc += simd_distance(path[i], path[i - 1]) }
            let t = simd_normalize(path[min(i + 1, n - 1)] - path[max(i - 1, 0)])
            var nn = normal(i)
            nn = nn - t * simd_dot(nn, t)
            if simd_length(nn) < 1e-5 { nn = simd_cross(t, SIMD3(0, 0, 1)) }
            nn = simd_normalize(nn)
            let side = simd_normalize(simd_cross(t, nn))
            let s = Float(i) / Float(n - 1)
            let w = width(s)
            let c = color(s)
            let x = arc * alongScale + alongOffset
            vertex(path[i] + side * w * 0.5, nn, c, SIMD2(x, v0))
            vertex(path[i] - side * w * 0.5, nn, c, SIMD2(x, v1))
        }
        for i in 0..<UInt32(n - 1) {
            let a = base + i * 2, b = a + 1, c = a + 2, d = a + 3
            idx += [a, b, c, b, d, c]
        }
    }

    public func geometry(_ material: SCNMaterial) -> SCNGeometry {
        func floatData(_ a: [Float]) -> Data { a.withUnsafeBufferPointer { Data(buffer: $0) } }
        let vc = pos.count / 3
        let v = SCNGeometrySource(data: floatData(pos), semantic: .vertex, vectorCount: vc,
                                  usesFloatComponents: true, componentsPerVector: 3,
                                  bytesPerComponent: 4, dataOffset: 0, dataStride: 12)
        let nn = SCNGeometrySource(data: floatData(nrm), semantic: .normal, vectorCount: vc,
                                   usesFloatComponents: true, componentsPerVector: 3,
                                   bytesPerComponent: 4, dataOffset: 0, dataStride: 12)
        let c = SCNGeometrySource(data: floatData(col), semantic: .color, vectorCount: vc,
                                  usesFloatComponents: true, componentsPerVector: 4,
                                  bytesPerComponent: 4, dataOffset: 0, dataStride: 16)
        let tc = SCNGeometrySource(data: floatData(tex), semantic: .texcoord, vectorCount: vc,
                                   usesFloatComponents: true, componentsPerVector: 2,
                                   bytesPerComponent: 4, dataOffset: 0, dataStride: 8)
        let el = SCNGeometryElement(data: idx.withUnsafeBufferPointer { Data(buffer: $0) },
                                    primitiveType: .triangles, primitiveCount: idx.count / 3,
                                    bytesPerIndex: 4)
        let g = SCNGeometry(sources: [v, nn, c, tc], elements: [el])
        g.materials = [material]
        return g
    }
}

// MARK: - Small helpers

@inline(__always) func smoothstep(_ a: Float, _ b: Float, _ x: Float) -> Float {
    let t = min(max((x - a) / (b - a), 0), 1)
    return t * t * (3 - 2 * t)
}

@inline(__always) func mixc(_ a: SIMD3<Float>, _ b: SIMD3<Float>, _ t: Float) -> SIMD3<Float> {
    a + (b - a) * min(max(t, 0), 1)
}

extension RGB {
    var c4: SIMD4<Float> { SIMD4(r, g, b, 1) }
    public var nsColor: NSColor { NSColor(srgbRed: CGFloat(r), green: CGFloat(g), blue: CGFloat(b), alpha: 1) }
}

/// Hash noise in 0…1 for spots and grain.
@inline(__always) func hash2(_ x: Float, _ y: Float, _ seed: Float) -> Float {
    let h = sin(x * 127.1 + y * 311.7 + seed * 74.7) * 43758.5453
    return h - floor(h)
}

enum Materials {
    static func surface(roughness: CGFloat = 0.55, metalness: CGFloat = 0.0,
                        clearcoat: CGFloat = 0, emission: NSColor? = nil) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .physicallyBased
        m.diffuse.contents = NSColor.white
        m.roughness.contents = roughness
        m.metalness.contents = metalness
        if clearcoat > 0 { m.clearCoat.contents = clearcoat; m.clearCoatRoughness.contents = 0.2 }
        if let emission { m.emission.contents = emission }
        m.isDoubleSided = false
        return m
    }

    static func solid(_ color: NSColor, roughness: CGFloat = 0.5, metalness: CGFloat = 0,
                      emission: NSColor? = nil) -> SCNMaterial {
        let m = surface(roughness: roughness, metalness: metalness, emission: emission)
        m.diffuse.contents = color
        return m
    }
}

/// Soft round dot, used for particles.
func softDotImage(size: Int = 64) -> NSImage {
    let img = NSImage(size: NSSize(width: size, height: size))
    img.lockFocus()
    let ctx = NSGraphicsContext.current!.cgContext
    let colors = [NSColor.white.cgColor, NSColor.white.withAlphaComponent(0).cgColor] as CFArray
    let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1])!
    let c = CGPoint(x: size / 2, y: size / 2)
    ctx.drawRadialGradient(grad, startCenter: c, startRadius: 0, endCenter: c,
                           endRadius: CGFloat(size) / 2, options: [])
    img.unlockFocus()
    return img
}
