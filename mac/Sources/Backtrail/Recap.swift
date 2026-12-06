import SwiftUI

let RECAP_STATUS: [String: (String, Color)] = [
    "active": ("Active", Color(hex: 0x34d399)),
    "paused": ("Paused", Color(hex: 0xfbbf24)),
    "done": ("Done", Color(hex: 0x60a5fa)),
    "dropped": ("Dropped", Color(hex: 0x8b8b95)),
]

let NEXT_LOOK: [String: (String, Color)] = [
    "proposed": ("Suggested", Color(hex: 0xa9a3ff)),
    "open": ("To do", Color(hex: 0xf1f0f7)),
    "doing": ("In progress", Color(hex: 0x60a5fa)),
    "looks_done": ("Built, check it", Color(hex: 0xfbbf24)),
]

func youText(_ t: String) -> String {
    var s = t
    for (a, b) in [("the owner's", "your"), ("Owner's", "Your"), ("owner's", "your"), ("The owner", "You"), ("the owner", "you"), ("Owner", "You"), ("owner", "you")] {
        s = s.replacingOccurrences(of: "\\b\(a)\\b", with: b, options: .regularExpression)
    }
    s = s.replacingOccurrences(of: "\\ban you\\b", with: "your", options: .regularExpression)
    for v in ["wants", "needs", "judges", "counts", "treats", "thinks", "prefers", "likes", "asks", "says", "uses", "approves", "merges", "decides",
              "reviews", "accepts", "checks", "sees", "gets", "keeps", "owns", "runs", "reads", "confirms", "rejects", "picks", "chooses", "plays", "types"] {
        s = s.replacingOccurrences(of: "\\b([Yy]ou) \(v)\\b", with: "$1 \(v.dropLast())", options: .regularExpression)
    }
    return s.replacingOccurrences(of: "\\b([Yy]ou) has\\b", with: "$1 have", options: .regularExpression)
}

func dayNumber(_ t: String) -> Double? {
    let f = DateFormatter()
    f.dateFormat = "yyyy-MM-dd"
    f.timeZone = TimeZone(identifier: "UTC")
    return f.date(from: String(t.prefix(10)))?.timeIntervalSince1970
}

func daysSince(_ t: String) -> Int {
    guard let d = dayNumber(t) else { return 0 }
    let today = dayNumber(ISO8601DateFormatter().string(from: Date())) ?? d
    return max(0, Int(((today - d) / 86400).rounded()))
}

func elapsedText(_ n: Int) -> String {
    n == 0 ? "today" : n == 1 ? "yesterday" : n < 60 ? "\(n) days ago" : n < 365 ? "\(Int((Double(n) / 30).rounded())) months ago" : "\(n / 365) year\(n >= 730 ? "s" : "") ago"
}

func headlineText(_ r: J) -> String {
    let h = r["headline"].str.replacingOccurrences(of: "^(?i)(active|done|dropped|paused)\\s*:\\s*", with: "", options: .regularExpression)
    return h.prefix(1).uppercased() + h.dropFirst()
}

func builtOn(_ i: J, _ last: String) -> String {
    let u = String((i["updated"].s ?? i["created"].str).prefix(10))
    return !last.isEmpty && u > last ? last : u
}

func lifeStart(_ d: J) -> String? {
    let sessions = d["sources"].arr.filter { $0["kind"].str == "session" && $0["first_ts"].str > "2000" }.map { String($0["first_ts"].str.prefix(10)) }
    let decided = d["items"].arr.filter { $0["type"].str == "decision" && $0["state"].str == "settled" }
        .map { String(($0["source_ts"].s ?? $0["created"].str).prefix(10)) }.filter { $0 > "2000" }
    return (sessions + decided).min()
}

func pickNext(_ d: J) -> [J] {
    let items = d["items"].arr
    let r = d["recap"]["recap"]
    let away = Set(r["elsewhere"].arr.map { $0["id"].str })
    let live = ["open", "doing", "looks_done", "proposed"]
    let wanted = r["next"].arr.compactMap { id in items.first { $0.id == id.str } }.filter { live.contains($0["state"].str) }
    let wantedIds = Set(wanted.map(\.id))
    let rest = items.filter { $0["type"].str == "step" && ["doing", "open", "looks_done"].contains($0["state"].str) && !away.contains($0.id) && !wantedIds.contains($0.id) }
        .sorted { a, b in
            let da = a["state"].str == "doing" ? 0 : 1, db = b["state"].str == "doing" ? 0 : 1
            return da != db ? da < db : a["created"].str > b["created"].str
        }
    return Array((wanted + rest).prefix(3))
}

struct LifeStrip: View {
    let d: J
    let color: Color
    let last: String

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            if let first = lifeStart(d), let t0 = dayNumber(first) {
                let today = dayNumber(ISO8601DateFormatter().string(from: Date())) ?? t0
                let t1 = max(today, t0 + 86400)
                let x = { (s: String) -> CGFloat in
                    let t = min(max(dayNumber(s) ?? t0, t0), t1)
                    return 4 + CGFloat((t - t0) / (t1 - t0)) * (w - 8)
                }
                let sessions = d["sources"].arr.filter { $0["kind"].str == "session" && $0["first_ts"].str > "2000" }.map { String($0["first_ts"].str.prefix(10)) }
                let per = Dictionary(grouping: sessions, by: { $0 }).mapValues(\.count)
                let mx = CGFloat(per.values.max() ?? 1)
                let decided = d["items"].arr.filter { $0["type"].str == "decision" && $0["state"].str == "settled" }
                    .map { String(($0["source_ts"].s ?? $0["created"].str).prefix(10)) }.filter { $0 > "2000" }
                let built = d["items"].arr.filter { $0["type"].str == "step" && Story.isDone($0["state"].str) }
                    .map { builtOn($0, last) }.filter { $0 > "2000" }
                let quiet = daysSince(last), qx = x(last), ax: CGFloat = 46
                let bar = max(2, min(6, (w - 8) / CGFloat((t1 - t0) / 86400) - 1))
                ZStack(alignment: .topLeading) {
                    if quiet >= 3 {
                        Hatch().fill(Color.white.opacity(0.07)).frame(width: max(0, w - 4 - qx), height: ax - 4)
                            .clipShape(RoundedRectangle(cornerRadius: 4)).offset(x: qx, y: 4)
                        if w - 4 - qx > 120 {
                            Text("Quiet for \(quiet) days").font(.system(size: 11.5, weight: .medium)).foregroundStyle(Color.soft).offset(x: qx + 10, y: 16)
                        }
                    }
                    Rectangle().fill(Color.white.opacity(0.11)).frame(width: w - 8, height: 1).offset(x: 4, y: ax)
                    ForEach(per.keys.sorted(), id: \.self) { s in
                        let h = 4 + CGFloat(per[s]!) / mx * 26
                        RoundedRectangle(cornerRadius: 1.5).fill(color.opacity(0.75)).frame(width: bar, height: h)
                            .shadow(color: color.opacity(0.4), radius: 3).offset(x: x(s) - bar / 2, y: ax - h)
                    }
                    ForEach(Array(decided.enumerated()), id: \.offset) { _, s in
                        RoundedRectangle(cornerRadius: 1).fill(Color(hex: 0xd9d4ff).opacity(0.8)).frame(width: 6, height: 6)
                            .rotationEffect(.degrees(45)).offset(x: x(s) - 3, y: 8)
                    }
                    ForEach(Array(built.enumerated()), id: \.offset) { _, s in
                        Circle().fill(Color(hex: 0x34d399)).overlay(Circle().strokeBorder(Color(hex: 0x0a0a11), lineWidth: 1.5))
                            .frame(width: 7, height: 7).offset(x: x(s) - 3.5, y: ax - 3.5)
                    }
                    Circle().fill(color).frame(width: 9, height: 9).shadow(color: color, radius: 5).offset(x: qx - 4.5, y: ax - 4.5)
                    Text("Started \(dayFmt(first))").font(.system(size: 11.5)).foregroundStyle(Color.mut).offset(y: 54)
                    Text("Last worked \(dayFmt(last))").font(.system(size: 11.5, weight: .medium)).foregroundStyle(color)
                        .fixedSize().frame(width: 140).offset(x: min(max(qx, 150), w - 60) - 70, y: 54)
                    if w - qx > 150 {
                        Text("Today").font(.system(size: 11.5)).foregroundStyle(Color.mut).frame(width: w, alignment: .trailing).offset(y: 54)
                    }
                }
            }
        }
        .frame(height: 74)
    }
}

struct Hatch: Shape {
    func path(in rect: CGRect) -> Path {
        var p = Path()
        var x = -rect.height
        while x < rect.width {
            p.addRect(CGRect(x: 0, y: 0, width: 1.6, height: rect.height * 1.5)
                .applying(CGAffineTransform(rotationAngle: .pi / 4)).applying(CGAffineTransform(translationX: x + rect.height, y: -2)))
            x += 6
        }
        return p
    }
}

struct NextCard: View {
    @EnvironmentObject var store: Store
    let i: J
    let part: String?
    @State private var busy = false

    var body: some View {
        let state = i["state"].str
        let look = NEXT_LOOK[state] ?? NEXT_LOOK["open"]!
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 8) {
                Text(look.0).font(.system(size: 11.5, weight: .semibold)).foregroundStyle(look.1)
                if let part {
                    Text(part).font(.system(size: 11.5)).foregroundStyle(Color.soft).lineLimit(1)
                        .padding(.horizontal, 6).padding(.vertical, 1).background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 5))
                }
                Spacer(minLength: 0)
                if state == "proposed" {
                    Button { act("/api/review", ["accept": true]) } label: { Label("Keep", systemImage: "checkmark") }.buttonStyle(BtnStyle(kind: .ok, small: true))
                    Button("Skip") { act("/api/review", ["accept": false, "park": true, "reason": "Skipped from the project page"]) }
                        .buttonStyle(BtnStyle(kind: .ghost, small: true)).help("Not needed. Kept on file, out of the list.")
                } else if state == "open" || state == "doing" {
                    Button { act("/api/tick") } label: { Label("Done", systemImage: "checkmark") }.buttonStyle(BtnStyle(kind: .ok, small: true))
                } else if state == "looks_done" {
                    Button { act("/api/tick") } label: { Label("It works", systemImage: "checkmark") }.buttonStyle(BtnStyle(kind: .ok, small: true))
                }
            }
            Text(youText(i["title"].str)).font(.system(size: 13.5, weight: .medium)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                .help(i["title"].str)
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
        .background(Color.white.opacity(0.025), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Color.line, lineWidth: 1))
        .opacity(busy ? 0.5 : 1).disabled(busy)
    }

    private func act(_ path: String, _ extra: [String: Any] = [:]) {
        busy = true
        Task {
            _ = try? await API.post(path, extra.merging(["id": i.id]) { a, _ in a })
            busy = false
            store.changed()
        }
    }
}

struct RecapCard: View {
    @EnvironmentObject var store: Store
    let d: J
    let color: Color
    let onSuggestions: () -> Void
    @State private var asked = false
    @State private var more = false
    @State private var showAway = false

    var body: some View {
        let view = d["recap"]
        let r = view["recap"]
        let has = !r.isNull
        let last = view["last"].s.flatMap { $0.isEmpty ? nil : $0 } ?? String(d["thread"]["last"].str.prefix(10))
        let days = daysSince(last)
        let cold = days >= 60
        let status = RECAP_STATUS[r["status"].str] ?? RECAP_STATUS["active"]!
        let next = pickNext(d)
        let partOf = Dictionary(r["parts"].arr.flatMap { p in p["steps"].arr.map { ($0.str, p["name"].str) } }, uniquingKeysWith: { a, _ in a })
        let shown = Set(next.map(\.id))
        let live = ["rejected", "parked", "superseded"]
        let suggestions = d["items"].arr.filter { $0["type"].str == "step" && $0["state"].str == "proposed" && !live.contains($0["state"].str) && !shown.contains($0.id) }.count
        let away = r["elsewhere"].arr.filter { e in d["items"].arr.contains { $0.id == e["id"].str } }
        let awayTo = Array(Set(away.map { $0["to"].str })).sorted()
        let running = asked || view["running"].bool

        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 12) {
                    HStack(spacing: 6) {
                        Circle().fill(status.1).frame(width: 6, height: 6).shadow(color: status.1, radius: 4)
                        Text(has ? status.0 : "No recap yet").font(.system(size: 12.5, weight: .semibold))
                    }
                    .foregroundStyle(status.1).padding(.horizontal, 10).padding(.vertical, 4)
                    .background(status.1.opacity(0.11), in: Capsule()).overlay(Capsule().strokeBorder(status.1.opacity(0.2), lineWidth: 1))
                    if !last.isEmpty { Text("Last worked \(dayFmt(last)), \(elapsedText(days))").font(.system(size: 12.5)).foregroundStyle(Color.soft) }
                }
                Text(has ? headlineText(r) : (d["decided"].arr.first.map { "Latest decision: \($0["title"].str)" } ?? d["thread"]["summary"].str))
                    .font(.system(size: 28, weight: .bold)).tracking(-0.6).lineSpacing(2)
                    .fixedSize(horizontal: false, vertical: true).frame(maxWidth: 900, alignment: .leading).padding(.top, 16)
                if has, cold, let w = r["what"].s, !w.isEmpty {
                    Text(w).font(.system(size: 16)).foregroundStyle(Color.soft).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: 820, alignment: .leading).padding(.top, 12)
                }
                LifeStrip(d: d, color: color, last: last).padding(.top, 24)
            }
            .padding(.horizontal, 32).padding(.top, 28).padding(.bottom, 10)

            Divider().overlay(Color.line)
            HStack(alignment: .top, spacing: 0) {
                VStack(alignment: .leading, spacing: 16) {
                    if has {
                        let all = [("what", "What it is"), ("stands", "Where it stands"), ("stopped", "When you stopped")]
                            .map { ($0.0, $0.1, r[$0.0].str) }.filter { !$0.2.isEmpty }
                        let lead = days >= 60 ? ["stopped"] : days >= 7 ? [r["stopped"].str.isEmpty ? "stands" : "stopped"] : ["stands"]
                        let rest = all.filter { !lead.contains($0.0) && !($0.0 == "what" && cold) }
                        ForEach(all.filter { lead.contains($0.0) }, id: \.0) { f in fact(f.1, f.2) }
                        if more { ForEach(rest, id: \.0) { f in fact(f.1, f.2) } }
                        if !rest.isEmpty {
                            Button { withAnimation(.easeOut(duration: 0.15)) { more.toggle() } } label: {
                                HStack(spacing: 6) {
                                    Text(more ? "Show less" : "Also: " + rest.map { $0.1.lowercased() }.joined(separator: ", "))
                                    Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold)).rotationEffect(.degrees(more ? 180 : 0))
                                }
                                .font(.system(size: 12.5, weight: .medium)).foregroundStyle(Color.soft)
                                .padding(.horizontal, 12).frame(height: 26).overlay(Capsule().strokeBorder(Color.line2, lineWidth: 1)).contentShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    } else {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("A recap says what this project is, where it stands and how to pick it up, written from its own sessions and decisions.")
                                .font(.system(size: 13.5)).foregroundStyle(Color.soft).fixedSize(horizontal: false, vertical: true)
                            Button { write() } label: { Label(running ? "Writing the recap" : "Write a recap", systemImage: running ? "hourglass" : "sparkles") }
                                .buttonStyle(BtnStyle(kind: .primary)).disabled(running)
                        }
                        .padding(16).overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.line2, style: StrokeStyle(lineWidth: 1, dash: [4, 3])))
                    }
                }
                .padding(.horizontal, 32).padding(.vertical, 22).frame(maxWidth: .infinity, alignment: .leading)

                Divider().overlay(Color.line)
                VStack(alignment: .leading, spacing: 12) {
                    Text(days >= 7 || r["status"].str == "paused" ? "Pick it up" : "Up next").font(.system(size: 15, weight: .semibold))
                    if let s = r["restart"].s, !s.isEmpty { Text(s).font(.system(size: 13.5)).foregroundStyle(Color.soft).fixedSize(horizontal: false, vertical: true) }
                    if next.isEmpty {
                        Text(["done", "dropped"].contains(r["status"].str) ? "Nothing open. This project is closed." : "No open step.")
                            .font(.system(size: 13.5)).foregroundStyle(Color.mut)
                    }
                    ForEach(next, id: \.id) { i in NextCard(i: i, part: partOf[i.id]) }
                    if suggestions > 0 {
                        Button(action: onSuggestions) {
                            Label("\(suggestions) more suggestion\(suggestions > 1 ? "s" : "") to keep or skip", systemImage: "arrow.right")
                                .labelStyle(TrailingIcon()).font(.system(size: 12.5, weight: .medium)).foregroundStyle(BRAND_HI)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 24).padding(.vertical, 20).frame(width: 380, alignment: .leading)
                .background(Color.black.opacity(0.2))
            }
            .fixedSize(horizontal: false, vertical: true)

            if has || !away.isEmpty {
                Divider().overlay(Color.line)
                HStack(spacing: 14) {
                    if has { Text("Recap written \(dayFmt(view["written"].s)) from this project's sessions and decisions.") }
                    if has, !view["fresh"].bool, !running {
                        Button { write() } label: { Label("Newer work since then. Rewrite it", systemImage: "arrow.clockwise") }
                            .buttonStyle(.plain).foregroundStyle(Color.soft)
                    }
                    if has, running { Label("Rewriting", systemImage: "hourglass").foregroundStyle(Color.soft) }
                    Spacer(minLength: 0)
                    if !away.isEmpty {
                        Button { withAnimation(.easeOut(duration: 0.15)) { showAway.toggle() } } label: {
                            HStack(spacing: 8) {
                                Circle().fill(Color.open).frame(width: 6, height: 6)
                                Text("\(away.count) item\(away.count > 1 ? "s" : "") here look\(away.count > 1 ? "" : "s") like \(awayTo.joined(separator: " and "))")
                                Image(systemName: "chevron.down").font(.system(size: 10, weight: .semibold)).rotationEffect(.degrees(showAway ? 180 : 0))
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .font(.system(size: 12.5)).foregroundStyle(Color.mut)
                .padding(.horizontal, 32).padding(.vertical, 12)
                if showAway {
                    VStack(alignment: .trailing, spacing: 6) {
                        ForEach(away, id: \.["id"].str) { e in
                            HStack(spacing: 12) {
                                Text(youText(d["items"].arr.first { $0.id == e["id"].str }?["title"].str ?? e["id"].str))
                                    .font(.system(size: 13.5)).foregroundStyle(Color.soft).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                                Button("Move to \(e["to"].str)") { move([e]) }.buttonStyle(BtnStyle(small: true))
                            }
                            .padding(.horizontal, 12).padding(.vertical, 8)
                            .background(Color.white.opacity(0.03), in: RoundedRectangle(cornerRadius: 8))
                        }
                        if away.count > 1 { Button("Move all \(away.count)") { move(away) }.buttonStyle(BtnStyle(small: true)) }
                    }
                    .padding(.horizontal, 32).padding(.bottom, 14)
                }
            }
        }
        .background {
            ZStack {
                LinearGradient(colors: [Color(hex: 0x15151f), Color(hex: 0x0f0f17)], startPoint: .top, endPoint: .bottom)
                RadialGradient(colors: [color.opacity(0.13), .clear], center: .topLeading, startRadius: 0, endRadius: 620)
            }
            .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
            .shadow(color: .black.opacity(0.45), radius: 24, y: 14)
        }
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Color.white.opacity(0.1), lineWidth: 1))
        .task(id: running) {
            guard running else { return }
            for _ in 0..<45 {
                try? await Task.sleep(nanoseconds: 4_000_000_000)
                store.changed()
            }
            asked = false
        }
        .onChange(of: view["written"].str) { asked = false }
    }

    private func fact(_ label: String, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 16) {
            Text(label).font(.system(size: 12.5, weight: .medium)).foregroundStyle(Color.mut).frame(width: 128, alignment: .leading)
            Text(text).font(.system(size: 14.5)).foregroundStyle(Color.ink.opacity(0.9)).lineSpacing(3).fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func write() {
        asked = true
        Task { _ = try? await API.post("/api/recap", ["thread": d["thread"]["name"].str]); store.changed() }
    }

    private func move(_ away: [J]) {
        Task {
            for e in away { _ = try? await API.post("/api/move", ["id": e["id"].str, "thread": e["to"].str]) }
            store.changed()
        }
    }
}

struct TrailingIcon: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 5) { configuration.title; configuration.icon.font(.system(size: 11, weight: .semibold)) }
    }
}
