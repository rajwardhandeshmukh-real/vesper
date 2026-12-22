import AppKit
import SceneKit

/// Textures made of the song title written small, one line per row, rows stacked on top of each
/// other. Petals and dragon bodies are covered in these so the shapes are literally made of words.
enum WordTexture {
    static let size = 2048
    static let rows = 40                         // rows per texture height (keeps tiling seamless)

    /// Width of one "TITLE · " copy in texture units (0…1), so meshes can centre a copy.
    static func copyWidth(title: String) -> Float {
        let (_, n) = layout(title)
        return 1 / Float(n)
    }

    private static func attributed(_ title: String, color: NSColor) -> NSAttributedString {
        let font = serif(CGFloat(size / rows) * 0.74, weight: .bold)
        return NSAttributedString(string: title + "   ",
                                  attributes: [.font: font, .foregroundColor: color, .kern: 0.4])
    }

    /// (one copy's width in px, number of copies across) — copies are squeezed to tile exactly.
    private static func layout(_ title: String) -> (CGFloat, Int) {
        let w = attributed(title, color: .white).size().width
        let n = max(1, Int((CGFloat(size) / max(w, 1)).rounded()))
        return (w, n)
    }

    /// White letters on a clear (or tinted) background.
    static func make(title: String, letter: NSColor = .white, background: NSColor = .clear) -> CGImage {
        let title = title.isEmpty ? "Vesper" : title
        let s = size
        let ctx = CGContext(data: nil, width: s, height: s, bitsPerComponent: 8, bytesPerRow: s * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.setFillColor(background.cgColor)
        ctx.fill(CGRect(x: 0, y: 0, width: s, height: s))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        let str = attributed(title, color: letter)
        let (w, n) = layout(title)
        let cell = CGFloat(s) / CGFloat(n)
        let rowH = CGFloat(s) / CGFloat(rows)
        let textH = str.size().height
        for r in 0..<rows {
            let y = CGFloat(r) * rowH + (rowH - textH) / 2
            // Stagger rows (like bricks) so the gaps between copies don't line up.
            let stagger = CGFloat((Double(r) * 0.381966).truncatingRemainder(dividingBy: 1)) * cell
            for k in -2...n {
                ctx.saveGState()
                // Squeeze each copy into its cell so the row tiles seamlessly.
                ctx.translateBy(x: CGFloat(k) * cell + stagger, y: y)
                ctx.scaleBy(x: cell / w, y: 1)
                str.draw(at: .zero)
                ctx.restoreGState()
            }
        }
        NSGraphicsContext.restoreGraphicsState()
        return ctx.makeImage()!
    }

    /// The serif used for every word in the app (Apple's New York).
    public static func serif(_ size: CGFloat, weight: NSFont.Weight = .regular, italic: Bool = false) -> NSFont {
        var d = NSFont.systemFont(ofSize: size, weight: weight).fontDescriptor
        d = d.withDesign(.serif) ?? d
        if italic { d = d.withSymbolicTraits(.italic) }
        return NSFont(descriptor: d, size: size) ?? NSFont.systemFont(ofSize: size, weight: weight)
    }

    /// Rows of the title's words and nothing else: no tiles or panels behind them, so everything
    /// between the letters is empty and the words float in the scene. Glyph brightness varies word
    /// to word; a few words are full white so they burn hotter. Colour comes from the mesh.
    public static func glowWords(title: String, seed: UInt64) -> CGImage {
        let words = title.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        // Arabic and Hebrew titles read along the rows from the right.
        let list = words.isEmpty ? ["Vesper"] : Writing.rightToLeft(title) ? words.reversed() : words
        let s = size
        let ctx = CGContext(data: nil, width: s, height: s, bitsPerComponent: 8, bytesPerRow: s * 4,
                            space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        ctx.clear(CGRect(x: 0, y: 0, width: s, height: s))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        let rowH = CGFloat(s) / CGFloat(rows)
        let font = serif(rowH * 0.6, weight: .semibold)
        let gap = rowH * 0.34                       // hollow space between words
        let pad = rowH * 0.12                       // tile margin around a word
        let tileH = rowH * 0.74                     // leaves a hollow line between rows
        var rng = SplitMix64(seed: seed ^ 0x9E37_79B9)
        for r in 0..<rows {
            // One row: the title's words from a different starting word, repeated to fill the width.
            var items: [(NSAttributedString, CGFloat, CGFloat)] = []   // text, width, brightness
            var total: CGFloat = 0
            var k = r % list.count
            while total < CGFloat(s) * 0.98 || items.count < 2 {
                let hot = rng.unit() < 0.1
                let b = hot ? 1.0 : CGFloat(rng.range(0.5, 0.86))
                let halo = NSShadow()
                halo.shadowBlurRadius = rowH * 0.05
                halo.shadowOffset = .zero
                halo.shadowColor = NSColor(white: 1, alpha: 0.3 * b)
                let str = NSAttributedString(string: list[k], attributes: [
                    .font: font, .foregroundColor: NSColor(white: b, alpha: 1), .kern: rowH * 0.01,
                    .shadow: halo])
                let w = str.size().width + pad * 2
                items.append((str, w, b)); total += w + gap
                k = (k + 1) % list.count
            }
            let squeeze = CGFloat(s) / total          // tiles exactly across the texture
            let y = CGFloat(r) * rowH + (rowH - tileH) / 2
            var x = CGFloat(rng.range(0, 1)) * rowH * 4
            for (str, w, _) in items {
                for wrap in [-CGFloat(s), 0, CGFloat(s)] {
                    let x0 = x + wrap
                    if x0 > CGFloat(s) || x0 + w * squeeze < 0 { continue }
                    ctx.saveGState()
                    ctx.translateBy(x: x0 + pad * squeeze, y: y + (tileH - str.size().height) / 2 + rowH * 0.02)
                    ctx.scaleBy(x: squeeze, y: 1)
                    str.draw(at: .zero)
                    ctx.restoreGState()
                }
                x += (w + gap) * squeeze
            }
        }
        NSGraphicsContext.restoreGraphicsState()
        return ctx.makeImage()!
    }

    /// Glowing, hollow word material: only the word tiles are drawn; the glyphs light up in the
    /// mesh's vertex colour, and the brightest words burn towards white (and bloom).
    /// `reveal` value that shows the whole surface.
    public static let revealAll: Float = 1000

    /// `solid`: a closed shape (a tube, a skull) — only its outside is drawn, so the letters on its far
    /// side never show through the gaps backwards. `rim`: how much more its edges glow, where it turns away
    /// from the viewer, so that its outline is drawn in light; below 0, how much less (a petal seen edge on is
    /// all squashed words, which would draw a bright streak across the others).
    public static func glowMaterial(_ image: CGImage, gain: Float = 3.4, hot: Float = 1.6,
                                    tint: SIMD3<Float> = SIMD3(1, 1, 1), solid: Bool = false, rim: Float = 0) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .constant
        for p in [m.diffuse, m.emission] {
            p.contents = image
            p.wrapS = .repeat; p.wrapT = .repeat
            p.mipFilter = .linear; p.minificationFilter = .linear; p.magnificationFilter = .linear
            p.maxAnisotropy = 8
        }
        m.isDoubleSided = !solid
        m.cullMode = .back
        m.blendMode = .alpha
        m.writesToDepthBuffer = true
        m.readsFromDepthBuffer = true
        m.setValue(NSNumber(value: gain), forKey: "gain")
        m.setValue(NSNumber(value: hot), forKey: "hot")
        m.setValue(SCNVector3(CGFloat(tint.x), CGFloat(tint.y), CGFloat(tint.z)), forKey: "tintMul")
        m.setValue(NSNumber(value: Float(0)), forKey: "pulse")
        m.setValue(NSNumber(value: Self.revealAll), forKey: "reveal")
        m.setValue(NSNumber(value: Float(0)), forKey: "wave")
        m.setValue(NSNumber(value: Float(-100)), forKey: "waveY")
        m.setValue(NSNumber(value: Float(1)), forKey: "fade")
        m.setValue(NSNumber(value: Float(0)), forKey: "tube")
        m.setValue(NSNumber(value: rim), forKey: "rim")
        m.setValue(NSNumber(value: Float(0)), forKey: "midZ")
        m.setValue(NSNumber(value: Float(0)), forKey: "deep")
        // diffuse = texture × vertex colour; emission = the raw texture. Dividing recovers the colour.
        // pulse: extra glow on the beat (0 … 1).
        // wave/waveY: a band of light at world height waveY, sweeping up the scene after each beat.
        // fade: 1 drawn fully … 0 gone (node opacity has no effect on these, so fading goes through here).
        // tube: 1 lights a tube from the viewer's upper left, so it looks round whichever way it is turned.
        // rim: extra glow where the surface turns edge on (below 0: less).
        // midZ/deep: how far in front of the viewer the middle of the shape is, and how far it reaches from
        //         there; what is nearer is brighter and what is behind dimmer (deep 0: all the same).
        // reveal: world height below which the surface is drawn. Each word tile appears on its own,
        //         a little after the front passes it, with a bright flash (the launch animation).
        m.shaderModifiers = [.fragment: """
        #pragma arguments
        float gain;
        float hot;
        float3 tintMul;
        float pulse;
        float reveal;
        float wave;
        float waveY;
        float fade;
        float tube;
        float rim;
        float midZ;
        float deep;
        #pragma body
        float4 d = _surface.diffuse;
        float a = d.a;
        if (a * fade < 0.1) { discard_fragment(); }        // only the letters themselves exist
        float flash = 0.0;
        float3 wp = (scn_frame.inverseViewTransform * float4(_surface.position, 1.0)).xyz;
        if (reveal < 500.0) {
            float2 cell = floor(_surface.diffuseTexcoord * float2(30.0, 40.0));
            float h = fract(sin(dot(cell, float2(12.9898, 78.233))) * 43758.5453);
            float edge = reveal - h * 0.28;
            if (wp.y > edge) { discard_fragment(); }
            flash = 1.0 - smoothstep(0.0, 0.18, edge - wp.y);
        }
        float lum = max(_surface.emission.r, 0.0005);
        float3 tint = d.rgb / lum * tintMul;
        float ink = _surface.emission.a;                     // the letter itself, however faded the mesh is there
        float burn = smoothstep(0.93, 1.0, lum / max(ink, 0.001)) * smoothstep(0.45, 0.85, a);  // letter cores only
        float dy = (wp.y - waveY) / 0.3;                     // squared by hand: Metal leaves a negative number to a power undefined
        float band = wave * exp(-dy * dy);
        float g = gain * (1.0 + pulse + band * 1.4);
        if (tube > 0.0) {
            float key = max(dot(normalize(_surface.normal), float3(-0.6, 0.45, 0.66)), 0.0);
            g *= mix(1.0, 0.5 + 1.1 * key * key, tube);
        }
        if (rim != 0.0) {
            float turned = 1.0 - min(abs(dot(normalize(_surface.normal), normalize(_surface.view))), 1.0);
            turned *= turned;
            g *= 1.0 + rim * (rim > 0.0 ? turned : turned * turned);
        }
        if (deep > 0.0) {
            float near = clamp((_surface.position.z - midZ) / deep, -1.0, 1.0);
            g *= 1.0 + (near > 0.0 ? 0.35 : 0.95) * near;
        }
        float3 col = tint * lum * g + mix(tint, float3(1.0), 0.6) * burn * hot * (1.0 + 1.6 * pulse + band) * a;
        col += mix(tint, float3(1.0), 0.45) * lum * (0.55 * pulse + 0.8 * band);   // the beat lifts the words towards white
        col += mix(normalize(tint + 0.001) * 1.7, float3(1.0), 0.55) * flash * 2.4 * a;
        _output.color = float4(col * fade, a * fade);
        """]
        return m
    }

    /// A small solid part that glows in one colour (eyes, teeth, claws), or in the mesh's own times `tint`;
    /// brighter by `pulse`.
    public static func glowSolid(_ tint: SIMD3<Float>, gain: Float) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = NSColor.white
        m.setValue(SCNVector3(CGFloat(tint.x), CGFloat(tint.y), CGFloat(tint.z)), forKey: "tintMul")
        m.setValue(NSNumber(value: gain), forKey: "gain")
        m.setValue(NSNumber(value: Float(0)), forKey: "pulse")
        m.setValue(NSNumber(value: Float(1)), forKey: "fade")
        m.blendMode = .alpha
        m.shaderModifiers = [.fragment: """
        #pragma arguments
        float3 tintMul;
        float gain;
        float pulse;
        float fade;
        #pragma body
        if (fade < 0.02) { discard_fragment(); }
        _output.color = float4(_surface.diffuse.rgb * tintMul * gain * (1.0 + pulse) * fade, fade);
        """]
        return m
    }

    /// The uniforms the glow shaders read.
    static let uniformKeys = ["gain", "hot", "tintMul", "pulse", "reveal", "wave", "waveY", "fade", "tube", "rim", "midZ", "deep"]

    /// A copy that can be faded or lit on its own (it shares the texture, so it costs next to nothing).
    static func independent(_ m: SCNMaterial) -> SCNMaterial {
        let c = m.copy() as! SCNMaterial
        for k in uniformKeys { if let v = m.value(forKey: k) { c.setValue(v, forKey: k) } }
        return c
    }

    /// Give every geometry under `node` its own materials (for one falling petal, say).
    static func makeIndependent(_ node: SCNNode) {
        node.enumerateHierarchy { n, _ in
            guard let g = n.geometry?.copy() as? SCNGeometry else { return }
            g.materials = g.materials.map(independent)
            n.geometry = g
        }
    }

    /// Fade every glow material under `node` (which must have its own materials).
    static func setFade(_ node: SCNNode, _ f: Float) {
        let v = NSNumber(value: f)
        node.enumerateHierarchy { n, _ in n.geometry?.materials.forEach { $0.setValue(v, forKey: "fade") } }
    }

    /// Material that shows only the letters (everything between them is cut away).
    static func cutoutMaterial(_ image: CGImage, roughness: CGFloat = 0.5) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .physicallyBased
        m.diffuse.contents = image
        m.diffuse.wrapS = .repeat
        m.diffuse.wrapT = .repeat
        m.diffuse.mipFilter = .linear
        m.diffuse.maxAnisotropy = 8
        m.roughness.contents = roughness
        m.metalness.contents = 0.0
        m.isDoubleSided = true
        m.blendMode = .replace
        m.writesToDepthBuffer = true
        m.shaderModifiers = [.fragment: """
        if (_output.color.a < 0.45) { discard_fragment(); }
        _output.color.a = 1.0;
        """]
        return m
    }

    /// Opaque material with the words printed over a base colour.
    static func printedMaterial(_ image: CGImage, roughness: CGFloat = 0.6) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .physicallyBased
        m.diffuse.contents = image
        m.diffuse.wrapS = .repeat
        m.diffuse.wrapT = .repeat
        m.diffuse.mipFilter = .linear
        m.diffuse.maxAnisotropy = 8
        m.emission.contents = image
        m.emission.intensity = 0.8
        m.emission.wrapS = .repeat
        m.emission.wrapT = .repeat
        m.emission.mipFilter = .linear
        m.roughness.contents = roughness
        m.metalness.contents = 0.1
        return m
    }
}

/// Real 3D extruded letters from the title.
enum Letters3D {
    private static var cache: [Character: SCNText] = [:]
    static let font = WordTexture.serif(10, weight: .heavy)

    /// A letter about `height` tall, centred on its node.
    static func node(_ ch: Character, height: Float, material: SCNMaterial, depth: CGFloat = 2.2) -> SCNNode {
        let text: SCNText
        if let t = cache[ch] { text = t.copy() as! SCNText } else {
            let t = SCNText(string: String(ch), extrusionDepth: depth)
            t.font = font
            t.flatness = 0.15
            t.chamferRadius = 0.25
            cache[ch] = t
            text = t.copy() as! SCNText
        }
        text.materials = [material]
        let n = SCNNode(geometry: text)
        let (mn, mx) = n.boundingBox
        n.pivot = SCNMatrix4MakeTranslation((mn.x + mx.x) / 2, (mn.y + mx.y) / 2, (mn.z + mx.z) / 2)
        n.simdScale = SIMD3(repeating: height / 7.2)
        let holder = SCNNode()
        holder.addChildNode(n)
        return holder
    }

    /// Letters of the title (no spaces), for cycling through.
    static func letters(_ title: String) -> [Character] {
        let l = title.uppercased().filter { !$0.isWhitespace && $0 != "·" }
        return l.isEmpty ? Array("INKBLOOM") : Array(l)
    }

    /// One row of big white letters: a sprite sheet so fire particles can be letters.
    static func sheet(_ title: String) -> (CGImage, Int) {
        var seen = Set<Character>(), uniq: [Character] = []
        for c in letters(title) where !seen.contains(c) { seen.insert(c); uniq.append(c) }
        let cells = min(uniq.count, 16), cell = 128
        let ctx = CGContext(data: nil, width: cell * cells, height: cell, bitsPerComponent: 8,
                            bytesPerRow: cell * cells * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
        let f = WordTexture.serif(104, weight: .black)
        for (i, c) in uniq.prefix(cells).enumerated() {
            let s = NSAttributedString(string: String(c), attributes: [.font: f, .foregroundColor: NSColor.white])
            let sz = s.size()
            s.draw(at: CGPoint(x: CGFloat(i * cell) + (CGFloat(cell) - sz.width) / 2, y: (CGFloat(cell) - sz.height) / 2))
        }
        NSGraphicsContext.restoreGraphicsState()
        return (ctx.makeImage()!, cells)
    }
}

