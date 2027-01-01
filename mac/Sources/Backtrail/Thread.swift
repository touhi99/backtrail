import SwiftUI

struct ThreadView: View {
    @EnvironmentObject var store: Store
    let name: String
    @State private var d: J?

    init(name: String) {
        self.name = name
        _d = State(initialValue: API.cached(threadPage(name)))
    }
    @State private var showDone = false
    @State private var view = View_(rawValue: Snapshot.env["BACKTRAIL_VIEW"] ?? "") ?? .parts
    @State private var shelf = Shelf(rawValue: Snapshot.env["BACKTRAIL_TAB"] ?? "") ?? .steps
    @State private var chapter: Int?
    @State private var showRejected = false
    @State private var opened = false
    @State private var pages = API.cached("/api/reading")?.arr ?? []

    enum View_: String { case parts, history, finished, filed }
    enum Shelf: String, CaseIterable { case steps = "Steps", suggestions = "Suggestions", decisions = "Decisions", artifacts = "Artifacts", sources = "Sources" }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                if let d, !d["thread"].isNull { content(d, proxy) } else { Color.clear.frame(height: 400) }
            }
        }
        .background(PageGlow())
        .task { if let j = try? await API.get("/api/reading") { pages = j.arr } }
        .task(id: store.focusItem) { await open(store.focusItem) }
        .task(id: store.tick) {
            if let fresh = try? await API.fresh(threadPage(name)) {
                d = fresh
            } else if d == nil {
                d = API.cached(threadPage(name))
            }
            if !opened, let d {
                opened = true
                if view == .parts, d["recap"]["recap"].isNull, d["changes"]["total"].int > 0 { view = .finished }
            }
        }
    }

    private func open(_ item: String?) async {
        guard let item, let page = try? await API.fresh(threadPage(name) + "&item=" + API.q(item)) else { return }
        store.focusItem = nil
        let focus = page["focus"]
        guard let target = Shelf.allCases.first(where: { "\($0)" == focus["tab"].str }) else { return }
        view = .filed
        shelf = target
        showRejected = focus["list"].str == "rejected"
        showDone = focus["list"].str == "done"
    }

    private func content(_ d: J, _ proxy: ScrollViewProxy) -> some View {
        let th = d["thread"]
        let hue = store.hue(th["name"].str)
        let c = store.moving.contains { $0["name"].str == th["name"].str } ? hue : (STATE_COLOR[th["state"].str] ?? .mut)
        let total = d["changes"]["total"].int
        let asks = [
            GuideAsk(id: "parts", label: "What is each part for?", active: view == .parts) { view = .parts },
            GuideAsk(id: "history", label: "How did it get here?", active: view == .history) { view = .history },
            GuideAsk(id: "finished", label: total == 1 ? "Its one finished change" : "All \(total) finished changes", active: view == .finished) { view = .finished },
            GuideAsk(id: "filed", label: "Everything filed", active: view == .filed) { view = .filed },
        ].filter { $0.id != "finished" || total > 0 }

        return VStack(alignment: .leading, spacing: 24) {
            HStack(spacing: 14) {
                Glyph(name: th["name"].str, color: c, size: 44).shadow(color: c.opacity(0.25), radius: 14)
                VStack(alignment: .leading, spacing: 2) {
                    Text(th["name"].str).font(.system(size: 26, weight: .bold)).tracking(-0.5)
                    HStack(spacing: 0) {
                        if let p = th["parent"].s, !p.isEmpty {
                            Button { store.go(.thread(p)) } label: { (Text("Part of ") + Text(p).foregroundStyle(Color.soft) + Text(". ")) }.buttonStyle(.fullArea)
                        }
                        if let s = th["summary"].s { Text(s).lineLimit(1) }
                    }
                    .font(.system(size: 13.5)).foregroundStyle(Color.mut)
                }
                Spacer()
                Button { store.capture = .some(name) } label: { Label("Add", systemImage: "plus") }
                    .buttonStyle(BtnStyle(kind: .primary))
            }
            let children = d["children"].arr
            if !children.isEmpty {
                FlowLayout(spacing: 8) {
                    ForEach(children, id: \.["name"].str) { k in
                        Button { store.go(.thread(k["name"].str)) } label: {
                            HStack(spacing: 6) {
                                Circle().fill(store.hue(k["name"].str)).frame(width: 7, height: 7)
                                Text(k["name"].str)
                            }
                        }
                        .buttonStyle(BtnStyle(kind: .ghost))
                    }
                }
            }

            RecapCard(d: d, color: c) { k in
                view = .history
                chapter = k
                Task {
                    try? await Task.sleep(nanoseconds: 120_000_000)
                    withAnimation { proxy.scrollTo("chapter-\(k)", anchor: .center) }
                }
            }

            let mine = pages.filter { p in p["project"].str == name || children.contains { $0["name"].str == p["project"].str } }
            if !mine.isEmpty { ReadingRow(pages: mine) }

            AsksRow(asks: asks).id("asks")

            switch view {
            case .parts:
                PartsView(d: d, color: c)
            case .history:
                ChapterList(d: d, color: c, focus: chapter) { view = .finished }
                MadeView(d: d)
                Button { store.go(.decisions(name)) } label: {
                    Label("Every decision, with what replaced what", systemImage: "arrow.right").labelStyle(TrailingIcon())
                        .font(.system(size: 13.5)).foregroundStyle(Color.soft)
                }
                .buttonStyle(.fullArea)
            case .finished:
                FinishedView(thread: name)
            case .filed:
                filed(d, c)
            }
        }
        .padding(.horizontal, 32).padding(.top, 30).padding(.bottom, 44)
        .frame(maxWidth: 1120)
        .frame(maxWidth: .infinity)
    }

    private func finished(_ counts: J) -> String {
        let said = counts["said"].int
        return "\(counts["open"].int) open, \(counts["done"].int) done" + (said > 0 ? ", \(said) said done but not proven" : "")
    }

    @ViewBuilder private func filed(_ d: J, _ c: Color) -> some View {
        let counts = d["counts"]
        let suggested = counts["proposed"].int
        HStack(spacing: 2) {
            ForEach(Shelf.allCases.filter { $0 != .suggestions || shelf == .suggestions }, id: \.self) { t in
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
                .buttonStyle(.fullArea)
            }
        }
        .padding(4)
        .background(Color.white.opacity(0.02), in: RoundedRectangle(cornerRadius: 11))
        .overlay(RoundedRectangle(cornerRadius: 11).strokeBorder(Color.line, lineWidth: 1))

        switch shelf {
        case .steps:
            if counts["asks"].int > 0 {
                PagedRows(name, "asks", size: 20) { q in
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
                    .padding(.horizontal, 20).padding(.vertical, 16)
                }
                .panel(radius: 18)
            }
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("Steps").font(.system(size: 15, weight: .semibold))
                    Spacer()
                    Text(finished(counts)).font(.system(size: 12.5)).monospacedDigit().foregroundStyle(Color.mut)
                }
                .padding(.horizontal, 20).padding(.top, 16).padding(.bottom, 8)
                if counts["open"].int == 0 {
                    Text("No open steps.").font(.system(size: 13)).foregroundStyle(Color.mut).padding(.horizontal, 20).padding(.bottom, 16)
                }
                PagedRows(name, "open", size: 10) { s in StepRow(s: s, color: c) }
                if counts["done"].int + counts["said"].int > 0 {
                    Divider().overlay(Color.line)
                    Button { withAnimation(.easeOut(duration: 0.15)) { showDone.toggle() } } label: {
                        HStack(spacing: 6) {
                            Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).rotationEffect(.degrees(showDone ? 90 : 0))
                            Text("Finished")
                            Text("\(counts["done"].int + counts["said"].int)").monospacedDigit().foregroundStyle(Color.mut)
                        }
                        .font(.system(size: 13.5)).foregroundStyle(Color.soft)
                        .padding(.horizontal, 20).padding(.vertical, 12).contentShape(Rectangle())
                    }
                    .buttonStyle(.fullArea)
                    if showDone { PagedRows(name, "done", size: 10) { s in StepRow(s: s, color: c) } }
                }
            }
            .panel(radius: 18)
        case .suggestions:
            archive(counts)
        case .decisions:
            SettledView(thread: name)
        case .artifacts:
            ArtifactsView(thread: name, total: counts["artifacts"].int)
        case .sources:
            SourcesView(thread: name, total: counts["sources"].int)
        }
    }

    private func itemTime(_ i: J) -> String { i["source_ts"].s ?? i["created"].str }

    @ViewBuilder private func archive(_ counts: J) -> some View {
        let proposed = counts["proposed"].int
        let rejected = counts["rejected"].int
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Suggested by Claude, not kept yet").font(.system(size: 15, weight: .semibold))
                Spacer()
                Text("\(proposed)").font(.system(size: 12.5)).monospacedDigit().foregroundStyle(Color.mut)
            }
            .padding(.horizontal, 20).padding(.top, 16).padding(.bottom, 8)
            if proposed == 0 { Text("Nothing here.").font(.system(size: 13)).foregroundStyle(Color.mut).padding(.horizontal, 20).padding(.bottom, 16) }
            PagedRows(name, "proposed", size: 15) { i in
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
        if rejected > 0 {
            VStack(alignment: .leading, spacing: 0) {
                Button { withAnimation(.easeOut(duration: 0.15)) { showRejected.toggle() } } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).rotationEffect(.degrees(showRejected ? 90 : 0))
                        Text("Rejected or not valid now")
                        Text("\(rejected)").monospacedDigit().foregroundStyle(Color.mut)
                    }
                    .font(.system(size: 13.5)).foregroundStyle(Color.soft)
                    .padding(.horizontal, 20).padding(.vertical, 12).contentShape(Rectangle())
                }
                .buttonStyle(.fullArea)
                if showRejected {
                    PagedRows(name, "rejected", size: 15) { i in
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
}

let STALE_LABEL = ["in_effect": "Already in effect", "superseded": "Replaced later", "done": "Said done"]

func staleOf(_ i: J) -> (label: String, reason: String)? {
    let parts = (i["stale"].s ?? "").split(separator: "|", omittingEmptySubsequences: false).map(String.init)
    guard let k = parts.first, let l = STALE_LABEL[k], k != "done" || i["label"].str.isEmpty else { return nil }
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
        let label = s["label"].str
        let look = stepLook(s)
        let done = isFinished(s)
        let sure = done && label != "said"
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: look.icon).font(.system(size: 17)).foregroundStyle(look.color)
                .frame(width: 20, height: 20).padding(.top, 1).help(look.help)

            VStack(alignment: .leading, spacing: 5) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    if let sub = s["sub"].s { Chip(text: sub, color: .mut) }
                    if s["tag"].str == "bug" { Image(systemName: "ladybug").font(.system(size: 12)).foregroundStyle(Color.dropped) }
                    Text(s["title"].str)
                        .font(.system(size: 15, weight: done ? .regular : .medium))
                        .foregroundStyle(done ? Color.mut : Color.ink)
                        .strikethrough(sure, color: .mut)
                        .fixedSize(horizontal: false, vertical: true)
                    if label != "open" { Chip(text: look.name, color: look.color).fixedSize().help(look.help) }
                }
                if label == "quoted" {
                    Text("You said: \u{201C}\(s["answer"].str)\u{201D}").font(.system(size: 13)).foregroundStyle(Color.soft).fixedSize(horizontal: false, vertical: true)
                }
                if !s["checks"].arr.isEmpty { ProofView(checks: s["checks"].arr) }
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
                    .buttonStyle(.fullArea)
                }
                if s["origin"].str == "owner" && !done && label != "suggested" { ItemActions(i: s).padding(.top, 2) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if label == "suggested" || (label == "said" && state == "proposed") {
                HStack(spacing: 6) {
                    Button("Keep") { act("/api/review", ["accept": true]) }.buttonStyle(BtnStyle())
                    Button("Skip") { act("/api/review", ["accept": false, "park": true, "reason": "Skipped from the project page"]) }
                        .buttonStyle(BtnStyle(kind: .ghost)).help("Not needed. Kept on file, out of the list.")
                }
                .disabled(busy)
            } else if ["said", "quoted", "confirmed"].contains(label) {
                Button("Not done") { act("/api/notyet") }.buttonStyle(BtnStyle(kind: .ghost)).disabled(busy).help("Put it back in the open list.")
            } else if !done {
                HStack(spacing: 6) {
                    if label != "eyes" {
                        Button(state == "doing" ? "Back to to-do" : "Start") { act("/api/doing") }
                            .buttonStyle(BtnStyle(kind: .ghost))
                    }
                    Button(label == "eyes" ? "It works" : "Done") { act("/api/tick") }.buttonStyle(BtnStyle())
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
            await store.save(path, extra.merging(["id": s.id]) { a, _ in a })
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
