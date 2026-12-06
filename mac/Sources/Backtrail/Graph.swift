import SwiftUI

let KIND_COLOR: [String: Color] = [
    "project": .moving, "service": .purple, "tool": .open, "model": Color(hex: 0xf87171), "site": .accent, "topic": Color(hex: 0xf472b6),
]
private let CLAIM_STATUS: [String: (String, Color)] = [
    "active": ("kept", .accent), "proposed": ("suggested", .mut), "superseded": ("replaced", .open), "retracted": ("rejected", .dropped),
]
func shortName(_ s: String) -> String {
    s.replacingOccurrences(of: #" \(.*\)"#, with: "", options: .regularExpression)
}

final class GraphData {
    nonisolated(unsafe) static var shared: GraphData?

    let nodes: [J]
    let ids: [String]
    let index: [String: Int]
    let names: [String]
    let kinds: [String]
    let colors: [Color]
    let claims: [Int]
    let edges: [(a: Int, b: Int, w: CGFloat, topic: Bool)]
    let adj: [[(n: Int, w: Int)]]
    let ring: RingLayout
    let signature: String

    init(_ r: J) {
        let ns = r["nodes"].arr.filter { $0["claims"].int > 0 }
        nodes = ns
        ids = ns.map(\.id)
        index = Dictionary(uniqueKeysWithValues: ids.enumerated().map { ($1, $0) })
        names = ns.map { shortName($0["name"].str) }
        kinds = ns.map { $0["kind"].str }
        colors = kinds.map { KIND_COLOR[$0] ?? .mut }
        claims = ns.map { $0["claims"].int }
        var es: [(a: Int, b: Int, w: CGFloat, topic: Bool)] = []
        var adj = Array(repeating: [(n: Int, w: Int)](), count: ns.count)
        let kinds = self.kinds
        for e in r["edges"].arr {
            guard let a = index[e["a"].str], let b = index[e["b"].str] else { continue }
            let w = e["w"].int
            es.append((a, b, CGFloat(w), kinds[a] == "topic" || kinds[b] == "topic"))
            adj[a].append((b, w)); adj[b].append((a, w))
        }
        edges = es
        self.adj = adj.map { $0.sorted { $0.w > $1.w } }
        ring = ringLayout(ids: ids, names: ns.map { $0["name"].str }, kinds: kinds, claims: claims, adj: adj)
        signature = "\(ns.count)-\(es.count)-\(claims.reduce(0, +))"
    }

    func related(_ i: Int) -> [(n: Int, w: Int)] {
        let strong = adj[i].filter { $0.w >= 2 }
        let pool = strong.count >= 3 ? strong : adj[i]
        let me = Double(claims[i])
        func score(_ x: (n: Int, w: Int)) -> Double { Double(x.w) / (me * Double(max(claims[x.n], 1))).squareRoot() }
        return Array(pool.sorted { score($0) > score($1) }.prefix(10))
    }

    static func load() async -> GraphData? {
        guard let r = try? await API.get("/api/kg/graph") else { return shared }
        let fresh = await Task.detached { GraphData.quickSignature(r) }.value
        if let s = shared, s.signature == fresh { return s }
        let d = await Task.detached { GraphData(r) }.value
        shared = d
        return d
    }

    private static func quickSignature(_ r: J) -> String {
        let ns = r["nodes"].arr.filter { $0["claims"].int > 0 }
        let ids = Set(ns.map(\.id))
        let ec = r["edges"].arr.filter { ids.contains($0["a"].str) && ids.contains($0["b"].str) }.count
        return "\(ns.count)-\(ec)-\(ns.map { $0["claims"].int }.reduce(0, +))"
    }
}

struct MentionsGraph: View {
    let tabs: AnyView
    @EnvironmentObject var store: Store
    @State private var data: GraphData? = GraphData.shared
    @State private var sel = ""
    @State private var panelOpen = false
    @State private var panelTab = "claims"
    @State private var panelStatus = ""
    @State private var lineage: [J] = []

    var body: some View {
        GeometryReader { geo in
            let canvas = CGSize(width: geo.size.width - (panelOpen ? 400 : 0), height: geo.size.height - (sel.isEmpty ? 200 : 250))
            ZStack(alignment: .topLeading) {
                if let data {
                    MentionsMap(data: data, sel: $sel)
                        .frame(width: canvas.width, height: canvas.height)
                        .offset(y: sel.isEmpty ? 200 : 250)
                }

                header
                    .frame(maxWidth: min(760, canvas.width - 64), alignment: .leading)
                    .padding(.leading, 32).padding(.top, 28)

                if panelOpen {
                    ClaimsPanel(sel: $sel, tab: $panelTab, status: $panelStatus, data: data, close: { panelOpen = false })
                        .frame(width: 368)
                        .padding(16)
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
                } else {
                    Button { panelOpen = true } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "sidebar.right")
                            Text("Claims")
                        }
                    }
                        .buttonStyle(BtnStyle()).help("Show the claims panel")
                        .padding(20).frame(maxWidth: .infinity, alignment: .topTrailing)
                }
            }
        }
        .background(
            ZStack {
                Color.bg
                RadialGradient(colors: [Color.moving.opacity(0.08), .clear], center: UnitPoint(x: 0.62, y: 0.2), startRadius: 0, endRadius: 600)
                RadialGradient(colors: [Color.accent.opacity(0.06), .clear], center: UnitPoint(x: 0.2, y: 0.8), startRadius: 0, endRadius: 600)
            }
        )
        .task(id: store.tick) {
            if let d = await GraphData.load(), d !== data { data = d }
            if sel.isEmpty, let n = ProcessInfo.processInfo.environment["BACKTRAIL_ENTITY"], let d = data, let i = d.names.firstIndex(of: n) { sel = d.ids[i] }
        }
        .onChange(of: sel) { _, v in panelOpen = !v.isEmpty }
        .task { if let l = try? await API.get("/api/kg/lineage") { lineage = l.arr } }
        .background(Button("Deselect") { sel = "" }.keyboardShortcut(.escape, modifiers: []).opacity(0))
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 16) { Text("Explore").font(.system(size: 22, weight: .semibold)).tracking(-0.3).allowsHitTesting(false); tabs }
            if let data { guide(data).padding(16).panel(radius: 16) }
        }
    }

    private func guide(_ d: GraphData) -> some View {
        let ranked = d.ids.indices.sorted { d.claims[$0] > d.claims[$1] }
        if let i = d.index[sel] {
            let name = d.names[i]
            let near = d.adj[i].first
            let hasLineage = lineage.contains { $0["path"].str.components(separatedBy: " → ").contains(d.nodes[i]["name"].str) }
            var asks = [GuideAsk(id: "decided", label: "What did we decide about \(name)?", active: panelOpen && panelTab == "claims" && panelStatus == "active") {
                panelOpen = true; panelTab = "claims"; panelStatus = "active"
            }]
            if hasLineage { asks.append(GuideAsk(id: "lineage", label: "Where did \(name) come from?", active: panelOpen && panelTab == "lineage") { panelOpen = true; panelTab = "lineage" }) }
            if let near { asks.append(GuideAsk(id: "next", label: "Go to \(d.names[near.n])") { sel = d.ids[near.n] }) }
            asks.append(GuideAsk(id: "ring", label: "Back to every topic") { sel = "" })
            return GuideHeader(head: "\(name): \(d.claims[i]) claims\(near.map { ", linked most to \(d.names[$0.n])" } ?? "").", compact: true, asks: asks)
        }
        let top = ranked.prefix(3)
        let head = top.count >= 3
            ? "\(d.names[top[top.startIndex]]) is named most, in \(d.claims[top[top.startIndex]]) claims; \(d.names[top[top.startIndex + 1]]) and \(d.names[top[top.startIndex + 2]]) follow."
            : "No topics yet."
        return GuideHeader(head: head, compact: true, asks: top.map { i in GuideAsk(id: d.ids[i], label: "What links to \(d.names[i])?") { sel = d.ids[i] } })
    }

}

private struct ClaimsPanel: View {
    @EnvironmentObject var store: Store
    @Environment(\.openURL) private var openURL
    @Binding var sel: String
    @Binding var tab: String
    @Binding var status: String
    let data: GraphData?
    let close: () -> Void
    private var nodes: [J] { data?.nodes ?? [] }
    private var shownTab: String { tab }
    @State private var q = ""
    @State private var speaker = ""
    @State private var det: J?
    @State private var lineage: [J] = []
    @State private var shown = 8

    var body: some View {
        let cur = nodes.first { $0.id == sel }
        let byId = Dictionary(uniqueKeysWithValues: nodes.map { ($0.id, $0) })
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                if let cur {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(cur["name"].str).font(.system(size: 19, weight: .semibold)).lineLimit(1)
                            HStack(spacing: 6) {
                                Circle().fill(KIND_COLOR[cur["kind"].str] ?? .mut).frame(width: 7, height: 7)
                                Text(cur["kind"].str)
                                Text("\(cur["claims"].int) claims")
                            }
                            .font(.system(size: 12)).foregroundStyle(Color.mut)
                        }
                        Spacer()
                        Button { sel = "" } label: { Image(systemName: "xmark").font(.system(size: 11, weight: .semibold)) }
                            .buttonStyle(BtnStyle(kind: .ghost)).help("Deselect (Esc)")
                    }
                    let nbr = neighbours(cur.id)
                    if !nbr.isEmpty {
                        FlowLayout(spacing: 5) {
                            ForEach(nbr.prefix(10), id: \.0) { id, w in
                                Button { sel = id } label: {
                                    HStack(spacing: 4) {
                                        Circle().fill(KIND_COLOR[byId[id]?["kind"].str ?? ""] ?? .mut).frame(width: 6, height: 6)
                                        Text(shortName(byId[id]?["name"].str ?? id))
                                        Text("\(w)").foregroundStyle(Color.mut)
                                    }
                                    .font(.system(size: 11.5)).foregroundStyle(Color.soft)
                                    .padding(.horizontal, 8).frame(height: 24)
                                    .background(Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                                    .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Color.line2, lineWidth: 1))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
                HStack(spacing: 6) {
                    HStack(spacing: 4) {
                        tabButton("claims", "Claims", det.map { "\($0["total"].int)" })
                        tabButton("lineage", "Lineage", lineageFor(cur).isEmpty ? nil : "\(lineageFor(cur).count)")
                    }
                    .padding(4).background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                    Button(action: close) { Image(systemName: "sidebar.right") }.buttonStyle(BtnStyle(kind: .ghost)).help("Hide panel")
                }
            }
            .padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 12)
            Divider().overlay(Color.line)

            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    switch shownTab {
                    case "lineage": lineageList(cur)
                    default: claims(cur: cur)
                    }
                }
                .padding(.horizontal, 16).padding(.vertical, 12)
            }
        }
        .background(Color(hex: 0x141417).opacity(0.96), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Color.line2, lineWidth: 1))
        .shadow(color: .black.opacity(0.5), radius: 30, y: 24)
        .task(id: "\(sel)|\(q)|\(status)|\(speaker)") {
            shown = 8
            try? await Task.sleep(nanoseconds: q.isEmpty ? 0 : 250_000_000)
            det = try? await API.get("/api/kg/claims?entity=\(API.q(sel))&q=\(API.q(q))&status=\(status)&speaker=\(speaker)")
        }
        .task { if let l = try? await API.get("/api/kg/lineage") { lineage = l.arr } }
    }

    private func neighbours(_ id: String) -> [(String, Int)] {
        guard let data, let i = data.index[id] else { return [] }
        return data.related(i).map { (data.ids[$0.n], $0.w) }
    }

    private func lineageFor(_ cur: J?) -> [J] {
        guard let cur else { return lineage }
        return lineage.filter { $0["path"].str.components(separatedBy: " → ").contains(cur["name"].str) }
    }

    private func pick(name: String) {
        if let n = nodes.first(where: { $0["name"].str == name }) { sel = n.id; tab = "claims" }
    }

    private func tabButton(_ id: String, _ label: String, _ n: String?, badge: Color? = nil) -> some View {
        Button { tab = id } label: {
            HStack(spacing: 5) {
                Text(label)
                if let n {
                    Text(n).font(.system(size: 11)).monospacedDigit().foregroundStyle(badge ?? Color.mut)
                        .padding(.horizontal, badge == nil ? 0 : 6)
                        .background(badge.map { $0.opacity(0.15) } ?? .clear, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                }
            }
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(shownTab == id ? .white : Color.soft)
            .frame(maxWidth: .infinity).frame(height: 30)
            .background(shownTab == id ? Color(hex: 0x2a2a30) : .clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func filterChip(_ v: String, _ cur: Binding<String>, _ label: String, _ dot: Color? = nil) -> some View {
        let on = cur.wrappedValue == v
        return Button { cur.wrappedValue = on ? "" : v } label: {
            HStack(spacing: 5) {
                if let dot { Circle().fill(dot).frame(width: 6, height: 6) }
                Text(label)
            }
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(on ? Color.accent : Color.soft)
            .padding(.horizontal, 9).frame(height: 26)
            .background(on ? Color.accent.opacity(0.15) : Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Color.line2, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder private func claims(cur: J?) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").font(.system(size: 12)).foregroundStyle(Color.mut)
            TextField("Search the claims", text: $q).textFieldStyle(.plain).font(.system(size: 13))
        }
        .padding(.horizontal, 10).frame(height: 34)
        .background(Color.black.opacity(0.35), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.line2, lineWidth: 1))
        FlowLayout(spacing: 5) {
            filterChip("active", $status, "Kept", .accent)
            filterChip("proposed", $status, "Suggested", .mut)
            filterChip("superseded", $status, "Replaced", .open)
            filterChip("owner", $speaker, "You")
            filterChip("assistant", $speaker, "Claude")
        }
        .padding(.bottom, 4)
        let list = det?["claims"].arr ?? []
        let ev = det?["evidence"].arr ?? []
        if det != nil && list.isEmpty { Text("Nothing matches.").font(.system(size: 13)).foregroundStyle(Color.mut) }
        ForEach(list.prefix(shown)) { c in
            ClaimCard(c: c, ev: ev.filter { $0["claim_id"].str == c.id }, showEntities: cur == nil, kinds: Dictionary(uniqueKeysWithValues: nodes.map { ($0["name"].str, $0["kind"].str) }), pick: pick)
        }
        if list.count > shown {
            Button("Show \(min(8, list.count - shown)) more") { shown += 8 }.buttonStyle(BtnStyle(kind: .ghost))
        }
    }

    @ViewBuilder private func lineageList(_ cur: J?) -> some View {
        let ls = lineageFor(cur)
        if ls.isEmpty { Text("No lineage recorded\(cur == nil ? "" : " for this one").").font(.system(size: 13)).foregroundStyle(Color.mut) }
        ForEach(ls.prefix(40)) { l in
            VStack(alignment: .leading, spacing: 6) {
                FlowLayout(spacing: 5) {
                    ForEach(Array(l["path"].str.components(separatedBy: " → ").enumerated()), id: \.offset) { i, n in
                        HStack(spacing: 5) {
                            if i > 0 { Text("→").foregroundStyle(Color.mut) }
                            Button { pick(name: n) } label: {
                                Text(shortName(n)).padding(.horizontal, 8).frame(height: 22)
                                    .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Color.line2, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                        .font(.system(size: 12.5))
                    }
                }
                HStack(spacing: 8) {
                    Chip(text: l["type"].str.replacingOccurrences(of: "relation:", with: ""), color: .soft)
                    Text(dayFmt(l["asserted_at"].s))
                }
                .font(.system(size: 11.5)).foregroundStyle(Color.mut)
                if let quote = l["quote"].s {
                    Text("“\(quote)”").font(.system(size: 11.5)).italic().foregroundStyle(Color.soft).lineLimit(3)
                }
            }
            .padding(12).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.white.opacity(0.025), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.line, lineWidth: 1))
        }
    }
}

private struct ClaimCard: View {
    @EnvironmentObject var store: Store
    let c: J
    let ev: [J]
    let showEntities: Bool
    let kinds: [String: String]
    let pick: (String) -> Void
    @State private var quote = false

    var body: some View {
        let st = CLAIM_STATUS[c["status"].str] ?? (c["status"].str, Color.mut)
        let names = showEntities ? c["entities"].str.components(separatedBy: " | ").filter { !$0.isEmpty } : []
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 7) {
                Text(dayFmt(c["asserted_at"].s)).monospacedDigit()
                HStack(spacing: 3) {
                    Image(systemName: c["speaker"].str == "owner" ? "person.fill" : "sparkles").font(.system(size: 9))
                    Text(c["speaker"].str == "owner" ? "You" : c["speaker"].str == "assistant" ? "Claude" : "Unknown")
                }
                .foregroundStyle(Color.soft).padding(.horizontal, 6).padding(.vertical, 1).background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                Spacer()
                Circle().fill(st.1).frame(width: 6, height: 6)
                Text(st.0).foregroundStyle(st.1)
            }
            .font(.system(size: 11.5)).foregroundStyle(Color.mut)
            Text(c["text"].str).font(.system(size: 14)).foregroundStyle(c["status"].str == "superseded" ? Color.soft : Color.ink)
                .lineLimit(3).fixedSize(horizontal: false, vertical: true)
            if !names.isEmpty {
                FlowLayout(spacing: 4) {
                    ForEach(names.prefix(4), id: \.self) { n in
                        Button { pick(n) } label: {
                            HStack(spacing: 4) {
                                Circle().fill(KIND_COLOR[kinds[n] ?? ""] ?? .mut).frame(width: 6, height: 6)
                                Text(shortName(n))
                            }
                            .font(.system(size: 11.5)).foregroundStyle(Color.soft)
                            .padding(.horizontal, 8).frame(height: 22)
                            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Color.line2, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            if !ev.isEmpty {
                Button { withAnimation(.easeOut(duration: 0.15)) { quote.toggle() } } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.right").font(.system(size: 8, weight: .bold)).rotationEffect(.degrees(quote ? 90 : 0))
                        Text("Quote")
                    }
                    .font(.system(size: 12)).foregroundStyle(Color.mut)
                }
                .buttonStyle(.plain)
                if quote {
                    ForEach(Array(ev.prefix(2).enumerated()), id: \.offset) { _, v in
                        VStack(alignment: .leading, spacing: 3) {
                            Text("“\(v["quote"].str)”").font(.system(size: 12)).foregroundStyle(Color.soft).fixedSize(horizontal: false, vertical: true)
                            Button { store.go(.source(v["source_id"].int, chunk: nil)) } label: {
                                Text((v["stated"].str == "inferred" ? "inferred, " : "") + (v["source_title"].s ?? v["source"].str))
                                    .font(.system(size: 11)).foregroundStyle(Color.mut).underline()
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.leading, 10).overlay(alignment: .leading) { Rectangle().fill(Color.line2).frame(width: 2) }
                    }
                }
            }
        }
        .padding(.vertical, 10).padding(.leading, 14).padding(.trailing, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.025), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.line, lineWidth: 1))
        .overlay(alignment: .leading) {
            UnevenRoundedRectangle(topLeadingRadius: 14, bottomLeadingRadius: 14).fill(st.1).frame(width: 3)
        }
    }
}
