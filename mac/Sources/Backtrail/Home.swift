import SwiftUI

private let AMBER = Color(hex: 0xfbbf24)
private let ROWS = 5
private let STRIP = 14

private func dayBefore(_ today: String, _ back: Int) -> String {
    let base = utcDay.date(from: today) ?? .now
    return utcDay.string(from: base.addingTimeInterval(-Double(back) * 86400))
}

private func listed(_ names: [String]) -> String {
    names.count < 2 ? names.joined() : names.dropLast().joined(separator: ", ") + " and " + names[names.count - 1]
}

private func headline(_ projects: [J], _ today: String) -> String {
    let moved = projects.filter { $0["last"].str == today }.map { $0["thread"].str }
    if moved.count > 3 { return "\(moved.prefix(2).joined(separator: ", ")) and \(moved.count - 2) more moved forward today" }
    if !moved.isEmpty { return "\(listed(moved)) moved forward today" }
    guard let newest = projects.max(by: { $0["last"].str < $1["last"].str }), !newest["last"].str.isEmpty else { return "Nothing finished yet" }
    return "Nothing finished yet today. \(newest["thread"].str) moved last, on \(dayFmt(newest["last"].str))"
}

private func openText(_ p: J) -> String? {
    p["open"].isNull ? nil : "Worked on \(dayFmt(p["open"]["day"].str)), nothing finished yet: \(p["open"]["title"].str)"
}

struct HomeView: View {
    @EnvironmentObject var store: Store
    @State private var data: J? = API.cached("/api/home")

    var body: some View {
        ScrollView {
            if let data { content(data) } else { Color.clear.frame(height: 400) }
        }
        .task(id: store.tick) { await load() }
    }

    private func load() async {
        if let fresh = try? await API.get("/api/home") { data = fresh }
    }

    private func content(_ data: J) -> some View {
        let today = data["today"].str
        let projects = data["projects"].arr
        let rows = Array(projects.prefix(ROWS))
        let quieter = Array(projects.dropFirst(ROWS))
        let days = (0..<STRIP).map { dayBefore(today, STRIP - 1 - $0) }
        let most = max(1, rows.flatMap { p in days.map { p["days"][$0].int } }.max() ?? 1)
        let hues = colors(rows)
        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 24) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(projects.isEmpty ? "No projects yet" : headline(projects, today))
                        .font(.system(size: 36, weight: .bold)).tracking(-1)
                        .fixedSize(horizontal: false, vertical: true).frame(maxWidth: 760, alignment: .leading)
                    Text(projects.isEmpty ? "Run bt build in a terminal to read your sessions." : "Bars show finished changes per day. Open a project for its whole story.")
                        .font(.system(size: 15)).foregroundStyle(Color.soft)
                }
                Spacer(minLength: 0)
                Button { store.capture = .some(nil) } label: { Label("Jot", systemImage: "plus") }
                    .buttonStyle(BtnStyle(kind: .primary)).padding(.top, 6)
            }
            .padding(.bottom, 14)
            let loose = data["needs"].arr
            if !loose.isEmpty {
                VStack(alignment: .leading, spacing: 12) { ForEach(loose) { n in NeedLine(need: n, done: refresh) } }
                    .padding(.horizontal, 22).padding(.vertical, 16).frame(maxWidth: .infinity, alignment: .leading).panel()
            }
            ForEach(Array(rows.enumerated()), id: \.element["thread"].str) { i, p in
                ProjectRow(p: p, today: today, days: days, most: most, color: hues[i], done: refresh)
            }
            if !quieter.isEmpty {
                Text("Quieter lately").font(.system(size: 13.5)).foregroundStyle(Color.mut).padding(.top, 16)
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12, alignment: .top), count: 3), spacing: 12) {
                    ForEach(quieter, id: \.["thread"].str) { p in QuietCard(p: p) }
                }
            }
        }
        .padding(.horizontal, 32).padding(.top, 34).padding(.bottom, 44)
        .frame(maxWidth: 1120)
        .frame(maxWidth: .infinity)
    }

    private func refresh() {
        store.changed()
    }

    private func colors(_ rows: [J]) -> [Color] {
        let own = rows.map { p in store.moving.firstIndex { $0["name"].str == p["thread"].str }.map { $0 % HUES.count } }
        var spare = HUES.indices.filter { !own.contains($0) }
        return own.map { i in
            if let i { return HUES[i] }
            return spare.isEmpty ? Color.soft : HUES[spare.removeFirst()]
        }
    }
}

private struct ProjectRow: View {
    @EnvironmentObject var store: Store
    let p: J
    let today: String
    let days: [String]
    let most: Int
    let color: Color
    let done: () -> Void
    @State private var over = false

    var body: some View {
        let name = p["thread"].str
        let last = p["last"].str
        let needs = Array(p["needs"].arr.prefix(2))
        HStack(alignment: .center, spacing: 24) {
            VStack(alignment: .leading, spacing: 3) {
                Text(name).font(.system(size: 20, weight: .semibold)).tracking(-0.3).lineLimit(1)
                Text(last.isEmpty ? "Just started" : last == today ? "Today" : dayFmt(last)).font(.system(size: 12.5)).foregroundStyle(Color.mut)
            }
            .frame(width: 150, alignment: .leading)
            VStack(alignment: .leading, spacing: 8) {
                ForEach(p["latest"].arr, id: \.["line"].str) { x in
                    Text(x["line"].str).font(.system(size: 15.5)).fixedSize(horizontal: false, vertical: true)
                }
                if let open = openText(p) { Text(open).font(.system(size: 13.5)).foregroundStyle(Color.soft).fixedSize(horizontal: false, vertical: true) }
                ForEach(needs) { n in NeedLine(need: n, done: done) }
                if needs.isEmpty, !p["next"].isNull {
                    (Text("Next  ").fontWeight(.semibold).foregroundStyle(BRAND_HI) + Text(p["next"]["title"].str))
                        .font(.system(size: 13.5)).foregroundStyle(Color.soft).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            strip.frame(width: 250)
        }
        .padding(.horizontal, 22).padding(.vertical, 18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            if !needs.isEmpty {
                LinearGradient(colors: [AMBER.opacity(0.14), .clear], startPoint: .leading, endPoint: UnitPoint(x: 0.6, y: 0.5))
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            }
        }
        .panel()
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(needs.isEmpty ? Color.white.opacity(over ? 0.18 : 0) : AMBER.opacity(over ? 0.7 : 0.5)))
        .contentShape(Rectangle())
        .onTapGesture { store.go(.thread(name)) }
        .onHover { over = $0 }
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { store.go(.thread(name)) }
    }

    private var strip: some View {
        VStack(spacing: 6) {
            HStack(alignment: .bottom, spacing: 4) {
                ForEach(days, id: \.self) { day in
                    let n = p["days"][day].int
                    RoundedRectangle(cornerRadius: 3)
                        .fill(n > 0 ? color : Color.white.opacity(0.1))
                        .frame(height: n > 0 ? 52 * (0.22 + 0.78 * sqrt(Double(n) / Double(most))) : 4)
                        .shadow(color: n > 0 ? color.opacity(0.45) : .clear, radius: 5)
                        .help("\(dayFmt(day)): \(n) finished")
                }
            }
            .frame(height: 52, alignment: .bottom)
            HStack { Text(dayFmt(days.first)); Spacer(); Text("today") }.font(.system(size: 11.5)).foregroundStyle(Color.mut)
        }
    }
}

private struct NeedLine: View {
    @EnvironmentObject var store: Store
    let need: J
    let done: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            (Text("Needs you  ").fontWeight(.semibold).foregroundStyle(AMBER) + Text(need["text"].str))
                .font(.system(size: 13.5)).foregroundStyle(Color(hex: 0xffd98a)).fixedSize(horizontal: false, vertical: true)
            if need["kind"].str == "eyes" {
                Button("Works") { seen(true) }.buttonStyle(BtnStyle(kind: .ok, small: true))
                Button("Doesn’t") { seen(false) }.buttonStyle(BtnStyle(small: true))
            } else {
                Button("Answer") {
                    store.focusItem = need.id
                    store.go(.thread(need["thread"].str))
                }
                .buttonStyle(BtnStyle(small: true))
            }
        }
        .help(need["place"].str)
    }

    private func seen(_ works: Bool) {
        Task {
            _ = try? await API.post("/api/seen", ["id": need.id, "works": works])
            done()
        }
    }
}

private struct QuietCard: View {
    @EnvironmentObject var store: Store
    let p: J
    @State private var over = false

    var body: some View {
        let latest = p["latest"].arr.first.map { "\(dayFmt(p["last"].str)): \($0["line"].str)" }
        Button { store.go(.thread(p["thread"].str)) } label: {
            VStack(alignment: .leading, spacing: 4) {
                Text(p["thread"].str).font(.system(size: 15.5, weight: .semibold))
                Text(openText(p) ?? latest ?? "").font(.system(size: 13)).foregroundStyle(Color.soft).lineLimit(2).multilineTextAlignment(.leading)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 18).padding(.vertical, 14)
            .frame(maxWidth: .infinity, minHeight: 88, alignment: .topLeading)
            .contentShape(Rectangle())
            .panel()
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.white.opacity(over ? 0.18 : 0)))
        }
        .buttonStyle(.plain)
        .onHover { over = $0 }
    }
}
