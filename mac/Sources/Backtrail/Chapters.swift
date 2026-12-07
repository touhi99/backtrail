import SwiftUI

func rangeText(_ a: String, _ b: String) -> String {
    if a == b { return dayFmt(a) }
    return a.prefix(7) == b.prefix(7) ? "\(Int(a.suffix(2)) ?? 0)–\(dayFmt(b))" : "\(dayFmt(a)) – \(dayFmt(b))"
}

private func dateOf(_ i: J) -> String { String((i["source_ts"].s ?? i["created"].str).prefix(10)) }

func chapterIndex(_ chs: [J], _ d: String) -> Int? {
    guard !chs.isEmpty, !d.isEmpty else { return nil }
    if let k = chs.firstIndex(where: { d >= $0["from"].str && d <= $0["to"].str }) { return k }
    return chs.lastIndex { $0["from"].str <= d } ?? 0
}

struct ChapterList: View {
    let d: J
    let color: Color
    let focus: Int?

    var body: some View {
        let chs = d["recap"]["recap"]["chapters"].arr
        let away = Set(d["recap"]["recap"]["elsewhere"].arr.map { $0["id"].str })
        let items = d["items"].arr.filter { !away.contains($0.id) }
        if chs.isEmpty {
            Text("The story comes from the recap. Write one above to see the chapters.").font(.system(size: 13.5)).foregroundStyle(Color.mut)
        } else {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(chs.enumerated()), id: \.offset) { k, c in
                    let mine = items.filter { chapterIndex(chs, dateOf($0)) == k }
                    let built = mine.filter { $0["type"].str == "step" && Story.isDone($0["state"].str) }
                    let decided = mine.filter { $0["type"].str == "decision" && $0["state"].str == "settled" && $0.id != c["turn"].str }
                    let prs = d["prs"].arr.filter { $0["state"].str == "MERGED" && chapterIndex(chs, String(($0["merged_on"].s.flatMap { $0.isEmpty ? nil : $0 } ?? $0["ts"].str).prefix(10))) == k }
                    let arts = d["artifacts"].arr.filter { !$0["title"].str.isEmpty && chapterIndex(chs, String($0["ts"].str.prefix(10))) == k }
                    let turn = c["turn"].str.isEmpty ? nil : d["items"].arr.first { $0.id == c["turn"].str }
                    HStack(alignment: .top, spacing: 16) {
                        Text("\(k + 1)").font(.system(size: 15, weight: .bold)).foregroundStyle(Color(hex: 0x0b0b12))
                            .frame(width: 40, height: 40).background(color, in: Circle())
                            .shadow(color: focus == k ? color : .clear, radius: 10)
                            .frame(maxHeight: .infinity, alignment: .top)
                            .background(alignment: .top) {
                                if k < chs.count - 1 { Rectangle().fill(color.opacity(0.25)).frame(width: 1).padding(.top, 44) }
                            }
                        VStack(alignment: .leading, spacing: 12) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(rangeText(c["from"].str, c["to"].str) + (k == chs.count - 1 ? ", now" : "")).font(.system(size: 12.5)).foregroundStyle(Color.mut)
                                Text(c["title"].str).font(.system(size: 19, weight: .semibold))
                                if !c["result"].str.isEmpty { Text(youText(c["result"].str)).font(.system(size: 15)).foregroundStyle(Color.soft) }
                            }
                            if let turn {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("The decision that set its direction, \(dayFmt(dateOf(turn)))").font(.system(size: 11.5, weight: .medium)).foregroundStyle(Color.mut)
                                    Text(youText(turn["title"].str)).font(.system(size: 13.5, weight: .medium))
                                    if let q = turn["quote"].s, !q.isEmpty {
                                        Text("“\(q.count > 180 ? String(q.prefix(180)) + "…" : q)”").font(.system(size: 12.5)).italic().foregroundStyle(Color.mut)
                                            .padding(.leading, 10).overlay(alignment: .leading) { Rectangle().fill(Color.line2).frame(width: 2) }
                                    }
                                }
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.horizontal, 16).padding(.vertical, 12).frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color.white.opacity(0.03), in: RoundedRectangle(cornerRadius: 12))
                                .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(Color.line, lineWidth: 1))
                            }
                            HStack(alignment: .top, spacing: 32) {
                                if !built.isEmpty { group("Built", built, diamond: false) }
                                if !decided.isEmpty { group("Decided", decided, diamond: true) }
                            }
                            if !prs.isEmpty || !arts.isEmpty {
                                FlowChips(prs: Array(prs.prefix(8)), arts: Array(arts.prefix(6)))
                            }
                        }
                        .padding(.top, 4).padding(.bottom, 30)
                    }
                    .id("chapter-\(k)")
                }
            }
        }
    }

    private func group(_ label: String, _ list: [J], diamond: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.system(size: 11.5, weight: .medium)).foregroundStyle(Color.mut)
            ForEach(Array(list.prefix(6)), id: \.id) { i in
                HStack(alignment: .firstTextBaseline, spacing: 9) {
                    if diamond {
                        RoundedRectangle(cornerRadius: 1).fill(Color(hex: 0xd9d4ff).opacity(0.7)).frame(width: 6, height: 6).rotationEffect(.degrees(45))
                    } else {
                        Circle().fill(color).frame(width: 7, height: 7)
                    }
                    Text(youText(i["title"].str)).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                }
                .font(.system(size: 13.5)).foregroundStyle(Color.soft)
            }
            if list.count > 6 { Text("and \(list.count - 6) more").font(.system(size: 11.5)).foregroundStyle(Color.mut) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct FlowChips: View {
    let prs: [J]
    let arts: [J]
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 220), spacing: 6, alignment: .leading)], alignment: .leading, spacing: 6) {
            ForEach(prs, id: \.["url"].str) { p in chip("arrow.triangle.merge", Color.accent, p["title"].s.flatMap { $0.isEmpty ? nil : $0 } ?? "#\(p["number"].int)", p["url"].str) }
            ForEach(arts, id: \.["id"].str) { a in chip("doc.text", BRAND_HI, a["title"].str, a["url"].str) }
        }
    }

    private func chip(_ icon: String, _ tint: Color, _ title: String, _ url: String) -> some View {
        Button { if let u = URL(string: url) { NSWorkspace.shared.open(u) } } label: {
            HStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 11)).foregroundStyle(tint)
                Text(title).lineLimit(1)
            }
            .font(.system(size: 11.5)).foregroundStyle(Color.soft).padding(.horizontal, 10).padding(.vertical, 5)
            .background(Color.white.opacity(0.05), in: Capsule())
        }
        .buttonStyle(.plain)
    }
}
