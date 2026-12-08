import SwiftUI

private struct TrackLane {
    let name: String
    var ses: [String: [J]] = [:]
    var dec: [String: [J]] = [:]
    var last = ""
}

private let TRACK_H: CGFloat = 52
private let RULER_H: CGFloat = 30
private let SHOWN = 8

private func isoDay(_ d: Date) -> String {
    var c = Calendar(identifier: .gregorian)
    c.timeZone = TimeZone(identifier: "UTC")!
    let p = c.dateComponents([.year, .month, .day], from: d)
    return String(format: "%04d-%02d-%02d", p.year!, p.month!, p.day!)
}

private func longDay(_ d: String) -> String {
    let f = DateFormatter()
    f.locale = Locale(identifier: "en_GB")
    f.dateFormat = "yyyy-MM-dd"
    f.timeZone = TimeZone(identifier: "UTC")
    guard let x = f.date(from: d) else { return d }
    return x.formatted(Date.FormatStyle(locale: Locale(identifier: "en_GB"), timeZone: TimeZone(identifier: "UTC")!).weekday(.wide).day().month(.wide))
}

private func trailPath() -> String { "/api/trail?since=\(isoDay(Date.now.addingTimeInterval(-29 * 86400)))" }

struct TracksView: View {
    @EnvironmentObject var store: Store
    let tabs: AnyView
    @State private var data: J? = API.cached(trailPath())
    @State private var span = 14
    @State private var day: String?
    @State private var every = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 16) {
                    Text("Explore").font(.system(size: 22, weight: .semibold)).tracking(-0.3)
                    tabs
                    Spacer()
                    HStack(spacing: 2) {
                        ForEach([(7, "Week"), (14, "2 weeks"), (30, "Month")], id: \.0) { k, l in
                            Button { span = k } label: {
                                Text(l).font(.system(size: 12.5, weight: .medium)).padding(.horizontal, 11).frame(height: 26)
                                    .background(span == k ? Color.white.opacity(0.08) : .clear, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                                    .foregroundStyle(span == k ? Color.ink : Color.mut).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(2)
                    .background(Color.white.opacity(0.025), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.line, lineWidth: 1))
                }
                if let data { content(data) } else { Text("Loading").foregroundStyle(Color.mut) }
            }
            .padding(.horizontal, 32).padding(.top, 28).padding(.bottom, 28)
        }
        .task(id: store.tick) { if let d = try? await API.get(trailPath()) { data = d } }
    }

    @ViewBuilder private func content(_ data: J) -> some View {
        let today = isoDay(.now)
        let axis = (0..<span).map { isoDay(Date.now.addingTimeInterval(-Double(span - 1 - $0) * 86400)) }
        let from = axis[0]
        let all = lanes(data, from: from)
        let shown = every ? all : Array(all.prefix(SHOWN))
        let decDays = axis.filter { d in all.contains { $0.dec[d] != nil } }
        let cur = day.flatMap { axis.contains($0) ? $0 : nil } ?? decDays.last ?? today
        let ci = axis.firstIndex(of: cur) ?? axis.count - 1
        let decided = all.flatMap { l in (l.dec[cur] ?? []).map { (l.name, $0["title"].str) } }
        let sessions = all.flatMap { l in (l.ses[cur] ?? []).map { (l.name, $0) } }
        let peak = max(1, all.flatMap { $0.ses.values.map(\.count) }.max() ?? 1)
        let di = decDays.firstIndex(of: cur)
        let prev: String? = di.map { $0 > 0 ? decDays[$0 - 1] : nil } ?? decDays.last { $0 < cur }
        let next: String? = di.map { $0 + 1 < decDays.count ? decDays[$0 + 1] : nil } ?? decDays.first { $0 > cur }
        let busiest = decDays.max { a, b in all.reduce(0) { $0 + ($1.dec[a]?.count ?? 0) } < all.reduce(0) { $0 + ($1.dec[b]?.count ?? 0) } }
        let projects = decided.map(\.0).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
        let head = decided.isEmpty
            ? "\(longDay(cur)): \(sessions.isEmpty ? "nothing logged." : "\(sessions.count) sessions, nothing decided.")"
            : "\(longDay(cur)): \(decided.count) \(decided.count == 1 ? "decision" : "decisions") in \(projects.count > 2 ? "\(projects.count) projects" : projects.joined(separator: " and "))."
        let asks = steps(prev: prev, next: next, busiest: busiest == cur ? nil : busiest)

        GuideHeader(head: head, sub: decided.isEmpty ? nil : "Each decision that day is labelled on its track at the playhead.", asks: asks)
        timeline(shown, axis: axis, ci: ci, peak: peak)
        if all.count > SHOWN {
            Button(every ? "Show the \(SHOWN) most recent" : "Show all \(all.count) projects") { every.toggle() }.buttonStyle(BtnStyle(kind: .ghost))
        }
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) { Text("At the playhead").font(.system(size: 15, weight: .semibold)); Text(dayFmt(cur)).font(.system(size: 12.5)).foregroundStyle(Color.mut) }
            if decided.isEmpty && sessions.isEmpty { Text("Nothing logged that day.").font(.system(size: 13)).foregroundStyle(Color.mut) }
            ForEach(Array(decided.prefix(8).enumerated()), id: \.offset) { _, x in
                Button { store.graphMode = "lanes"; store.graphThread = x.0; store.go(.graph) } label: {
                    HStack(alignment: .top, spacing: 10) {
                        RoundedRectangle(cornerRadius: 1.5).fill(store.hue(x.0)).frame(width: 8, height: 8).rotationEffect(.degrees(45)).padding(.top, 5)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(x.1).font(.system(size: 13.5)).foregroundStyle(Color.ink).multilineTextAlignment(.leading)
                            Text(x.0).font(.system(size: 12)).foregroundStyle(Color.mut)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            if !sessions.isEmpty { Text("Sessions").font(.system(size: 12.5)).foregroundStyle(Color.mut).padding(.top, 4) }
            ForEach(Array(sessions.prefix(6).enumerated()), id: \.offset) { _, x in
                Button { store.go(.source(x.1["id"].int, chunk: nil)) } label: {
                    HStack(spacing: 10) {
                        RoundedRectangle(cornerRadius: 2).fill(store.hue(x.0).opacity(0.7)).frame(width: 10, height: 8)
                        Text(x.1["title"].str).font(.system(size: 13)).foregroundStyle(Color.soft).lineLimit(1)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(18).frame(maxWidth: .infinity, alignment: .leading).panel(radius: 16)
    }

    private func steps(prev: String?, next: String?, busiest: String?) -> [GuideAsk] {
        var asks: [GuideAsk] = []
        if let prev { asks.append(GuideAsk(id: "prev", label: "← Decisions on \(dayFmt(prev))") { day = prev }) }
        if let next { asks.append(GuideAsk(id: "next", label: "Decisions on \(dayFmt(next)) →") { day = next }) }
        if let busiest { asks.append(GuideAsk(id: "busy", label: "Busiest day: \(dayFmt(busiest))") { day = busiest }) }
        return asks
    }

    private func lanes(_ data: J, from: String) -> [TrackLane] {
        var per: [String: TrackLane] = [:]
        for s in data["sources"].arr where s["kind"].str == "session" && s["d"].str >= from {
            let t = s["thread"].str, d = s["d"].str
            per[t, default: TrackLane(name: t)].ses[d, default: []].append(s)
            if d > per[t]!.last { per[t]!.last = d }
        }
        for i in data["items"].arr where i["type"].str == "decision" && i["d"].str >= from {
            let t = i["thread"].str, d = i["d"].str
            per[t, default: TrackLane(name: t)].dec[d, default: []].append(i)
            if d > per[t]!.last { per[t]!.last = d }
        }
        return per.values.sorted { $0.last > $1.last }
    }

    private func timeline(_ lanes: [TrackLane], axis: [String], ci: Int, peak: Int) -> some View {
        let n = axis.count
        return HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 6) {
                    RoundedRectangle(cornerRadius: 2).fill(Color.soft.opacity(0.5)).frame(width: 10, height: 8); Text("sessions")
                    RoundedRectangle(cornerRadius: 1).fill(Color.soft).frame(width: 7, height: 7).rotationEffect(.degrees(45)).padding(.leading, 6); Text("decisions")
                }
                .font(.system(size: 11.5)).foregroundStyle(Color.mut).padding(.horizontal, 14).frame(height: RULER_H)
                ForEach(lanes, id: \.name) { l in
                    Button { store.go(.thread(l.name)) } label: {
                        HStack(spacing: 10) {
                            RoundedRectangle(cornerRadius: 3).fill(store.hue(l.name)).frame(width: 10, height: 10)
                            Text(l.name).font(.system(size: 13)).lineLimit(2)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 14).frame(height: TRACK_H).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .overlay(alignment: .top) { Rectangle().fill(Color.line).frame(height: 1) }
                }
            }
            .frame(width: 200)
            .overlay(alignment: .trailing) { Rectangle().fill(Color.line).frame(width: 1) }
            GeometryReader { geo in
                let cw = geo.size.width / CGFloat(n)
                let px = (CGFloat(ci) + 0.5) * cw
                ZStack(alignment: .topLeading) {
                    ForEach(Array(axis.enumerated()), id: \.offset) { i, d in
                        Rectangle().fill(i % 2 == 0 ? Color.white.opacity(0.02) : .clear).frame(width: cw).offset(x: CGFloat(i) * cw)
                        if i != ci && (n <= 14 || i % 3 == 0) {
                            Text(i == 0 || d.hasSuffix("-01") ? dayFmt(d) : String(Int(d.suffix(2)) ?? 0))
                                .font(.system(size: 11.5, design: .monospaced)).foregroundStyle(Color.mut).fixedSize()
                                .offset(x: CGFloat(i) * cw + 6, y: 8)
                        }
                    }
                    ForEach(Array(lanes.enumerated()), id: \.offset) { k, l in
                        let top = RULER_H + CGFloat(k) * TRACK_H, hue = store.hue(l.name)
                        Rectangle().fill(Color.line).frame(height: 1).offset(y: top)
                        ForEach(Array(axis.enumerated()), id: \.offset) { i, d in
                            let s = l.ses[d]?.count ?? 0, c = l.dec[d]?.count ?? 0
                            if s > 0 {
                                RoundedRectangle(cornerRadius: 3).fill(hue.opacity(0.55))
                                    .frame(width: max(cw - 8, 2), height: max(CGFloat(s) / CGFloat(peak) * 26, 3))
                                    .offset(x: CGFloat(i) * cw + 4, y: top + TRACK_H - 4 - max(CGFloat(s) / CGFloat(peak) * 26, 3))
                            }
                            if c > 0 {
                                let sz = min(5 + CGFloat(c) * 1.1, 12)
                                RoundedRectangle(cornerRadius: 1.5).fill(hue).frame(width: sz, height: sz).rotationEffect(.degrees(45))
                                    .shadow(color: i == ci ? hue : .clear, radius: 6)
                                    .position(x: (CGFloat(i) + 0.5) * cw, y: top + 12)
                            }
                        }
                        if let first = l.dec[axis[ci]]?.first {
                            let more = (l.dec[axis[ci]]?.count ?? 1) - 1
                            let right = CGFloat(ci) > CGFloat(n) * 0.55
                            let room = min(geo.size.width * 0.46, right ? px - 12 : geo.size.width - px - 12)
                            Text(first["title"].str + (more > 0 ? " +\(more)" : "")).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                                .padding(.horizontal, 8).frame(height: 22)
                                .background(Color(hex: 0x15131f).opacity(0.94), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(hue, lineWidth: 1))
                                .frame(width: max(room, 40), alignment: right ? .trailing : .leading)
                                .position(x: right ? px - 12 - max(room, 40) / 2 : px + 12 + max(room, 40) / 2, y: top + 14)
                                .allowsHitTesting(false)
                        }
                    }
                    Rectangle().fill(Color.ink).frame(width: 2).shadow(color: .white, radius: 5)
                        .frame(height: geo.size.height - RULER_H + 4).offset(x: px - 1, y: RULER_H - 4)
                    Text(dayFmt(axis[ci])).font(.system(size: 11, weight: .semibold, design: .monospaced)).foregroundStyle(Color(hex: 0x111114))
                        .padding(.horizontal, 6).padding(.vertical, 1).background(Color.ink, in: RoundedRectangle(cornerRadius: 4))
                        .fixedSize().position(x: min(max(px, 34), geo.size.width - 34), y: 15)
                }
                .contentShape(Rectangle())
                .onTapGesture { p in
                    let i = Int(p.x / cw)
                    if axis.indices.contains(i) { day = axis[i] }
                }
            }
            .frame(height: RULER_H + TRACK_H * CGFloat(lanes.count))
        }
        .panel(radius: 16)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}
