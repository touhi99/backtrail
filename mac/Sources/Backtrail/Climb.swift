import SwiftUI

private func spanDays(_ a: String, _ b: String) -> Double {
    guard let x = dayNumber(a), let y = dayNumber(b) else { return 0 }
    return (y - x) / 86400
}

private func isoDay(_ t: Double) -> String {
    let f = DateFormatter()
    f.dateFormat = "yyyy-MM-dd"
    f.timeZone = TimeZone(identifier: "UTC")
    return f.string(from: Date(timeIntervalSince1970: t))
}

private func plusDay(_ d: String) -> String { dayNumber(d).map { isoDay($0 + 86400) } ?? d }

func quietFor(_ n: Int) -> String {
    n < 60 ? "\(n) days" : n < 365 ? "\(Int((Double(n) / 30).rounded())) months" : n < 730 ? "over a year" : "\(n / 365) years"
}

private let RELEASE = try? NSRegularExpression(pattern: "\\bv?(\\d+\\.\\d+\\.\\d+)\\b")

struct ClimbData {
    let first: String
    let last: String
    let made: [String: Int]
    let decided: [String: Int]
    let releases: [(day: String, tag: String, title: String)]

    init(_ d: J) {
        let last = d["recap"]["last"].s.flatMap { $0.isEmpty ? nil : $0 } ?? String(d["thread"]["last"].str.prefix(10))
        let away = Set(d["recap"]["recap"]["elsewhere"].arr.map { $0["id"].str })
        var made: [String: Int] = [:], decided: [String: Int] = [:]
        func add(_ to: inout [String: Int], _ day: String) { if day > "2000" { to[day, default: 0] += 1 } }
        for i in d["items"].arr where !away.contains(i.id) {
            let st = i["state"].str
            if i["type"].str == "step", st == "done" || st == "looks_done" { add(&made, builtOn(i, last)) }
            if i["type"].str == "decision", st == "settled" { add(&decided, String((i["source_ts"].s ?? i["created"].str).prefix(10))) }
        }
        let merged = d["prs"].arr.filter { $0["state"].str == "MERGED" && !$0["merged_on"].str.isEmpty }
        for p in merged { add(&made, String(p["merged_on"].str.prefix(10))) }
        for s in d["sources"].arr where s["kind"].str == "session" && s["first_ts"].str > "2000" { add(&made, String(s["first_ts"].str.prefix(10))) }
        releases = merged.compactMap { p in
            let t = p["title"].str
            guard let m = RELEASE?.firstMatch(in: t, range: NSRange(t.startIndex..., in: t)), let r = Range(m.range(at: 1), in: t) else { return nil }
            return (String(p["merged_on"].str.prefix(10)), "v" + t[r], t)
        }
        self.first = d["recap"]["first"].s.flatMap { $0.isEmpty ? nil : $0 } ?? made.keys.min() ?? last
        self.last = last
        self.made = made
        self.decided = decided
    }
}

private struct ClimbAxis {
    struct Seg { let a: String; let b: String; let n: Double }
    let first: String
    let segs: [Seg]
    let gaps: [Seg]
    let weights: [Double]
    let total: Double

    init(first: String, last: String, end: String, days: [String]) {
        let lastEnd = plusDay(last)
        let stop = max(end, lastEnd)
        let pts = Array(Set([first, last, lastEnd, stop] + days.filter { $0 > first && $0 < stop })).sorted()
        let segs = zip(pts, pts.dropFirst()).map { Seg(a: $0, b: $1, n: spanDays($0, $1)) }
        let inside = segs.filter { $0.a < lastEnd }
        let big = inside.filter { $0.n > 30 }
        let active = max(1, inside.filter { $0.n <= 30 }.reduce(0) { $0 + $1.n })
        let weights = segs.map { s in s.a >= lastEnd ? min(s.n, 0.3 * active) : s.n > 30 ? min(s.n, 0.18 * active / Double(big.count)) : s.n }
        self.first = first
        self.segs = segs
        self.gaps = big
        self.weights = weights
        self.total = max(1, weights.reduce(0, +))
    }

    func frac(_ d: String) -> Double {
        if d <= first { return 0 }
        var acc = 0.0
        for (s, wt) in zip(segs, weights) {
            if d <= s.b { return (acc + (s.n > 0 ? wt * spanDays(s.a, d) / s.n : 0)) / total }
            acc += wt
        }
        return 1
    }
}

private func monoPath(_ p: [CGPoint], close base: CGFloat? = nil) -> Path {
    var path = Path()
    guard p.count > 1 else { return path }
    let n = p.count
    let dx = (0..<n - 1).map { p[$0 + 1].x - p[$0].x }
    let sl = (0..<n - 1).map { (p[$0 + 1].y - p[$0].y) / dx[$0] }
    let m: [CGFloat] = (0..<n).map { k in
        if k == 0 { return sl[0] }
        if k == n - 1 { return sl[n - 2] }
        let a = sl[k - 1], b = sl[k]
        return a * b <= 0 ? 0 : 3 * (dx[k - 1] + dx[k]) / ((2 * dx[k] + dx[k - 1]) / a + (dx[k] + 2 * dx[k - 1]) / b)
    }
    path.move(to: p[0])
    for k in 0..<n - 1 {
        let h = dx[k] / 3
        path.addCurve(to: p[k + 1], control1: CGPoint(x: p[k].x + h, y: p[k].y + m[k] * h), control2: CGPoint(x: p[k + 1].x - h, y: p[k + 1].y - m[k + 1] * h))
    }
    if let base {
        path.addLine(to: CGPoint(x: p[n - 1].x, y: base))
        path.addLine(to: CGPoint(x: p[0].x, y: base))
        path.closeSubpath()
    }
    return path
}

private struct ClimbGeo {
    let w: CGFloat, cw: CGFloat, R: CGFloat
    let AH: CGFloat, top: CGFloat, base: CGFloat, H: CGFloat
    let axis: ClimbAxis
    let cum: [(String, Int)]
    let tot: Double
    let pts: [CGPoint]
    let sw: CGFloat
    let cs: [CGFloat]

    init(_ data: ClimbData, _ chs: [J], w: CGFloat, ended: Bool, end: String) {
        let n = chs.count
        let R: CGFloat = ended ? 28 : 128
        let cw = w - R
        let AH: CGFloat = n > 0 ? 70 : 0
        let top = AH + 44, base = top + 210
        let axis = ClimbAxis(first: data.first, last: data.last, end: end, days: Array(data.made.keys) + Array(data.decided.keys) + chs.flatMap { [$0["from"].str, $0["to"].str] })
        var run = 0
        let cum = data.made.keys.sorted().map { day -> (String, Int) in run += data.made[day]!; return (max(day, data.first), run) }
        let tot = Double(max(1, run))
        let X = { (s: String) -> CGFloat in 10 + CGFloat(axis.frac(max(s, data.first))) * (cw - 20) }
        let mid = { (s: String) -> CGFloat in X(plusDay(s)) }
        let Y = { (v: Int) -> CGFloat in base - CGFloat(Double(v) / tot) * (base - top) }
        let sw = min(220, (cw + 40) / CGFloat(max(1, n)))
        var c = chs.map { (X($0["from"].str) + X(plusDay($0["to"].str))) / 2 }
        for k in c.indices { c[k] = max(c[k], sw / 2 - 12, k > 0 ? c[k - 1] + sw : -1e9) }
        for k in c.indices.reversed() { c[k] = min(c[k], k == n - 1 ? cw + 24 - sw / 2 : c[k + 1] - sw) }
        let raw = [CGPoint(x: X(data.first), y: base)] + cum.map { CGPoint(x: mid($0.0), y: Y($0.1)) } + [CGPoint(x: mid(data.last), y: Y(run))]
        self.w = w
        self.R = R
        self.cw = cw
        self.AH = AH
        self.top = top
        self.base = base
        self.H = base + 30
        self.axis = axis
        self.cum = cum
        self.tot = tot
        self.sw = sw
        self.cs = c
        self.pts = raw.enumerated().filter { k, p in k == 0 || p.x > raw[k - 1].x + 0.5 }.map(\.element)
    }

    func x(_ s: String) -> CGFloat { 10 + CGFloat(axis.frac(max(s, axis.first))) * (cw - 20) }
    func mid(_ s: String) -> CGFloat { x(plusDay(s)) }
    func y(_ v: Int) -> CGFloat { base - CGFloat(Double(v) / tot) * (base - top) }
    func valueAt(_ day: String) -> Int { cum.last { $0.0 <= day }?.1 ?? 0 }
    func band(_ c: J) -> (CGFloat, CGFloat) { let a = x(c["from"].str) + 2; return (a, max(x(plusDay(c["to"].str)) - 2, a + 22)) }
}

struct Climb: View {
    let d: J
    let color: Color
    let focus: Int?
    let onHover: (Int?) -> Void
    let onPick: (Int) -> Void
    @State private var drawn: CGFloat = 0
    @State private var pulse = false
    @State private var width: CGFloat = 0

    var body: some View {
        let data = ClimbData(d)
        let chs = d["recap"]["recap"]["chapters"].arr
        let status = d["recap"]["recap"]["status"].str
        let ended = status == "dropped" || status == "done"
        let end = max(isoDay(Date().timeIntervalSince1970), data.last)
        VStack(alignment: .leading, spacing: 0) {
            chart(data, chs, status: status, ended: ended, end: end)
            if width > 0 {
                Became(d: d, color: color, geo: ClimbGeo(data, chs, w: width, ended: ended, end: end), focus: focus, onHover: onHover, onPick: onPick)
            }
        }
        .background(GeometryReader { g in Color.clear.onAppear { width = g.size.width }.onChange(of: g.size.width) { width = $0 } })
        .onAppear {
            withAnimation(.timingCurve(0.3, 0.7, 0.2, 1, duration: 1.5).delay(0.1)) { drawn = 1 }
            withAnimation(.easeOut(duration: 2.4).repeatForever(autoreverses: false)) { pulse = true }
        }
    }

    private func chart(_ data: ClimbData, _ chs: [J], status: String, ended: Bool, end: String) -> some View {
        GeometryReader { geo in
            let g = ClimbGeo(data, chs, w: geo.size.width, ended: ended, end: end)
            ZStack(alignment: .topLeading) {
                bands(g, chs)
                ridge(g, data, ended: ended)
                marks(g, data)
                ending(g, data, end: end, status: status)
                hits(g, chs)
                labels(g, chs)
            }
        }
        .frame(height: (chs.isEmpty ? 0 : 70) + 44 + 210 + 30)
    }

    private func bands(_ g: ClimbGeo, _ chs: [J]) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(Array(chs.enumerated()), id: \.offset) { k, c in
                let (a, b) = g.band(c)
                let now = k == chs.count - 1, on = focus == k
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(now || on ? color.opacity(on ? 0.16 : 0.09) : Color.white.opacity(0.028))
                    .frame(width: b - a, height: g.base - g.top + 26).offset(x: a, y: g.top - 26)
            }
            Path { p in
                for (k, c) in chs.enumerated() {
                    let (a, b) = g.band(c)
                    p.move(to: CGPoint(x: g.cs[k], y: g.AH - 4))
                    p.addCurve(to: CGPoint(x: (a + b) / 2, y: g.top - 26), control1: CGPoint(x: g.cs[k], y: g.AH + 16), control2: CGPoint(x: (a + b) / 2, y: g.AH + 8))
                }
            }
            .stroke(color.opacity(0.4), lineWidth: 1)
            ForEach(g.axis.gaps, id: \.a) { s in
                let a = g.x(s.a), b = g.x(s.b)
                Hatch().fill(Color.white.opacity(0.07)).frame(width: max(0, b - a - 8), height: g.base - g.top).clipped().offset(x: a + 4, y: g.top)
                Text("\(quietFor(Int(s.n.rounded()))) quiet").font(.system(size: 11.5)).foregroundStyle(Color.mut).fixedSize()
                    .position(x: (a + b) / 2, y: g.base + 14)
            }
        }
    }

    private func ridge(_ g: ClimbGeo, _ data: ClimbData, ended: Bool) -> some View {
        let tint = ended ? Color(hex: 0x8b8b95) : color
        let line = monoPath(g.pts)
        return ZStack(alignment: .topLeading) {
            monoPath(g.pts, close: g.base).fill(LinearGradient(colors: [tint.opacity(0.5), tint.opacity(0)], startPoint: .init(x: 0.5, y: g.top / g.H), endPoint: .init(x: 0.5, y: g.base / g.H)))
                .opacity(Double(drawn))
            line.trim(from: 0, to: drawn).stroke(tint, style: StrokeStyle(lineWidth: 8, lineCap: .round)).blur(radius: 7).opacity(0.55)
            line.trim(from: 0, to: drawn).stroke(ended ? Color(hex: 0xc9c8d4) : color, style: StrokeStyle(lineWidth: 2.6, lineCap: .round, lineJoin: .round))
            Rectangle().fill(Color.white.opacity(0.12)).frame(width: g.cw, height: 1).offset(y: g.base)
            Text("Started \(dayFmt(data.first))").font(.system(size: 11.5)).foregroundStyle(Color.mut).offset(y: g.H - 16)
        }
        .frame(width: g.w, height: g.H, alignment: .topLeading)
    }

    private func marks(_ g: ClimbGeo, _ data: ClimbData) -> some View {
        ZStack(alignment: .topLeading) {
            ForEach(data.decided.keys.filter { $0 >= data.first && $0 <= data.last }.sorted(), id: \.self) { day in
                let c = data.decided[day]!
                let r = min(4.6, 1.6 + sqrt(Double(c)) * 0.55)
                Circle().fill(Color(hex: 0xece9ff).opacity(0.9)).frame(width: r * 2, height: r * 2)
                    .position(x: g.mid(day), y: g.y(g.valueAt(day))).help("\(c) decision\(c > 1 ? "s" : "") on \(dayFmt(day))")
            }
            ForEach(data.releases, id: \.tag) { rel in
                let x = g.mid(rel.day), y = g.y(g.valueAt(rel.day))
                Rectangle().fill(Color.white.opacity(0.7)).frame(width: 1, height: 30).position(x: x, y: y - 15)
                Text(rel.tag).font(.system(size: 12.5, weight: .bold, design: .monospaced)).foregroundStyle(.white).fixedSize()
                    .padding(.horizontal, 9).frame(height: 23)
                    .background(Color(hex: 0x0d0d14), in: RoundedRectangle(cornerRadius: 7))
                    .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(color, lineWidth: 1)).shadow(color: color.opacity(0.65), radius: 6)
                    .help(rel.title)
                    .position(x: min(x + CGFloat(rel.tag.count) * 3.9 + 9, g.cw - CGFloat(rel.tag.count) * 3.9 - 9), y: y - 40)
            }
        }
    }

    private func ending(_ g: ClimbGeo, _ data: ClimbData, end: String, status: String) -> some View {
        let ex = max(g.x(end), g.mid(data.last)), ey = g.y(g.cum.last?.1 ?? 0)
        let quiet = Int(spanDays(data.last, end).rounded())
        let lx = g.mid(data.last)
        let sc = status == "dropped" ? Color(hex: 0x8b8b95) : Color(hex: 0x60a5fa)
        return ZStack(alignment: .topLeading) {
            if quiet >= 3 {
                Path { p in p.move(to: CGPoint(x: lx, y: ey)); p.addLine(to: CGPoint(x: ex, y: ey)) }
                    .stroke(Color.white.opacity(0.33), style: StrokeStyle(lineWidth: 1, dash: [2, 5]))
                Text("Quiet for \(quietFor(quiet))").font(.system(size: 12.5, weight: .medium)).foregroundStyle(Color.soft).fixedSize()
                    .frame(width: 200, alignment: ex - lx > 150 ? .center : .trailing)
                    .position(x: ex - lx > 150 ? (lx + ex) / 2 : ex - 100, y: ey - 18)
            }
            if status == "dropped" || status == "done" {
                RoundedRectangle(cornerRadius: 4).fill(sc).frame(width: 16, height: 16).shadow(color: sc, radius: 6).position(x: lx, y: ey)
                Text("\(status == "dropped" ? "Dropped" : "Done") \(dayFmt(data.last))").font(.system(size: 12.5, weight: .bold)).foregroundStyle(.white).fixedSize()
                    .frame(width: 200, alignment: .leading).position(x: lx + 14 + 100, y: ey + 26)
            } else {
                Path { p in
                    p.move(to: CGPoint(x: ex + 12, y: ey))
                    p.addCurve(to: CGPoint(x: g.w - 16, y: ey - 38), control1: CGPoint(x: ex + g.R * 0.45, y: ey), control2: CGPoint(x: ex + g.R * 0.5, y: ey - 34))
                }
                .stroke(color, style: StrokeStyle(lineWidth: 2, lineCap: .round, dash: [3, 6]))
                Circle().fill(Color(hex: 0x0f0f17)).overlay(Circle().strokeBorder(color, lineWidth: 2)).frame(width: 15, height: 15).position(x: g.w - 10, y: ey - 38)
                Text("Next").font(.system(size: 12, weight: .bold)).foregroundStyle(color).fixedSize().frame(width: 60, alignment: .trailing).position(x: g.w - 32, y: ey - 58)
                Circle().fill(color.opacity(0.35)).frame(width: 30, height: 30).scaleEffect(pulse ? 1.6 : 0.7).opacity(pulse ? 0 : 0.9).position(x: ex, y: ey)
                Circle().fill(color).overlay(Circle().strokeBorder(.white, lineWidth: 2.2)).frame(width: 15, height: 15).shadow(color: color, radius: 6).position(x: ex, y: ey)
                Text("You are here").font(.system(size: 12.5, weight: .bold)).foregroundStyle(.white).fixedSize().position(x: min(ex, g.w - 46), y: ey + 26)
            }
        }
    }

    private func hits(_ g: ClimbGeo, _ chs: [J]) -> some View {
        HStack(spacing: 0) {
            ForEach(Array(chs.enumerated()), id: \.offset) { k, c in
                let (a, b) = g.band(c)
                let prev = k > 0 ? g.band(chs[k - 1]).1 : 0
                Color.clear.frame(width: max(0, a - prev))
                Color.clear.frame(width: max(0, b - max(a, prev))).contentShape(Rectangle())
                    .onHover { if $0 { onHover(k) } }
                    .onTapGesture { onPick(k) }
            }
        }
        .frame(height: g.base - g.top + 26).padding(.top, g.top - 26)
    }

    private func labels(_ g: ClimbGeo, _ chs: [J]) -> some View {
        HStack(alignment: .top, spacing: 0) {
            ForEach(Array(chs.enumerated()), id: \.offset) { k, c in
                let gap = k == 0 ? g.cs[0] - g.sw / 2 : g.cs[k] - g.cs[k - 1] - g.sw
                let now = k == chs.count - 1, on = focus == k
                Color.clear.frame(width: max(0, gap), height: 1)
                Button { onPick(k) } label: {
                    VStack(spacing: 4) {
                        Text(now ? "NOW" : "\(k + 1)").font(.system(size: 11.5, weight: .bold)).tracking(0.4).foregroundStyle(color.opacity(now || on ? 1 : 0.75))
                        Text(c["title"].str).font(.system(size: 15, weight: .semibold)).multilineTextAlignment(.center).lineLimit(2)
                            .foregroundStyle(now || on ? Color.white : Color(hex: 0xcfcedb)).fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(.horizontal, 6).frame(width: g.sw).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { if $0 { onHover(k) } }
            }
        }
        .frame(height: g.AH, alignment: .top)
    }
}

private struct Became: View {
    let d: J
    let color: Color
    let geo: ClimbGeo
    let focus: Int?
    let onHover: (Int?) -> Void
    let onPick: (Int) -> Void

    struct Cell { let k: Int; let name: String; let part: String; let gone: Bool }

    var body: some View {
        let r = d["recap"]["recap"]
        let chs = r["chapters"].arr
        let cells = chs.enumerated().flatMap { k, c in
            c["added"].arr.map { Cell(k: k, name: $0["name"].str, part: $0["part"].str, gone: false) }
                + c["removed"].arr.map { Cell(k: k, name: $0["name"].str, part: $0["part"].str, gone: true) }
        }
        let names = r["parts"].arr.map { $0["name"].str }
        let rows = (names + [""]).map { n in (n.isEmpty ? "Other" : n, cells.filter { n.isEmpty ? !names.contains($0.part) : $0.part == n }) }.filter { !$0.1.isEmpty }
        if !cells.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text("What it became").font(.system(size: 12.5, weight: .semibold)).foregroundStyle(color)
                    if !r["grew"].str.isEmpty { Text(youText(r["grew"].str)).font(.system(size: 15)).foregroundStyle(Color.soft).fixedSize(horizontal: false, vertical: true) }
                }
                VStack(alignment: .leading, spacing: 0) {
                    ForEach(rows, id: \.0) { name, list in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(name).font(.system(size: 11.5, weight: .medium)).foregroundStyle(Color.mut).padding(.top, 7)
                            HStack(alignment: .top, spacing: 0) {
                                ForEach(chs.indices, id: \.self) { k in
                                    let gap = k == 0 ? geo.cs[0] - geo.sw / 2 : geo.cs[k] - geo.cs[k - 1] - geo.sw
                                    Color.clear.frame(width: max(0, gap), height: 1)
                                    VStack(spacing: 6) {
                                        ForEach(list.filter { $0.k == k }, id: \.name) { c in chip(c) }
                                    }
                                    .frame(width: geo.sw - 16).padding(.horizontal, 8)
                                }
                            }
                            .padding(.bottom, 8)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .overlay(alignment: .top) { Rectangle().fill(Color.white.opacity(0.07)).frame(height: 1) }
                    }
                }
                .background(alignment: .topLeading) {
                    ZStack(alignment: .topLeading) {
                        ForEach(chs.indices, id: \.self) { k in
                            LinearGradient(colors: [color.opacity(0), color.opacity(focus == k ? 0.4 : 0.15), color.opacity(0)], startPoint: .top, endPoint: .bottom)
                                .frame(width: 1).offset(x: geo.cs[k])
                        }
                    }
                    .allowsHitTesting(false)
                }
            }
            .padding(.top, 22)
        }
    }

    private func chip(_ c: Cell) -> some View {
        let dim = focus != nil && focus != c.k
        return Text((c.gone ? "− " : "") + c.name)
            .font(.system(size: 12.5, weight: .medium)).strikethrough(c.gone).multilineTextAlignment(.center).lineLimit(2)
            .foregroundStyle(c.gone ? Color(hex: 0x9897ab) : Color.ink)
            .padding(.horizontal, 10).padding(.vertical, 3)
            .background(c.gone ? Color.clear : color.opacity(0.12), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 11, style: .continuous).strokeBorder(c.gone ? Color.white.opacity(0.15) : color.opacity(0.33), style: StrokeStyle(lineWidth: 1, dash: c.gone ? [3, 3] : [])))
            .shadow(color: dim || c.gone ? .clear : color.opacity(0.3), radius: 6)
            .opacity(dim ? 0.35 : 1)
            .contentShape(Rectangle())
            .onHover { if $0 { onHover(c.k) } }
            .onTapGesture { onPick(c.k) }
            .help(c.gone ? "Removed: \(c.name)" : c.name)
    }
}
