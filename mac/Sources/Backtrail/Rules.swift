import SwiftUI

struct RulesView: View {
    @EnvironmentObject var store: Store
    let d: J
    let story: Story
    let color: Color

    var body: some View {
        let items = d["items"].arr
        let rules = d["recap"]["recap"]["rules"].arr.compactMap { r -> (J, String)? in
            guard let i = items.first(where: { $0.id == r["id"].str }) else { return nil }
            return (i, r["why"].str)
        }
        let fallback = rules.isEmpty ? Array(d["decided"].arr.prefix(5)) : []
        let turns = Array(story.turns.suffix(4).reversed())
        VStack(alignment: .leading, spacing: 24) {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 14, alignment: .top)], alignment: .leading, spacing: 14) {
                ForEach(rules, id: \.0.id) { i, why in
                    card(title: i["title"].str, why: why, quote: i["quote"].s, day: i["source_ts"].s ?? i["created"].str, source: i)
                }
                ForEach(fallback, id: \.id) { x in
                    card(title: x["title"].str, why: "", quote: nil, day: x["day"].str, source: x)
                }
            }
            if !turns.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Where you changed course").font(.system(size: 15, weight: .semibold))
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 360), spacing: 12, alignment: .top)], alignment: .leading, spacing: 12) {
                        ForEach(Array(turns.enumerated()), id: \.offset) { _, t in
                            HStack(alignment: .top, spacing: 12) {
                                Image(systemName: "arrow.uturn.backward").font(.system(size: 13, weight: .semibold)).foregroundStyle(Color.open)
                                    .frame(width: 28, height: 28).background(Color.open.opacity(0.15), in: RoundedRectangle(cornerRadius: 8))
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(youText(t.old)).foregroundStyle(Color.mut).strikethrough(color: Color.dropped.opacity(0.6))
                                    Text(youText(t.new))
                                    Text(dayFmt(t.day)).font(.system(size: 11.5)).foregroundStyle(Color.mut)
                                }
                                .font(.system(size: 13.5)).fixedSize(horizontal: false, vertical: true)
                                Spacer(minLength: 0)
                            }
                            .padding(14).background(Color.white.opacity(0.03), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }
                    }
                }
            }
            Button { store.go(.decisions(d["thread"]["name"].str)) } label: {
                Label("Every decision, with what replaced what", systemImage: "arrow.right").labelStyle(TrailingIcon())
                    .font(.system(size: 12.5, weight: .medium)).foregroundStyle(BRAND_HI)
            }
            .buttonStyle(.plain)
        }
    }

    private func card(title: String, why: String, quote: String?, day: String, source: J) -> some View {
        Button {
            let sid = source["source_id"].int
            if sid > 0 { store.go(.source(sid, chunk: source["chunk_id"].int > 0 ? source["chunk_id"].int : nil)) }
        } label: {
            VStack(alignment: .leading, spacing: 10) {
                Capsule().fill(color).frame(width: 32, height: 4).shadow(color: color, radius: 6)
                Text(youText(title)).font(.system(size: 15.5, weight: .semibold)).fixedSize(horizontal: false, vertical: true)
                if !why.isEmpty { Text(youText(why)).font(.system(size: 13.5)).foregroundStyle(Color.soft).fixedSize(horizontal: false, vertical: true) }
                if let q = quote, !q.isEmpty {
                    Text("“\(q.count > 140 ? String(q.prefix(140)) + "…" : q)”").font(.system(size: 12.5)).italic().foregroundStyle(Color.mut)
                        .padding(.leading, 10).overlay(alignment: .leading) { Rectangle().fill(Color.line2).frame(width: 2) }
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
                Text("Decided \(dayFmt(day))").font(.system(size: 11.5)).foregroundStyle(Color.mut)
            }
            .padding(20).frame(maxWidth: .infinity, minHeight: 150, alignment: .topLeading)
            .background(Color.white.opacity(0.03), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Color.line, lineWidth: 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
