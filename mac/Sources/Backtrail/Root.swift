import SwiftUI

struct RootView: View {
    @EnvironmentObject var store: Store
    @Environment(\.openURL) private var openURL

    var body: some View {
        HStack(spacing: 0) {
            Sidebar()
            main
                .background(Atmos(hues: store.moving.map { store.hue($0["name"].str) }))
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.white.opacity(0.07), lineWidth: 1))
                .padding([.top, .bottom, .trailing], 8)
        }
        .background(Color.side)
        .foregroundStyle(Color.ink)
        .task { await store.reload() }
        .sheet(isPresented: Binding(get: { store.capture != nil }, set: { if !$0 { store.capture = nil } })) {
            CaptureSheet(thread: store.capture ?? nil)
        }
        .sheet(item: $store.sheet) { s in
            VStack(spacing: 0) {
                HStack {
                    Spacer()
                    Button { store.sheet = nil } label: { Image(systemName: "xmark").font(.system(size: 11, weight: .semibold)) }
                        .buttonStyle(BtnStyle(kind: .ghost)).keyboardShortcut(.cancelAction).help("Close (Esc)")
                }
                .padding(.horizontal, 12).padding(.top, 10)
                switch s {
                case .search(let q, let t): SearchView(initial: q, scope: t)
                }
            }
            .frame(width: 1000, height: 720)
            .background(Color.bg)
            .environmentObject(store)
        }
    }

    @ViewBuilder private var main: some View {
        if store.offline {
            Offline()
        } else if store.today == nil {
            Color.clear.frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack(alignment: .leading, spacing: 0) {
                if let prev = store.back.last {
                    Button { store.goBack() } label: {
                        HStack(spacing: 4) {
                            Image(systemName: "chevron.left").font(.system(size: 11, weight: .semibold))
                            Text(prev.label).font(.system(size: 12.5)).lineLimit(1)
                        }
                    }
                    .buttonStyle(BtnStyle(kind: .ghost)).foregroundStyle(Color.mut).help("Back (⌘[)")
                    .padding(.leading, 12).padding(.top, 8)
                }
                switch store.page {
                case .home: HomeView()
                case .graph: GraphView()
                case .corrections: CorrectionsView()
                case .decisions(let name): DecisionsView(project: name).id(name)
                case .thread(let name): ThreadView(name: name).id(name)
                case .map(let name): MapView(thread: name).id(name)
                case .source(let id, let c): SourceView(id: id, chunk: c).id("\(id)-\(c ?? 0)")
                }
            }
        }
    }
}

struct Offline: View {
    @EnvironmentObject var store: Store
    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "bolt.horizontal.circle").font(.system(size: 34)).foregroundStyle(Color.mut)
            Text("Backtrail store not running").font(.system(size: 20, weight: .semibold))
            Text("Start it with `bt serve`, or load the dev.backtrail.serve login agent.")
                .font(.system(size: 13)).foregroundStyle(Color.mut)
            Button("Try again") { Task { await store.reload() } }.buttonStyle(BtnStyle(kind: .primary)).padding(.top, 6)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct Sidebar: View {
    @EnvironmentObject var store: Store
    @Environment(\.openURL) private var openURL
    @State private var showOthers = false
    @State private var query = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            HStack(spacing: 8) {
                TrailMark().stroke(Color.white, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                    .frame(width: 14, height: 14)
                    .frame(width: 26, height: 26)
                    .background(LinearGradient(colors: [Color(hex: 0xb0a4ff), Color(hex: 0x6a56ff)], startPoint: .topLeading, endPoint: .bottomTrailing), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(Color.white.opacity(0.25), lineWidth: 0.5))
                    .shadow(color: Color(hex: 0x7563ff).opacity(0.6), radius: 8, y: 3)
                Text("Backtrail").font(.system(size: 15, weight: .semibold))
                Spacer()
                Button { store.capture = .some(store.scope.isEmpty ? nil : store.scope) } label: {
                    Image(systemName: "plus").font(.system(size: 12, weight: .medium)).frame(width: 14)
                }
                .buttonStyle(BtnStyle(kind: .ghost, small: true)).help("New item")
            }
            .padding(.leading, 8).padding(.top, 34).padding(.bottom, 8)

            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass").font(.system(size: 11)).foregroundStyle(Color.mut)
                TextField(store.scope.isEmpty ? "Search" : "Search \(store.scope)", text: $query)
                    .textFieldStyle(.plain).font(.system(size: 12.5))
                    .onSubmit {
                        let q = query.trimmingCharacters(in: .whitespaces)
                        if !q.isEmpty { store.sheet = .search(q, thread: store.scope); query = "" }
                    }
            }
            .padding(.horizontal, 9).frame(height: 30)
            .background(Color.white.opacity(0.025), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(Color.line, lineWidth: 1))
            .padding(.bottom, 12)

            NavRow(icon: "house", label: "Home", active: store.page == .home) { store.go(.home) }
            NavRow(icon: "safari", label: "Explore", active: store.page == .graph) { store.go(.graph) }
            NavRow(icon: "arrow.uturn.backward.circle", label: "Corrections", active: store.page == .corrections) { store.go(.corrections) }

            Text("Projects").font(.system(size: 11.5, weight: .medium)).foregroundStyle(Color.mut)
                .padding(.horizontal, 10).padding(.top, 20).padding(.bottom, 5)
            ScrollView {
                VStack(alignment: .leading, spacing: 1) {
                    ForEach(store.moving, id: \.["name"].str) { t in threadRow(t, in: store.moving, color: store.hue(t["name"].str)) }
                    let others = store.threads.filter { $0["state"].str != "moving" && $0["name"].str != "Unsorted" }
                    if !others.isEmpty {
                        NavRow(icon: "chevron.right", label: showOthers ? "Fewer" : "\(others.count) more", active: false, small: true, muted: true, turn: showOthers) {
                            withAnimation(.easeOut(duration: 0.15)) { showOthers.toggle() }
                        }
                        if showOthers {
                            ForEach(["built", "parked", "open", "dropped"], id: \.self) { st in
                                let g = others.filter { $0["state"].str == st }
                                if !g.isEmpty {
                                    Text(STATE_NAME[st] ?? st).font(.system(size: 11.5)).foregroundStyle(Color.mut)
                                        .padding(.horizontal, 10).padding(.top, 10).padding(.bottom, 3)
                                    ForEach(g, id: \.["name"].str) { t in threadRow(t, in: g, color: STATE_COLOR[st] ?? .mut) }
                                }
                            }
                        }
                    }
                }
            }
            .scrollIndicators(.never)

            Spacer(minLength: 10)
        }
        .padding(.horizontal, 10)
        .frame(width: 232)
    }

    private func threadRow(_ t: J, in list: [J], color: Color) -> some View {
        let name = t["name"].str
        let parent = t["parent"].str
        let nested = !parent.isEmpty && list.contains { $0["name"].str == parent }
        return NavRow(dot: color, label: name, active: store.page == .thread(name), small: true) {
            store.go(.thread(name))
        }
        .padding(.leading, nested ? 16 : 0)
    }
}

struct NavRow: View {
    var icon: String? = nil
    var dot: Color? = nil
    var label: String
    var active: Bool
    var small = false
    var muted = false
    var turn = false
    var external = false
    var action: () -> Void
    @State private var hover = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                if let icon {
                    Image(systemName: icon).font(.system(size: icon == "chevron.right" ? 10 : 12.5, weight: icon == "chevron.right" ? .semibold : .regular))
                        .rotationEffect(.degrees(turn ? 90 : 0)).frame(width: 16).opacity(0.85)
                }
                if let dot { Dot(color: dot).shadow(color: dot.opacity(0.7), radius: 4).frame(width: 16) }
                Text(label).lineLimit(1)
                Spacer(minLength: 0)
                if external && hover {
                    Image(systemName: "arrow.up.right").font(.system(size: 10, weight: .semibold)).foregroundStyle(Color.mut)
                }
            }
            .font(.system(size: 13))
            .foregroundStyle(active || hover ? Color.ink : muted ? Color.mut : Color.soft)
            .padding(.horizontal, 10)
            .frame(height: small ? 28 : 30)
            .background {
                if active {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(LinearGradient(colors: [BRAND.opacity(0.2), BRAND.opacity(0.05)], startPoint: .leading, endPoint: .trailing))
                        .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(BRAND.opacity(0.2), lineWidth: 1))
                } else {
                    RoundedRectangle(cornerRadius: 7, style: .continuous).fill(hover ? Color.white.opacity(0.04) : .clear)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .help(external ? "Opens in the web app" : "")
    }
}
