import SwiftUI

/// A made-up trail, with the colours of its scene.
struct Trail: Identifiable, Hashable {
    let id: Int
    let name: String
    let place: String
    let km: Double
    let climb: Int
    let hours: String
    let sky: [UInt32]
    let hills: [UInt32]
    let sun: UInt32
    let sunAt: CGPoint
    let stars: Bool
    static let all: [Trail] = [
        Trail(id: 1, name: "Lantern Ridge", place: "Evening light, open crest", km: 12.4, climb: 840, hours: "4 h 30", sky: [0x3B1E5E, 0xB8417A, 0xFF9A62, 0xFFD9A0], hills: [0xC46A86, 0x8E4478, 0x5A2B62, 0x2C1640], sun: 0xFFF0C2, sunAt: CGPoint(x: 0.68, y: 0.52), stars: false),
        Trail(id: 2, name: "Two Lakes", place: "Pine woods, still water", km: 8.1, climb: 310, hours: "2 h 45", sky: [0x2E8BA8, 0x7CC7C9, 0xD9F0DC], hills: [0x8CC2B4, 0x4F9A92, 0x23696C, 0x0E3D45], sun: 0xFFFBE6, sunAt: CGPoint(x: 0.3, y: 0.34), stars: false),
        Trail(id: 3, name: "North Star Hut", place: "Overnight, bring a lamp", km: 17.9, climb: 1260, hours: "7 h 10", sky: [0x070B24, 0x14235A, 0x3A4F94], hills: [0x34468A, 0x202E66, 0x131C46, 0x070B22], sun: 0xF4F1DC, sunAt: CGPoint(x: 0.76, y: 0.24), stars: true),
        Trail(id: 4, name: "Heron Pass", place: "Meadows to the saddle", km: 14.6, climb: 920, hours: "5 h 15", sky: [0x3C78D8, 0x8FBDF2, 0xE9F3FB], hills: [0x9DB9D6, 0x6E9A8C, 0x3F7352, 0x1C4430], sun: 0xFFFFFF, sunAt: CGPoint(x: 0.22, y: 0.26), stars: false),
        Trail(id: 5, name: "Copper Gorge", place: "Red rock, early start", km: 9.7, climb: 560, hours: "3 h 40", sky: [0xE8785A, 0xF7B77E, 0xFCE8C4], hills: [0xDD8A62, 0xB5583E, 0x7A3029, 0x3E1518], sun: 0xFFF6DC, sunAt: CGPoint(x: 0.55, y: 0.38), stars: false),
    ]
}

extension Color {
    init(_ hex: UInt32) { self.init(red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255) }
}

/// The height of a trail's line of hills, from 0 to 1.
func height(_ x: Double, _ seed: Double) -> Double {
    let a = sin(x * 5.1 + seed * 2.3) * 0.5 + sin(x * 11.7 + seed * 5.9) * 0.27 + sin(x * 23.3 + seed * 1.7) * 0.13 + sin(x * 51 + seed * 8.1) * 0.05
    return (a + 0.95) / 1.9
}

/// The height of a sharp crest, from 0 to 1.
func crest(_ x: Double, _ seed: Double) -> Double {
    func fold(_ v: Double) -> Double { 1 - abs(sin(v)) }
    let a = fold(x * 2.9 + seed * 1.3) * 0.56 + fold(x * 6.7 + seed * 2.9) * 0.25 + fold(x * 15.1 + seed * 4.1) * 0.12 + fold(x * 37 + seed) * 0.07
    return min(1, a * 1.25)
}

/// A drawn landscape in a trail's colours.
struct Scene2D: View {
    let trail: Trail
    var body: some View {
        Canvas { c, size in
            let w = size.width, h = size.height
            c.fill(Path(CGRect(origin: .zero, size: size)), with: .linearGradient(Gradient(colors: trail.sky.map { Color($0) }), startPoint: .zero, endPoint: CGPoint(x: 0, y: h * 0.8)))
            if trail.stars {
                for i in 0..<90 {
                    let x = abs((sin(Double(i) * 12.9898) * 43758.5453).truncatingRemainder(dividingBy: 1)) * w, y = abs((sin(Double(i) * 78.233) * 12543.123).truncatingRemainder(dividingBy: 1)) * h * 0.55
                    let r = 0.6 + Double(i % 4) * 0.35
                    c.fill(Path(ellipseIn: CGRect(x: x, y: abs(y), width: r * 2, height: r * 2)), with: .color(.white.opacity(0.45 + Double(i % 3) * 0.2)))
                }
            }
            let r = min(w, h) * 0.085, p = CGPoint(x: trail.sunAt.x * w, y: trail.sunAt.y * h)
            c.fill(Path(ellipseIn: CGRect(x: p.x - r * 4, y: p.y - r * 4, width: r * 8, height: r * 8)), with: .radialGradient(Gradient(colors: [Color(trail.sun).opacity(0.55), Color(trail.sun).opacity(0)]), center: p, startRadius: r, endRadius: r * 4))
            c.fill(Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)), with: .color(Color(trail.sun)))
            for (i, hex) in trail.hills.enumerated() {
                let base = h * (0.50 + 0.135 * Double(i)), amp = h * (0.30 - 0.05 * Double(i)), seed = Double(trail.id * 7 + i * 3)
                var path = Path(); path.move(to: CGPoint(x: 0, y: h))
                var x = 0.0
                while x <= w + 2 {
                    let u = x / w * (0.75 + 0.2 * Double(i))
                    path.addLine(to: CGPoint(x: x, y: base + amp * (0.55 - (i < 2 ? crest(u, seed) : height(u, seed))))); x += 1
                }
                path.addLine(to: CGPoint(x: w, y: h)); path.closeSubpath()
                c.fill(path, with: .linearGradient(Gradient(colors: [Color(hex), Color(i + 1 < trail.hills.count ? trail.hills[i + 1] : hex).opacity(0.92)]), startPoint: CGPoint(x: 0, y: base - amp * 0.4), endPoint: CGPoint(x: 0, y: h * 1.15)))
                if i == trail.hills.count - 1 {
                    var k = 0.0
                    while k < w {
                        let u = k / w * (0.75 + 0.2 * Double(i)), y = base + amp * (0.55 - height(u, seed)), s = h * (0.05 + 0.05 * abs(sin(k * 1.7)))
                        for level in 0..<3 {
                            let ly = y - s * (0.25 + 0.3 * Double(level)), lw = s * (0.24 - 0.06 * Double(level))
                            c.fill(Path { t in t.move(to: CGPoint(x: k - lw, y: ly + s * 0.35)); t.addLine(to: CGPoint(x: k, y: ly - s * 0.22)); t.addLine(to: CGPoint(x: k + lw, y: ly + s * 0.35)) }, with: .color(Color(hex)))
                        }
                        k += h * (0.03 + 0.045 * abs(cos(k * 0.9)))
                    }
                }
            }
        }
        .accessibilityLabel("Scene of \(trail.name)")
    }
}

/// The climb of a trail as a filled line, with how far the hike has come.
struct Profile: View {
    let trail: Trail
    let progress: Double
    var body: some View {
        Canvas { c, size in
            func at(_ u: Double) -> CGPoint { CGPoint(x: u * size.width, y: size.height * (0.96 - 0.86 * (0.12 + 0.2 * u + 0.68 * height(u * 1.1, Double(trail.id) * 3.1)) )) }
            var line = Path(); line.move(to: at(0)); for i in 1...160 { line.addLine(to: at(Double(i) / 160)) }
            var fill = line; fill.addLine(to: CGPoint(x: size.width, y: size.height)); fill.addLine(to: CGPoint(x: 0, y: size.height)); fill.closeSubpath()
            let tint = Color(trail.hills[1])
            c.fill(fill, with: .linearGradient(Gradient(colors: [tint.opacity(0.45), tint.opacity(0.04)]), startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            c.stroke(line, with: .color(tint), style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
            if progress > 0 {
                let p = at(progress)
                c.fill(Path(ellipseIn: CGRect(x: p.x - 9, y: p.y - 9, width: 18, height: 18)), with: .color(.white))
                c.fill(Path(ellipseIn: CGRect(x: p.x - 6, y: p.y - 6, width: 12, height: 12)), with: .color(tint))
            }
        }
        .accessibilityLabel("Climb of \(trail.name)")
    }
}

struct Stat: View {
    let value: String, name: String
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(value).font(.system(size: 24, weight: .bold, design: .rounded))
            Text(name).font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity, alignment: .leading).accessibilityElement(children: .combine)
    }
}

/// One trail: its scene, figures, climb and the button that starts it.
struct Detail: View {
    let trail: Trail
    let hero: CGFloat
    @Binding var hiking: Int?
    @State private var progress = 0.0
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Scene2D(trail: trail).id(trail.id).transition(.opacity).frame(height: hero)
                .overlay(alignment: .bottomLeading) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(trail.name).font(.system(size: 38, weight: .bold, design: .rounded))
                        Text(trail.place).font(.system(size: 16, weight: .medium)).opacity(0.9)
                    }.foregroundStyle(.white).shadow(color: .black.opacity(0.35), radius: 8).padding(24)
                }
            VStack(alignment: .leading, spacing: 18) {
                HStack { Stat(value: String(format: "%.1f km", trail.km), name: "Distance"); Stat(value: "\(trail.climb) m", name: "Climb"); Stat(value: trail.hours, name: "Time") }
                Profile(trail: trail, progress: progress).frame(maxHeight: .infinity)
                Button { hiking = hiking == trail.id ? nil : trail.id; progress = 0; if hiking != nil { run() } } label: {
                    Label(hiking == trail.id ? "On the trail" : "Start hike", systemImage: hiking == trail.id ? "location.fill" : "figure.hiking")
                        .font(.system(size: 18, weight: .bold, design: .rounded)).frame(maxWidth: .infinity).frame(height: 52)
                        .background(hiking == trail.id ? Color(trail.hills[1]) : Color(trail.hills[2]), in: RoundedRectangle(cornerRadius: 16)).foregroundStyle(.white)
                }.buttonStyle(.plain)
            }.padding(24)
        }.onChange(of: trail) { progress = 0 }
    }
    private func run() {
        Task { @MainActor in for i in 1...70 { try? await Task.sleep(for: .milliseconds(28)); guard hiking == trail.id else { return }; let t = Double(i) / 70; progress = 0.42 * (1 - pow(1 - t, 3)) } }
    }
}

struct Row: View {
    let trail: Trail, on: Bool
    var body: some View {
        HStack(spacing: 12) {
            Scene2D(trail: trail).frame(width: 64, height: 48).clipShape(RoundedRectangle(cornerRadius: 10))
            VStack(alignment: .leading, spacing: 2) { Text(trail.name).font(.system(size: 15, weight: .semibold)); Text(String(format: "%.1f km", trail.km)).font(.system(size: 13)).foregroundStyle(.secondary) }
            Spacer(minLength: 0)
        }.padding(8).background(on ? Color.primary.opacity(0.09) : .clear, in: RoundedRectangle(cornerRadius: 14)).contentShape(Rectangle())
    }
}

#if os(macOS)
struct Root: View {
    @State private var trail = Trail.all[1]
    @State private var hiking: Int?
    var body: some View {
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Trails").font(.system(size: 22, weight: .bold, design: .rounded)).padding(.horizontal, 8).padding(.top, 44).padding(.bottom, 8)
                ForEach(Trail.all) { t in
                    Button { withAnimation(.easeInOut(duration: 0.45)) { trail = t } } label: { Row(trail: t, on: t == trail) }.buttonStyle(.plain).accessibilityLabel(t.name)
                }
                Spacer()
            }.padding(12).frame(width: 236).background(Color(0xF3F1EE))
            Detail(trail: trail, hero: 330, hiking: $hiking).background(.white)
        }.frame(minWidth: 900, maxWidth: .infinity, minHeight: 600, maxHeight: .infinity).ignoresSafeArea().preferredColorScheme(.light)
    }
}
#else
struct Root: View {
    @State private var open: Trail?
    @State private var hiking: Int?
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(Trail.all) { t in
                        NavigationLink(value: t) {
                            Scene2D(trail: t).frame(height: 190).overlay(alignment: .bottomLeading) {
                                VStack(alignment: .leading, spacing: 2) { Text(t.name).font(.system(size: 26, weight: .bold, design: .rounded)); Text(String(format: "%.1f km, %d m up", t.km, t.climb)).font(.system(size: 15, weight: .medium)) }
                                    .foregroundStyle(.white).shadow(color: .black.opacity(0.35), radius: 6).padding(18)
                            }.clipShape(RoundedRectangle(cornerRadius: 26))
                        }.buttonStyle(.plain).accessibilityLabel(t.name)
                    }
                }.padding(.horizontal, 16)
            }
            .navigationTitle("Trails")
            .navigationDestination(for: Trail.self) { t in Detail(trail: t, hero: 440, hiking: $hiking).ignoresSafeArea(edges: .top).toolbarColorScheme(.dark, for: .navigationBar).statusBarHidden() }
        }.preferredColorScheme(.light)
    }
}
#endif

@main struct RidgeApp: App {
    var body: some Scene {
        #if os(macOS)
        WindowGroup { Root() }.windowStyle(.hiddenTitleBar).defaultSize(width: 940, height: 660)
        #else
        WindowGroup { Root() }
        #endif
    }
}
