import SwiftUI

private func spanDays(_ a: String, _ b: String) -> Double {
    guard let x = dayNumber(a), let y = dayNumber(b) else { return 0 }
    return (y - x) / 86400
}

private func todayIso() -> String { String(ISO8601DateFormatter().string(from: Date()).prefix(10)) }

func rangeText(_ a: String, _ b: String) -> String {
    if a == b { return dayFmt(a) }
    return a.prefix(7) == b.prefix(7) ? "\(Int(a.suffix(2)) ?? 0)–\(dayFmt(b))" : "\(dayFmt(a)) – \(dayFmt(b))"
}

private func quietText(_ n: Int) -> String {
    n < 60 ? "Quiet for \(n) days" : n < 365 ? "Quiet for \(Int((Double(n) / 30).rounded())) months" : n < 730 ? "Quiet for over a year" : "Quiet for \(n / 365) years"
}

struct TimeAxis {
    struct Seg { let a: String; let b: String; let n: Double }
    let first: String
    let segs: [Seg]
    let big: [Seg]
    let weight: (Seg) -> Double
    let total: Double

    init(days: [String], first: String, end: String) {
        let pts = Array(Set([first, end] + days.filter { $0 > first && $0 < end })).sorted()
        let segs = zip(pts, pts.dropFirst()).map { Seg(a: $0, b: $1, n: spanDays($0, $1)) }
        let big = segs.filter { $0.n > 30 }
        let active = max(7, segs.filter { $0.n <= 30 }.reduce(0) { $0 + $1.n })
        let count = Double(max(1, big.count))
        let weight = { (s: Seg) -> Double in s.n > 30 ? min(s.n, 0.18 * active / count) : s.n }
        self.first = first
        self.segs = segs
        self.big = big
        self.weight = weight
        self.total = max(1, segs.reduce(0) { $0 + weight($1) })
    }

    func frac(_ d: String) -> Double {
        if d <= first { return 0 }
        var acc = 0.0
        for s in segs {
            if d <= s.b { return (acc + (s.n > 0 ? weight(s) * spanDays(s.a, d) / s.n : 0)) / total }
            acc += weight(s)
        }
        return 1
    }
}

private func dateOf(_ i: J) -> String { String((i["source_ts"].s ?? i["created"].str).prefix(10)) }

func chapterIndex(_ chs: [J], _ d: String) -> Int? {
    guard !chs.isEmpty, !d.isEmpty else { return nil }
    if let k = chs.firstIndex(where: { d >= $0["from"].str && d <= $0["to"].str }) { return k }
    return chs.lastIndex { $0["from"].str <= d } ?? 0
}

struct StoryStrip: View {
    let d: J
    let color: Color
    let onPick: (Int) -> Void

    var body: some View {
        let chs = d["recap"]["recap"]["chapters"].arr
        let last = d["recap"]["last"].str
        let sessions = d["sources"].arr.filter { $0["kind"].str == "session" && $0["first_ts"].str > "2000" }.map { String($0["first_ts"].str.prefix(10)) }
        let decided = d["items"].arr.filter { $0["type"].str == "decision" && $0["state"].str == "settled" }.map(dateOf).filter { $0 > "2000" }
        let first = d["recap"]["first"].s.flatMap { $0.isEmpty ? nil : $0 } ?? sessions.min() ?? last
        let end = max(todayIso(), last)
        let n = chs.count
        VStack(alignment: .leading, spacing: 0) {
            GeometryReader { geo in
                let w = geo.size.width
                let ax = TimeAxis(days: sessions + decided + chs.flatMap { [$0["from"].str, $0["to"].str] } + [last], first: first, end: end)
                let x = { (s: String) -> CGFloat in 6 + CGFloat(ax.frac(s)) * (w - 12) }
                let per = Dictionary(grouping: sessions.filter { $0 >= first }, by: { $0 }).mapValues(\.count)
                let mx = CGFloat(per.values.max() ?? 1)
                let axY: CGFloat = 48, sy: CGFloat = 66
                let quiet = Int(spanDays(last, end).rounded()), qx = x(last)
                let bar = max(2, min(6, (w - 12) / CGFloat(max(1, Double(per.count) * 2.2))))
                let badges = chs.indices.reduce(into: [CGFloat]()) { acc, k in
                    let mid = (x(chs[k]["from"].str) + x(chs[k]["to"].str)) / 2
                    acc.append(min(w - 10, max(k > 0 ? acc[k - 1] + 20 : 10, mid)))
                }
                let cw = n > 0 ? (w - 12 * CGFloat(n - 1)) / CGFloat(n) : 0
                ZStack(alignment: .topLeading) {
                    ForEach(ax.big.filter { $0.b != end }, id: \.a) { g in
                        Hatch().fill(Color.white.opacity(0.07)).frame(width: max(0, x(g.b) - x(g.a) - 8), height: axY - 6)
                            .clipShape(RoundedRectangle(cornerRadius: 4)).offset(x: x(g.a) + 4, y: 6)
                    }
                    if quiet >= 3 {
                        Hatch().fill(Color.white.opacity(0.07)).frame(width: max(0, w - 6 - qx - 4), height: axY - 6)
                            .clipShape(RoundedRectangle(cornerRadius: 4)).offset(x: qx + 4, y: 6)
                    }
                    Rectangle().fill(Color.white.opacity(0.11)).frame(width: w - 12, height: 1).offset(x: 6, y: axY)
                    ForEach(ax.big, id: \.a) { g in
                        let m = (x(g.a) + x(g.b)) / 2
                        Text("//").font(.system(size: 11, weight: .semibold)).foregroundStyle(Color.white.opacity(0.35)).offset(x: m - 6, y: axY - 8)
                    }
                    ForEach(Array(chs.enumerated()), id: \.offset) { k, c in
                        RoundedRectangle(cornerRadius: 6).fill(color.opacity(k == n - 1 ? 0.1 : 0.05))
                            .frame(width: max(4, x(c["to"].str) - x(c["from"].str) + 4), height: 34).offset(x: x(c["from"].str) - 2, y: axY - 34)
                    }
                    ForEach(per.keys.sorted(), id: \.self) { s in
                        let h = 4 + CGFloat(per[s]!) / mx * 24
                        RoundedRectangle(cornerRadius: 1.5).fill(color.opacity(0.75)).frame(width: bar, height: h)
                            .shadow(color: color.opacity(0.4), radius: 3).offset(x: x(s) - bar / 2, y: axY - h)
                    }
                    ForEach(Array(decided.filter { $0 >= first }.enumerated()), id: \.offset) { _, s in
                        RoundedRectangle(cornerRadius: 1).fill(Color(hex: 0xd9d4ff).opacity(0.75)).frame(width: 6, height: 6)
                            .rotationEffect(.degrees(45)).offset(x: x(s) - 3, y: 4)
                    }
                    Circle().fill(color).frame(width: 9, height: 9).shadow(color: color, radius: 5).offset(x: qx - 4.5, y: axY - 4.5)
                    ForEach(Array(chs.enumerated()), id: \.offset) { k, c in
                        let a = x(c["from"].str), b = max(a + 2, x(c["to"].str))
                        Capsule().fill(color.opacity(k == n - 1 ? 1 : 0.55)).frame(width: b - a + 4, height: 4).offset(x: a - 2, y: sy - 2)
                        Path { p in
                            let cx = CGFloat(k) * (cw + 12) + cw / 2
                            p.move(to: CGPoint(x: badges[k], y: sy + 9))
                            p.addCurve(to: CGPoint(x: cx, y: 106), control1: CGPoint(x: badges[k], y: sy + 26), control2: CGPoint(x: cx, y: sy + 20))
                        }
                        .stroke(color.opacity(0.35), lineWidth: 1)
                        Button { onPick(k) } label: {
                            Text("\(k + 1)").font(.system(size: 10.5, weight: .bold)).foregroundStyle(Color(hex: 0x0b0b12))
                                .frame(width: 18, height: 18).background(color.opacity(k == n - 1 ? 1 : 0.8), in: Circle())
                        }
                        .buttonStyle(.plain).help(c["title"].str).offset(x: badges[k] - 9, y: sy - 9)
                    }
                    if quiet >= 3 {
                        if w - 6 - qx > 150 {
                            Text(quietText(quiet)).font(.system(size: 11.5, weight: .medium)).foregroundStyle(Color.soft).offset(x: qx + 12, y: 18)
                        } else {
                            Text(quietText(quiet)).font(.system(size: 11.5, weight: .medium)).foregroundStyle(Color.soft).padding(.horizontal, 6)
                                .background(Color(hex: 0x0f0f17).opacity(0.9), in: RoundedRectangle(cornerRadius: 5))
                                .frame(width: w, alignment: .trailing).offset(y: -2)
                        }
                    }
                    Text("Started \(dayFmt(first))").font(.system(size: 11.5)).foregroundStyle(Color.mut).offset(y: -20)
                    Text("Today").font(.system(size: 11.5)).foregroundStyle(Color.mut).frame(width: w, alignment: .trailing).offset(y: -20)
                }
            }
            .frame(height: n > 0 ? 106 : 88)
            if n > 0 {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(Array(chs.enumerated()), id: \.offset) { k, c in
                        ChapterCard(c: c, k: k, now: k == n - 1, d: d, color: color) { onPick(k) }
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.top, 20)
    }
}

private struct ChapterCard: View {
    let c: J
    let k: Int
    let now: Bool
    let d: J
    let color: Color
    let onPick: () -> Void
    @State private var hover = false

    var body: some View {
        let turn = c["turn"].str.isEmpty ? nil : d["items"].arr.first { $0.id == c["turn"].str }
        Button(action: onPick) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Text("\(k + 1)").font(.system(size: 10.5, weight: .bold)).foregroundStyle(Color(hex: 0x0b0b12))
                        .frame(width: 18, height: 18).background(color.opacity(now ? 1 : 0.8), in: Circle())
                    Text(rangeText(c["from"].str, c["to"].str)).font(.system(size: 11.5)).foregroundStyle(Color.mut).lineLimit(1)
                    Spacer(minLength: 0)
                    if now {
                        Text("Now").font(.system(size: 11.5, weight: .semibold)).foregroundStyle(color)
                            .padding(.horizontal, 6).padding(.vertical, 1).background(color.opacity(0.12), in: Capsule())
                    }
                }
                Text(c["title"].str).font(.system(size: 14.5, weight: .semibold)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                if !c["result"].str.isEmpty {
                    Text(youText(c["result"].str)).font(.system(size: 12.5)).foregroundStyle(Color.soft).lineLimit(3).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                if let turn {
                    HStack(spacing: 6) {
                        RoundedRectangle(cornerRadius: 1).fill(Color(hex: 0xd9d4ff).opacity(0.8)).frame(width: 6, height: 6).rotationEffect(.degrees(45))
                        Text(youText(turn["title"].str)).lineLimit(1)
                    }
                    .font(.system(size: 11.5)).foregroundStyle(Color.mut).padding(.top, 2)
                    .help(turn["quote"].s.map { "“\($0)”" } ?? turn["title"].str)
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 12).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(now ? color.opacity(0.07) : Color.white.opacity(hover ? 0.045 : 0.02), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(now ? color.opacity(0.4) : Color.line, lineWidth: 1))
            .shadow(color: now ? color.opacity(0.3) : .clear, radius: 12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
    }
}

struct ChapterList: View {
    let d: J
    let color: Color
    let focus: Int?

    var body: some View {
        let chs = d["recap"]["recap"]["chapters"].arr
        let away = Set(d["recap"]["recap"]["elsewhere"].arr.map { $0["id"].str })
        let items = d["items"].arr.filter { !away.contains($0.id) }
        if chs.isEmpty {
            Text("The story comes from the recap. Write one above to see the chapters.").font(.system(size: 13.5)).foregroundStyle(Color.mut)
        } else {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(chs.enumerated()), id: \.offset) { k, c in
                    let mine = items.filter { chapterIndex(chs, dateOf($0)) == k }
                    let built = mine.filter { $0["type"].str == "step" && Story.isDone($0["state"].str) }
                    let decided = mine.filter { $0["type"].str == "decision" && $0["state"].str == "settled" && $0.id != c["turn"].str }
                    let prs = d["prs"].arr.filter { $0["state"].str == "MERGED" && chapterIndex(chs, String(($0["merged_on"].s.flatMap { $0.isEmpty ? nil : $0 } ?? $0["ts"].str).prefix(10))) == k }
                    let arts = d["artifacts"].arr.filter { !$0["title"].str.isEmpty && chapterIndex(chs, String($0["ts"].str.prefix(10))) == k }
                    let turn = c["turn"].str.isEmpty ? nil : d["items"].arr.first { $0.id == c["turn"].str }
                    HStack(alignment: .top, spacing: 16) {
                        Text("\(k + 1)").font(.system(size: 15, weight: .bold)).foregroundStyle(Color(hex: 0x0b0b12))
                            .frame(width: 40, height: 40).background(color, in: Circle())
                            .shadow(color: focus == k ? color : .clear, radius: 10)
                            .frame(maxHeight: .infinity, alignment: .top)
                            .background(alignment: .top) {
                                if k < chs.count - 1 { Rectangle().fill(color.opacity(0.25)).frame(width: 1).padding(.top, 44) }
                            }
                        VStack(alignment: .leading, spacing: 12) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(rangeText(c["from"].str, c["to"].str) + (k == chs.count - 1 ? ", now" : "")).font(.system(size: 12.5)).foregroundStyle(Color.mut)
                                Text(c["title"].str).font(.system(size: 19, weight: .semibold))
                                if !c["result"].str.isEmpty { Text(youText(c["result"].str)).font(.system(size: 15)).foregroundStyle(Color.soft) }
                            }
                            if let turn {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("The decision that set its direction, \(dayFmt(dateOf(turn)))").font(.system(size: 11.5, weight: .medium)).foregroundStyle(Color.mut)
                                    Text(youText(turn["title"].str)).font(.system(size: 13.5, weight: .medium))
                                    if let q = turn["quote"].s, !q.isEmpty {
                                        Text("“\(q.count > 180 ? String(q.prefix(180)) + "…" : q)”").font(.system(size: 12.5)).italic().foregroundStyle(Color.mut)
                                            .padding(.leading, 10).overlay(alignment: .leading) { Rectangle().fill(Color.line2).frame(width: 2) }
                                    }
                                }
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.horizontal, 16).padding(.vertical, 12).frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color.white.opacity(0.03), in: RoundedRectangle(cornerRadius: 12))
                                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.line, lineWidth: 1))
                            }
                            HStack(alignment: .top, spacing: 32) {
                                if !built.isEmpty { group("Built", built, diamond: false) }
                                if !decided.isEmpty { group("Decided", decided, diamond: true) }
                            }
                            if !prs.isEmpty || !arts.isEmpty {
                                FlowChips(prs: Array(prs.prefix(8)), arts: Array(arts.prefix(6)))
                            }
                        }
                        .padding(.top, 4).padding(.bottom, 30)
                    }
                    .id("chapter-\(k)")
                }
            }
        }
    }

    private func group(_ label: String, _ list: [J], diamond: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.system(size: 11.5, weight: .medium)).foregroundStyle(Color.mut)
            ForEach(Array(list.prefix(6)), id: \.id) { i in
                HStack(alignment: .firstTextBaseline, spacing: 9) {
                    if diamond {
                        RoundedRectangle(cornerRadius: 1).fill(Color(hex: 0xd9d4ff).opacity(0.7)).frame(width: 6, height: 6).rotationEffect(.degrees(45))
                    } else {
                        Circle().fill(color).frame(width: 7, height: 7)
                    }
                    Text(youText(i["title"].str)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                }
                .font(.system(size: 13.5)).foregroundStyle(Color.soft)
            }
            if list.count > 6 { Text("and \(list.count - 6) more").font(.system(size: 11.5)).foregroundStyle(Color.mut) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct FlowChips: View {
    let prs: [J]
    let arts: [J]
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 6, alignment: .leading)], alignment: .leading, spacing: 6) {
            ForEach(prs, id: \.["url"].str) { p in chip("arrow.triangle.merge", Color.accent, p["title"].s.flatMap { $0.isEmpty ? nil : $0 } ?? "#\(p["number"].int)", p["url"].str) }
            ForEach(arts, id: \.["id"].str) { a in chip("doc.text", BRAND_HI, a["title"].str, a["url"].str) }
        }
    }

    private func chip(_ icon: String, _ tint: Color, _ title: String, _ url: String) -> some View {
        Button { if let u = URL(string: url) { NSWorkspace.shared.open(u) } } label: {
            HStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 11)).foregroundStyle(tint)
                Text(title).lineLimit(1)
            }
            .font(.system(size: 11.5)).foregroundStyle(Color.soft).padding(.horizontal, 10).padding(.vertical, 5)
            .background(Color.white.opacity(0.05), in: Capsule())
        }
        .buttonStyle(.plain)
    }
}
