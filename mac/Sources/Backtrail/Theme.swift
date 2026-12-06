import SwiftUI

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xff) / 255, green: Double((hex >> 8) & 0xff) / 255,
                  blue: Double(hex & 0xff) / 255, opacity: opacity)
    }
    static let bg = Color(hex: 0x0a0a11)
    static let side = Color(hex: 0x06060b)
    static let panel = Color(hex: 0x12121b)
    static let raised = Color(hex: 0x1a1a25)
    static let line = Color.white.opacity(0.063)
    static let line2 = Color.white.opacity(0.10)
    static let ink = Color(hex: 0xf1f0f7)
    static let soft = Color(hex: 0xb8b7c6)
    static let mut = Color(hex: 0x84839a)
    static let accent = Color(hex: 0x34d399)
    static let moving = Color(hex: 0x60a5fa)
    static let open = Color(hex: 0xfbbf24)
    static let dropped = Color(hex: 0xfb7185)
    static let purple = Color(hex: 0xc084fc)
}

let HUES: [Color] = [0x7aa2ff, 0x5fd4c4, 0xc99bf0, 0xffb38a, 0xff6fae, 0xffd166, 0x43c6ff, 0x9b8cff].map { Color(hex: $0) }


struct Dot: View {
    var color: Color
    var size: CGFloat = 8
    var body: some View { RoundedRectangle(cornerRadius: size * 0.3, style: .continuous).fill(color).frame(width: size, height: size) }
}

let STATE_COLOR: [String: Color] = [
    "moving": .moving, "built": .accent, "parked": .mut, "dropped": .dropped, "open": .open,
]
let STATE_NAME: [String: String] = ["moving": "In development", "built": "Built", "parked": "Parked", "dropped": "Dropped", "open": "Open idea"]
let HOW_COLOR: [String: Color] = ["owner-stated": .accent, "owner-accepted": .moving, "from a note": .mut]
let HOW_NAME: [String: String] = ["owner-stated": "you said it", "owner-accepted": "you accepted it", "from a note": "from a note"]

let BRAND = Color(hex: 0x8b7bff)
let BRAND_HI = Color(hex: 0xb7adff)

struct Panel: ViewModifier {
    var radius: CGFloat = 16
    var border: Color = .line
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        content
            .background {
                ZStack {
                    shape.fill(.ultraThinMaterial).opacity(0.35)
                    shape.fill(LinearGradient(colors: [Color.white.opacity(0.05), Color.white.opacity(0.012)], startPoint: .top, endPoint: .center))
                }
                .shadow(color: .black.opacity(0.45), radius: 24, y: 14)
            }
            .overlay(shape.strokeBorder(LinearGradient(colors: [Color.white.opacity(0.13), Color.white.opacity(0.05)], startPoint: .top, endPoint: .bottom), lineWidth: 1))
    }
}

extension View {
    func panel(radius: CGFloat = 16, border: Color = .line) -> some View { modifier(Panel(radius: min(radius, 16), border: border)) }
}

struct BtnStyle: ButtonStyle {
    enum Kind { case primary, normal, ghost, ok }
    var kind: Kind = .normal
    var big = false
    var small = false
    @State private var hover = false

    func makeBody(configuration: Configuration) -> some View {
        let fg: Color = switch kind {
        case .primary: .white
        case .ok: Color(hex: 0x7ff0c4)
        case .ghost: hover ? .ink : .soft
        case .normal: .ink
        }
        let bg: Color = switch kind {
        case .primary: .clear
        case .normal: Color.white.opacity(hover ? 0.07 : 0.03)
        case .ok: Color(hex: 0x34d399).opacity(hover ? 0.14 : 0.06)
        case .ghost: hover ? Color.white.opacity(0.05) : .clear
        }
        let stroke: Color = switch kind {
        case .normal: hover ? Color.white.opacity(0.15) : .line2
        case .ok: Color(hex: 0x34d399).opacity(hover ? 0.4 : 0.2)
        case .primary: Color.white.opacity(0.18)
        default: .clear
        }
        let h: CGFloat = big ? 34 : small ? 26 : 30
        let r: CGFloat = small ? 6 : 7
        return configuration.label
            .font(.system(size: small ? 12 : big ? 13.5 : 12.5, weight: kind == .primary ? .semibold : .medium))
            .foregroundStyle(fg)
            .padding(.horizontal, big ? 16 : small ? 9 : 12)
            .frame(height: h)
            .background {
                if kind == .primary {
                    RoundedRectangle(cornerRadius: r, style: .continuous)
                        .fill(LinearGradient(colors: [Color(hex: hover ? 0xb0a4ff : 0xa294ff), Color(hex: hover ? 0x8270ff : 0x7563ff)], startPoint: .top, endPoint: .bottom))
                        .shadow(color: Color(hex: 0x7563ff).opacity(hover ? 0.7 : 0.5), radius: hover ? 12 : 9, y: 4)
                } else {
                    RoundedRectangle(cornerRadius: r, style: .continuous).fill(bg)
                }
            }
            .overlay(RoundedRectangle(cornerRadius: r, style: .continuous).strokeBorder(stroke, lineWidth: 1))
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
            .animation(.easeOut(duration: 0.12), value: hover)
            .onHover { hover = $0 }
            .contentShape(Rectangle())
    }
}

struct HoverLift: ViewModifier {
    @State private var hover = false
    func body(content: Content) -> some View {
        content
            .brightness(hover ? 0.03 : 0)
            .offset(y: hover ? -2 : 0)
            .animation(.easeOut(duration: 0.18), value: hover)
            .onHover { hover = $0 }
    }
}

struct Ring: View {
    var value: Double
    var color: Color = .accent
    var size: CGFloat = 46
    var stroke: CGFloat = 5
    var body: some View {
        ZStack {
            Circle().stroke(Color.white.opacity(0.06), lineWidth: stroke)
            Circle().trim(from: 0, to: max(0, min(1, value)))
                .stroke(color, style: StrokeStyle(lineWidth: stroke, lineCap: .round))
                .rotationEffect(.degrees(-90))
                .shadow(color: color.opacity(0.6), radius: stroke * 0.8)
        }
        .frame(width: size, height: size)
    }
}

struct SegRing: View {
    var segs: [(Double, Color)]
    var size: CGFloat = 84
    var stroke: CGFloat = 9
    var body: some View {
        let tot = max(segs.reduce(0) { $0 + $1.0 }, 1)
        let gap = 0.012
        ZStack {
            Circle().stroke(Color(hex: 0x1d1d21), lineWidth: stroke)
            ForEach(Array(segs.enumerated()), id: \.offset) { n, s in
                let start = segs.prefix(n).reduce(0) { $0 + $1.0 } / tot
                let end = start + s.0 / tot
                if s.0 > 0 {
                    Circle().trim(from: start, to: max(start, end - gap))
                        .stroke(s.1, style: StrokeStyle(lineWidth: stroke, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                }
            }
        }
        .frame(width: size, height: size)
    }
}

struct Glyph: View {
    var name: String
    var color: Color
    var size: CGFloat = 36
    var body: some View {
        Text(String(name.prefix(1)))
            .font(.system(size: size * 0.42, weight: .semibold))
            .foregroundStyle(color)
            .frame(width: size, height: size)
            .background(color.opacity(0.10), in: RoundedRectangle(cornerRadius: size / 4, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: size / 4, style: .continuous).strokeBorder(color.opacity(0.2), lineWidth: 1))
    }
}

struct Chip: View {
    var text: String
    var color: Color
    var body: some View {
        Text(text)
            .font(.system(size: 11.5, weight: .semibold))
            .foregroundStyle(color)
            .padding(.horizontal, 7)
            .frame(height: 20)
            .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
    }
}

struct PageGlow: View {
    var body: some View {
        Color.clear.allowsHitTesting(false)
    }
}

struct Atmos: View {
    var hues: [Color]
    var body: some View {
        GeometryReader { g in
            ZStack {
                Color.bg
                RadialGradient(colors: [BRAND.opacity(0.26), .clear], center: UnitPoint(x: 0.12, y: -0.08), startRadius: 0, endRadius: max(g.size.width, 900) * 0.62)
                RadialGradient(colors: [(hues.count > 1 ? hues[1] : Color(hex: 0x5fd4c4)).opacity(0.14), .clear], center: UnitPoint(x: 0.92, y: 0.04), startRadius: 0, endRadius: 560)
                RadialGradient(colors: [(hues.count > 3 ? hues[3] : Color(hex: 0xff6fae)).opacity(0.10), .clear], center: UnitPoint(x: 0.7, y: 1.1), startRadius: 0, endRadius: 700)
                Canvas { ctx, size in
                    var seed: UInt64 = 7
                    for _ in 0..<Int(size.width * size.height / 9000) {
                        seed = seed &* 6364136223846793005 &+ 1442695040888963407
                        let x = CGFloat(seed >> 33 % 10000) / 10000 * size.width
                        seed = seed &* 6364136223846793005 &+ 1442695040888963407
                        let y = CGFloat(seed >> 33 % 10000) / 10000 * size.height
                        let a = 0.12 + Double(seed >> 60) / 16 * 0.25
                        ctx.fill(Path(ellipseIn: CGRect(x: x, y: y, width: 1.2, height: 1.2)), with: .color(.white.opacity(a)))
                    }
                }
            }
        }
        .allowsHitTesting(false)
    }
}

struct TrailMark: Shape {
    func path(in rect: CGRect) -> Path {
        let s = min(rect.width, rect.height) / 24
        var p = Path()
        p.addEllipse(in: CGRect(x: 2.5, y: 2.5, width: 5, height: 5))
        p.move(to: CGPoint(x: 7.5, y: 5))
        p.addLine(to: CGPoint(x: 13, y: 5))
        p.addArc(center: CGPoint(x: 13, y: 8.5), radius: 3.5, startAngle: .degrees(-90), endAngle: .degrees(90), clockwise: false)
        p.addLine(to: CGPoint(x: 11, y: 12))
        p.addArc(center: CGPoint(x: 11, y: 15.5), radius: 3.5, startAngle: .degrees(-90), endAngle: .degrees(90), clockwise: true)
        p.addLine(to: CGPoint(x: 16.5, y: 19))
        p.addEllipse(in: CGRect(x: 16.5, y: 16.5, width: 5, height: 5))
        return p.applying(CGAffineTransform(scaleX: s, y: s).translatedBy(x: rect.minX / s, y: rect.minY / s))
    }
}

struct AppIconArt: View {
    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 230, style: .continuous)
                .fill(LinearGradient(colors: [Color(hex: 0x1a1a1e), Color(hex: 0x0b0b0d)], startPoint: .top, endPoint: .bottom))
                .overlay(RoundedRectangle(cornerRadius: 230, style: .continuous).strokeBorder(Color.white.opacity(0.08), lineWidth: 6))
            RadialGradient(colors: [Color.accent.opacity(0.28), .clear], center: .center, startRadius: 0, endRadius: 420)
            TrailMark()
                .stroke(Color.accent, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                .frame(width: 24, height: 24)
                .scaleEffect(22)
                .shadow(color: Color.accent.opacity(0.6), radius: 1.5)
        }
        .frame(width: 824, height: 824)
        .padding(100)
    }
}
