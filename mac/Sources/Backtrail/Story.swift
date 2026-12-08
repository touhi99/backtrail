import Charts
import SwiftUI

func isDone(_ s: String) -> Bool { s == "done" || s == "looks_done" }

private func dayDate(_ s: String) -> Date {
    let f = DateFormatter()
    f.dateFormat = "yyyy-MM-dd"
    f.timeZone = TimeZone(identifier: "UTC")
    return f.date(from: String(s.prefix(10))) ?? .distantPast
}

private func clip(_ s: String, _ n: Int) -> String {
    guard s.count > n else { return s }
    let cut = s.prefix(n)
    return String(cut[..<(cut.lastIndex(of: " ") ?? cut.endIndex)]) + "…"
}

extension Calendar {
    static let utc: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = TimeZone(identifier: "UTC")!
        return c
    }()
}

extension ISO8601DateFormatter {
    static let day: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withFullDate]
        return f
    }()
}

struct PagedRows<Row: View>: View {
    @EnvironmentObject var store: Store
    @StateObject private var list: Paged
    let size: Int
    let row: (J) -> Row

    init(_ thread: String, _ name: String, size: Int, @ViewBuilder row: @escaping (J) -> Row) {
        _list = StateObject(wrappedValue: Paged(thread, name))
        self.size = size
        self.row = row
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(list.rows) { r in
                Divider().overlay(Color.line)
                row(r)
            }
            if list.total > list.rows.count {
                Divider().overlay(Color.line)
                Button("Show \(min(size, list.total - list.rows.count)) more") { Task { await list.more(size) } }
                    .buttonStyle(BtnStyle(kind: .ghost)).padding(.horizontal, 12).padding(.vertical, 8)
            }
        }
        .task(id: store.tick) { await list.load(size) }
    }
}

struct SettledView: View {
    @EnvironmentObject var store: Store
    @StateObject private var list: Paged

    init(thread: String) {
        _list = StateObject(wrappedValue: Paged(thread, "settled"))
    }

    var body: some View {
        let ok = list.top["ok"].int
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("What you settled").font(.system(size: 15, weight: .semibold))
                Text("\(list.total) decisions, \(ok) confirmed").font(.system(size: 12.5)).foregroundStyle(Color.mut)
            }
            if list.loaded && list.total == 0 { Text("No decisions yet.").font(.system(size: 13)).foregroundStyle(Color.mut) }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 270), spacing: 12, alignment: .top)], alignment: .leading, spacing: 12) {
                ForEach(Array(list.rows.enumerated()), id: \.offset) { _, x in
                    let item = x["item"].isNull ? nil : x["item"]
                    let you = x["you"].bool
                    let answer = x["answer"].bool
                    VStack(alignment: .leading, spacing: 8) {
                        Text(x["text"].str).font(.system(size: 14.5, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
                        if let q = x["quote"].s, !q.isEmpty {
                            Text(answer ? q : "“\(clip(q, 150))”").font(.system(size: 12.5)).italic().foregroundStyle(Color.mut)
                                .padding(.leading, 10).overlay(alignment: .leading) { Rectangle().fill(Color.line2).frame(width: 2) }
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        let also = item?["also"].arr ?? []
                        if !also.isEmpty {
                            Text("Also considered: " + alsoText(also))
                                .font(.system(size: 12.5)).foregroundStyle(Color.mut).lineLimit(2)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer(minLength: 0)
                        HStack(spacing: 8) {
                            Chip(text: answer ? (you ? "You answered" : "Claude answered") : you ? "You said" : "Claude",
                                 color: you ? .accent : .moving)
                            if x["ok"].bool { Text("✓ confirmed").foregroundStyle(Color.accent) }
                            Text(dayFmt(x["day"].s))
                            if let it = item { Spacer(minLength: 0); ItemActions(i: it) }
                        }
                        .font(.system(size: 11.5)).foregroundStyle(Color.mut)
                    }
                    .padding(14).frame(maxWidth: .infinity, minHeight: 120, alignment: .topLeading)
                    .background(Color.white.opacity(0.035), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(x["ok"].bool ? Color.accent.opacity(0.27) : .clear, lineWidth: 1))
                }
            }
            if list.total > list.rows.count {
                Button("Show \(min(12, list.total - list.rows.count)) more") { Task { await list.more(12) } }
                    .buttonStyle(.plain).font(.system(size: 12.5, weight: .medium)).foregroundStyle(Color.accent)
            }
        }
        .padding(20).panel(radius: 18)
        .task(id: store.tick) { await list.load(12) }
    }
}

struct MadeView: View {
    @EnvironmentObject var store: Store
    let d: J
    @StateObject private var list: Paged

    init(d: J) {
        self.d = d
        _list = StateObject(wrappedValue: Paged(d["thread"]["name"].str, "made"))
    }

    var body: some View {
        let total = d["counts"]["made"].int
        let made = list.loaded ? list.rows : d["made"].arr
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text("Made").font(.system(size: 15, weight: .semibold))
                Text("\(total)").font(.system(size: 12.5)).foregroundStyle(Color.mut)
            }
            if made.isEmpty { Text("Nothing made yet.").font(.system(size: 13)).foregroundStyle(Color.mut) }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 14)], alignment: .leading, spacing: 14) {
                ForEach(made) { m in
                    let commit = m["kind"].str == "commit"
                    Button { store.go(.source(m["id"].int, chunk: nil)) } label: {
                        VStack(alignment: .leading, spacing: 10) {
                            Image(systemName: commit ? "arrow.triangle.branch" : "doc.richtext")
                                .font(.system(size: 18)).foregroundStyle(commit ? Color.accent : Color.purple)
                                .frame(width: 38, height: 38)
                                .background((commit ? Color.accent : Color.purple).opacity(0.13), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                            Text(m["title"].str).font(.system(size: 13.5, weight: .medium)).lineLimit(2).multilineTextAlignment(.leading)
                            Text(commit ? "Commits, \(dayFmt(m["day"].s))" : dayFmt(m["day"].s)).font(.system(size: 12)).foregroundStyle(Color.mut)
                        }
                        .padding(14).frame(maxWidth: .infinity, minHeight: 130, alignment: .topLeading)
                        .background(Color.white.opacity(0.035), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).modifier(HoverLift())
                }
            }
            if total > made.count {
                Button("Show \(min(12, total - made.count)) more") { Task { if list.loaded { await list.more(12) } else { await list.load(made.count + 12) } } }
                    .buttonStyle(.plain).font(.system(size: 12.5, weight: .medium)).foregroundStyle(Color.accent)
            }
        }
        .padding(20).panel(radius: 18)
    }
}

struct SourcesView: View {
    @EnvironmentObject var store: Store
    let thread: String
    let total: Int

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Sources").font(.system(size: 15, weight: .semibold))
                Spacer()
                Text("\(total)").font(.system(size: 12.5)).foregroundStyle(Color.mut)
            }
            .padding(.horizontal, 20).padding(.top, 16).padding(.bottom, 8)
            PagedRows(thread, "sources", size: 15) { s in
                RowButton { store.go(.source(s["id"].int, chunk: nil)) } label: {
                    HStack(spacing: 12) {
                        Circle().fill(SOURCE_KIND_COLOR[s["kind"].str] ?? .mut).frame(width: 8, height: 8)
                        Text(s["title"].str).font(.system(size: 13.5)).lineLimit(1)
                        Spacer()
                        Text(dayFmt(s["last_ts"].s)).font(.system(size: 12)).foregroundStyle(Color.mut)
                    }
                }
            }
        }
        .panel(radius: 18)
    }
}

struct ArtifactsView: View {
    @EnvironmentObject var store: Store
    @Environment(\.openURL) private var openURL
    @StateObject private var list: Paged
    let total: Int

    init(thread: String, total: Int) {
        _list = StateObject(wrappedValue: Paged(thread, "artifacts"))
        self.total = total
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Artifacts").font(.system(size: 15, weight: .semibold))
                Spacer()
                Text("\(total)").font(.system(size: 12.5)).foregroundStyle(Color.mut)
            }
            .padding(.horizontal, 20).padding(.top, 16).padding(.bottom, 8)
            if total == 0 {
                Text("No artifact links found for this project.").font(.system(size: 13)).foregroundStyle(Color.mut)
                    .padding(.horizontal, 20).padding(.bottom, 20)
            }
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 240), spacing: 18, alignment: .top)], alignment: .leading, spacing: 20) {
                ForEach(list.rows) { a in
                    Button { if let u = URL(string: a["url"].str) { openURL(u) } } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            if a["source_id"].isNull {
                                RoundedRectangle(cornerRadius: 10).fill(Color(white: 0.08))
                                    .aspectRatio(16.0 / 10.0, contentMode: .fit)
                                    .overlay(Image(systemName: "doc").foregroundStyle(Color.mut))
                            } else {
                                ArtifactThumb(sourceID: a["source_id"].int)
                            }
                            Text(a["title"].str.isEmpty ? a["url"].str : a["title"].str)
                                .font(.system(size: 13, weight: .medium)).lineLimit(1)
                            Text(dayFmt(a["ts"].s)).font(.system(size: 12)).foregroundStyle(Color.mut)
                            if !a["about"].str.isEmpty {
                                Text(a["about"].str).font(.system(size: 12)).foregroundStyle(Color.mut).lineLimit(2)
                                    .multilineTextAlignment(.leading)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 20).padding(.bottom, 16)
            if list.total > list.rows.count {
                Divider().overlay(Color.line)
                Button("Show \(min(15, list.total - list.rows.count)) more") { Task { await list.more(15) } }
                    .buttonStyle(BtnStyle(kind: .ghost)).padding(.horizontal, 12).padding(.vertical, 8)
            }
        }
        .panel(radius: 18)
        .task(id: store.tick) { await list.load(15) }
    }
}
