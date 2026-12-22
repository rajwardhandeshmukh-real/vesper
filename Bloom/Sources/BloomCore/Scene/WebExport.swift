import SceneKit
import AppKit
import simd
import ImageIO
import UniformTypeIdentifiers

/// Writes the scene as it stands for the website's live 3D copy (`BloomPreview --webexport`):
/// every mesh and its material, the node tree, the word textures, and what the page needs to move the
/// flower and the dragons the way the app does. Nothing here runs in the app itself.
///
/// Files: `scene.json` (the tree, materials, parameters), `scene.bin` (vertex data: positions xyz,
/// colours rgba and texture coordinates as 32-bit floats, then indices; offsets in the JSON) and one
/// PNG per texture.
public enum WebExport {
    public struct Summary: CustomStringConvertible {
        public var nodes = 0, meshes = 0, vertices = 0, triangles = 0, bytes = 0, textures: [String] = []
        public var notes: [String] = []
        public var description: String {
            "\(nodes) nodes, \(meshes) meshes, \(vertices) vertices, \(triangles) triangles, "
                + "\(bytes / 1024) KB of mesh data, textures \(textures.joined(separator: ", "))"
                + (notes.isEmpty ? "" : "\n  " + notes.joined(separator: "\n  "))
        }
    }

    public static func write(_ b: BloomScene, to dir: URL) throws -> Summary {
        guard let flower = b.flower else { throw NSError(domain: "WebExport", code: 1, userInfo: [NSLocalizedDescriptionKey: "no flower yet"]) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var w = Writer(dir: dir)

        // The tree: the flower's holder, then the dragons. The dragons' bodies are rebuilt by the page
        // every frame, so their body node goes without geometry.
        let holder = w.add(b.holder, parent: -1, role: "holder")
        let parts = b.dragons.map(\.webParts)
        let skip = Set(parts.map { ObjectIdentifier($0.body) })
        var dragons: [[String: Any]] = []
        for (d, p) in zip(b.dragons, parts) {
            let root = w.add(d, parent: -1, role: "dragon", skipGeometry: skip)
            dragons.append([
                "node": root,
                "body": w.index[ObjectIdentifier(p.body)]!,
                "segments": p.segments.map { w.index[ObjectIdentifier($0)]! },
                "head": w.index[ObjectIdentifier(p.head)]!,
                "jaw": w.index[ObjectIdentifier(p.jaw)]!,
                "mouth": w.index[ObjectIdentifier(p.mouth)]!,
                "scales": p.scales.map { w.material($0) } ?? -1,
                "legs": p.legs.map { ["node": w.index[ObjectIdentifier($0.node)]!, "phase": $0.phase] as [String: Any] },
                "phase": p.phase, "size": p.size, "headS": p.headS, "ripple": p.ripple, "calm": p.calm,
                "trail": p.trail.flatMap { [$0.x, $0.y, $0.z] }.map(Writer.r),
                "hidden": d.isHidden,
            ])
        }

        // The flower: which nodes turn, which petals can fall, its measured shape and launch cloud.
        let petals: [[String: Any]] = flower.petals.map { p in
            ["node": w.index[ObjectIdentifier(p.node)]!, "hinge": w.index[ObjectIdentifier(p.hinge)]!,
             "depth": p.spec.depth, "tilt": p.spec.tilt, "curl": p.spec.curl, "phase": p.spec.phase]
        }
        let bf = flower.bloomFrame
        let c = parts.isEmpty ? Clearance() : b.dragons[0].targetClearance
        let sheet = Letters3D.sheet(flower.genome.title.isEmpty ? "Vesper" : flower.genome.title)
        let backdrop = b.cameraNode.childNodes.compactMap { $0.geometry?.firstMaterial }.first {
            $0.value(forKey: "c0") != nil
        }
        func v3(_ key: String) -> [Float] {
            guard let v = backdrop?.value(forKey: key) as? SCNVector3 else { return [0, 0, 0] }
            return [Float(v.x), Float(v.y), Float(v.z)]
        }
        let cam = b.cameraNode
        let bud = w.bud(flower.bud)
        // Registered before the list of textures is copied into the description below.
        let fireSheet = w.texture(sheet.0, name: "letters")
        let json: [String: Any] = [
            "version": 1,
            "title": flower.genome.title,
            "time": b.time,
            "textures": w.textures,
            "materials": w.materials,
            "meshes": w.meshes,
            "nodes": w.nodes,
            "flower": [
                "holder": holder,
                "flower": w.index[ObjectIdentifier(flower)]!,
                "pivot": w.index[ObjectIdentifier(flower.headPivot)]!,
                "spin": w.index[ObjectIdentifier(flower.spinNode)]!,
                "petals": petals,
                "top": flower.profile.top,
                "bloomCentre": [bf.centre.x, bf.centre.y, bf.centre.z],
                "bloomRadius": bf.radius,
                "crowd": flower.crowd, "lift": FlowerNode.lift(flower.crowd), "greenLift": FlowerNode.greenLift,
                "bud": bud,
                "cloud": flower.cloud.flatMap { [$0.p.x, $0.p.y, $0.p.z, $0.c.x, $0.c.y, $0.c.z] }.map(Writer.r),
            ],
            "dragons": dragons,
            "clearance": ["radius": c.radius.map(Writer.r), "low": c.low, "high": c.high,
                          "centre": [c.centre.x, c.centre.y, c.centre.z],
                          "yMin": Clearance.yMin, "yMax": Clearance.yMax],
            "dragon": ["segmentCount": DragonNode.segmentCount, "lineHeight": DragonNode.lineHeight,
                       "rows": WordTexture.rows, "speed": DragonNode.speed, "headScale": DragonNode.headScale,
                       "dorsal": a3(DragonNode.dorsal), "flank": a3(DragonNode.flank),
                       "belly": a3(DragonNode.belly), "ember": a3(DragonNode.ember)],
            "fire": ["sheet": fireSheet, "frames": sheet.1],
            "backdrop": ["c0": v3("c0"), "c1": v3("c1")],
            "camera": ["fov": cam.camera?.fieldOfView ?? 36,
                       "position": a3(cam.simdWorldPosition),
                       "matrix": Writer.m(cam.simdWorldTransform)],
            "beat": ["gain": BloomScene.beatGain, "softest": BloomScene.softestBeat],
            "bloom": ["base": BloomScene.bloomBase, "beat": BloomScene.bloomBeat,
                      "threshold": cam.camera?.bloomThreshold ?? 0.5, "blur": cam.camera?.bloomBlurRadius ?? 8,
                      "vignetting": cam.camera?.vignettingIntensity ?? 0, "vignettingPower": cam.camera?.vignettingPower ?? 1],
        ]
        let data = try JSONSerialization.data(withJSONObject: json, options: [.sortedKeys])
        try compact(data).write(to: dir.appendingPathComponent("scene.json"))
        // Raw DEFLATE, which the page undoes with DecompressionStream("deflate-raw").
        let packed = try (w.bin as NSData).compressed(using: .zlib) as Data
        try packed.write(to: dir.appendingPathComponent("scene.bin"))
        var s = w.summary
        s.bytes = packed.count
        return s
    }

    private static func a3(_ v: SIMD3<Float>) -> [Float] { [v.x, v.y, v.z] }

    /// Floats come out of JSONSerialization with 17 digits ("0.90000000000000002"): six are plenty.
    private static func compact(_ data: Data) -> Data {
        let text = String(decoding: data, as: UTF8.self) as NSString
        let re = try! NSRegularExpression(pattern: #"-?\d+\.\d{7,}(?:e-?\d+)?"#)
        let out = NSMutableString()
        var last = 0
        for m in re.matches(in: text as String, range: NSRange(location: 0, length: text.length)) {
            out.append(text.substring(with: NSRange(location: last, length: m.range.location - last)))
            let v = Double(text.substring(with: m.range)) ?? 0
            out.append(String(format: "%.6g", v))
            last = m.range.location + m.range.length
        }
        out.append(text.substring(from: last))
        return Data((out as String).utf8)
    }

    private struct Writer {
        let dir: URL
        var bin = Data()
        var nodes: [[String: Any]] = []
        var meshes: [[String: Any]] = []
        var materials: [[String: Any]] = []
        var textures: [[String: Any]] = []
        var index: [ObjectIdentifier: Int] = [:]
        private var materialKeys: [String: Int] = [:]
        private var textureIndex: [ObjectIdentifier: Int] = [:]
        var summary = Summary()

        init(dir: URL) { self.dir = dir }

        static func r(_ x: Float) -> Float { (x * 1e5).rounded() / 1e5 }
        static func m(_ t: simd_float4x4) -> [Float] {
            [t.columns.0, t.columns.1, t.columns.2, t.columns.3].flatMap { [$0.x, $0.y, $0.z, $0.w] }.map(r)
        }

        /// Adds `node` and everything under it; returns its index.
        @discardableResult
        mutating func add(_ node: SCNNode, parent: Int, role: String? = nil,
                          skipGeometry: Set<ObjectIdentifier> = []) -> Int {
            let i = nodes.count
            index[ObjectIdentifier(node)] = i
            var t = node.simdTransform
            if node.simdPivot != matrix_identity_float4x4 { t = t * node.simdPivot.inverse }
            var entry: [String: Any] = ["p": parent, "m": Self.m(t)]
            if let role { entry["r"] = role }
            if node.isHidden { entry["h"] = true }
            nodes.append(entry)
            summary.nodes += 1
            if let g = node.geometry, !skipGeometry.contains(ObjectIdentifier(node)) {
                let ids = meshes(g)
                if !ids.isEmpty { nodes[i]["g"] = ids }
            }
            for child in node.childNodes { add(child, parent: i, skipGeometry: skipGeometry) }
            return i
        }

        private mutating func align() { while bin.count % 4 != 0 { bin.append(0) } }

        private mutating func floats(_ source: SCNGeometrySource, count want: Int, scale: Float = 1) -> Int? {
            guard source.usesFloatComponents, source.bytesPerComponent == 4 else {
                summary.notes.append("skipped a non-float \(source.semantic.rawValue) source")
                return nil
            }
            align()
            let off = bin.count
            let n = source.componentsPerVector
            source.data.withUnsafeBytes { raw in
                var out = [Float](); out.reserveCapacity(source.vectorCount * want)
                for v in 0..<source.vectorCount {
                    let o = source.dataOffset + v * source.dataStride
                    for k in 0..<want {
                        out.append(k < n ? raw.load(fromByteOffset: o + k * 4, as: Float.self) * scale : 1)
                    }
                }
                out.withUnsafeBufferPointer { bin.append(Data(buffer: $0)) }
            }
            return off
        }

        /// One mesh per element of `g`.
        private mutating func meshes(_ g: SCNGeometry) -> [Int] {
            guard let vs = g.sources(for: .vertex).first,
                  g.firstMaterial?.colorBufferWriteMask != [] else { return [] }          // only hides others: nothing to see
            let vc = vs.vectorCount
            // A sphere's points come back at radius 0.5 whatever its radius: scale them to it.
            var scale: Float = 1
            if let sphere = g as? SCNSphere {
                var reach: Float = 0
                vs.data.withUnsafeBytes { raw in
                    for v in 0..<vc {
                        let o = vs.dataOffset + v * vs.dataStride
                        let p = SIMD3(raw.load(fromByteOffset: o, as: Float.self), raw.load(fromByteOffset: o + 4, as: Float.self),
                                      raw.load(fromByteOffset: o + 8, as: Float.self))
                        reach = max(reach, simd_length(p))
                    }
                }
                if reach > 0 { scale = Float(sphere.radius) / reach }
            }
            guard let pos = floats(vs, count: 3, scale: scale) else { return [] }
            let col = g.sources(for: .color).first.flatMap { $0.vectorCount == vc ? floats($0, count: 4) : nil } ?? -1
            let uv = g.sources(for: .texcoord).first.flatMap { $0.vectorCount == vc ? floats($0, count: 2) : nil } ?? -1
            // Which way the surface faces, only where a material is lit by it (the stem).
            let lit = g.materials.contains { (($0.value(forKey: "tube") as? NSNumber)?.floatValue ?? 0) > 0 }
            let nrm = !lit ? -1 : g.sources(for: .normal).first.flatMap { $0.vectorCount == vc ? floats($0, count: 3) : nil } ?? -1
            if lit, nrm < 0 { summary.notes.append("a lit tube without normals") }
            var ids: [Int] = []
            for (e, el) in g.elements.enumerated() {
                guard el.primitiveType == .triangles else {
                    summary.notes.append("skipped a \(el.primitiveType.rawValue) element"); continue
                }
                var idx: [UInt32] = []
                let n = el.primitiveCount * 3
                el.data.withUnsafeBytes { raw in
                    for k in 0..<n {
                        idx.append(el.bytesPerIndex == 2 ? UInt32(raw.load(fromByteOffset: k * 2, as: UInt16.self))
                                                         : raw.load(fromByteOffset: k * 4, as: UInt32.self))
                    }
                }
                align()
                let small = vc <= 65535
                let ioff = bin.count
                if small {
                    idx.map { UInt16($0) }.withUnsafeBufferPointer { bin.append(Data(buffer: $0)) }
                } else {
                    idx.withUnsafeBufferPointer { bin.append(Data(buffer: $0)) }
                }
                let mat = g.materials.isEmpty ? -1 : material(g.materials[e % g.materials.count])
                ids.append(meshes.count)
                meshes.append(["vc": vc, "ic": n, "pos": pos, "col": col, "uv": uv, "nrm": nrm, "idx": ioff,
                               "i16": small, "mat": mat])
                summary.meshes += 1; summary.triangles += n / 3
            }
            summary.vertices += vc
            return ids
        }

        /// The bud beside the flower at even steps of its opening, so that the page can open it: where every point
        /// of its petals, its shoot and its small leaves is at each step (as 16-bit shares of the room they take).
        mutating func bud(_ b: LittleBloom) -> [String: Any] {
            let steps = 9, was = b.open
            let parts: [(String, SCNNode, [SCNGeometrySource.Semantic])] =
                [("petals", b.petalNode, [.vertex, .texcoord]), ("shoot", b.shootNode, [.vertex, .normal]), ("sepals", b.sepalNode, [.vertex])]
            var values: [String: [[Float]]] = [:], axes: [[Float]] = []
            for k in 0..<steps {
                b.shape(Float(k) / Float(steps - 1))
                axes.append([b.webAxis.x, b.webAxis.y, b.webAxis.z])
                for (name, node, whats) in parts {
                    for what in whats {
                        guard let s = node.geometry?.sources(for: what).first else { continue }
                        values["\(name) \(what.rawValue)", default: []].append(numbers(s, count: what == .texcoord ? 2 : 3))
                    }
                }
            }
            b.shape(was)
            var out: [String: Any] = ["steps": steps, "axes": axes, "light": b.webLight, "tip": [b.site.tip.x, b.site.tip.y, b.site.tip.z]]
            for (name, node, whats) in parts {
                var d: [String: Any] = ["node": index[ObjectIdentifier(node)]!]
                for (what, short) in zip(whats, name == "petals" ? ["pos", "uv"] : ["pos", "nrm"]) {
                    guard let v = values["\(name) \(what.rawValue)"], Set(v.map(\.count)).count == 1 else { continue }
                    let low = v.joined().min()!, room = max(v.joined().max()! - low, 1e-6)
                    align()
                    d[short] = ["at": bin.count, "count": v[0].count, "low": low, "room": room]
                    v.joined().map { UInt16((($0 - low) / room * 65535).rounded()) }.withUnsafeBufferPointer { bin.append(Data(buffer: $0)) }
                }
                out[name] = d
            }
            return out
        }

        private func numbers(_ s: SCNGeometrySource, count: Int) -> [Float] {
            s.data.withUnsafeBytes { raw in
                (0..<s.vectorCount).flatMap { v in
                    (0..<count).map { raw.load(fromByteOffset: s.dataOffset + v * s.dataStride + $0 * 4, as: Float.self) }
                }
            }
        }

        /// The material's index, sharing one entry between identical copies (each dragon has its own).
        mutating func material(_ m: SCNMaterial) -> Int {
            func num(_ k: String) -> Float? { (m.value(forKey: k) as? NSNumber)?.floatValue }
            func vec(_ k: String) -> [Float]? {
                (m.value(forKey: k) as? SCNVector3).map { [Float($0.x), Float($0.y), Float($0.z)] }
            }
            let shader = m.shaderModifiers?[.fragment] ?? ""
            var e: [String: Any] = ["doubleSided": m.isDoubleSided,
                                    "blend": m.blendMode == .add ? "add" : "alpha",
                                    "depthWrite": m.writesToDepthBuffer]
            if shader.contains("reveal"), let img = cgImage(m.diffuse.contents) {
                let t = m.diffuse.contentsTransform
                e["kind"] = "words"
                e["tex"] = texture(img, name: "words")
                e["gain"] = num("gain") ?? 3.4; e["hot"] = num("hot") ?? 1.6
                e["tint"] = vec("tintMul") ?? [1, 1, 1]
                e["texScale"] = [Float(t.m11), Float(t.m22)]
                e["tube"] = num("tube") ?? 0
                e["rim"] = num("rim") ?? 0
            } else if shader.contains("tintMul") {
                e["kind"] = "solid"
                e["gain"] = num("gain") ?? 1; e["tint"] = vec("tintMul") ?? [1, 1, 1]
            } else {
                e["kind"] = "other"
                summary.notes.append("a material without the glow shader")
            }
            let key = String(describing: e.sorted { $0.key < $1.key })
            if let i = materialKeys[key] { return i }
            materialKeys[key] = materials.count
            materials.append(e)
            return materials.count - 1
        }

        /// The word textures are white letters of varying brightness: grey and alpha say it all, in
        /// about half the bytes of RGBA. Straight (not premultiplied) values, as PNG stores them.
        static func greyAndAlpha(_ img: CGImage) -> CGImage? {
            let w = img.width, h = img.height
            guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w * 4,
                                      space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            ctx.draw(img, in: CGRect(x: 0, y: 0, width: w, height: h))
            guard let px = ctx.data?.assumingMemoryBound(to: UInt8.self) else { return nil }
            var out = [UInt8](repeating: 0, count: w * h * 2)
            for i in 0..<(w * h) {
                let r = Int(px[i * 4]), g = Int(px[i * 4 + 1]), b = Int(px[i * 4 + 2]), a = Int(px[i * 4 + 3])
                guard r == g, g == b else { return nil }             // not grey: keep the colour image
                out[i * 2] = a == 0 ? 0 : UInt8(min(255, (r * 255 + a / 2) / a))
                out[i * 2 + 1] = UInt8(a)
            }
            guard let provider = CGDataProvider(data: Data(out) as CFData) else { return nil }
            return CGImage(width: w, height: h, bitsPerComponent: 8, bitsPerPixel: 16, bytesPerRow: w * 2,
                           space: CGColorSpaceCreateDeviceGray(),
                           bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.last.rawValue),
                           provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
        }

        private func cgImage(_ contents: Any?) -> CGImage? {
            guard let c = contents else { return nil }
            if CFGetTypeID(c as CFTypeRef) == CGImage.typeID { return (c as! CGImage) }
            if let n = c as? NSImage { return n.cgImage(forProposedRect: nil, context: nil, hints: nil) }
            return nil
        }

        mutating func texture(_ img: CGImage, name: String) -> Int {
            if let i = textureIndex[ObjectIdentifier(img)] { return i }
            let file = "\(name)-\(textures.count).png"
            let url = dir.appendingPathComponent(file)
            if let d = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) {
                CGImageDestinationAddImage(d, Self.greyAndAlpha(img) ?? img, nil)
                CGImageDestinationFinalize(d)
            }
            textureIndex[ObjectIdentifier(img)] = textures.count
            textures.append(["file": file, "w": img.width, "h": img.height])
            summary.textures.append(file)
            return textures.count - 1
        }
    }
}
