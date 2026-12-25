import SwiftUI

private let AMBER = Color(hex: 0xfbbf24)
private let BLAZE = Color(hex: 0xff8a4c)

private func day(_ s: String) -> Date? {
    let f = DateFormatter()
    f.dateFormat = "yyyy-MM-dd"
    return f.date(from: String(s.prefix(10)))
}

struct HomeView: View {
    @EnvironmentObject var store: Store
    @State private var data: J?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    Button { store.sheet = .search("", thread: "") } label: {
                        HStack(spacing: 9) {
                            Image(systemName: "magnifyingglass")
                            Text("Search what was decided")
                            Spacer()
                        }
                        .font(.system(size: 14)).foregroundStyle(Color.mut)
                        .padding(.horizontal, 16).frame(height: 42).contentShape(Rectangle()).panel()
                    }
                    .buttonStyle(.plain)
                    Button { store.capture = .some(nil) } label: {
                        HStack(spacing: 6) { Image(systemName: "plus"); Text("Jot") }.frame(height: 26)
                    }
                    .buttonStyle(BtnStyle())
                }
                NeedsYou { Task { await load() } }
                if let data {
                    if data["cards"].arr.isEmpty {
                        Text("No projects yet. Run bt build in a terminal to read your sessions.")
                            .font(.system(size: 14)).foregroundStyle(Color.soft)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(22).panel()
                    }
                    ForEach(Array(data["cards"].arr.enumerated()), id: \.offset) { n, card in
                        ProjectCard(card: card, lead: n == 0)
                    }
                }
            }
            .padding(.horizontal, 32).padding(.top, 36).padding(.bottom, 40)
            .frame(maxWidth: 1120)
            .frame(maxWidth: .infinity)
        }
        .task(id: store.tick) { await load() }
    }

    private func load() async {
        data = try? await API.get("/api/home")
    }
}

private struct ProjectCard: View {
    @EnvironmentObject var store: Store
    let card: J
    let lead: Bool
    @State private var over = false

    var body: some View {
        let name = card["thread"].str
        Button { store.go(.thread(name)) } label: {
            Group {
                if lead {
                    VStack(alignment: .leading, spacing: 18) {
                        Text(name).font(.system(size: 26, weight: .bold)).tracking(-0.6)
                        Trail(chapters: card["chapters"].arr, lead: true)
                        HStack(alignment: .center, spacing: 16) {
                            nowText.frame(maxWidth: .infinity, alignment: .leading)
                            nextText.frame(maxWidth: 360, alignment: .leading)
                        }
                    }
                    .padding(22)
                } else {
                    HStack(alignment: .center, spacing: 20) {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(name).font(.system(size: 16, weight: .semibold))
                            Trail(chapters: card["chapters"].arr, lead: false)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        VStack(alignment: .leading, spacing: 8) {
                            nowText
                            nextText
                        }
                        .frame(width: 280, alignment: .leading)
                    }
                    .padding(.horizontal, 20).padding(.vertical, 14)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(alignment: .topTrailing) {
                if lead {
                    RadialGradient(colors: [BLAZE.opacity(0.14), .clear], center: .topTrailing, startRadius: 0, endRadius: 320)
                        .frame(width: 420, height: 260)
                }
            }
            .contentShape(Rectangle())
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .panel()
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.white.opacity(over ? 0.18 : 0)))
        }
        .buttonStyle(.plain)
        .onHover { over = $0 }
    }

    @ViewBuilder private var nowText: some View {
        let now = card["now"].str
        if !now.isEmpty {
            Text(now).font(.system(size: lead ? 14.5 : 12.5)).foregroundStyle(Color.soft)
                .lineLimit(2).fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder private var nextText: some View {
        let next = card["next"].str
        if !next.isEmpty {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text("Next").font(.system(size: 12, weight: .bold)).foregroundStyle(BLAZE)
                Text(next).font(.system(size: lead ? 14.5 : 13)).foregroundStyle(Color.ink)
                    .lineLimit(2).fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(BLAZE.opacity(0.12), in: RoundedRectangle(cornerRadius: 9))
        }
    }
}

private struct Trail: View {
    let chapters: [J]
    let lead: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            ForEach(Array(chapters.enumerated()), id: \.offset) { n, chapter in
                let last = n == chapters.count - 1
                VStack(alignment: .leading, spacing: lead ? 9 : 6) {
                    HStack(spacing: 8) {
                        ZStack {
                            if last {
                                Circle().fill(BLAZE.opacity(0.22)).frame(width: lead ? 26 : 18, height: lead ? 26 : 18)
                            }
                            Circle().fill(last ? BLAZE : Color.accent)
                                .frame(width: last ? (lead ? 15 : 11) : (lead ? 10 : 8), height: last ? (lead ? 15 : 11) : (lead ? 10 : 8))
                                .shadow(color: (last ? BLAZE : Color.accent).opacity(0.7), radius: last ? 7 : 3)
                        }
                        .frame(width: lead ? 26 : 18, height: lead ? 26 : 18)
                        if !last {
                            Capsule().fill(Color.accent.opacity(0.4)).frame(height: lead ? 3 : 2)
                        }
                    }
                    Text(chapter["label"].str)
                        .font(.system(size: lead ? 13.5 : 12, weight: last ? .semibold : .regular))
                        .foregroundStyle(last ? Color.ink : Color.soft)
                        .lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    Text(dayFmt(chapter["from"].str)).font(.system(size: 11)).foregroundStyle(Color.mut)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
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

private struct NeedsYou: View {
    @EnvironmentObject var store: Store
    let done: () -> Void

    var body: some View {
        let today = store.today
        let allEyes = today?["eyes"].arr ?? []
        let allAsks = today?["waiting"].arr ?? []
        let allQuiet = today?["stale"].arr ?? []
        let asks = Array(allAsks.prefix(3))
        let eyes = Array(allEyes.prefix(3))
        let quiet = Array(allQuiet.prefix(4))
        let rest = allEyes.count + allAsks.count + allQuiet.count - eyes.count - asks.count - quiet.count
        if !(eyes.isEmpty && asks.isEmpty && quiet.isEmpty) {
            HomePanel(title: AnyView(HStack(spacing: 8) { Circle().fill(AMBER).frame(width: 6, height: 6); Text("Needs you") })) {
                Text(rest > 0 ? "\(rest) more on their projects" : "only what you can answer")
            } content: {
                ForEach(Array(asks.enumerated()), id: \.offset) { n, i in
                    row(first: n == 0, icon: AnyView(Image(systemName: "questionmark.circle").font(.system(size: 13)).foregroundStyle(AMBER)),
                        label: "Asks you", title: i["title"].str, thread: i["thread"].str) {
                        Button("Answer") { store.go(.thread(i["thread"].str)) }.buttonStyle(BtnStyle(small: true))
                    }
                }
                ForEach(Array(eyes.enumerated()), id: \.offset) { n, i in
                    row(first: asks.isEmpty && n == 0, icon: AnyView(Image(systemName: "eye").font(.system(size: 12)).foregroundStyle(AMBER)),
                        label: "Needs your eyes", title: i["claim"].str, thread: i["thread"].str) {
                        Button { run("/api/seen", i, ["works": true]) } label: { HStack(spacing: 4) { Image(systemName: "checkmark").font(.system(size: 10, weight: .semibold)); Text("Works") } }
                            .buttonStyle(BtnStyle(kind: .ok, small: true)).help(i["place"].str)
                        Button("Doesn't") { run("/api/seen", i, ["works": false]) }.buttonStyle(BtnStyle(small: true)).help(i["place"].str)
                    }
                }
                ForEach(Array(quiet.enumerated()), id: \.offset) { n, s in
                    let age = max(0, Calendar.current.dateComponents([.day], from: day(s["since"].str) ?? .now, to: .now).day ?? 0)
                    row(first: asks.isEmpty && eyes.isEmpty && n == 0, icon: AnyView(Image(systemName: "hourglass").font(.system(size: 12)).foregroundStyle(AMBER)),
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
