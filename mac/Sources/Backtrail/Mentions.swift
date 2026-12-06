import SwiftUI

private let KIND_ORDER: [(String, String)] = [("project", "Projects"), ("tool", "Tools"), ("topic", "Topics"), ("service", "Services"), ("model", "Models"), ("site", "Sites")]

struct MentionsMap: View {
    let data: GraphData
    @Binding var sel: String

    var body: some View {
        if let i = data.index[sel] {
            MentionsFocus(data: data, i: i, sel: $sel)
        } else {
            MentionsRing(data: data, sel: $sel)
        }
    }
}

private struct MentionsRing: View {
    let data: GraphData
    @Binding var sel: String
    @State private var q = ""
    @State private var hoverLeaf = -1
    @State private var hoverRegion: Int?

    var body: some View {
        let ring = data.ring
        let match: Set<Int>? = q.isEmpty ? nil : Set(data.ids.indices.filter { data.names[$0].localizedCaseInsensitiveContains(q) })
        HStack(alignment: .top, spacing: 24) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").font(.system(size: 12)).foregroundStyle(Color.mut)
                    TextField("Find an entity", text: $q).textFieldStyle(.plain).font(.system(size: 13))
                        .onSubmit { if let m = match?.sorted(by: { data.ids[$0] < data.ids[$1] }).first { sel = data.ids[m] } }
                }
                .padding(.horizontal, 10).frame(height: 34)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color.raised))
                .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(Color.line2))
                Text("Arcs are projects; each name sits with the project it is named with most. Hover a name to light its links, click to open it.")
                    .font(.system(size: 12.5)).foregroundStyle(Color.mut).fixedSize(horizontal: false, vertical: true)
                VStack(spacing: 2) {
                    ForEach(ring.regions, id: \.key) { r in
                        HStack(spacing: 10) {
                            Capsule().fill(r.color).frame(width: 16, height: 4)
                            Text(r.name).font(.system(size: 13)).foregroundStyle(hoverRegion == r.key ? Color.ink : Color.soft).fixedSize()
                            Spacer(minLength: 4)
                            Text("\(r.ids.count)").font(.system(size: 12)).monospacedDigit().foregroundStyle(Color.mut)
                        }
                        .padding(.horizontal, 8).frame(height: 30)
                        .background(RoundedRectangle(cornerRadius: 8).fill(hoverRegion == r.key ? Color.white.opacity(0.06) : .clear))
                        .contentShape(Rectangle())
                        .onHover { on in hoverRegion = on ? r.key : (hoverRegion == r.key ? nil : hoverRegion) }
                        .onTapGesture { if r.key >= 0 { sel = data.ids[r.key] } }
                    }
                }
                FlowLayout(spacing: 10) {
                    ForEach(KIND_ORDER, id: \.0) { k, label in
                        HStack(spacing: 5) { Circle().fill(KIND_COLOR[k] ?? .mut).frame(width: 8, height: 8); Text(label) }
                    }
                }
                .font(.system(size: 12)).foregroundStyle(Color.mut)
            }
            .frame(width: 240)
            GeometryReader { g in
                let s = min(g.size.width / RING_D, max(g.size.height / RING_D, 0.74))
                let side = RING_D * s
                ScrollView(.vertical) {
                    canvas(ring: ring, match: match, s: s, size: CGSize(width: g.size.width, height: side))
                        .frame(width: g.size.width, height: side)
                }
            }
        }
        .padding(.horizontal, 32).padding(.top, 8).padding(.bottom, 12)
    }

    private func canvas(ring: RingLayout, match: Set<Int>?, s: Double, size: CGSize) -> some View {
        let leaf = hoverLeaf, region = hoverRegion
        func touches(_ l: RingLink) -> Bool {
            if leaf >= 0 { return l.a == leaf || l.b == leaf }
            if let r = region { return ring.region[l.a] == r || ring.region[l.b] == r }
            return false
        }
        var hot = Set<Int>()
        for l in ring.links where touches(l) { hot.insert(l.a); hot.insert(l.b) }
        if leaf >= 0 { hot.insert(leaf) }
        if let r = region, let g = ring.regions.first(where: { $0.key == r }) { hot.formUnion(g.ids) }
        let active = leaf >= 0 || region != nil
        let maxW = Double(max(ring.links.map(\.w).max() ?? 1, 1))
        let center = CGPoint(x: size.width / 2, y: size.height / 2)
        let hr = region.flatMap { r in ring.regions.first { $0.key == r } }
        return Canvas { ctx, _ in
            var c = ctx
            c.translateBy(x: center.x, y: center.y)
            c.scaleBy(x: s, y: s)
            for r in ring.regions {
                var p = Path()
                let a0 = r.a0 - ring.step * 0.6, a1 = r.a1 + ring.step * 0.6
                let n = max(Int((a1 - a0) / 0.02), 2)
                for k in 0...n { let pt = ringPolar(a0 + (a1 - a0) * Double(k) / Double(n), ARC_R); k == 0 ? p.move(to: pt) : p.addLine(to: pt) }
                let on = !active || region == r.key
                c.stroke(p, with: .color(r.color.opacity(on ? 0.9 : 0.35)), style: StrokeStyle(lineWidth: region == r.key ? 6 : 4, lineCap: .round))
            }
            for l in ring.links where !touches(l) {
                c.stroke(l.path, with: .color(l.color.opacity(active || match != nil ? 0.06 : 0.32)), style: StrokeStyle(lineWidth: 0.9 + Double(l.w) / maxW * 1.6, lineCap: .round))
            }
            let hotColor = leaf >= 0 ? data.colors[leaf] : hr?.color ?? .white
            for l in ring.links where touches(l) {
                c.stroke(l.path, with: .color(hotColor.opacity(0.95)), style: StrokeStyle(lineWidth: 1.6 + Double(l.w) / maxW * 3, lineCap: .round))
            }
            for i in data.ids.indices {
                let a = ring.angle[i], p = ringPolar(a, RING_R), on = match.map { $0.contains(i) } ?? (active ? hot.contains(i) : true)
                let r = 2.4 + min(Double(data.claims[i]).squareRoot() * 0.24, 6.5)
                let dot = Path(ellipseIn: CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2))
                c.fill(dot, with: .color(data.colors[i].opacity(on ? 1 : 0.28)))
                c.stroke(dot, with: .color(Color(hex: 0x0b0b0c)), lineWidth: 1)
                let me = i == leaf, big = data.claims[i] >= 150, flip = a > .pi
                var t = c
                let tp = ringPolar(a, RING_R + 10)
                t.translateBy(x: tp.x, y: tp.y)
                t.rotate(by: .radians(a - .pi / 2 + (flip ? .pi : 0)))
                t.opacity = on ? 1 : 0.28
                let label = Text(data.names[i]).font(.system(size: me ? 13.5 : 12, weight: me || big ? .semibold : .regular))
                    .foregroundColor(me ? .white : big ? Color.ink : Color(hex: 0xa9aab5))
                t.draw(label, at: .zero, anchor: flip ? .trailing : .leading)
            }
            if leaf >= 0 || hr != nil {
                let title = leaf >= 0 ? data.names[leaf] : hr!.name
                let sub = leaf >= 0 ? "\(data.claims[leaf]) claims" : "\(hr!.ids.count) entities"
                c.draw(Text(title).font(.system(size: 24, weight: .bold)).foregroundColor(.white), at: CGPoint(x: 0, y: -8))
                c.draw(Text(sub).font(.system(size: 13)).foregroundColor(Color(hex: 0xa1a1aa)), at: CGPoint(x: 0, y: 18))
            }
        }
        .contentShape(Rectangle())
        .onContinuousHover { ph in
            guard case .active(let p) = ph else { hoverLeaf = -1; if hoverRegion != nil && hitRegion { hoverRegion = nil; hitRegion = false }; return }
            let h = pick(p, center: center, s: s, ring: ring)
            if h.leaf != hoverLeaf { hoverLeaf = h.leaf }
            if h.region != nil || hitRegion { hoverRegion = h.region; hitRegion = h.region != nil }
        }
        .onTapGesture(coordinateSpace: .local) { p in
            let h = pick(p, center: center, s: s, ring: ring)
            if h.leaf >= 0 { sel = data.ids[h.leaf] } else if let r = h.region, r >= 0 { sel = data.ids[r] }
        }
    }

    @State private var hitRegion = false

    private func pick(_ p: CGPoint, center: CGPoint, s: Double, ring: RingLayout) -> (leaf: Int, region: Int?) {
        let x = (p.x - center.x) / s, y = (p.y - center.y) / s
        let r = (x * x + y * y).squareRoot()
        var a = atan2(x, -y)
        if a < 0 { a += .pi * 2 }
        if r > ARC_R - 12 && r < ARC_R + 14 {
            return (-1, ring.regions.first { a >= $0.a0 - ring.step && a <= $0.a1 + ring.step }?.key)
        }
        if r < RING_R - 16 || r > ARC_R - 12 { return (-1, nil) }
        var best = -1, bd = ring.step * 0.6
        for (i, x) in ring.angle.enumerated() {
            let d = min(abs(x - a), .pi * 2 - abs(x - a))
            if d < bd { bd = d; best = i }
        }
        return (best, nil)
    }
}

private struct MentionsFocus: View {
    let data: GraphData
    let i: Int
    @Binding var sel: String

    var body: some View {
        let near = data.related(i)
        let maxW = CGFloat(max(near.map(\.w).max() ?? 1, 1))
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Button { sel = "" } label: { Label("All entities", systemImage: "arrow.left") }.buttonStyle(BtnStyle(kind: .ghost))
                Text("Lines are claims that name both; thicker means more. Click a neighbour to move there").font(.system(size: 12.5)).foregroundStyle(Color.mut)
            }
            .padding(.horizontal, 32)
            if near.isEmpty {
                Text("\(data.names[i]) has no claims shared with other entities yet.").font(.system(size: 13)).foregroundStyle(Color.mut)
                    .frame(maxWidth: .infinity).padding(.top, 40)
            }
            GeometryReader { g in
                let c = CGPoint(x: g.size.width / 2, y: g.size.height / 2 - 6)
                let rx = min(g.size.width / 2 - 110, 300), ry = min(g.size.height / 2 - 70, 200)
                let pts = near.enumerated().map { k, x in
                    let a = -Double.pi / 2 + Double(k) / Double(max(near.count, 1)) * .pi * 2
                    return (x: x, p: CGPoint(x: c.x + cos(a) * rx, y: c.y + sin(a) * ry))
                }
                ZStack {
                    Canvas { ctx, _ in
                        for (x, p) in pts {
                            var path = Path(); path.move(to: c); path.addLine(to: p)
                            ctx.stroke(path, with: .color(data.colors[x.n].opacity(0.55)), style: StrokeStyle(lineWidth: 1.5 + CGFloat(x.w) / maxW * 6, lineCap: .round))
                        }
                    }
                    ForEach(pts, id: \.x.n) { x, p in
                        Text("\(x.w)").font(.system(size: 11.5)).monospacedDigit().foregroundStyle(Color.soft)
                            .padding(.horizontal, 7).frame(minWidth: 30, minHeight: 20)
                            .background(Capsule().fill(Color(hex: 0x111114)))
                            .overlay(Capsule().strokeBorder(Color(hex: 0x2f2f36)))
                            .position(x: (c.x + p.x) / 2, y: (c.y + p.y) / 2)
                            .allowsHitTesting(false)
                    }
                    ForEach(pts, id: \.x.n) { x, p in
                        let r = 7 + min(CGFloat(data.claims[x.n]).squareRoot() * 0.9, 15)
                        let below = p.y >= c.y - 40
                        Group {
                            Circle().fill(data.colors[x.n].opacity(0.9)).frame(width: r * 2, height: r * 2)
                                .overlay(Circle().strokeBorder(Color.bg, lineWidth: 2))
                                .frame(width: r * 2 + 16, height: r * 2 + 16).contentShape(Circle())
                                .position(p)
                            Text(data.names[x.n]).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(Color.ink)
                                .multilineTextAlignment(.center).lineLimit(2)
                                .frame(width: 150, height: 36, alignment: below ? .top : .bottom)
                                .contentShape(Rectangle())
                                .position(x: p.x, y: below ? p.y + r + 22 : p.y - r - 22)
                        }
                        .onTapGesture { sel = data.ids[x.n] }
                        .help("\(data.names[x.n]): \(x.w) claims name both")
                    }
                    Circle().fill(data.colors[i].opacity(0.18)).frame(width: 80, height: 80).position(c).allowsHitTesting(false)
                    Circle().fill(data.colors[i]).frame(width: 60, height: 60).overlay(Circle().strokeBorder(.white.opacity(0.8), lineWidth: 2)).position(c).allowsHitTesting(false)
                    VStack(spacing: 3) {
                        Text(data.names[i]).font(.system(size: 19, weight: .bold))
                        Text("\(data.claims[i]) claims").font(.system(size: 12.5)).foregroundStyle(Color.mut)
                    }
                    .position(x: c.x, y: c.y + 62)
                    .allowsHitTesting(false)
                }
            }
        }
        .padding(.top, 8)
    }

}
