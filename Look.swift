import SwiftUI

/// Inglese se non si sceglie altro nelle impostazioni.
nonisolated enum Language: String {
    case en, it
    static let key = "language"
    static var current: Language { UserDefaults.standard.string(forKey: key).flatMap(Language.init) ?? .en }
}

/// Un testo dell'app nella lingua scelta.
nonisolated func tr(_ en: String, _ it: String) -> String { Language.current == .it ? it : en }

/// Colori di Ruscello, carattere di yG Music.
enum Look {
    static let base = Color(hex: 0x090A0D), card = Color(hex: 0x121419), line = Color(hex: 0x22262F)
    static let text = Color(hex: 0xECEEF2), soft = Color(hex: 0x9299A8), accent = Color(hex: 0x0E9F8E), bright = Color(hex: 0x2AD1BB)

    static func title(_ size: CGFloat) -> Font { .custom("PlusJakartaSans-ExtraBold", fixedSize: size) }

    /// Fondo quasi nero con un bagliore in alto, del colore di ciò che si guarda.
    static func backdrop(_ glow: Color = accent) -> some View {
        base.overlay { RadialGradient(colors: [glow.opacity(0.28), .clear], center: .top, startRadius: 0, endRadius: 460) }.ignoresSafeArea()
    }
}

extension Color {
    nonisolated init(hex: UInt32) { self.init(red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255) }
}

extension View {
    func card(_ radius: CGFloat = 14) -> some View {
        background(Look.card, in: .rect(cornerRadius: radius)).overlay { RoundedRectangle(cornerRadius: radius).strokeBorder(Look.line) }
    }
}

extension Android {
    private enum Motif { case spiral, dots, bars, rings, wedges, lattice, layers, cones, arches, scoops, diamonds }

    /// Il dolce che Google usa come nome in codice, i colori e il disegno della copertina.
    private var art: (sweet: String, top: UInt32, bottom: UInt32, motif: Motif) {
        switch level {
        case 21: ("Lollipop", 0x18C7B4, 0x0B4F6C, .spiral)
        case 22: ("Lollipop", 0x2FA8F0, 0x1B3B8B, .spiral)
        case 23: ("Marshmallow", 0xFF9EC4, 0xA83279, .dots)
        case 24: ("Nougat", 0xF0B45B, 0x9A4B1F, .bars)
        case 25: ("Nougat", 0xFFC46B, 0xC0562B, .bars)
        case 26: ("Oreo", 0x5F74E8, 0x141B41, .rings)
        case 27: ("Oreo", 0x46B3FF, 0x17255A, .rings)
        case 28: ("Pie", 0xB9E26B, 0x1F7A4D, .wedges)
        case 29: ("Quince Tart", 0xFFD25E, 0xB7791F, .lattice)
        case 30: ("Red Velvet Cake", 0xFF6B6B, 0x7A1030, .layers)
        case 31: ("Snow Cone", 0x7FD8FF, 0x3A63D8, .cones)
        case 32: ("Snow Cone", 0xA9B8FF, 0x4B2FB0, .cones)
        case 33: ("Tiramisu", 0xD9A066, 0x4A2A1A, .layers)
        case 34: ("Upside Down Cake", 0xFFB347, 0xC2375B, .arches)
        case 35: ("Vanilla Ice Cream", 0xF7D9A8, 0xA46BD0, .scoops)
        case 36: ("Baklava", 0x35D49A, 0x0F5470, .diamonds)
        case 37: ("Cinnamon Bun", 0xFF9A56, 0x8C2A2A, .spiral)
        default: ("", 0x2AD1BB, 0x0B5C53, .rings)
        }
    }
    var sweet: String { art.sweet }
    var glow: Color { Color(hex: art.top) }

    fileprivate var gradient: LinearGradient { LinearGradient(colors: [Color(hex: art.top), Color(hex: art.bottom)], startPoint: .topLeading, endPoint: .bottomTrailing) }

    fileprivate func draw(_ g: inout GraphicsContext, _ s: CGFloat) {
        let c = CGPoint(x: s * 0.68, y: s * 0.36), w = s * 0.055, white = GraphicsContext.Shading.color(.white.opacity(0.26)), faint = GraphicsContext.Shading.color(.white.opacity(0.14))
        func circle(_ p: CGPoint, _ r: CGFloat) -> Path { Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)) }
        func at(_ a: Double, _ r: CGFloat) -> CGPoint { CGPoint(x: c.x + cos(a) * r, y: c.y + sin(a) * r) }
        let round = StrokeStyle(lineWidth: w, lineCap: .round, lineJoin: .round)
        switch art.motif {
        case .spiral:
            var p = Path()
            for i in 0...220 { let t = Double(i) / 220, q = at(t * .pi * 6.5 + 0.6, s * 0.46 * t); if i == 0 { p.move(to: q) } else { p.addLine(to: q) } }
            g.stroke(p, with: white, style: round)
        case .dots:
            for (x, y, r) in [(0.62, 0.3, 0.2), (0.9, 0.5, 0.15), (0.88, 0.12, 0.12), (0.42, 0.08, 0.1), (0.63, 0.62, 0.09)] {
                g.fill(Path(roundedRect: CGRect(x: s * (x - r), y: s * (y - r * 0.8), width: s * r * 2, height: s * r * 1.6), cornerRadius: s * r * 0.6), with: x == 0.62 ? white : faint)
            }
        case .bars:
            g.rotate(by: .degrees(-32))
            for i in 0..<5 { g.fill(Path(roundedRect: CGRect(x: s * (0.12 + Double(i % 2) * 0.12), y: s * (0.22 + Double(i) * 0.17), width: s * 0.62, height: s * 0.1), cornerRadius: s * 0.05), with: i % 2 == 0 ? white : faint) }
        case .rings:
            g.fill(circle(c, s * 0.13), with: white)
            for r in [0.23, 0.34, 0.45] { g.stroke(circle(c, s * r), with: r < 0.3 ? white : faint, lineWidth: w) }
        case .wedges:
            for i in 0..<6 {
                let a = Double(i) * .pi / 3 - 0.3, gap = 0.07, off = i == 5 ? s * 0.08 : 0, o = CGPoint(x: c.x + cos(a + .pi / 6) * off, y: c.y + sin(a + .pi / 6) * off)
                var p = Path(); p.move(to: CGPoint(x: o.x + cos(a + .pi / 6) * s * 0.03, y: o.y + sin(a + .pi / 6) * s * 0.03))
                p.addArc(center: o, radius: s * 0.38, startAngle: .radians(a + gap), endAngle: .radians(a + .pi / 3 - gap), clockwise: false); p.closeSubpath()
                g.fill(p, with: i == 5 ? white : faint)
            }
        case .lattice:
            for i in 0..<5 { for up in [false, true] {
                let d = s * (Double(i) * 0.24 - 0.1); var p = Path()
                p.move(to: CGPoint(x: d, y: up ? s : -s * 0.1)); p.addLine(to: CGPoint(x: d + s * 0.9, y: up ? -s * 0.1 : s)); g.stroke(p, with: faint, lineWidth: w)
            } }
        case .layers:
            for i in 0..<4 {
                let y = s * (0.12 + Double(i) * 0.15); var p = Path(); p.move(to: CGPoint(x: s * 0.3, y: y))
                for k in 0...30 { let t = Double(k) / 30; p.addLine(to: CGPoint(x: s * (0.3 + t * 0.85), y: y + sin(t * 9 + Double(i) * 1.3) * s * 0.022)) }
                g.stroke(p, with: i % 2 == 0 ? white : faint, style: StrokeStyle(lineWidth: s * 0.085, lineCap: .round))
            }
        case .cones:
            g.fill(circle(CGPoint(x: c.x, y: s * 0.26), s * 0.2), with: white)
            g.fill(circle(CGPoint(x: c.x - s * 0.17, y: s * 0.33), s * 0.12), with: faint); g.fill(circle(CGPoint(x: c.x + s * 0.17, y: s * 0.33), s * 0.12), with: faint)
            var p = Path(); p.move(to: CGPoint(x: c.x - s * 0.24, y: s * 0.42)); p.addLine(to: CGPoint(x: c.x + s * 0.24, y: s * 0.42)); p.addLine(to: CGPoint(x: c.x, y: s * 0.84)); p.closeSubpath()
            g.stroke(p, with: white, style: round)
        case .arches:
            for (i, r) in [0.16, 0.28, 0.4, 0.52].enumerated() {
                var p = Path(); p.addArc(center: CGPoint(x: c.x, y: s * 0.08), radius: s * r, startAngle: .zero, endAngle: .degrees(180), clockwise: false)
                g.stroke(p, with: i % 2 == 0 ? white : faint, style: round)
            }
        case .scoops:
            for (x, y, r) in [(0.56, 0.4, 0.19), (0.84, 0.4, 0.19), (0.7, 0.19, 0.19)] { g.fill(circle(CGPoint(x: s * x, y: s * y), s * r), with: y < 0.3 ? white : faint) }
            for i in 0..<3 { var p = Path(); let x = s * (0.55 + Double(i) * 0.15); p.move(to: CGPoint(x: x, y: s * 0.66)); p.addLine(to: CGPoint(x: x, y: s * (0.72 + Double((i * 2) % 3) * 0.05))); g.stroke(p, with: white, style: round) }
        case .diamonds:
            for r in 0..<4 { for k in 0..<4 {
                let x = s * (0.42 + Double(k) * 0.2 + (r % 2 == 0 ? 0 : 0.1)), y = s * (0.1 + Double(r) * 0.17); var p = Path()
                p.move(to: CGPoint(x: x, y: y - s * 0.13)); p.addLine(to: CGPoint(x: x + s * 0.08, y: y)); p.addLine(to: CGPoint(x: x, y: y + s * 0.13)); p.addLine(to: CGPoint(x: x - s * 0.08, y: y)); p.closeSubpath()
                g.fill(p, with: (r + k) % 2 == 0 ? white : faint)
            } }
        }
    }
}

/// Una versione di Android come copertina di un disco.
struct Cover: View {
    let android: Android, side: CGFloat

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            android.gradient
            Canvas { g, z in android.draw(&g, z.width) }
            LinearGradient(colors: [.clear, .black.opacity(0.28)], startPoint: .center, endPoint: .bottom)
            Text(android.name).font(Look.title(side * 0.34)).foregroundStyle(.white).shadow(color: .black.opacity(0.25), radius: side * 0.03, y: side * 0.01)
                .padding(.leading, side * 0.09).padding(.bottom, side * 0.03)
        }
        .frame(width: side, height: side)
        .clipShape(.rect(cornerRadius: max(8, side * 0.07)))
    }
}
