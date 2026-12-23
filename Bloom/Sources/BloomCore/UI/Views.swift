import SwiftUI
import SceneKit
import AppKit

// MARK: - Root

public struct RootView: View {
    @ObservedObject var model: NowPlayingModel
    let compact: Bool

    public init(model: NowPlayingModel, compact: Bool = false) {
        self.model = model
        self.compact = compact
    }

    /// How big everything over the scene is drawn in a window of this size.
    static func scale(for size: CGSize) -> CGFloat { min(size.width / 1400, size.height / 860).clamped(0.4, 1.8) }

    public var body: some View {
        GeometryReader { geo in
            let scale = Self.scale(for: geo.size)
            // While "Vesper" is on the glass at launch, nothing else shows; then it all comes in.
            let playing = !model.title.isEmpty && !model.splash
            ZStack(alignment: .topLeading) {
                Color.black
                // The 3D scene (with its own dark album-coloured backdrop) fills the window.
                SceneHost(model: model)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                // Everything drawn over the scene lets the mouse through, so you can zoom anywhere.
                LyricsView(model: model, scale: scale)
                    .frame(width: geo.size.width * 0.4, height: geo.size.height * 0.56, alignment: .leading)
                    .padding(.leading, 70 * scale)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    .padding(.top, 60 * scale)
                    .opacity(playing && !model.riding ? 1 : 0)
                    .offset(y: playing ? 0 : 40 * scale)
                    .allowsHitTesting(false)

                // Flying with a dragon: the words circle the flower, the title sits at the top.
                if model.riding {
                    RideLyricsView(model: model, scale: scale)
                        .transition(.opacity)
                        .allowsHitTesting(false)
                    RideTitle(model: model, scale: scale)
                        .frame(maxWidth: .infinity, alignment: .top)
                        .transition(.opacity.combined(with: .offset(y: -12 * scale)))
                        .allowsHitTesting(false)
                }

                // Nothing playing yet (the app, not the screen saver): say how to begin.
                if model.onCommand != nil, model.title.isEmpty, !model.splash {
                    Text("Play a song in Music to begin")
                        .font(.system(size: 22 * scale, weight: .regular, design: .serif).italic())
                        .foregroundStyle(.white.opacity(0.5))
                        .shadow(color: .black.opacity(0.5), radius: 10 * scale)
                        .padding(.leading, 70 * scale)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                        .transition(.opacity)
                        .allowsHitTesting(false)
                }

                // The album, its title and the artist, top left; the text stops short of the controls.
                NowPlayingBadge(model: model, scale: scale,
                                maxText: max(170 * scale, geo.size.width / 2 - 200 * scale - 202 * scale))
                    .padding(.top, 34 * scale + model.topInset)
                    .padding(.leading, 70 * scale)
                    .opacity(playing && !model.riding ? 1 : 0)
                    .offset(y: playing ? 0 : -10 * scale)
                    .allowsHitTesting(false)

                // Play, skip, shuffle and repeat: always at the top in the middle; in the bottom right
                // corner while riding a dragon, where the song's title has the top. (Not in the screen saver.)
                if model.onCommand != nil {
                    TransportBar(model: model, scale: scale * (model.riding ? 0.92 : 1))
                        .padding(.top, model.riding ? 0 : max(24 * scale, 28) + model.topInset)
                        .padding(.trailing, model.riding ? 34 * scale : 0)
                        .padding(.bottom, model.riding ? 30 * scale : 0)
                        .frame(maxWidth: .infinity, maxHeight: .infinity,
                               alignment: model.riding ? .bottomTrailing : .top)
                        .opacity(playing ? 1 : 0)
                        .allowsHitTesting(playing)
                }

                // Zoomed in: the way back to the normal view, bottom right (above the controls while riding,
                // when they have that corner).
                if model.onCommand != nil, model.zoomed, playing {
                    RecenterButton(palette: model.palette, scale: scale) { model.scene.resetView() }
                        .padding(.trailing, 34 * scale)
                        .padding(.bottom, (model.riding ? 94 : 30) * scale)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
                        .transition(.opacity.combined(with: .offset(y: 8 * scale)))
                }

                if let hint = model.statusHint {
                    Text(hint)
                        .font(.system(size: 14 * scale, weight: .regular, design: .serif).italic())
                        .foregroundStyle(.white.opacity(0.8))
                        .padding(.horizontal, 18).padding(.vertical, 9)
                        .background(.white.opacity(0.06), in: Capsule())
                        .overlay(Capsule().strokeBorder(.white.opacity(0.1)))
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                        .padding(.bottom, 34 * scale)
                        .transition(.opacity)
                        .allowsHitTesting(false)
                }

                // Launch: VESPER on frosted glass, which then melts away as the flower starts to form.
                if model.splash {
                    SplashView(palette: model.palette, scale: scale)
                        .transition(.asymmetric(insertion: .identity,
                                                removal: .modifier(active: Dissolve(amount: 1), identity: Dissolve(amount: 0))))
                        .zIndex(10)
                }
            }
            .animation(.spring(response: 1.1, dampingFraction: 0.88), value: playing)
            .animation(.easeInOut(duration: 0.4), value: model.statusHint)
            .animation(.easeInOut(duration: 0.35), value: model.topInset)
        }
        .ignoresSafeArea()
    }
}

extension CGFloat {
    func clamped(_ a: CGFloat, _ b: CGFloat) -> CGFloat { Swift.min(Swift.max(self, a), b) }
}

enum Palette2 {
    static let blush = Color(red: 1.0, green: 0.74, blue: 0.87)
    static let rose = Color(red: 1.0, green: 0.45, blue: 0.72)
    static let mint = Color(red: 0.42, green: 1.0, blue: 0.68)
}

// MARK: - Logo

/// Vesper's mark: a music note whose round head has opened into a rose. The note's stem is the
/// flower's stem, and its flag curls away as a leaf. Like the app's flowers, it is drawn in rows of
/// tiny glowing tiles with gaps between them.
public struct LogoMark: View {
    public init() {}

    public var body: some View {
        Canvas { ctx, size in
            let S = Double(min(size.width, size.height))
            let o = CGPoint(x: (Double(size.width) - S) / 2, y: (Double(size.height) - S) / 2)
            func pt(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: o.x + x * S, y: o.y + y * S) }
            func mix(_ a: CGPoint, _ b: CGPoint, _ t: Double) -> CGPoint {
                CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t)
            }
            let mint = Palette2.mint, deep = Color(red: 0.16, green: 0.78, blue: 0.46)
            func tiled(_ unit: Double, _ phase: Double = 0) -> [CGFloat] {
                [7, 2.2, 4.5, 2.2, 9, 2.2, 5.5, 2.2].map { CGFloat($0 * unit) }
            }

            // The stem: up from the right of the bloom, a gentle curve.
            let foot = pt(0.515, 0.64), top = pt(0.552, 0.085)
            var stem = Path()
            stem.move(to: foot)
            stem.addQuadCurve(to: top, control: pt(0.568, 0.38))
            var green = ctx
            green.addFilter(.shadow(color: mint.opacity(0.7), radius: S * 0.02))
            green.stroke(stem, with: .color(deep.opacity(0.35)), style: StrokeStyle(lineWidth: S * 0.012, lineCap: .round))
            green.stroke(stem, with: .color(mint),
                         style: StrokeStyle(lineWidth: S * 0.03, lineCap: .round, dash: tiled(S * 0.01)))

            // The note's flag is a leaf: its edges, a midrib and veins, all in tiles.
            let tip = pt(0.815, 0.47), outer = pt(0.93, 0.17), inner = pt(0.66, 0.37), join = pt(0.556, 0.27)
            var edge = Path()
            edge.move(to: top)
            edge.addQuadCurve(to: tip, control: outer)
            edge.addQuadCurve(to: join, control: inner)
            green.stroke(edge, with: .color(mint),
                         style: StrokeStyle(lineWidth: S * 0.022, lineCap: .round, lineJoin: .round, dash: tiled(S * 0.008)))
            func quad(_ a: CGPoint, _ c: CGPoint, _ b: CGPoint, _ t: Double) -> CGPoint {
                mix(mix(a, c, t), mix(c, b, t), t)
            }
            let ribControl = mix(outer, inner, 0.55)
            var rib = Path()
            rib.move(to: mix(top, join, 0.25))
            rib.addQuadCurve(to: tip, control: ribControl)
            green.stroke(rib, with: .color(mint.opacity(0.8)),
                         style: StrokeStyle(lineWidth: S * 0.014, lineCap: .round, dash: tiled(S * 0.006)))
            for k in 1...4 {                                  // veins, from the midrib out to the edge
                let t = Double(k) / 5.2
                let from = quad(mix(top, join, 0.25), ribControl, tip, t)
                let to = quad(top, outer, tip, min(t + 0.16, 0.95))
                var vein = Path()
                vein.move(to: from)
                vein.addQuadCurve(to: to, control: mix(from, to, 0.5).applying(.init(translationX: 0, y: -S * 0.012)))
                green.stroke(vein, with: .color(mint.opacity(0.55)), style: StrokeStyle(lineWidth: S * 0.01, lineCap: .round))
            }

            // The note's head: a rose seen from above, tilted like a note head. A tight swirl at its
            // heart, then rings of cupped petals, each overlapping the ring inside it.
            var head = ctx
            head.translateBy(x: o.x + 0.31 * S, y: o.y + 0.71 * S)
            head.rotate(by: .radians(-0.4))
            head.scaleBy(x: 1, y: 0.86)
            head.addFilter(.shadow(color: Palette2.rose.opacity(0.75), radius: S * 0.026))
            let R = 0.235 * S
            let white = Color(red: 1, green: 0.93, blue: 0.96)
            // Each petal is a scallop: an arc bulging out from the heart whose ends curl back in, so
            // neighbours meet in soft points — the outline of a rose seen from above.
            let rings: [(n: Int, r: Double, lw: Double, color: Color, turn: Double)] = [
                (6, 1.0, 0.08, Palette2.rose, 0.25),
                (5, 0.75, 0.085, Color(red: 1, green: 0.6, blue: 0.8), 0.9),
                (4, 0.52, 0.09, Palette2.blush, 0.2),
                (3, 0.32, 0.09, white, 1.3),
            ]
            for ring in rings {
                for k in 0..<ring.n {
                    let az = ring.turn + Double(k) / Double(ring.n) * 2 * .pi
                    let c = CGPoint(x: ring.r * R * 0.5 * cos(az), y: ring.r * R * 0.5 * sin(az))
                    let rad = ring.r * R * 0.5
                    let span = 1.25 + 1.6 / Double(ring.n)
                    var petal = Path()
                    petal.addArc(center: c, radius: rad, startAngle: .radians(az - span),
                                 endAngle: .radians(az + span), clockwise: false)
                    head.stroke(petal, with: .color(ring.color.opacity(0.62)),
                                style: StrokeStyle(lineWidth: R * ring.lw * 0.6, lineCap: .round, dash: tiled(R * 0.02)))
                    // The middle of each petal's edge, where it curls, is thicker and brighter.
                    var lip = Path()
                    lip.addArc(center: c, radius: rad, startAngle: .radians(az - span * 0.45),
                               endAngle: .radians(az + span * 0.45), clockwise: false)
                    head.stroke(lip, with: .color(ring.color),
                                style: StrokeStyle(lineWidth: R * ring.lw, lineCap: .round, dash: tiled(R * 0.024), dashPhase: R * 0.03))
                }
            }
            var swirl = Path()
            for k in 0...48 {
                let t = Double(k) / 48
                let a = 0.6 + t * 1.7 * 2 * .pi
                let rr = R * (0.04 + 0.2 * t)
                let p = CGPoint(x: rr * cos(a), y: rr * sin(a))
                if k == 0 { swirl.move(to: p) } else { swirl.addLine(to: p) }
            }
            head.stroke(swirl, with: .color(white),
                        style: StrokeStyle(lineWidth: R * 0.085, lineCap: .round, lineJoin: .round, dash: tiled(R * 0.02)))
        }
    }
}

/// The wordmark: VESPER in a light, widely spaced serif, white warming to blush, softly glowing.
public struct Wordmark: View {
    let size: CGFloat
    public init(size: CGFloat) { self.size = size }
    public var body: some View {
        Text("VESPER")
            .font(.system(size: size * 0.6, weight: .light, design: .serif))
            .kerning(size * 0.6 * 0.3)
            .foregroundStyle(LinearGradient(colors: [.white, Palette2.blush],
                                            startPoint: .topLeading, endPoint: .bottomTrailing))
            .shadow(color: Palette2.rose.opacity(0.45), radius: size * 0.16)
            .fixedSize()
    }
}

/// The launch screen: the mark and VESPER in the middle of a pane of frosted, fluted glass tinted
/// with the album's colours. It shows once, as the app opens, then melts away.
public struct SplashView: View {
    let palette: [RGB]
    let scale: CGFloat
    @State private var shown = false
    public init(palette: [RGB], scale: CGFloat, shown: Bool = false) {
        self.palette = palette; self.scale = scale; _shown = State(initialValue: shown)
    }

    public var body: some View {
        let word: CGFloat = 104 * scale
        ZStack {
            FrostedGlass(palette: palette, scale: scale)
            VStack(spacing: 20 * scale) {
                LogoMark().frame(width: 170 * scale, height: 170 * scale)
                Wordmark(size: word)
                    .offset(x: word * 0.6 * 0.3 / 2)          // the letter spacing trails the last letter
                Text("A FLOWER FOR EVERY SONG")
                    .font(.system(size: 12.5 * scale, weight: .semibold, design: .serif))
                    .tracking(4.2 * scale)
                    .foregroundStyle(Palette2.blush.opacity(0.8))
                    .offset(x: 2.1 * scale)
            }
            .shadow(color: .black.opacity(0.35), radius: 24 * scale)
            .opacity(shown ? 1 : 0)
            .scaleEffect(shown ? 1 : 0.94)
            .blur(radius: shown ? 0 : 12 * scale)
        }
        .onAppear { withAnimation(.easeOut(duration: 1.0)) { shown = true } }
    }
}

/// Fades, softens and swells a little as it goes.
struct Dissolve: ViewModifier {
    let amount: Double
    func body(content: Content) -> some View {
        content
            .opacity(1 - amount)
            .blur(radius: amount * 28)
            .scaleEffect(1 + amount * 0.05)
    }
}

/// Frosted glass in front of slowly drifting pools of the album's colours: a milky pane with fine
/// grain, vertical flutes catching the light, and a sheen across it.
struct FrostedGlass: View {
    let palette: [RGB]
    let scale: CGFloat

    var body: some View {
        TimelineView(.animation) { ctx in
            let t = ctx.date.timeIntervalSinceReferenceDate
            Canvas { g, size in
                let w = Double(size.width), h = Double(size.height), s = Double(scale)
                let all = CGRect(origin: .zero, size: size)
                g.fill(Path(all), with: .color(Color(red: 0.035, green: 0.03, blue: 0.05)))
                // What is behind the glass: soft pools of colour, drifting.
                let cols = Self.colours(palette)
                let spots: [(x: Double, y: Double, r: Double, sp: Double)] =
                    [(0.3, 0.38, 0.62, 0.11), (0.72, 0.62, 0.58, 0.083), (0.55, 0.2, 0.42, 0.13), (0.2, 0.8, 0.45, 0.07)]
                for (i, sp) in spots.enumerated() {
                    let c = cols[i % cols.count]
                    let x = (sp.x + 0.07 * sin(t * sp.sp + Double(i) * 1.9)) * w
                    let y = (sp.y + 0.06 * cos(t * sp.sp * 1.3 + Double(i))) * h
                    let r = sp.r * max(w, h) * 0.62
                    g.fill(Path(ellipseIn: CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)),
                           with: .radialGradient(Gradient(colors: [c.opacity(0.62), c.opacity(0.22), c.opacity(0)]),
                                                 center: CGPoint(x: x, y: y), startRadius: 0, endRadius: r))
                }
                // The pane: milky, with flutes that bend the light at their edges.
                g.fill(Path(all), with: .color(.white.opacity(0.045)))
                let flute = 30 * s
                var x = 0.0
                while x < w {
                    g.fill(Path(CGRect(x: x, y: 0, width: flute, height: h)),
                           with: .linearGradient(Gradient(stops: [
                            .init(color: .white.opacity(0.0), location: 0),
                            .init(color: .white.opacity(0.05), location: 0.38),
                            .init(color: .white.opacity(0.012), location: 0.7),
                            .init(color: .black.opacity(0.07), location: 0.97),
                            .init(color: .white.opacity(0.0), location: 1)]),
                                                 startPoint: CGPoint(x: x, y: 0), endPoint: CGPoint(x: x + flute, y: 0)))
                    x += flute
                }
                var grain = g
                grain.opacity = 0.09
                grain.blendMode = .overlay
                grain.fill(Path(all), with: .tiledImage(Image(nsImage: Grain.image), scale: 0.5))
                // A sheen across the glass, and its edges a little darker.
                g.fill(Path(all), with: .linearGradient(Gradient(stops: [
                    .init(color: .white.opacity(0.07), location: 0),
                    .init(color: .white.opacity(0), location: 0.42),
                    .init(color: .white.opacity(0.03), location: 0.75),
                    .init(color: .white.opacity(0), location: 1)]),
                    startPoint: .zero, endPoint: CGPoint(x: w, y: h)))
                g.fill(Path(all), with: .radialGradient(Gradient(colors: [.clear, .black.opacity(0.4)]),
                                                        center: CGPoint(x: w / 2, y: h / 2),
                                                        startRadius: min(w, h) * 0.35, endRadius: max(w, h) * 0.75))
            }
        }
    }

    /// The album's colours, made bright enough to glow through the glass.
    static func colours(_ palette: [RGB]) -> [Color] {
        let lifted = palette.prefix(4).map { c -> Color in
            let (h, s, b) = c.hsb
            let l = RGB.hsb(h, min(max(s * 1.15, s > 0.12 ? 0.5 : 0), 0.9), min(max(b, 0.55) * 1.1, 1))
            return Color(red: Double(l.r), green: Double(l.g), blue: Double(l.b))
        }
        return lifted.isEmpty ? [Palette2.rose, Palette2.blush] : lifted
    }
}

// MARK: - Now playing badge

/// The album cover, large, with the song's title and the artist beside it.
public struct NowPlayingBadge: View {
    @ObservedObject var model: NowPlayingModel
    let scale: CGFloat
    let maxText: CGFloat
    public init(model: NowPlayingModel, scale: CGFloat, maxText: CGFloat) {
        self.model = model; self.scale = scale; self.maxText = maxText
    }

    public var body: some View {
        let side = 112 * scale, corner = 14 * scale
        let accent = TransportBar.accent(model.palette)
        HStack(alignment: .center, spacing: 20 * scale) {
            ZStack {
                RoundedRectangle(cornerRadius: corner, style: .continuous).fill(.white.opacity(0.06))
                Image(systemName: "music.note").font(.system(size: side * 0.3, weight: .light))
                    .foregroundStyle(.white.opacity(0.3))
                if let art = model.artwork {
                    Image(nsImage: art).resizable().aspectRatio(contentMode: .fill)
                        .frame(width: side, height: side)
                        .transition(.opacity)
                }
            }
            .frame(width: side, height: side)
            .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: corner, style: .continuous).strokeBorder(.white.opacity(0.14)))
            .shadow(color: accent.opacity(0.28), radius: 30 * scale)
            .shadow(color: .black.opacity(0.55), radius: 22 * scale, y: 10 * scale)
            VStack(alignment: .leading, spacing: 8 * scale) {
                Text(model.title)
                    .font(.system(size: 32 * scale, weight: .regular, design: .serif).italic())
                    .foregroundStyle(.white.opacity(0.96))
                    .lineLimit(2)
                    .minimumScaleFactor(0.8)
                Text(model.artist.uppercased())
                    .font(.system(size: 13 * scale, weight: .semibold, design: .serif))
                    .tracking(2.6 * scale)
                    .foregroundStyle(Palette2.blush.opacity(0.75))
                    .lineLimit(1)
            }
            .frame(maxWidth: maxText, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
            .shadow(color: .black.opacity(0.55), radius: 12 * scale)
        }
        .animation(.easeInOut(duration: 0.6), value: model.title)
        .animation(.easeInOut(duration: 0.5), value: model.artwork != nil)
    }
}

// MARK: - Riding a dragon: the title at the top, the lyrics round the flower

public struct RideTitle: View {
    @ObservedObject var model: NowPlayingModel
    let scale: CGFloat
    public init(model: NowPlayingModel, scale: CGFloat) { self.model = model; self.scale = scale }
    /// From the top of the screen (under a notch): the space above, the title's row, a gap, the artist's row.
    private static let above = 30.0, titleRow = 36.0, gap = 6.0, artistRow = 13.0
    /// How far down the title reaches: the lyrics that circle the flower stay below it.
    static func bottom(scale: CGFloat, topInset: CGFloat) -> Double {
        Double(topInset) + (above + titleRow + gap + artistRow) * Double(scale)
    }
    public var body: some View {
        VStack(spacing: Self.gap * scale) {
            Text(model.title)
                .font(.system(size: 30 * scale, weight: .regular, design: .serif).italic())
                .foregroundStyle(.white.opacity(0.96))
                .shadow(color: Palette2.rose.opacity(0.35), radius: 14 * scale)
                .frame(height: Self.titleRow * scale)
            if !model.artist.isEmpty {
                Text(model.artist.uppercased())
                    .font(.system(size: 10.5 * scale, weight: .semibold, design: .serif))
                    .tracking(2.6 * scale)
                    .foregroundStyle(Palette2.blush.opacity(0.7))
                    .frame(height: Self.artistRow * scale)
            }
        }
        .lineLimit(1)
        .padding(.top, Self.above * scale + model.topInset)
        .shadow(color: .black.opacity(0.6), radius: 12 * scale)
        .animation(.easeInOut(duration: 0.6), value: model.title)
    }
}

struct RideLyricsView: View {
    @ObservedObject var model: NowPlayingModel
    let scale: CGFloat
    var body: some View {
        TimelineView(.animation) { ctx in
            let clock = model.lyricClock(at: ctx.date.timeIntervalSince1970)
            let frame = model.scene.rideFrame
            let lines = model.shownLyrics
            let palette = model.palette
            let pulse = Interlude.beatPulse(at: clock.song, beats: model.rhythm?.beats ?? [])
            let topInset = model.topInset
            Canvas { g, size in
                LyricRing.draw(&g, size: size, lines: lines, clock: clock, frame: frame, scale: scale, topInset: topInset,
                               palette: palette, pulse: pulse)
            }
        }
    }
}

/// The sung line written round the flower, on an oval that hugs the bloom: along the top, and, when
/// it is long, carried on round the bottom. Lines slide in round the oval from the left and leave to
/// the right. As in the normal view, louder words are bigger, the light fills each letter as it is
/// sung and glows in the album's colour, and the second voice runs round a smaller oval inside.
public enum LyricRing {
    /// An oval: `rx` wide, `up` tall above the centre and `down` below, walked by arc length.
    struct Oval {
        let c: CGPoint, rx: Double, up: Double, down: Double
        private var table: [(t: Double, s: Double)] = []
        init(c: CGPoint, rx: Double, up: Double, down: Double) {
            self.c = c; self.rx = rx; self.up = up; self.down = down
            // Arc length measured from the top (t = π/2), increasing clockwise, all the way round.
            let n = 720
            var s = 0.0, last = point(.pi / 2)
            table.reserveCapacity(n + 1)
            table.append((.pi / 2, 0))
            for k in 1...n {
                let t = .pi / 2 - 2 * .pi * Double(k) / Double(n)
                let p = point(t)
                s += hypot(p.x - last.x, p.y - last.y); last = p
                table.append((t, s))
            }
        }
        var length: Double { table.last!.s }
        func point(_ t: Double) -> CGPoint {
            let ry = sin(t) >= 0 ? up : down
            return CGPoint(x: c.x + rx * cos(t), y: c.y - ry * sin(t))
        }
        /// The parameter `s` along the oval clockwise from the top (wrapping round).
        func param(_ s: Double) -> Double {
            let L = length
            var u = s.truncatingRemainder(dividingBy: L); if u < 0 { u += L }
            var lo = 0, hi = table.count - 1
            while hi - lo > 1 { let m = (lo + hi) / 2; if table[m].s < u { lo = m } else { hi = m } }
            let a = table[lo], b = table[hi]
            let w = b.s > a.s ? (u - a.s) / (b.s - a.s) : 0
            return a.t + (b.t - a.t) * w
        }
        /// Where a letter goes, and its turn, `s` along clockwise from the top. `inside` turns the
        /// letter to read the other way (left to right along the bottom).
        func place(_ s: Double, inside: Bool) -> (CGPoint, Double) {
            let t = param(s)
            let ry = sin(t) >= 0 ? up : down
            let dir = CGPoint(x: rx * sin(t), y: ry * cos(t))           // clockwise
            let ang = atan2(dir.y, dir.x)
            return (point(t), inside ? ang + .pi : ang)
        }
    }

    /// The second voice's oval sits this far (in the main voice's font sizes) inside the main one, and
    /// its letters stand on the flower side of it.
    static let secondInset = 0.25

    /// One voice laid round an oval: its letters, their widths at font size `fs` (each letter's word
    /// at its own size), and the runs of letters along the top and, for a long line, round the bottom.
    struct Laid {
        let letters: [SungLetter]
        let fs: Double
        let italic: Bool
        /// Each letter resolved at its size, once a frame, for every layer.
        let glyphs: [GraphicsContext.ResolvedText]
        let widths: [Double]
        /// The letters of each run, from left to right.
        let parts: [[Int]]
    }

    /// Letters `r` in the order they stand from left to right. A line that reads from the right is turned
    /// round; in either kind, words that read the other way from the line are turned round within it.
    static func leftToRight(_ letters: [SungLetter], _ r: Range<Int>) -> [Int] {
        let back = Writing.rightToLeft(letters.map(\.text).joined())
        func other(_ i: Int) -> Bool { letters[i].time != nil && Writing.rightToLeft(letters[i].text) != back }
        var out: [Int] = [], i = r.lowerBound
        while i < r.upperBound {
            guard other(i) else { out.append(i); i += 1; continue }
            // A run read the other way: these letters, and the spaces between them.
            var end = i, k = i
            while k < r.upperBound, other(k) || letters[k].time == nil { if other(k) { end = k }; k += 1 }
            out += (i...end).reversed()
            i = end + 1
        }
        return back ? out.reversed() : out
    }

    static func letter(_ l: SungLetter, size fs: Double, italic: Bool) -> Text {
        var font = Font.system(size: fs * l.size, weight: italic ? .regular : .medium, design: .serif)
        if italic { font = font.italic() }
        return Text(l.text).font(font).foregroundColor(Color(white: 0.97))
    }

    /// Lays `letters` round an oval `length` long. Short lines arch over the top; long ones split at
    /// the gap between words nearest their middle and carry on round the bottom; all shrink to fit if they must.
    static func lay(_ letters: [SungLetter], size base: Double, italic: Bool, length L: Double,
                    in g: GraphicsContext) -> Laid? {
        guard !letters.isEmpty else { return nil }
        let topCap = L * 0.56, bottomCap = L * 0.4            // the most of the oval one part may use
        var glyphs: [GraphicsContext.ResolvedText] = []
        func measure(_ fs: Double) -> [Double] {
            glyphs = letters.map { g.resolve(letter($0, size: fs, italic: italic)) }
            return glyphs.map { Double($0.measure(in: CGSize(width: 1e4, height: 1e4)).width) + fs * 0.035 }
        }
        var fs = base
        var widths = measure(fs)
        var split = letters.count
        let total = widths.reduce(0, +)
        if total > topCap {
            var acc = 0.0, bestGap = Double.infinity
            for (i, l) in letters.enumerated() {
                // Between words: at a space, or where the next word follows directly.
                if l.time == nil || (i > 0 && l.time?.index == 0 && letters[i - 1].time != nil), abs(acc - total / 2) < bestGap { bestGap = abs(acc - total / 2); split = i }
                acc += widths[i]
            }
        }
        let rest = split < letters.count && letters[split].time == nil ? split + 1 : split
        let parts = [0..<split, rest..<letters.count].filter { !$0.isEmpty }
        let spans = parts.map { r in r.map { widths[$0] }.reduce(0, +) }
        let fit = min(topCap / max(spans[0], 1), spans.count > 1 ? bottomCap / max(spans[1], 1) : 1, 1)
        if fit < 1 { fs *= fit; widths = measure(fs) }
        return Laid(letters: letters, fs: fs, italic: italic, glyphs: glyphs, widths: widths,
                    parts: parts.map { leftToRight(letters, $0) })
    }

    public static func draw(_ g: inout GraphicsContext, size: CGSize, lines: [LyricLine], time t: Double,
                            frame f: BloomScene.RideFrame, scale: CGFloat, topInset: CGFloat = 0,
                            palette: [RGB] = [], pulse: Double = 0) {
        draw(&g, size: size, lines: lines, clock: LyricClock(t), frame: f, scale: scale, topInset: topInset,
             palette: palette, pulse: pulse)
    }

    static func draw(_ g: inout GraphicsContext, size: CGSize, lines: [LyricLine], clock: LyricClock,
                     frame f: BloomScene.RideFrame, scale: CGFloat, topInset: CGFloat, palette: [RGB], pulse: Double) {
        let t = clock.song
        let show = LyricStage.smooth((Double(f.amount) - 0.55) / 0.45)
        guard show > 0.01, !lines.isEmpty else { return }
        let half = Double(size.height) / 2
        let c = CGPoint(x: Double(size.width) / 2 + Double(f.centre.x) * half, y: half - Double(f.centre.y) * half)
        let base = 29 * Double(scale), sc = Double(scale)
        // Just outside the petals, but never off the screen, nor up into the title: that sits lower under
        // a notch, and the loudest words, held, stand well above the others.
        let ceiling = RideTitle.bottom(scale: scale, topInset: topInset) + 12 * sc
            + base * Voices.loudest * (1 + LyricLook.heldSwell)
        let rx = min(Double(f.reach.x) * half * 1.03 + 14 * sc, Double(size.width) / 2 - 34 * sc - base)
        let up = min(max(Double(f.reach.y) * half * 1.05 + 18 * sc, rx * 0.5), Double(c.y) - ceiling)
        let down = min(max(Double(f.reach.z) * half + 24 * sc, rx * 0.5), Double(size.height) - Double(c.y) - 22 * sc - base * 1.1)
        guard rx > 40, up > 30, down > 30 else { return }
        let oval = Oval(c: c, rx: rx, up: up, down: down)
        let glow = LyricLook.colours(palette)

        for st in LyricStage.stages(at: clock, in: lines) {
            let alpha = st.enter * (1 - st.exit) * show
            guard alpha > 0.003 else { continue }              // slid away (its letters drift up in the flat view)
            let line = lines[st.index]
            let voices = LyricLook.letters(for: line)
            let main = lay(voices.main, size: base, italic: false, length: oval.length, in: g)
            // The second voice runs round a smaller oval inside, smaller and in italics.
            let gap = secondInset * (main?.fs ?? base)
            let inner = voices.backing.isEmpty ? nil : Oval(c: c, rx: rx - gap, up: up - gap, down: down - gap)
            let second = inner.flatMap { lay(voices.backing, size: base * LyricLineView.second, italic: true, length: $0.length, in: g) }
            guard main != nil || second != nil else { continue }

            let slide = ((1 - st.enter) * 0.32 - st.exit * 0.26) * (rx + up) / 2     // in from the left, out to the right
            let blur = (1 - st.enter) * 4 + st.exit * 5
            let spread = LyricStage.leaveSpread(line)
            // The dark shadow of the letters so they read over the petals, the glow of those being
            // sung, then the letters (see `SungTextRenderer.Pass`).
            for pass in [SungTextRenderer.Pass.shade, .glow, .letters] {
                var layer = g
                layer.opacity = alpha
                if pass == .shade {
                    layer.addFilter(.shadow(color: .black.opacity(0.65), radius: 11 * scale, options: .shadowOnly))
                }
                if blur > 0.05 { layer.addFilter(.blur(radius: blur)) }
                layer.drawLayer { l in
                    let ring = Ring(time: t, early: st.early, exitAt: st.exitAt, spread: spread, pulse: pulse, scale: sc,
                                    slide: slide, pass: pass == .shade ? .letters : pass)
                    if let main { ring.draw(main, on: oval, outside: true, glow: glow.main.color, in: l) }
                    if let second, let inner { ring.draw(second, on: inner, outside: false, glow: glow.second.color, in: l) }
                }
            }
        }
    }

    /// Draws a laid-out voice round its oval at one moment, each letter lit as it is sung.
    struct Ring {
        let time: Double, early: Double, exitAt: Double, spread: Double, pulse: Double, scale: Double, slide: Double
        let pass: SungTextRenderer.Pass

        /// `outside`: the letters stand outside the oval (above it along the top, below it along the
        /// bottom); otherwise on the flower side.
        func draw(_ v: Laid, on oval: Oval, outside: Bool, glow: Color, in l: GraphicsContext) {
            let L = oval.length
            for (k, part) in v.parts.enumerated() {
                let top = k == 0
                let anchor: UnitPoint = top == outside ? .bottom : .top
                let span = part.map { v.widths[$0] }.reduce(0, +)
                // Top: reads clockwise from the left. Bottom: reads left to right below the flower,
                // which is anticlockwise round the oval, from L/2 + span/2 back towards L/2 - span/2.
                var s = top ? -span / 2 + slide : L / 2 + span / 2 - slide
                for i in part {
                    let w = v.widths[i]
                    let mid = top ? s + w / 2 : s - w / 2
                    s = top ? s + w : s - w
                    guard let lt = v.letters[i].time else { continue }              // the spaces
                    let st = LyricLook.state(lt, at: time, exitAt: exitAt, spread: spread, pulse: pulse, early: early)
                    // The ring moves the line in and out itself; a letter only waits to rise in (the
                    // second voice comes in when it is about to be sung).
                    let rise = LyricStage.smooth((time + early - lt.appear) / LyricLook.riseTime)
                    guard rise > 0.002 else { continue }
                    if pass == .glow, st.glow <= 0.01 || st.fill <= 0 { continue }
                    let em = v.fs * v.letters[i].size
                    let glyph = v.glyphs[i]
                    let (at, ang) = oval.place(mid, inside: !top)
                    var cx = l
                    cx.opacity = rise
                    cx.translateBy(x: at.x, y: at.y)
                    cx.rotate(by: .radians(ang))
                    cx.translateBy(x: st.spread * em, y: 0)
                    cx.scaleBy(x: st.swell, y: st.swell)                           // a held note swells
                    if st.fill < 1, pass == .letters {
                        var dim = cx
                        dim.opacity = rise * LyricLook.dim
                        dim.draw(glyph, at: .zero, anchor: anchor)
                    }
                    guard st.fill > 0 else { continue }
                    var lit = cx
                    if st.fill < 1 {
                        let gw = w - v.fs * 0.035
                        SungTextRenderer.light(&lit, over: CGRect(x: -gw / 2, y: 0, width: gw, height: 0), fill: st.fill,
                                               feather: 0.35 * em, pad: 2 * em, rightToLeft: lt.rightToLeft)
                    }
                    if pass == .letters { lit.draw(glyph, at: .zero, anchor: anchor) }
                    else {
                        SungTextRenderer.glowing(in: lit, glow: glow, amount: st.glow, pulse: pulse, em: em) {
                            $0.draw(glyph, at: .zero, anchor: anchor)
                        }
                    }
                }
            }
        }
    }
}

// MARK: - Lyrics: one line at a time, lit as it is sung

public struct LyricsView: View {
    @ObservedObject var model: NowPlayingModel
    let scale: CGFloat
    public init(model: NowPlayingModel, scale: CGFloat) { self.model = model; self.scale = scale }

    public var body: some View {
        // Hidden while riding a dragon (the ring shows the words then): no need to draw it every frame.
        TimelineView(.animation(paused: model.riding)) { ctx in
            let clock = model.lyricClock(at: ctx.date.timeIntervalSince1970)
            let lines = model.shownLyrics
            ZStack(alignment: .leading) {
                // No one singing: three dots in the words' place, lighting up until they start.
                if !model.lyricsLoading {
                    InterludeDots(model: model, clock: clock, scale: scale)
                }
                // Each letter rises in, is lit and drifts up into light by itself (see `LyricLook`).
                let glow = LyricLook.colours(model.palette)
                let pulse = Interlude.beatPulse(at: clock.song, beats: model.rhythm?.beats ?? [])
                ForEach(LyricStage.stages(at: clock, in: lines), id: \.index) { st in
                    LyricLineView(line: lines[st.index], time: clock.song, early: st.early, exitAt: st.exitAt,
                                  spread: LyricStage.leaveSpread(lines[st.index]), scale: scale,
                                  colours: (glow.main.color, glow.second.color), pulse: pulse)
                }
                if lines.isEmpty, !model.title.isEmpty, model.lyricsLoading {
                    Text("Finding the words…")
                        .font(.system(size: 22 * scale, weight: .regular, design: .serif).italic())
                        .foregroundStyle(.white.opacity(0.45))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }
}

/// When each line slides in and fades out. Everything is a function of the song position (and, in a
/// pause, of how long it has lasted: `LyricClock`), so it is perfectly smooth and never depends on
/// SwiftUI animation timing.
public enum LyricStage {
    /// The lyrics run this far ahead of the song: a letter takes 0.15 s to come alight, so it is bright as
    /// its word is heard, not after.
    public static let ahead = 0.12
    /// A line on show: how far in (`enter`, 0 … 1) and out (`exit`, 0 … 1 over `fade`), the moment of
    /// the song it starts to go, and how far its coming in is ahead of the song (`LyricClock`).
    struct Stage { let index: Int; let enter: Double; let exit: Double; let exitAt: Double; let early: Double }
    static let lead = 0.42         // a line starts rising in this long before it is sung
    static let fade = 0.5
    /// How long one letter takes to go: to drift up and melt into light.
    static let leave = 0.9

    /// The letters of a line go one after another, in the order they are sung, over this long.
    static func leaveSpread(_ l: LyricLine) -> Double {
        min(0.3, 0.012 * Double((l.words + l.backing).reduce(0) { $0 + $1.text.count }))
    }

    /// When line `j` starts to go: a little after it has been said, and in time for the next.
    static func exitAt(_ lines: [LyricLine], _ j: Int) -> Double {
        let l = lines[j]
        let next = j + 1 < lines.count ? lines[j + 1].time : .infinity
        return max(min(saidEnd(l) + 0.55, next - lead - 0.15), l.time + 0.3)
    }

    /// When the last letter of line `j` has drifted up and faded.
    static func gone(_ lines: [LyricLine], _ j: Int) -> Double {
        exitAt(lines, j) + leaveSpread(lines[j]) + leave
    }

    static func smooth(_ x: Double) -> Double { let c = min(max(x, 0), 1); return c * c * (3 - 2 * c) }

    /// When the last word of a line has been said, by either voice.
    static func saidEnd(_ l: LyricLine) -> Double {
        func end(_ words: [LyricWord]) -> Double? {
            words.last.map { w in w.end ?? max(l.end ?? w.time + 0.6, w.time + 0.3) }
        }
        let said = [end(l.words), end(l.backing)].compactMap { $0 }
        return said.max() ?? l.end ?? l.time + 3
    }

    /// The latest line `j` (not the last) can still be going, whatever its words: its letters
    /// start to go at the latest just before the next line comes in.
    static func latestGone(_ lines: [LyricLine], _ j: Int) -> Double {
        max(lines[j + 1].time - lead - 0.15, lines[j].time + 0.3) + 0.3 + leave
    }

    static func stages(at t: Double, in lines: [LyricLine]) -> [Stage] { stages(at: LyricClock(t), in: lines) }

    static func stages(at c: LyricClock, in lines: [LyricLine]) -> [Stage] {
        let t = c.song
        var i = LRC.index(at: t + lead, in: lines) ?? -1
        if c.early > 0 { i = max(i, min(LRC.index(at: c.stage + lead, in: lines) ?? -1, c.last)) }
        guard i >= 0 else { return [] }
        var out: [Stage] = []
        // Back from the line coming in, past every line still going: with quick lines there can
        // be several. `latestGone` only grows down the lines, so once one is surely gone, all before are.
        for j in stride(from: i, through: 0, by: -1) {
            if j < i, t >= latestGone(lines, j) { break }
            let coming = j <= c.last ? c.early : 0
            let enter = smooth((t + coming - lines[j].time + lead) / fade)
            // Once it has been sung it goes; at the latest as the next line comes in.
            let leaves = exitAt(lines, j)
            let going = leaves <= c.begun ? c.early : 0
            let exit = smooth((t + going - leaves) / fade)
            if enter > 0.001 && t + going < gone(lines, j) {
                out.append(Stage(index: j, enter: enter, exit: exit, exitAt: leaves - going, early: coming))
            }
        }
        return out.reversed()
    }

    /// Paused at `t`: how far the stage runs on until nothing is half way in or out, the last line that
    /// comes in, and up to when a line may start to go. Lines that have begun to go finish going, and so
    /// does one the next line is already coming in over (quick lines). The next one comes in only if it
    /// would have while they went; it then waits to be sung.
    static func rest(from t: Double, in lines: [LyricLine], gaps: [Interlude.Gap]) -> (at: Double, last: Int, begun: Double) {
        var at = t, begun = t
        var last = LRC.index(at: t + lead, in: lines) ?? -1
        for j in stride(from: last, through: 0, by: -1) {
            if j < last, t >= latestGone(lines, j) { break }
            let leaves = exitAt(lines, j)
            if j < last || leaves <= t { at = max(at, gone(lines, j)); begun = max(begun, leaves) }
        }
        if last >= 0, last + 1 < lines.count, exitAt(lines, last) <= t, lines[last + 1].time - lead <= at { last += 1 }
        let rising = last < 0 ? [] : { $0.main + $0.backing }(LyricLook.letters(for: lines[last])).compactMap(\.time?.appear).sorted()
        while true {
            let before = at
            for a in rising where a <= at { at = max(at, a + LyricLook.riseTime) }
            for g in gaps {                                             // the three dots, coming or going
                if g.start <= at, at < g.start + Interlude.appear { at = g.start + Interlude.appear }
                let left = g.end - Interlude.leaveLead
                if at >= left + 0.03, at < left + Interlude.leaveTime { at = left + Interlude.leaveTime }
            }
            if at == before { return (at, last, begun) }
        }
    }
}

/// One sung line: the main voice in the serif, each word as big as it is loud, and under it, smaller
/// and in italics, the second voice. Every letter is drawn by `SungTextRenderer`.
struct LyricLineView: View {
    let line: LyricLine
    let time: Double
    /// How far its coming in is ahead of the song (`LyricClock`).
    var early = 0.0
    /// When the line starts to go, and over how long its letters go.
    let exitAt: Double
    let spread: Double
    let scale: CGFloat
    /// The glow of the main voice and of the second voice.
    let colours: (main: Color, second: Color)
    /// The beat's glow, 0 … 1.
    let pulse: Double

    /// The second voice against the main one.
    static let second = 0.56

    var body: some View {
        let parts = LyricLook.letters(for: line)
        let base = (Writing.width(line.text) > 44 ? 42 : 52) * scale
        let back = Writing.rightToLeft(line.text)
        VStack(alignment: .leading, spacing: 6 * scale) {
            if !parts.main.isEmpty {
                voice(parts.main, size: base, italic: false, glow: colours.main)
            }
            if !parts.backing.isEmpty {
                voice(parts.backing, size: base * Self.second, italic: true, glow: colours.second)
            }
        }
        .environment(\.layoutDirection, back ? .rightToLeft : .leftToRight)       // Arabic and Hebrew start at the right
    }

    /// One voice: one text, laid out once, drawn by `SungTextRenderer` in its three layers. It is
    /// filled plain white; the renderer gives the letters their grain.
    private func voice(_ letters: [SungLetter], size: CGFloat, italic: Bool, glow: Color) -> some View {
        Self.text(letters, size: size, italic: italic)
            .foregroundStyle(.white)
            .lineSpacing(size * 0.1)
            .textRenderer(SungTextRenderer(time: time, early: early, exitAt: exitAt, spread: spread, glow: glow,
                                           pulse: pulse, scale: scale, size: size, rightToLeft: Writing.rightToLeft(line.text)))
            .fixedSize(horizontal: false, vertical: true)
            .scaleEffect(x: 1, y: 1.1, anchor: .leading)       // a little stretched, top and bottom
    }

    /// The letters as one Text, each tagged with when it is sung and set as big as its word is loud.
    static func text(_ letters: [SungLetter], size: CGFloat, italic: Bool) -> Text {
        var out = Text("")
        for l in letters {
            var font = Font.system(size: size * l.size, weight: italic ? .regular : .medium, design: .serif)
            if italic { font = font.italic() }
            let t = Text(l.text).font(font)
            out = out + (l.time.map { t.customAttribute($0) } ?? t)
        }
        return out
    }
}

/// Draws each letter as `LyricLook` says: dim until it is sung, then filled with light from the left
/// as it is sung, glowing in the album's colour while its word sounds (a little more on the beat),
/// swelling on a held note, rising in and drifting up into light.
struct SungTextRenderer: TextRenderer {
    var time: Double
    var early = 0.0
    var exitAt: Double
    var spread: Double
    var glow: Color
    var pulse: Double
    var scale: CGFloat
    /// The voice's font size before louder words are made bigger.
    var size: CGFloat
    /// The line starts at the right.
    var rightToLeft = false
    /// A voice is drawn in three layers, in this order: the dark shadow of its letters (so they read
    /// on any background), the glow of those being sung, and the letters themselves, once. So the
    /// shadow never dims the glow, and the glow never tints or thickens the letters.
    enum Pass { case shade, glow, letters }

    /// The letters' matte paper grain.
    static let grain = GraphicsContext.Shading.tiledImage(Image(nsImage: Grain.image), scale: 0.5)

    /// Room round the text for the shadow, the glow, letters rising in and drifting up as they go.
    var displayPadding: EdgeInsets {
        let p = 40 * scale
        let drift = (LyricLook.driftUp + 0.5) * Voices.loudest * size       // over the loudest word
        return EdgeInsets(top: p + drift, leading: p, bottom: p + LyricLook.rise * scale, trailing: p)
    }

    func draw(layout: Text.Layout, in ctx: inout GraphicsContext) {
        let area = layout.reduce(CGRect.null) { $0.union($1.typographicBounds.rect) }
        guard !area.isNull else { return }
        // Lines set from the right are laid out in the padding's width too, and stand that much too far
        // right: the widest belongs at the left edge.
        if rightToLeft, let left = layout.joined().filter({ $0[LetterTime.self] != nil }).map(\.typographicBounds.rect.minX).min() {
            ctx.translateBy(x: -left, y: 0)
        }
        // The text is filled plain white: drawn with the grain fill, "shadow only" draws every letter.
        var shade = ctx
        shade.addFilter(.shadow(color: .black.opacity(0.55), radius: 16 * scale, options: .shadowOnly))
        shade.drawLayer { l in letters(layout, in: l, pass: .letters) }
        letters(layout, in: ctx, pass: .glow)
        // The letters, then the grain laid over exactly them.
        let pad = displayPadding
        ctx.drawLayer { l in
            letters(layout, in: l, pass: .letters)
            l.blendMode = .sourceIn
            l.fill(Path(CGRect(x: area.minX - pad.leading, y: area.minY - pad.top,
                               width: area.width + pad.leading + pad.trailing,
                               height: area.height + pad.top + pad.bottom)), with: Self.grain)
        }
    }

    private func letters(_ layout: Text.Layout, in ctx: GraphicsContext, pass: Pass) {
        let sc = Double(scale)
        for line in layout {
            for run in line {
                guard let lt = run[LetterTime.self] else { continue }          // the spaces
                let st = LyricLook.state(lt, at: time, exitAt: exitAt, spread: spread, pulse: pulse, early: early)
                guard st.opacity > 0.002 else { continue }
                let b = run.typographicBounds.rect
                let em = Double(b.height) / 1.25                                // about the font size
                var c = ctx
                c.opacity = st.opacity
                if st.blur > 0.05 { c.addFilter(.blur(radius: st.blur * sc)) }
                // Move and swell the letter about its middle; going, it drifts up and grows.
                c.translateBy(x: b.midX + st.spread * em, y: b.midY + st.dy * sc - st.lift * em)
                let size = st.swell * LyricLook.grow(st.away)
                c.scaleBy(x: size, y: size)
                c.translateBy(x: -b.midX, y: -b.midY)
                // Its glow while sung (as bright as the letter), and the flare as it goes, at its own
                // brightness while the letter fades: only for letters the singer reached.
                let glowing = max(st.glow * st.opacity, st.flare)
                if pass == .glow, glowing <= 0.01 || st.fill <= 0 { continue }
                if st.fill < 1, pass == .letters {
                    var dim = c
                    dim.opacity = st.opacity * LyricLook.dim
                    dim.draw(run)
                }
                guard st.fill > 0 else { continue }
                var lit = c
                if st.fill < 1 {
                    Self.light(&lit, over: b, fill: st.fill, feather: 0.35 * em, pad: 40 * sc, rightToLeft: lt.rightToLeft)
                }
                if pass == .letters { lit.draw(run) }
                else {
                    var light = lit
                    light.opacity = 1
                    Self.glowing(in: light, glow: glow, amount: glowing, pulse: pulse, em: em) { $0.draw(run) }
                }
            }
        }
    }

    /// Clips to the part of `b` the light has reached: its edge is soft, and crosses the letter the way it
    /// is read.
    static func light(_ g: inout GraphicsContext, over b: CGRect, fill: Double, feather: Double, pad: Double, rightToLeft: Bool) {
        let w = Double(b.width), x0 = Double(b.minX)
        let gone = -feather + (w + feather) * fill                          // how far across its edge is
        let top = Double(b.minY) - pad, h = Double(b.height) + 2 * pad
        /// The strip from `a` to `b` across, counted from the side the letter is read from.
        func strip(_ a: Double, _ b: Double) -> CGRect {
            CGRect(x: rightToLeft ? x0 + w - b : x0 + a, y: top, width: max(b - a, 0), height: h)
        }
        let edge = rightToLeft ? x0 + w - gone : x0 + gone, end = rightToLeft ? edge - feather : edge + feather
        g.clipToLayer { m in
            m.fill(Path(strip(-pad, gone)), with: .color(.white))
            m.fill(Path(strip(gone, gone + feather)),
                   with: .linearGradient(Gradient(colors: [.white, .white.opacity(0)]),
                                         startPoint: CGPoint(x: edge, y: 0), endPoint: CGPoint(x: end, y: 0)))
        }
    }

    /// The glow round a lit letter while its word sounds, without the letter itself (`draw` draws the
    /// letter): a soft white halo, and the album colour round it. Each is its own drawing: two shadows
    /// stacked on the matte grain fill draw no glow at all. `em` is the letter's font size: the glow
    /// spreads a quarter of it (a little more on the beat), so small letters glow as brightly as big ones.
    static func glowing(in ctx: GraphicsContext, glow: Color, amount: Double, pulse: Double, em: Double,
                        _ draw: (GraphicsContext) -> Void) {
        guard amount > 0.01 else { return }
        var halo = ctx
        halo.opacity *= 0.35 * amount
        halo.addFilter(.blur(radius: 0.05 * em))
        draw(halo)
        var lit = ctx
        lit.addFilter(.shadow(color: glow.opacity(min(1, amount)), radius: (0.25 + 0.08 * pulse) * em,
                              options: .shadowOnly))
        draw(lit)
    }
}

enum Grain {
    /// Tileable paper grain made from noise: gives the lyrics a slight matte texture.
    static let image: NSImage = {
        let s = 160
        var px = [UInt8](repeating: 0, count: s * s * 4)
        var rng = SplitMix64(seed: 99)
        for i in 0..<(s * s) {
            let n = rng.unit()
            let v = UInt8(208 + 47 * (n * n))          // mostly light, a few darker specks
            px[i * 4] = v; px[i * 4 + 1] = v; px[i * 4 + 2] = v; px[i * 4 + 3] = 255
        }
        let ctx = CGContext(data: &px, width: s, height: s, bitsPerComponent: 8, bytesPerRow: s * 4,
                            space: CGColorSpaceCreateDeviceRGB(),
                            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        return NSImage(cgImage: ctx.makeImage()!, size: NSSize(width: s / 2, height: s / 2))
    }()
}

// MARK: - 3D view

struct SceneHost: NSViewRepresentable {
    let model: NowPlayingModel

    func makeCoordinator() -> SceneDriver { SceneDriver(scene: model.scene) }

    func makeNSView(context: Context) -> SCNView {
        let v = ZoomableSceneView(frame: .zero, options: nil)
        v.bloom = model.scene
        v.scene = model.scene.scene
        v.pointOfView = model.scene.cameraNode
        v.backgroundColor = .black
        v.antialiasingMode = .multisampling4X
        v.preferredFramesPerSecond = 120          // as fast as the display goes
        v.rendersContinuously = true
        v.isPlaying = true
        v.allowsCameraControl = false
        v.delegate = context.coordinator
        let model = self.model
        v.onEscape = { [weak model] in                  // back out of a zoom or a ride, else out of full screen
            guard let model else { return }
            if model.scene.isZoomed { model.scene.resetView() } else { model.onEscape?() }
        }
        return v
    }

    func updateNSView(_ nsView: SCNView, context: Context) {}
}

/// The 3D view, with looking closer built in. Only the scene moves; the lyrics and logo stay put.
///  • pinch, or the mouse wheel: zoom in or out at the pointer (on a dragon, the view follows it)
///  • drag, or two-finger scroll on a trackpad: move around while zoomed in
///  • double-click, or a two-finger double-tap: back to the normal view
///  • click a dragon: ride along and see what it sees (Esc or double-click to leave)
final class ZoomableSceneView: SCNView {
    weak var bloom: BloomScene?
    /// A click (not a drag) landed on something; the point is in view points from the top left.
    var onTap: ((BloomScene.Tapped, CGPoint) -> Void)?
    var onEscape: (() -> Void)?
    private var downAt: NSPoint?
    private var travelled: CGFloat = 0

    override var mouseDownCanMoveWindow: Bool { false }
    override var acceptsFirstResponder: Bool { true }
    private var aspect: Float { Float(bounds.width / max(bounds.height, 1)) }

    // The glow is as wide on every screen: it needs to know how many pixels high the view is.
    override func layout() { super.layout(); tellHeight() }
    override func viewDidChangeBackingProperties() { super.viewDidChangeBackingProperties(); tellHeight() }
    private func tellHeight() { if window != nil { bloom?.setViewHeight(convertToBacking(bounds).height) } }

    private func ndc(_ e: NSEvent) -> SIMD2<Float> {
        let p = convert(e.locationInWindow, from: nil)
        return SIMD2(Float(p.x / max(bounds.width, 1) * 2 - 1), Float(p.y / max(bounds.height, 1) * 2 - 1))
    }

    /// A drag or scroll in points, as a fraction of the view (y up: the scene follows the fingers).
    private func moved(_ dx: CGFloat, _ dyUp: CGFloat) -> SIMD2<Float> {
        SIMD2(Float(dx / max(bounds.width, 1) * 2), Float(dyUp / max(bounds.height, 1) * 2))
    }

    override func magnify(with e: NSEvent) {
        bloom?.zoom(by: Float(1 + e.magnification), at: ndc(e), aspect: aspect)
    }

    override func smartMagnify(with e: NSEvent) {
        guard let b = bloom else { return }
        if b.isZoomed { b.resetView() } else { b.zoom(by: 3, at: ndc(e), aspect: aspect) }
    }

    override func scrollWheel(with e: NSEvent) {
        let zoomKey = !e.modifierFlags.intersection([.command, .option]).isEmpty
        if e.hasPreciseScrollingDeltas && !zoomKey {
            bloom?.pan(by: moved(e.scrollingDeltaX, -e.scrollingDeltaY), aspect: aspect)
        } else {
            let step: Float = e.hasPreciseScrollingDeltas ? 0.006 : 0.12
            bloom?.zoom(by: exp(Float(e.scrollingDeltaY) * step), at: ndc(e), aspect: aspect)
        }
    }

    override func mouseDown(with e: NSEvent) {
        window?.makeFirstResponder(self)
        let p = convert(e.locationInWindow, from: nil)
        downAt = nil
        if e.clickCount == 1, bounds.height - p.y < 30 { window?.performDrag(with: e); return }   // the title bar strip still moves the window
        if e.clickCount == 2 { bloom?.resetView(); return }
        downAt = p
        travelled = 0
    }

    override func mouseDragged(with e: NSEvent) {
        travelled += abs(e.deltaX) + abs(e.deltaY)
        bloom?.pan(by: moved(e.deltaX, -e.deltaY), aspect: aspect)
    }

    override func mouseUp(with e: NSEvent) {
        guard let p = downAt, travelled < 5 else { downAt = nil; return }
        downAt = nil
        let w = max(bounds.width, 1), h = max(bounds.height, 1)
        let at = SIMD2(Float(p.x / w * 2 - 1), Float(p.y / h * 2 - 1))
        let point = CGPoint(x: p.x, y: h - p.y)
        bloom?.tap(at: at, aspect: aspect) { [weak self] r in self?.onTap?(r, point) }
    }

    override func keyDown(with e: NSEvent) {
        if e.keyCode == 53 { onEscape?() } else { super.keyDown(with: e) }       // Esc
    }
}

/// Advances the scene once per drawn frame, on SceneKit's render thread, so motion never waits
/// for the main thread. Also writes the frame rate and the slowest frame to fps.txt every 2 s.
final class SceneDriver: NSObject, SCNSceneRendererDelegate {
    let scene: BloomScene
    private var last: TimeInterval = 0
    private var frames = 0
    private var since: TimeInterval = 0
    private var worst: TimeInterval = 0

    init(scene: BloomScene) { self.scene = scene }

    private var clock = FrameClock()
    private var jitter: [Double] = []

    func renderer(_ renderer: SCNSceneRenderer, updateAtTime time: TimeInterval) {
        let raw = last == 0 ? 1.0 / 60 : time - last
        last = time
        scene.tick(dt: Float(clock.step(at: time)))
        frames += 1
        worst = max(worst, raw)
        jitter.append(raw)
        if since == 0 { since = time }
        if time - since >= 2 {
            let mean = jitter.reduce(0, +) / Double(max(jitter.count, 1))
            let sd = sqrt(jitter.map { ($0 - mean) * ($0 - mean) }.reduce(0, +) / Double(max(jitter.count, 1)))
            let line = String(format: "%.1f fps, slowest frame %.0f ms, frame-time wobble %.1f ms\n",
                              Double(frames) / (time - since), worst * 1000, sd * 1000)
            frames = 0; since = time; worst = 0; jitter.removeAll(keepingCapacity: true)
            DispatchQueue.global(qos: .utility).async {
                let url = StateStore.shared.directory.appendingPathComponent("fps.txt")
                try? line.write(to: url, atomically: true, encoding: .utf8)
            }
        }
    }
}

// MARK: - Playback controls

/// Shuffle, back, play/pause, forward and repeat. The play button is ringed by how far through the
/// song you are; lit toggles take the album's liveliest colour. No box round them: just a soft
/// shadow behind, so they read on any background.
public struct TransportBar: View {
    @ObservedObject var model: NowPlayingModel
    let scale: CGFloat
    public init(model: NowPlayingModel, scale: CGFloat) { self.model = model; self.scale = scale }

    public var body: some View {
        let accent = Self.accent(model.palette)
        HStack(spacing: 20 * scale) {
            ToggleGlyph(symbol: "shuffle", on: model.shuffle, accent: accent, scale: scale,
                        help: model.shuffle ? "Shuffle is on" : "Shuffle is off") { model.send(.shuffle) }
            GlyphButton(glyph: .back, accent: accent, scale: scale, help: "Previous") { model.send(.previous) }
            PlayButton(model: model, accent: accent, scale: scale)
            GlyphButton(glyph: .forward, accent: accent, scale: scale, help: "Next") { model.send(.next) }
            ToggleGlyph(symbol: model.repeatMode == .one ? "repeat.1" : "repeat", on: model.repeatMode != .off,
                        accent: accent, scale: scale,
                        help: ["off": "Repeat is off", "all": "Repeating all", "one": "Repeating this song"][model.repeatMode.rawValue]!) {
                model.send(.cycleRepeat)
            }
        }
        .padding(.horizontal, 24 * scale)
        .padding(.vertical, 8 * scale)
        // A soft shade, no box; deeper when zoomed in, with bright petals right behind.
        .background(Capsule().fill(Color.black.opacity(model.zoomed && !model.riding ? 0.62 : 0.26)).blur(radius: 20 * scale))
        .animation(.easeInOut(duration: 0.25), value: model.shuffle)
        .animation(.easeInOut(duration: 0.25), value: model.repeatMode)
    }

    /// The album's liveliest colour, lifted so it glows on the dark.
    static func accent(_ palette: [RGB]) -> Color {
        let score: (RGB) -> Float = { $0.hsb.s * 0.7 + $0.hsb.b * 0.3 }
        guard let c = palette.max(by: { score($0) < score($1) }), c.hsb.s > 0.18 else { return Palette2.blush }
        let (h, s, b) = c.hsb
        let lifted = RGB.hsb(h, min(s, 0.72), max(b, 0.95))
        return Color(red: Double(lifted.r), green: Double(lifted.g), blue: Double(lifted.b))
    }
}

/// Shrinks a little while pressed.
struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.88 : 1)
            .animation(.spring(response: 0.22, dampingFraction: 0.6), value: configuration.isPressed)
    }
}

enum Glyph { case play, pause, back, forward }

/// The transport symbols, drawn here so they are slender and rounded rather than stock icons.
struct GlyphShape: Shape {
    let glyph: Glyph
    func path(in r: CGRect) -> Path {
        var p = Path()
        let w = r.width, h = r.height
        func at(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: r.minX + w * x, y: r.minY + h * y) }
        func triangle(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint) { p.move(to: a); p.addLine(to: b); p.addLine(to: c); p.closeSubpath() }
        switch glyph {
        case .play:
            triangle(at(0.22, 0.1), at(0.9, 0.5), at(0.22, 0.9))
        case .pause:
            p.addRoundedRect(in: CGRect(x: r.minX + w * 0.2, y: r.minY + h * 0.1, width: w * 0.2, height: h * 0.8),
                             cornerSize: CGSize(width: w * 0.07, height: w * 0.07))
            p.addRoundedRect(in: CGRect(x: r.minX + w * 0.6, y: r.minY + h * 0.1, width: w * 0.2, height: h * 0.8),
                             cornerSize: CGSize(width: w * 0.07, height: w * 0.07))
        case .forward:
            triangle(at(0.1, 0.14), at(0.7, 0.5), at(0.1, 0.86))
            p.addRoundedRect(in: CGRect(x: r.minX + w * 0.78, y: r.minY + h * 0.14, width: w * 0.13, height: h * 0.72),
                             cornerSize: CGSize(width: w * 0.05, height: w * 0.05))
        case .back:
            triangle(at(0.9, 0.14), at(0.3, 0.5), at(0.9, 0.86))
            p.addRoundedRect(in: CGRect(x: r.minX + w * 0.09, y: r.minY + h * 0.14, width: w * 0.13, height: h * 0.72),
                             cornerSize: CGSize(width: w * 0.05, height: w * 0.05))
        }
        return p
    }
}

/// A glyph with its corners softened: filled, and outlined with round joins.
struct SoftGlyph: View {
    let glyph: Glyph
    let size: CGFloat
    var body: some View {
        ZStack {
            GlyphShape(glyph: glyph).fill(.white)
            GlyphShape(glyph: glyph).stroke(.white, style: StrokeStyle(lineWidth: size * 0.12, lineJoin: .round))
        }
        .frame(width: size, height: size)
    }
}

struct GlyphButton: View {
    let glyph: Glyph
    let accent: Color
    let scale: CGFloat
    let help: String
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            SoftGlyph(glyph: glyph, size: 15 * scale)
                .opacity(hover ? 1 : 0.8)
                .shadow(color: accent.opacity(hover ? 0.9 : 0), radius: 7 * scale)
                .frame(width: 34 * scale, height: 34 * scale)
                .contentShape(Circle())
                .scaleEffect(hover ? 1.1 : 1)
        }
        .buttonStyle(PressStyle())
        .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hover = h } }
        .help(help)
        .accessibilityLabel(help)
    }
}

/// Glides back to the normal view. Shown only while zoomed in or riding a dragon.
public struct RecenterButton: View {
    let accent: Color
    let scale: CGFloat
    let action: () -> Void
    @State private var hover = false

    public init(palette: [RGB], scale: CGFloat, action: @escaping () -> Void) {
        self.accent = TransportBar.accent(palette); self.scale = scale; self.action = action
    }

    public var body: some View {
        Button(action: action) {
            HStack(spacing: 9 * scale) {
                Image(systemName: "viewfinder")
                    .font(.system(size: max(17 * scale, 14), weight: .light))
                Text("Recenter")
                    .font(.system(size: max(15 * scale, 12), weight: .regular, design: .serif))
            }
            .foregroundStyle(.white.opacity(hover ? 1 : 0.92))
            .shadow(color: accent.opacity(hover ? 0.95 : 0.4), radius: 8 * scale)
            .shadow(color: .black.opacity(0.5), radius: 6 * scale)
            .padding(.horizontal, 14 * scale)
            .frame(minHeight: max(36 * scale, 28))
            .contentShape(Rectangle())
            .scaleEffect(hover ? 1.04 : 1)
        }
        .buttonStyle(PressStyle())
        // A soft shade, no box: it has to be found over bright petals.
        .background(Capsule().fill(Color.black.opacity(0.78)).padding(.horizontal, -8 * scale).blur(radius: 13 * scale))
        .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hover = h } }
        .help("Back to the normal view (⌘0)")
        .accessibilityLabel("Recenter the view")
    }
}

struct ToggleGlyph: View {
    let symbol: String
    let on: Bool
    let accent: Color
    let scale: CGFloat
    let help: String
    let action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 14 * scale, weight: .medium))
                .contentTransition(.symbolEffect(.replace))
                .foregroundStyle(on ? accent : Color.white.opacity(hover ? 0.95 : 0.55))
                .shadow(color: on ? accent.opacity(0.85) : .white.opacity(hover ? 0.4 : 0), radius: 6 * scale)
                .frame(width: 32 * scale, height: 32 * scale)
                .overlay(alignment: .bottom) {
                    Circle().fill(accent).frame(width: 3.5 * scale, height: 3.5 * scale)
                        .shadow(color: accent, radius: 3 * scale)
                        .offset(y: 3 * scale)
                        .opacity(on ? 1 : 0)
                }
                .contentShape(Circle())
                .scaleEffect(hover ? 1.08 : 1)
        }
        .buttonStyle(PressStyle())
        .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hover = h } }
        .help(help)
        .accessibilityLabel(help)
    }
}

/// Play/pause, inside a ring that fills as the song goes on.
struct PlayButton: View {
    @ObservedObject var model: NowPlayingModel
    let accent: Color
    let scale: CGFloat
    @State private var hover = false

    var body: some View {
        let d = 48 * scale, ring = 2.2 * scale
        Button { model.send(.playPause) } label: {
            ZStack {
                Circle().fill(Color.white.opacity(hover ? 0.13 : 0.07))
                Circle().strokeBorder(Color.white.opacity(0.17), lineWidth: 1.1 * scale)
                SongProgressRing(model: model, accent: accent, width: ring)
                    .padding(ring / 2)
                ZStack {
                    SoftGlyph(glyph: .play, size: d * 0.32).opacity(model.isPlaying ? 0 : 1)
                        .scaleEffect(model.isPlaying ? 0.6 : 1).offset(x: d * 0.015)
                    SoftGlyph(glyph: .pause, size: d * 0.32).opacity(model.isPlaying ? 1 : 0)
                        .scaleEffect(model.isPlaying ? 1 : 0.6)
                }
                .shadow(color: .white.opacity(hover ? 0.75 : 0.35), radius: 6 * scale)
                .animation(.spring(response: 0.3, dampingFraction: 0.75), value: model.isPlaying)
            }
            .frame(width: d, height: d)
            .shadow(color: accent.opacity(hover ? 0.55 : 0.25), radius: 12 * scale)
            .contentShape(Circle())
            .scaleEffect(hover ? 1.05 : 1)
        }
        .buttonStyle(PressStyle())
        .onHover { h in withAnimation(.easeOut(duration: 0.15)) { hover = h } }
        .help(model.isPlaying ? "Pause" : "Play")
        .accessibilityLabel(model.isPlaying ? "Pause" : "Play")
    }
}

struct SongProgressRing: View {
    @ObservedObject var model: NowPlayingModel
    let accent: Color
    let width: CGFloat

    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !model.isPlaying)) { ctx in
            let length = model.duration
            let done = length > 0 ? min(max(model.position(at: ctx.date.timeIntervalSince1970) / length, 0), 1) : 0
            Circle()
                .trim(from: 0, to: done)
                .stroke(LinearGradient(colors: [accent.opacity(0.75), .white], startPoint: .bottomLeading, endPoint: .topTrailing),
                        style: StrokeStyle(lineWidth: width, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .shadow(color: accent.opacity(0.9), radius: 3)
                .opacity(done > 0.001 ? 1 : 0)
        }
    }
}
