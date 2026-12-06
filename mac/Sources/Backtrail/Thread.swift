import SwiftUI

let STEP_STATUS: [String: (String, Color, String)] = [
    "doing": ("In progress", .moving, "You marked it in progress. Claude does not set this."),
    "looks_done": ("Built, check it", .accent, "Claude or a commit says it is built. Confirm it works, or say not yet."),
]

struct ThreadView: View {
    @EnvironmentObject var store: Store
    @Environment(\.openURL) private var openURL
    let name: String
    @State private var d: J?

    init(name: String) {
        self.name = name
        let c = API.cached("/api/thread?name=\(API.q(name))")
        _d = State(initialValue: c)
        _story = State(initialValue: c.map(Story.init))
    }
    @State private var showDone = false
    @State private var shown = 10
    @State private var view = View_(rawValue: Snapshot.env["BACKTRAIL_VIEW"] ?? "") ?? .parts
    @State private var shelf = Shelf(rawValue: Snapshot.env["BACKTRAIL_TAB"] ?? "") ?? .steps
    @State private var story: Story?
    @State private var showRejected = false

    enum View_: String { case parts, rules, history, filed }
    enum Shelf: String, CaseIterable { case steps = "Steps", suggestions = "Suggestions", decisions = "Decisions", artifacts = "Artifacts", sources = "Sources", agent = "Coding agent" }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                if let d, !d["thread"].isNull { content(d, proxy) } else { Color.clear.frame(height: 400) }
            }
        }
        .background(PageGlow())
        .task(id: store.tick) {
            if let fresh = try? await API.get("/api/thread?name=\(API.q(name))") {
                d = fresh
                story = Story(fresh)
            }
        }
    }

    private func content(_ d: J, _ proxy: ScrollViewProxy) -> some View {
        let th = d["thread"]
        let hue = store.hue(th["name"].str)
        let c = store.moving.contains { $0["name"].str == th["name"].str } ? hue : (STATE_COLOR[th["state"].str] ?? .mut)
        let items = d["items"].arr
        let asks = [
            GuideAsk(id: "parts", label: "What is each part for?", active: view == .parts) { view = .parts },
            GuideAsk(id: "rules", label: "Which rules hold?", active: view == .rules) { view = .rules },
            GuideAsk(id: "history", label: "What happened, when?", active: view == .history) { view = .history },
            GuideAsk(id: "filed", label: "Everything filed", active: view == .filed) { view = .filed },
        ]

        return VStack(alignment: .leading, spacing: 24) {
            HStack(spacing: 14) {
                Glyph(name: th["name"].str, color: c, size: 44).shadow(color: c.opacity(0.25), radius: 14)
                VStack(alignment: .leading, spacing: 2) {
                    Text(th["name"].str).font(.system(size: 26, weight: .bold)).tracking(-0.5)
                    HStack(spacing: 0) {
                        if let p = th["parent"].s, !p.isEmpty {
                            Button { store.go(.thread(p)) } label: { (Text("Part of ") + Text(p).foregroundStyle(Color.soft) + Text(". ")) }.buttonStyle(.plain)
                        }
                        if let s = th["summary"].s { Text(s).lineLimit(1) }
                    }
                    .font(.system(size: 13.5)).foregroundStyle(Color.mut)
                }
                Spacer()
                ForEach(d["children"].arr, id: \.["name"].str) { k in
                    Button { store.go(.thread(k["name"].str)) } label: {
                        HStack(spacing: 6) {
                            Circle().fill(store.hue(k["name"].str)).frame(width: 7, height: 7)
                            Text(k["name"].str)
                        }
                    }
                    .buttonStyle(BtnStyle(kind: .ghost))
                }
                Button { store.capture = .some(name) } label: { Label("Add", systemImage: "plus") }
                    .buttonStyle(BtnStyle(kind: .primary))
            }

            RecapCard(d: d, color: c) {
                view = .filed
                shelf = .suggestions
                withAnimation { proxy.scrollTo("asks", anchor: .top) }
            }

            AsksRow(asks: asks).id("asks")

            switch view {
            case .parts:
                PartsView(d: d, color: c)
            case .rules:
                if let story { RulesView(d: d, story: story, color: c) }
            case .history:
                let prs = d["prs"].arr
                let merged = prs.filter { $0["state"].str == "MERGED" }
                if let m = merged.first {
                    Button { if let u = URL(string: m["url"].str) { openURL(u) } } label: {
                        HStack(spacing: 8) {
                            Image(systemName: prLook("MERGED").icon).foregroundStyle(Color.accent)
                            Text("\(prs.count) pull requests, \(merged.count) merged. Latest: \(m["title"].str.isEmpty ? "#\(m["number"].int)" : m["title"].str)\(m["merged_on"].str.isEmpty ? "" : ", \(dayFmt(m["merged_on"].s))")")
                        }
                        .font(.system(size: 13.5)).foregroundStyle(Color.soft)
                    }
                    .buttonStyle(.plain)
                }
                Button { store.go(.map(name)) } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "point.3.connected.trianglepath.dotted").foregroundStyle(c)
                        Text("Map of how its notes, items and other projects connect")
                        Image(systemName: "arrow.right").font(.system(size: 11, weight: .semibold))
                    }
                    .font(.system(size: 13.5)).foregroundStyle(Color.soft)
                }
                .buttonStyle(.plain)
                if let story {
                    JourneyView(s: story, color: c)
                    MadeView(s: story)
                }
            case .filed:
                filed(d, items, c)
            }
        }
        .padding(.horizontal, 32).padding(.top, 30).padding(.bottom, 44)
        .frame(maxWidth: 1120)
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder private func filed(_ d: J, _ items: [J], _ c: Color) -> some View {
        let steps = items.filter { $0["type"].str == "step" && !["proposed", "rejected", "parked", "superseded"].contains($0["state"].str) }
        let doneN = steps.filter { $0["state"].str == "done" }.count
        let openSteps = steps.filter { $0["state"].str != "done" }
            .sorted { ($0["state"].str == "looks_done" ? 0 : $0["state"].str == "doing" ? 1 : 2) < ($1["state"].str == "looks_done" ? 0 : $1["state"].str == "doing" ? 1 : 2) }
        let doneSteps = steps.filter { $0["state"].str == "done" }.sorted { $0["updated"].str > $1["updated"].str }
        let suggested = items.filter { $0["state"].str == "proposed" }.count
        HStack(spacing: 2) {
            ForEach(Shelf.allCases, id: \.self) { t in
                Button { withAnimation(.easeOut(duration: 0.15)) { shelf = t } } label: {
                    HStack(spacing: 5) {
                        Text(t.rawValue)
                        if t == .suggestions, suggested > 0 { Text("\(suggested)").monospacedDigit().foregroundStyle(BRAND_HI) }
                    }
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(shelf == t ? Color.ink : Color.mut)
                    .padding(.horizontal, 12).frame(height: 28)
                    .background(shelf == t ? Color.white.opacity(0.09) : .clear, in: RoundedRectangle(cornerRadius: 8))
                    .contentShape(RoundedRectangle(cornerRadius: 8))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(Color.white.opacity(0.02), in: RoundedRectangle(cornerRadius: 11))
        .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(Color.line, lineWidth: 1))

        switch shelf {
        case .steps:
            ForEach(items.filter { $0["type"].str == "question" && $0["state"].str == "open" && $0["origin"].str == "owner" }) { q in
                HStack(alignment: .top, spacing: 12) {
                    Image(systemName: "questionmark.circle").font(.system(size: 17)).foregroundStyle(Color.soft)
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 8) { WhoChip(i: q); Text("Your question, \(dayFmt(q["created"].s))") }
                            .font(.system(size: 12)).foregroundStyle(Color.mut)
                        Text(q["title"].str).font(.system(size: 16, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
                        if let b = q["body"].s, !b.isEmpty { Text(b).font(.system(size: 13)).foregroundStyle(Color.soft) }
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 20).padding(.vertical, 16).panel(radius: 18)
            }
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("Steps").font(.system(size: 15, weight: .semibold))
                    Spacer()
                    Text("\(doneN) of \(steps.count) done").font(.system(size: 12.5)).monospacedDigit().foregroundStyle(Color.mut)
                }
                .padding(.horizontal, 20).padding(.top, 16).padding(.bottom, 8)
                if openSteps.isEmpty {
                    Text("No open steps.").font(.system(size: 13)).foregroundStyle(Color.mut).padding(.horizontal, 20).padding(.bottom, 16)
                }
                ForEach(openSteps.prefix(shown)) { s in
                    Divider().overlay(Color.line)
                    StepRow(s: s, color: c)
                }
                if openSteps.count > shown {
                    Divider().overlay(Color.line)
                    Button("Show \(min(10, openSteps.count - shown)) more") { shown += 10 }
                        .buttonStyle(BtnStyle(kind: .ghost)).padding(.horizontal, 12).padding(.vertical, 8)
                }
                if !doneSteps.isEmpty {
                    Divider().overlay(Color.line)
                    Button { withAnimation(.easeOut(duration: 0.15)) { showDone.toggle() } } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).rotationEffect(.degrees(showDone ? 90 : 0))
                            Text("Done")
                            Text("\(doneSteps.count)").monospacedDigit().foregroundStyle(Color.mut)
                        }
                        .font(.system(size: 13.5)).foregroundStyle(Color.soft)
                        .padding(.horizontal, 20).padding(.vertical, 12).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    if showDone {
                        ForEach(doneSteps) { s in
                            Divider().overlay(Color.line)
                            StepRow(s: s, color: c)
                        }
                    }
                }
            }
            .panel(radius: 18)
        case .suggestions:
            archive(items)
        case .decisions:
            if let story { SettledView(s: story) }
        case .artifacts:
            ArtifactsView(artifacts: d["artifacts"].arr)
        case .sources:
            SourcesView(sources: d["sources"].arr)
        case .agent:
            agentView(d["agent"])
        }
    }

    private func itemTime(_ i: J) -> String { i["source_ts"].s ?? i["created"].str }

    @ViewBuilder private func archive(_ items: [J]) -> some View {
        let prop = items.filter { $0["state"].str == "proposed" }.sorted { itemTime($0) > itemTime($1) }
        let rej = items.filter { ["rejected", "parked"].contains($0["state"].str) || ($0["state"].str == "superseded" && $0["type"].str != "decision") }
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Suggested by Claude, not kept yet").font(.system(size: 15, weight: .semibold))
                Spacer()
                Text("\(prop.count)").font(.system(size: 12.5)).monospacedDigit().foregroundStyle(Color.mut)
            }
            .padding(.horizontal, 20).padding(.top, 16).padding(.bottom, 8)
            if prop.isEmpty { Text("Nothing here.").font(.system(size: 13)).foregroundStyle(Color.mut).padding(.horizontal, 20).padding(.bottom, 16) }
            ForEach(prop) { i in
                Divider().overlay(Color.line)
                HStack(alignment: .center, spacing: 12) {
                    Image(systemName: "sparkles").font(.system(size: 14)).foregroundStyle(Color.moving)
                        .frame(width: 32, height: 32).background(Color.moving.opacity(0.12), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(i["title"].str).font(.system(size: 14, weight: .medium)).fixedSize(horizontal: false, vertical: true)
                        HStack(spacing: 4) {
                            Text("\(i["type"].str == "step" ? "Step" : i["type"].str == "decision" ? "Decision" : "Question"), \(dayFmt(itemTime(i)))")
                            if let st = staleOf(i) { Text(","); Text(st.label).foregroundStyle(Color.open).help(st.reason) }
                        }
                        .font(.system(size: 12)).foregroundStyle(Color.mut)
                        if let b = i["body"].s, !b.isEmpty { Text(b).font(.system(size: 12.5)).foregroundStyle(Color.mut).lineLimit(3) }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    ItemActions(i: i)
                }
                .padding(.horizontal, 20).padding(.vertical, 12)
            }
        }
        .panel(radius: 18)
        if !rej.isEmpty {
            VStack(alignment: .leading, spacing: 0) {
                Button { withAnimation(.easeOut(duration: 0.15)) { showRejected.toggle() } } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).rotationEffect(.degrees(showRejected ? 90 : 0))
                        Text("Rejected or not valid now")
                        Text("\(rej.count)").monospacedDigit().foregroundStyle(Color.mut)
                    }
                    .font(.system(size: 13.5)).foregroundStyle(Color.soft)
                    .padding(.horizontal, 20).padding(.vertical, 12).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if showRejected {
                    ForEach(rej) { i in
                        Divider().overlay(Color.line)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(i["title"].str).font(.system(size: 14)).foregroundStyle(Color.mut).strikethrough(color: .mut)
                            (Text(i["state"].str == "parked" ? "Why not valid: " : "Why rejected: ") + Text(i["answer"].s.flatMap { $0.isEmpty ? nil : $0 } ?? "No reason given."))
                                .font(.system(size: 12.5)).foregroundStyle(Color.mut)
                        }
                        .padding(.horizontal, 20).padding(.vertical, 10)
                    }
                }
            }
            .panel(radius: 18)
        }
    }

    private func agentView(_ agent: J) -> some View {
        let cmd = agent["start"].str
        return VStack(alignment: .leading, spacing: 10) {
            Text("Work on it in \(agent["name"].str)").font(.system(size: 15, weight: .semibold))
            HStack(spacing: 8) {
                Text(cmd).font(.system(size: 12, design: .monospaced)).foregroundStyle(Color.soft).lineLimit(1).truncationMode(.middle)
                    .textSelection(.enabled)
                    .padding(.horizontal, 14).frame(maxWidth: .infinity, minHeight: 36, alignment: .leading)
                    .background(Color(hex: 0x0c0c0e), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.line, lineWidth: 1))
                Button { copy(cmd) } label: { Label("Copy", systemImage: "doc.on.doc") }.buttonStyle(BtnStyle())
                ForEach(["Review", "Extend", "Explore"], id: \.self) { v in
                    Button(v) { copy("\(v) the Backtrail thread \"\(name)\". Use backtrail brief, search and show; file proposed items with a source and a verbatim quote (skill/SKILL.md).") }
                        .buttonStyle(BtnStyle())
                }
            }
        }
        .padding(20).panel(radius: 18)
    }

    private func copy(_ t: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(t, forType: .string)
    }
}

let STALE_LABEL = ["in_effect": "Already in effect", "superseded": "Replaced later", "done": "Already done"]

func staleOf(_ i: J) -> (label: String, reason: String)? {
    let parts = (i["stale"].s ?? "").split(separator: "|", omittingEmptySubsequences: false).map(String.init)
    guard let k = parts.first, let l = STALE_LABEL[k] else { return nil }
    return (l, parts.dropFirst().joined(separator: "|"))
}

func alsoText(_ items: [J]) -> String {
    items.compactMap { a -> String? in
        let t = a["title"].str
        guard !t.isEmpty else { return nil }
        guard let note = [a["reason"].s, a["body"].s].compactMap({ $0 }).first(where: { !$0.isEmpty }) else { return t }
        return "\(t) (\(note))"
    }.joined(separator: ", ")
}

struct StepRow: View {
    @EnvironmentObject var store: Store
    @Environment(\.openURL) private var openURL
    let s: J
    let color: Color
    @State private var busy = false
    @State private var ask: ReasonAsk?

    var body: some View {
        let state = s["state"].str
        let done = state == "done"
        HStack(alignment: .top, spacing: 14) {
            Button { act("/api/tick") } label: {
                ZStack {
                    Circle().strokeBorder(done ? color : Color(hex: 0x3a3a42), lineWidth: 1.5)
                        .background(Circle().fill(done ? color : .clear))
                    if done { Image(systemName: "checkmark").font(.system(size: 9, weight: .heavy)).foregroundStyle(Color(hex: 0x04130c)) }
                }
                .frame(width: 20, height: 20).contentShape(Circle())
            }
            .buttonStyle(.plain).padding(.top, 1).help(done ? "Mark not done" : "Mark done")

            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    if let sub = s["sub"].s { Chip(text: sub, color: .mut) }
                    if s["tag"].str == "bug" { Image(systemName: "ladybug").font(.system(size: 12)).foregroundStyle(Color.dropped) }
                    Text(s["title"].str)
                        .font(.system(size: 15, weight: done ? .regular : .medium))
                        .foregroundStyle(done ? Color.mut : Color.ink)
                        .strikethrough(done, color: .mut)
                        .fixedSize(horizontal: false, vertical: true)
                    if let st = STEP_STATUS[state] { Chip(text: st.0, color: st.1).help(st.2) }
                }
                if state == "looks_done", let a = s["answer"].s {
                    (Text("Claude says it built: ").foregroundStyle(Color.mut) + Text(a).foregroundStyle(Color.soft))
                        .font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
                }
                if !done, let b = s["body"].s, !b.isEmpty {
                    Text(b).font(.system(size: 13)).foregroundStyle(Color.soft).lineLimit(3)
                }
                let blocked = s["blocked_by"].arr
                if !blocked.isEmpty {
                    Text("Blocked by " + blocked.map { $0["title"].str }.joined(separator: ", "))
                        .font(.system(size: 12.5)).foregroundStyle(Color.mut).lineLimit(2)
                }
                if s["source_id"].int > 0 {
                    Button { store.go(.source(s["source_id"].int, chunk: s["chunk_id"].int > 0 ? s["chunk_id"].int : nil)) } label: {
                        Label(s["source_title"].str, systemImage: "doc.text").font(.system(size: 12)).foregroundStyle(Color.mut)
                    }
                    .buttonStyle(.plain)
                }
                if s["origin"].str == "owner" && !done { ItemActions(i: s).padding(.top, 2) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if !done {
                HStack(spacing: 6) {
                    if state == "looks_done" {
                        Button("Not yet") { act("/api/notyet") }.buttonStyle(BtnStyle(kind: .ghost))
                    } else {
                        Button(state == "doing" ? "Back to to-do" : "Start") { act("/api/doing") }
                            .buttonStyle(BtnStyle(kind: .ghost))
                    }
                    Button("Done") { act("/api/tick") }.buttonStyle(BtnStyle())
                    Button("Ignore") {
                        ask = ReasonAsk(title: "Why ignore it?") { act("/api/review", ["accept": false, "park": true, "reason": $0]) }
                    }
                    .buttonStyle(BtnStyle(kind: .ghost)).help("Not a problem or not needed any more. Kept on file, out of the list.")
                }
                .disabled(busy)
            }
        }
        .padding(.horizontal, 20).padding(.vertical, 13)
        .opacity(busy ? 0.5 : 1)
        .reasonPrompt($ask)
    }

    private func act(_ path: String, _ extra: [String: Any] = [:]) {
        busy = true
        Task {
            _ = try? await API.post(path, extra.merging(["id": s.id]) { a, _ in a })
            busy = false
            store.changed()
        }
    }
}

func prLook(_ state: String) -> (icon: String, color: Color, label: String) {
    switch state {
    case "MERGED": return ("arrow.triangle.merge", .accent, "merged")
    case "OPEN": return ("arrow.triangle.pull", .open, "open")
    case "CLOSED": return ("xmark.circle", .dropped, "closed unmerged")
    default: return ("questionmark.circle", .mut, "unchecked")
    }
}
