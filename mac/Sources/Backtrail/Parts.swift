import SwiftUI

private let AHEAD: CGFloat = 96

struct PartMark: Identifiable {
    enum Kind { case decision, built, open, suggested }
    let i: J
    let kind: Kind
    var id: String { i.id }
    let last: String
    var day: String { kind == .built ? builtOn(i, last) : String((i["source_ts"].s ?? i["created"].str).prefix(10)) }
    var tip: String {
        let k = switch kind { case .decision: "Decided"; case .built: "Built"; case .open: "To do"; case .suggested: "Suggested" }
        return "\(k), \(dayFmt(day)): \(youText(i["title"].str))"
    }
}

private func marks(_ p: J, _ byId: [String: J], _ last: String) -> [PartMark] {
    let gone = ["rejected", "parked", "superseded"]
    var out: [PartMark] = []
    for id in p["decisions"].arr.map(\.str) {
        if let i = byId[id], !gone.contains(i["state"].str), i["state"].str != "proposed" { out.append(PartMark(i: i, kind: .decision, last: last)) }
    }
    for id in p["steps"].arr.map(\.str) {
        guard let i = byId[id], !gone.contains(i["state"].str) else { continue }
        let st = i["state"].str
        out.append(PartMark(i: i, kind: Story.isDone(st) ? .built : st == "proposed" ? .suggested : .open, last: last))
    }
    return out.sorted { $0.day < $1.day }
}

struct MarkGlyph: View {
    let m: PartMark
    let color: Color
    var body: some View {
        Group {
            switch m.kind {
            case .decision: RoundedRectangle(cornerRadius: 2).fill(Color(hex: 0xd9d4ff).opacity(0.85)).frame(width: 9, height: 9).rotationEffect(.degrees(45))
            case .built: Circle().fill(color).frame(width: 12, height: 12).shadow(color: color.opacity(0.55), radius: 5)
            case .open: Circle().strokeBorder(color, lineWidth: 2).frame(width: 12, height: 12)
            case .suggested: Circle().strokeBorder(Color(hex: 0xa9a3ff), style: StrokeStyle(lineWidth: 1, dash: [2, 2])).frame(width: 12, height: 12)
            }
        }
        .frame(width: 12, height: 12)
        .help(m.tip)
    }
}

private struct PartTrack: View {
    let marks: [PartMark]
    let color: Color
    let t0: Double

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let span = max(40, w - AHEAD)
            let t1 = max(Date().timeIntervalSince1970, t0 + 86400)
            let past = marks.filter { $0.kind == .decision || $0.kind == .built }
            let ahead = marks.filter { $0.kind == .open || $0.kind == .suggested }
            let fit = max(1, Int((AHEAD - 24) / 15))
            let x = { (m: PartMark) -> CGFloat in
                let t = min(max(dayNumber(m.day) ?? t0, t0), t1)
                return CGFloat((t - t0) / (t1 - t0)) * (span - 12)
            }
            ZStack(alignment: .topLeading) {
                Rectangle().fill(Color.white.opacity(0.1)).frame(width: span, height: 1).offset(y: 19)
                Rectangle().fill(Color.clear).frame(width: 1, height: 26)
                    .overlay(Rectangle().stroke(Color.white.opacity(0.15), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))).offset(x: span + 6, y: 4)
                ForEach(past) { m in MarkGlyph(m: m, color: color).offset(x: x(m), y: m.kind == .decision ? 2 : 13) }
                ForEach(Array(ahead.prefix(fit).enumerated()), id: \.offset) { k, m in MarkGlyph(m: m, color: color).offset(x: span + 16 + CGFloat(k) * 15, y: 13) }
                if ahead.count > fit {
                    Text("+\(ahead.count - fit)").font(.system(size: 11.5)).foregroundStyle(Color.mut).offset(x: span + 16 + CGFloat(fit) * 15, y: 11)
                }
                if marks.isEmpty { Text("Nothing filed under this part").font(.system(size: 12.5)).foregroundStyle(Color.mut).offset(y: 11) }
            }
        }
        .frame(height: 30)
    }
}

private struct PartLane: View {
    @EnvironmentObject var store: Store
    let p: J
    let marks: [PartMark]
    let color: Color
    let t0: Double
    let open: Bool
    let toggle: () -> Void
    @State private var hover = false

    var body: some View {
        let steps = marks.filter { $0.kind != .decision }
        let kept = steps.filter { $0.kind != .suggested }
        let suggested = steps.count - kept.count
        let built = kept.filter { $0.kind == .built }.count
        let todo = steps.first { $0.kind == .open } ?? steps.first { $0.kind == .suggested }
        let latest = marks.last { $0.kind == .built || $0.kind == .decision }
        let decisions = marks.filter { $0.kind == .decision }
        VStack(alignment: .leading, spacing: 0) {
            Button(action: toggle) {
                HStack(alignment: .center, spacing: 24) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(p["name"].str).font(.system(size: 15, weight: .semibold))
                        if let g = p["goal"].s, !g.isEmpty {
                            Text(g).font(.system(size: 12.5)).foregroundStyle(Color.soft).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .frame(width: 300, alignment: .leading)
                    VStack(alignment: .leading, spacing: 6) {
                        PartTrack(marks: marks, color: color, t0: t0)
                        HStack(spacing: 12) {
                            if !kept.isEmpty {
                                Text("\(built) of \(kept.count) built").fontWeight(.medium)
                                    .foregroundStyle(built == kept.count ? color : Color.mut)
                            }
                            if suggested > 0 { Text("\(suggested) suggested").foregroundStyle(Color(hex: 0xa9a3ff)) }
                            if let todo {
                                (Text("Next here: ") + Text(youText(todo.i["title"].str)).foregroundStyle(Color.soft)).lineLimit(1)
                            } else if let latest {
                                (Text("Latest: ") + Text(youText(latest.i["title"].str)).foregroundStyle(Color.soft)).lineLimit(1)
                            }
                        }
                        .font(.system(size: 12.5)).foregroundStyle(Color.mut)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    Image(systemName: "chevron.down").font(.system(size: 12, weight: .semibold)).foregroundStyle(Color.mut)
                        .rotationEffect(.degrees(open ? 180 : 0))
                }
                .padding(.horizontal, 20).padding(.vertical, 16).contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if open {
                HStack(alignment: .top, spacing: 24) {
                    VStack(alignment: .leading, spacing: 7) {
                        Text("Steps").font(.system(size: 12.5, weight: .medium)).foregroundStyle(Color.mut)
                        if steps.isEmpty { Text("No steps.").font(.system(size: 12.5)).foregroundStyle(Color.mut) }
                        ForEach(steps.reversed()) { m in
                            HStack(alignment: .firstTextBaseline, spacing: 10) {
                                MarkGlyph(m: m, color: color)
                                Text(youText(m.i["title"].str)).foregroundStyle(m.kind == .built ? Color.soft : Color.ink)
                                    .fixedSize(horizontal: false, vertical: true)
                                Text(m.kind == .built ? dayFmt(m.day) : NEXT_LOOK[m.i["state"].str]?.0 ?? "")
                                    .font(.system(size: 11.5)).foregroundStyle(NEXT_LOOK[m.i["state"].str]?.1 ?? Color.mut)
                            }
                            .font(.system(size: 13.5))
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    VStack(alignment: .leading, spacing: 7) {
                        Text("Decisions that shape it").font(.system(size: 12.5, weight: .medium)).foregroundStyle(Color.mut)
                        if decisions.isEmpty { Text("No decisions.").font(.system(size: 12.5)).foregroundStyle(Color.mut) }
                        ForEach(decisions.reversed()) { m in
                            Button {
                                let sid = m.i["source_id"].int
                                if sid > 0 { store.go(.source(sid, chunk: m.i["chunk_id"].int > 0 ? m.i["chunk_id"].int : nil)) }
                            } label: {
                                HStack(alignment: .firstTextBaseline, spacing: 10) {
                                    MarkGlyph(m: m, color: color)
                                    Text(youText(m.i["title"].str)).foregroundStyle(Color.soft).fixedSize(horizontal: false, vertical: true)
                                    Text(dayFmt(m.day)).font(.system(size: 11.5)).foregroundStyle(Color.mut)
                                }
                                .font(.system(size: 13.5)).contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, 20).padding(.bottom, 18)
            }
        }
        .background(RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.white.opacity(open ? 0.035 : hover ? 0.025 : 0)))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(open ? Color.line2 : .clear, lineWidth: 1))
        .onHover { hover = $0 }
    }
}

struct PartsView: View {
    let d: J
    let color: Color
    @State private var open: String?

    var body: some View {
        let parts = d["recap"]["recap"]["parts"].arr
        let away = Set(d["recap"]["recap"]["elsewhere"].arr.map { $0["id"].str })
        let byId = Dictionary(d["items"].arr.filter { !away.contains($0.id) }.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let t0 = dayNumber(lifeStart(d) ?? "") ?? Date().timeIntervalSince1970
        if parts.isEmpty {
            Text("Parts come from the recap. Write one above to see what each part of the project is for.")
                .font(.system(size: 13.5)).foregroundStyle(Color.mut)
        } else {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 24) {
                    Color.clear.frame(width: 300, height: 14)
                    GeometryReader { geo in
                        let span = max(40, geo.size.width - AHEAD)
                        ZStack(alignment: .topLeading) {
                            Text("Started \(dayFmt(lifeStart(d)))")
                            Text("Today").frame(width: span, alignment: .trailing)
                            Text("Ahead").offset(x: span + 16)
                        }
                        .font(.system(size: 11.5)).foregroundStyle(Color.mut)
                    }
                    .frame(height: 14)
                    Color.clear.frame(width: 12, height: 14)
                }
                .padding(.horizontal, 20)
                ForEach(parts, id: \.["name"].str) { p in
                    let name = p["name"].str
                    PartLane(p: p, marks: marks(p, byId, d["recap"]["last"].str), color: color, t0: t0, open: open == name) {
                        withAnimation(.easeOut(duration: 0.15)) { open = open == name ? nil : name }
                    }
                }
                HStack(spacing: 20) {
                    legend(AnyView(Circle().fill(color).frame(width: 12, height: 12)), "Built")
                    legend(AnyView(Circle().strokeBorder(color, lineWidth: 2).frame(width: 12, height: 12)), "To do")
                    legend(AnyView(Circle().strokeBorder(Color(hex: 0xa9a3ff), style: StrokeStyle(lineWidth: 1, dash: [2, 2])).frame(width: 12, height: 12)), "Suggested")
                    legend(AnyView(RoundedRectangle(cornerRadius: 2).fill(Color(hex: 0xd9d4ff)).frame(width: 9, height: 9).rotationEffect(.degrees(45))), "Decided")
                }
                .font(.system(size: 12.5)).foregroundStyle(Color.mut).padding(.horizontal, 20).padding(.top, 10)
            }
        }
    }

    private func legend(_ v: AnyView, _ t: String) -> some View { HStack(spacing: 7) { v; Text(t) } }
}
