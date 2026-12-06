import SwiftUI

private let AMBER = Color(hex: 0xfbbf24)
private let CHANGE_KINDS = ["decided", "finished", "answered", "session", "commit"]
private let CHANGE_LABEL = ["decided": "Decided", "finished": "Finished", "answered": "Answered", "session": "Session", "commit": "Commit"]
private let CHANGE_COLOR: [String: Color] = ["decided": Color(hex: 0x93c5fd), "finished": Color(hex: 0x6ee7b7), "answered": Color(hex: 0xfcd34d), "session": Color(hex: 0xc4b5fd), "commit": Color(hex: 0xa1a1aa)]
private let CORR_NAME = ["misread": "misread you", "unchecked": "didn’t check", "off_target": "off target", "overreach": "did too much", "too_much": "too long", "unresearched": "didn’t research"]

private func rank(_ k: String) -> Int { CHANGE_KINDS.firstIndex(of: k) ?? CHANGE_KINDS.count }

private func localDay(_ d: Date = .now) -> String {
    let f = DateFormatter()
    f.dateFormat = "yyyy-MM-dd"
    return f.string(from: d)
}

private func day(_ s: String) -> Date? {
    let f = DateFormatter()
    f.dateFormat = "yyyy-MM-dd"
    return f.date(from: String(s.prefix(10)))
}

private func lastVisit() -> String {
    let d = UserDefaults.standard
    let today = localDay()
    let seen = d.string(forKey: "homeVisitDay") ?? ""
    let prev = !seen.isEmpty && seen < today ? seen : d.string(forKey: "homeVisitPrev") ?? ""
    d.set(today, forKey: "homeVisitDay")
    d.set(prev, forKey: "homeVisitPrev")
    return prev
}

private func sinceLabel(_ since: String, _ today: String) -> String {
    guard since < today, let a = day(since), let b = day(today) else { return "Today" }
    let days = Calendar.current.dateComponents([.day], from: a, to: b).day ?? 0
    if days == 1 { return "Since yesterday" }
    if days < 7 { return "Since \(a.formatted(Date.FormatStyle(locale: Locale(identifier: "en_GB")).weekday(.wide)))" }
    return "Since \(dayFmt(since))"
}

struct HomeView: View {
    @EnvironmentObject var store: Store
    @State private var prev = lastVisit()
    @State private var data: J?
    @State private var ask = "moved"

    private var since: String { prev.isEmpty ? localDay(.now.addingTimeInterval(-3 * 86400)) : prev }

    var body: some View {
        ScrollViewReader { proxy in
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                if let data {
                    let top = homeMovers(data, since)
                    let focus = ask == "decided" ? top.first : nil
                    VStack(alignment: .leading, spacing: 24) {
                        HomeHeadline(data: data, since: since, note: subline, ask: ask)
                        AsksRow(asks: [
                            GuideAsk(id: "moved", label: "What moved most?", active: ask == "moved") { ask = "moved" },
                            GuideAsk(id: "waiting", label: "What waits on me?\(waitCount > 0 ? " \(waitCount)" : "")", active: ask == "waiting") {
                                ask = "waiting"; withAnimation(.easeOut(duration: 0.35)) { proxy.scrollTo("needs", anchor: .top) }
                            },
                        ] + (top.first.map { t in [GuideAsk(id: "decided", label: "What did \(t) decide?", active: ask == "decided") { ask = "decided" }] } ?? []))
                        VStack(alignment: .leading, spacing: 12) {
                            HomeTimeline(data: data, since: since, focus: focus, labels: labels(data, top: top, focus: focus))
                            HStack(spacing: 18) {
                                ForEach(["decided", "finished", "session"], id: \.self) { k in
                                    HStack(spacing: 7) { KindMark(kind: k).frame(width: 10); Text(k == "session" ? "Worked on" : CHANGE_LABEL[k] ?? k) }
                                }
                                Spacer()
                                Button {
                                    if let focus { store.graphMode = "lanes"; store.graphThread = focus } else { store.graphMode = "tracks" }
                                    store.go(.graph)
                                } label: { Text(focus.map { "Every \($0) decision →" } ?? "Any day in Tracks →").foregroundStyle(Color.soft) }.buttonStyle(.plain)
                            }
                            .font(.system(size: 12.5)).foregroundStyle(Color.mut).padding(.leading, 18)
                        }
                    }
                    .padding(.top, 16)
                }

                NeedsYou { Task { await load() } }.id("needs")

                if let data {
                    let recent = data["changes"].arr.filter { $0["d"].str >= since && ["decided", "finished", "answered"].contains($0["kind"].str) }
                    if !recent.isEmpty {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("What moved").font(.system(size: 22, weight: .bold)).tracking(-0.5)
                            Moved(rows: recent)
                        }
                    }
                }
            }
            .padding(.horizontal, 36).padding(.top, 28).padding(.bottom, 48)
            .frame(maxWidth: 1120)
            .frame(maxWidth: .infinity)
        }
        .task(id: store.tick) { await load() }
        }
    }

    private var waitCount: Int {
        (store.today?["looks"].arr.count ?? 0) + (store.today?["waiting"].arr.count ?? 0) + min(store.today?["stale"].arr.count ?? 0, 4)
    }

    private func labels(_ data: J, top: [String], focus: String?) -> [J] {
        if ask == "waiting" { return [] }
        if let focus {
            var seen = Set<String>()
            return homeDecided(data, since, focus).filter { seen.insert($0["d"].str).inserted }.prefix(3).map { $0 }
        }
        return top.prefix(2).compactMap { homeDecided(data, since, $0).first }
    }

    private var subline: String {
        guard let d = day(prev) else { return "" }
        let n = Calendar.current.dateComponents([.day], from: d, to: .now).day ?? 0
        return n <= 1 ? "You were here yesterday." : "\(n) days since your last visit."
    }

    private func load() async {
        let from = localDay(.now.addingTimeInterval(-Double(TIMELINE_DAYS - 1) * 86400))
        data = try? await API.get("/api/home?since=\(from)")
    }
}

struct HomePanel<Aside: View, Content: View>: View {
    let title: AnyView
    @ViewBuilder let aside: Aside
    @ViewBuilder let content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                title.font(.system(size: 13, weight: .semibold))
                Spacer(minLength: 8)
                aside.font(.system(size: 12.5)).foregroundStyle(Color.mut)
            }
            .padding(.horizontal, 16).frame(height: 42)
            Rectangle().fill(Color.line).frame(height: 1)
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .panel()
    }
}

struct KindMark: View {
    let kind: String
    var body: some View {
        switch kind {
        case "decided", "decision": RoundedRectangle(cornerRadius: 1.5).fill(Color(hex: 0x93c5fd)).frame(width: 7, height: 7).rotationEffect(.degrees(45))
        case "finished", "step": Circle().strokeBorder(Color(hex: 0x6ee7b7), lineWidth: 1.8).frame(width: 9, height: 9)
        case "answered", "question": Circle().strokeBorder(Color(hex: 0xfcd34d), lineWidth: 1.8).frame(width: 9, height: 9)
        case "session": RoundedRectangle(cornerRadius: 2).fill(Color(hex: 0xc4b5fd)).frame(width: 7, height: 7)
        default: Circle().fill(Color(hex: 0x71717a)).frame(width: 5, height: 5)
        }
    }
}

private struct NeedsYou: View {
    @EnvironmentObject var store: Store
    let done: () -> Void

    var body: some View {
        let today = store.today
        let allLooks = today?["looks"].arr ?? []
        let allAsks = today?["waiting"].arr ?? []
        let allQuiet = today?["stale"].arr ?? []
        let asks = Array(allAsks.prefix(3))
        let looks = Array(allLooks.prefix(3))
        let quiet = Array(allQuiet.prefix(4))
        let rest = allLooks.count + allAsks.count + allQuiet.count - looks.count - asks.count - quiet.count
        if today != nil {
            HomePanel(title: AnyView(HStack(spacing: 8) { Circle().fill(AMBER).frame(width: 6, height: 6); Text("Needs you") })) {
                Text(rest > 0 ? "\(rest) more on their projects" : "only what you can answer")
            } content: {
                if looks.isEmpty && asks.isEmpty && quiet.isEmpty {
                    Text("Nothing waits on you.").font(.system(size: 13.5)).foregroundStyle(Color.mut).padding(16)
                }
                ForEach(Array(asks.enumerated()), id: \.offset) { n, i in
                    row(first: n == 0, icon: AnyView(Image(systemName: "questionmark.circle").font(.system(size: 13)).foregroundStyle(AMBER)),
                        label: "Asks you", title: i["title"].str, thread: i["thread"].str) {
                        Button("Answer") { store.go(.thread(i["thread"].str)) }.buttonStyle(BtnStyle(small: true))
                    }
                }
                ForEach(Array(looks.enumerated()), id: \.offset) { n, i in
                    row(first: asks.isEmpty && n == 0, icon: AnyView(Image(systemName: "checkmark.circle").font(.system(size: 13)).foregroundStyle(AMBER)),
                        label: "Looks done", title: i["title"].str, thread: i["thread"].str) {
                        Button { run("/api/tick", i) } label: { HStack(spacing: 4) { Image(systemName: "checkmark").font(.system(size: 10, weight: .semibold)); Text("Done") } }
                            .buttonStyle(BtnStyle(kind: .ok, small: true))
                        Button("Not yet") { run("/api/notyet", i) }.buttonStyle(BtnStyle(small: true))
                    }
                }
                ForEach(Array(quiet.enumerated()), id: \.offset) { n, s in
                    let age = max(0, Calendar.current.dateComponents([.day], from: day(s["since"].str) ?? .now, to: .now).day ?? 0)
                    row(first: asks.isEmpty && looks.isEmpty && n == 0, icon: AnyView(Image(systemName: "hourglass").font(.system(size: 12)).foregroundStyle(AMBER)),
                        label: "Open \(age) days", title: s["title"].str, thread: s["thread"].str, age: age) {
                        Button("Keep") { run("/api/keep", s) }.buttonStyle(BtnStyle(small: true)).help("Still wanted; hide it here for 30 days")
                        Button("Park") { run("/api/review", s, ["accept": false, "park": true, "reason": "parked from Home"]) }
                            .buttonStyle(BtnStyle(small: true)).help("Not valid now; kept on file, out of the way")
                    }
                }
            }
        }
    }

    private func row<A: View>(first: Bool, icon: AnyView, label: String, title: String, thread: String, age: Int? = nil, @ViewBuilder actions: () -> A) -> some View {
        VStack(spacing: 0) {
            if !first { Rectangle().fill(Color.line).frame(height: 1) }
            HStack(spacing: 12) {
                icon.frame(width: 16)
                Text(label).font(.system(size: 12.5)).foregroundStyle(Color.mut).lineLimit(1).frame(width: 118, alignment: .leading)
                Button { store.go(.thread(thread)) } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(title).font(.system(size: 13.5)).foregroundStyle(Color.ink).lineLimit(1).truncationMode(.tail)
                        if let age {
                            let hue = store.hue(thread)
                            GeometryReader { g in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(Color.white.opacity(0.05))
                                    Capsule().fill(LinearGradient(colors: [hue.opacity(0.35), hue], startPoint: .leading, endPoint: .trailing))
                                        .frame(width: g.size.width * CGFloat(min(1, max(0.08, Double(age) / 60))))
                                        .shadow(color: hue.opacity(0.6), radius: 4)
                                }
                            }
                            .frame(maxWidth: 220).frame(height: 4)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                }
                .buttonStyle(.plain).help(title)
                Button { store.go(.thread(thread)) } label: {
                    HStack(spacing: 6) { Dot(color: store.hue(thread)); Text(thread).lineLimit(1) }
                        .font(.system(size: 12.5)).foregroundStyle(Color.mut).fixedSize()
                }
                .buttonStyle(.plain)
                HStack(spacing: 6) { actions() }.fixedSize().frame(minWidth: 150, alignment: .trailing)
            }
            .padding(.horizontal, 16).frame(minHeight: 46)
        }
    }

    private func run(_ path: String, _ i: J, _ extra: [String: Any] = [:]) {
        Task {
            _ = try? await API.post(path, extra.merging(["id": i.id]) { a, _ in a })
            store.changed()
            done()
        }
    }
}

private let TIMELINE_DAYS = 14

@MainActor private func openChange(_ store: Store, _ c: J) {
    let src = c["source_id"].int
    if src > 0 {
        let chunk = c["chunk_id"].int
        store.go(.source(src, chunk: chunk > 0 ? chunk : nil))
    } else {
        store.go(.thread(c["thread"].str))
    }
}

private func homeMovers(_ data: J, _ since: String) -> [String] {
    var score: [String: Int] = [:]
    for c in data["changes"].arr where c["d"].str >= since {
        score[c["thread"].str, default: 0] += ["decided", "finished"].contains(c["kind"].str) ? 3 : 1
    }
    return score.sorted { $0.value > $1.value || ($0.value == $1.value && $0.key < $1.key) }.map(\.key)
}

private func homeDecided(_ data: J, _ since: String, _ t: String) -> [J] {
    data["changes"].arr.filter { $0["thread"].str == t && $0["kind"].str == "decided" && $0["d"].str >= since }.sorted { $0["d"].str > $1["d"].str }
}

private struct HomeHeadline: View {
    @EnvironmentObject var store: Store
    let data: J
    let since: String
    let note: String
    let ask: String

    var body: some View {
        let top = Array(homeMovers(data, since).prefix(2))
        let looks = store.today?["looks"].arr.count ?? 0, asks = store.today?["waiting"].arr.count ?? 0, quiet = min(store.today?["stale"].arr.count ?? 0, 4)
        let waiting = looks + asks + quiet
        let dec = top.first.map { homeDecided(data, since, $0) } ?? []
        let when = sinceLabel(since, data["today"].str)
        let grad = LinearGradient(colors: [Color(hex: 0xf4f2ff), BRAND_HI, BRAND], startPoint: .leading, endPoint: .trailing)
        return VStack(alignment: .leading, spacing: 12) {
            Text(Date.now.formatted(Date.FormatStyle(locale: Locale(identifier: "en_GB")).weekday(.wide).day().month(.wide)))
                .font(.system(size: 12, weight: .semibold)).foregroundStyle(BRAND_HI)
            VStack(alignment: .leading, spacing: 0) {
                if ask == "waiting" {
                    Text(waiting == 0 ? "Nothing waits on you." : "\(waiting) \(waiting == 1 ? "thing waits" : "things wait")").foregroundStyle(grad)
                    if waiting > 0 { Text("on you.") }
                } else if ask == "decided", let t = top.first {
                    HStack(spacing: 0) { name(t); Text(" decided") }
                    Text("\(dec.count) \(dec.count == 1 ? "thing" : "things") \(when.replacingOccurrences(of: "Since", with: "since")).").foregroundStyle(grad)
                } else if top.isEmpty {
                    Text("A quiet stretch.").foregroundStyle(grad)
                } else {
                    Text("\(when),").foregroundStyle(grad)
                    HStack(spacing: 0) {
                        name(top[0])
                        if top.count > 1 { Text(" and "); name(top[1]) }
                        Text(" moved most.")
                    }
                }
            }
            .font(.system(size: 46, weight: .bold)).tracking(-1.6).lineLimit(1).minimumScaleFactor(0.6)
            Text(subText(waiting: (looks, asks, quiet), dec: dec))
                .font(.system(size: 15)).foregroundStyle(Color.soft).fixedSize(horizontal: false, vertical: true)
        }
    }

    private func subText(waiting w: (Int, Int, Int), dec: [J]) -> String {
        switch ask {
        case "waiting":
            let parts = [w.1 > 0 ? "\(w.1) question\(w.1 > 1 ? "s" : "") only you can answer" : nil,
                         w.0 > 0 ? "\(w.0) built step\(w.0 > 1 ? "s" : "") to check" : nil,
                         w.2 > 0 ? "\(w.2) step\(w.2 > 1 ? "s" : "") gone quiet" : nil].compactMap { $0 }
            return parts.isEmpty ? "Every step is either done or still moving." : parts.joined(separator: ", ") + ". Each has its action below."
        case "decided":
            return dec.first.map { "Latest: \($0["title"].str). Each decision is labelled on its lane." } ?? "No decisions on this project in that stretch."
        default:
            return "\(note.isEmpty ? "" : note + " ")The newest decision on each busy lane is labelled where it sits."
        }
    }

    private func name(_ t: String) -> some View {
        let hue = store.hue(t)
        return Button { store.go(.thread(t)) } label: { Text(t).foregroundStyle(hue).shadow(color: hue.opacity(0.45), radius: 14) }.buttonStyle(.plain)
    }
}

private struct HomeTimeline: View {
    @EnvironmentObject var store: Store
    let data: J
    let since: String
    let focus: String?
    let labels: [J]

    var body: some View {
        let changes = data["changes"].arr
        let end = day(data["today"].str) ?? .now
        let days = (0..<TIMELINE_DAYS).map { localDay(end.addingTimeInterval(-Double(TIMELINE_DAYS - 1 - $0) * 86400)) }
        var lanes: [String] = []
        for c in changes where !lanes.contains(c["thread"].str) { lanes.append(c["thread"].str) }
        let moving = store.moving.map { $0["name"].str }
        let order = lanes.sorted { (moving.firstIndex(of: $0) ?? 99) < (moving.firstIndex(of: $1) ?? 99) }
        let shown = Array(order.prefix(8))
        var cell: [String: [J]] = [:]
        for c in changes { cell["\(c["thread"].str)|\(c["d"].str)", default: []].append(c) }
        let LW: CGFloat = 156, RH: CGFloat = 40, TOP: CGFloat = 34
        let H = TOP + CGFloat(shown.count) * RH + 6
        let band = days.firstIndex { $0 >= since }
        return VStack(alignment: .leading, spacing: 4) {
            GeometryReader { geo in
                let cw = (geo.size.width - LW - 8) / CGFloat(TIMELINE_DAYS)
                let x = { (i: Int) in LW + (CGFloat(i) + 0.5) * cw }
                ZStack(alignment: .topLeading) {
                    if let band {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .fill(LinearGradient(colors: [BRAND.opacity(0.22), BRAND.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                            .frame(width: CGFloat(TIMELINE_DAYS - band) * cw + 4, height: H)
                            .offset(x: LW + CGFloat(band) * cw, y: 0)
                        Path { p in p.move(to: CGPoint(x: LW + CGFloat(band) * cw, y: 0)); p.addLine(to: CGPoint(x: LW + CGFloat(band) * cw, y: H)) }
                            .stroke(BRAND_HI.opacity(0.5), style: StrokeStyle(lineWidth: 1, dash: [2, 4]))
                        Text(sinceLabel(since, data["today"].str)).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(Color(hex: 0xd9d3ff))
                            .offset(x: LW + CGFloat(band) * cw + 10, y: 8)
                    }
                    ForEach(Array(days.enumerated()), id: \.offset) { i, d in
                        if i % 2 == 0 && (band == nil || i < band! - 2) {
                            Text(dayFmt(d)).font(.system(size: 10.5)).foregroundStyle(Color(hex: 0x6f6e86)).fixedSize()
                                .position(x: x(i), y: 14)
                        }
                    }
                    ForEach(Array(shown.enumerated()), id: \.offset) { li, t in
                        let y = TOP + CGFloat(li) * RH + RH / 2
                        let hue = store.hue(t)
                        let active = days.indices.filter { cell["\(t)|\(days[$0])"] != nil }
                        Group {
                        Button { store.go(.thread(t)) } label: {
                            HStack(spacing: 9) { Circle().fill(hue).frame(width: 8, height: 8).shadow(color: hue, radius: 4); Text(t).font(.system(size: 13, weight: .medium)).foregroundStyle(Color(hex: 0xe4e2f0)).lineLimit(1) }
                                .frame(width: LW - 6, height: RH, alignment: .leading).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .position(x: (LW - 6) / 2, y: y)
                        Rectangle().fill(Color.white.opacity(0.045)).frame(width: geo.size.width - LW - 8, height: 1).offset(x: LW, y: y)
                        if let f = active.first, let l = active.last, l > f {
                            Capsule().fill(LinearGradient(colors: [hue.opacity(0.15), hue.opacity(0.9)], startPoint: .leading, endPoint: .trailing))
                                .frame(width: x(l) - x(f), height: 2.2).offset(x: x(f), y: y - 1.1)
                                .shadow(color: hue.opacity(0.7), radius: 4)
                        }
                        ForEach(active, id: \.self) { i in
                            let rows = cell["\(t)|\(days[i])"] ?? []
                            let busy = rows.filter { ["session", "commit"].contains($0["kind"].str) }.count
                            let decided = rows.contains { $0["kind"].str == "decided" }
                            let finished = rows.contains { ["finished", "answered"].contains($0["kind"].str) }
                            Button { openChange(store, rows.first { ["decided", "finished"].contains($0["kind"].str) } ?? rows[0]) } label: {
                                ZStack {
                                    Color.clear
                                    if busy > 0 {
                                        let r = min(13, 6 + CGFloat(busy) * 2.2)
                                        if days[i] >= since { Circle().fill(hue.opacity(0.28)).frame(width: r * 2.4, height: r * 2.4).blur(radius: 6) }
                                        Circle().fill(RadialGradient(colors: [.white.opacity(0.85), hue], center: UnitPoint(x: 0.35, y: 0.35), startRadius: 0, endRadius: r * 0.55))
                                            .frame(width: r, height: r).shadow(color: hue, radius: 5)
                                    }
                                    if decided {
                                        RoundedRectangle(cornerRadius: 1.8).fill(Color(hex: 0xa5c8ff)).frame(width: 9, height: 9).rotationEffect(.degrees(45))
                                            .shadow(color: Color(hex: 0xa5c8ff), radius: 4).offset(y: -13)
                                    }
                                    if finished {
                                        Circle().fill(Color.bg).frame(width: 10, height: 10).overlay(Circle().strokeBorder(Color(hex: 0x7ff0c4), lineWidth: 2.2))
                                            .shadow(color: Color(hex: 0x7ff0c4), radius: 4).offset(y: 13)
                                    }
                                }
                                .frame(width: cw, height: RH).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .help("\(dayFmt(days[i]))\n" + rows.prefix(6).map { "\(CHANGE_LABEL[$0["kind"].str] ?? ""): \($0["title"].str)" }.joined(separator: "\n"))
                            .position(x: x(i), y: y)
                        }
                        ForEach(labels.filter { $0["thread"].str == t }, id: \.["d"].str) { l in
                            if let i = days.firstIndex(of: l["d"].str) {
                                let cx = x(i), lr = cx - LW - 14, rr = geo.size.width - cx - 14, left = lr >= rr
                                let room = min(340, max(60, left ? lr : rr))
                                Text(l["title"].str).font(.system(size: 12, weight: .semibold)).foregroundStyle(.white).lineLimit(1).truncationMode(.tail)
                                    .padding(.horizontal, 8).frame(height: 22)
                                    .background(Color(hex: 0x15131f).opacity(0.94), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(hue.opacity(0.8), lineWidth: 1))
                                    .frame(width: room, alignment: left ? .trailing : .leading)
                                    .position(x: left ? cx - 14 - room / 2 : cx + 14 + room / 2, y: y - 13)
                                    .allowsHitTesting(false)
                            }
                        }
                        }
                        .opacity(focus == nil || focus == t ? 1 : 0.3)
                    }
                }
            }
            .frame(height: H)
            if order.count > shown.count {
                Text("\(order.count - shown.count) quieter projects not shown").font(.system(size: 12.5)).foregroundStyle(Color.mut)
            }
        }
    }
}

private struct Moved: View {
    @EnvironmentObject var store: Store
    let rows: [J]

    var body: some View {
        var groups: [(String, [J])] = []
        for c in rows {
            if let i = groups.firstIndex(where: { $0.0 == c["thread"].str }) { groups[i].1.append(c) } else { groups.append((c["thread"].str, [c])) }
        }
        return LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 12, alignment: .top)], spacing: 12) {
            ForEach(Array(groups.prefix(6).enumerated()), id: \.offset) { _, g in
                let top = Array(g.1.sorted { rank($0["kind"].str) != rank($1["kind"].str) ? rank($0["kind"].str) < rank($1["kind"].str) : $0["d"].str > $1["d"].str }.prefix(3))
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Circle().fill(store.hue(g.0)).frame(width: 10, height: 10).shadow(color: store.hue(g.0), radius: 6)
                        Button { store.go(.thread(g.0)) } label: { Text(g.0).font(.system(size: 15, weight: .semibold)).foregroundStyle(Color.ink) }.buttonStyle(.plain)
                        Spacer()
                        if g.1.count > 3 {
                            Button { store.go(.thread(g.0)) } label: { Text("\(g.1.count - 3) more").font(.system(size: 12.5)).foregroundStyle(Color.mut) }.buttonStyle(.plain)
                        }
                    }
                    ForEach(Array(top.enumerated()), id: \.offset) { _, c in
                        Button { openChange(store, c) } label: {
                            HStack(alignment: .firstTextBaseline, spacing: 10) {
                                KindMark(kind: c["kind"].str).frame(width: 12)
                                Text(c["title"].str).font(.system(size: 13.5)).foregroundStyle(Color.soft)
                                    .multilineTextAlignment(.leading).fixedSize(horizontal: false, vertical: true)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(20)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .panel()
                .background { RadialGradient(colors: [store.hue(g.0).opacity(0.22), .clear], center: .topLeading, startRadius: 0, endRadius: 240).clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous)).allowsHitTesting(false) }
                .overlay(alignment: .top) { LinearGradient(colors: [.clear, store.hue(g.0), .clear], startPoint: .leading, endPoint: .trailing).frame(height: 1).padding(.horizontal, 24) }
                .modifier(HoverLift())
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
    }
}

