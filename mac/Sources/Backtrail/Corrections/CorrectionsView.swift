import Charts
import SwiftUI

private let neutral = Color.white.opacity(0.3)

private let kindStyle: [(key: String, label: String, color: Color, hint: String)] = [
    ("off_target", "Off target", Color(hex: 0x818cf8), "Not what was wanted, or not good enough"),
    ("misread", "Misread you", Color(hex: 0xc084fc), "Misunderstood the request or lost context it had"),
    ("unchecked", "Didn’t check", Color(hex: 0x22d3ee), "Said it was done or working without checking"),
    ("overreach", "Did too much", Color(hex: 0xf0abfc), "Did or planned something not asked for"),
    ("unresearched", "Didn’t research", Color(hex: 0x60a5fa), "Answered from memory instead of checking"),
    ("too_much", "Too long", Color(hex: 0x94a3b8), "Too much text, too many steps or too costly"),
]

private let verdictText: [String: (String, Color)] = [
    "fewer": ("Fewer corrections", Color.accent),
    "more": ("More corrections", Color.dropped),
    "no_change": ("No clear change", Color.soft),
    "too_early": ("Too early to tell", Color.soft),
    "no_baseline": ("Too little before it to compare", Color.soft),
]

private func pct(_ n: Int, _ d: Int) -> Int { d > 0 ? n * 100 / d : 0 }

private let dayParse: DateFormatter = {
    let f = DateFormatter()
    f.dateFormat = "yyyy-MM-dd"
    f.locale = Locale(identifier: "en_US_POSIX")
    return f
}()

private func date(_ day: String) -> Date { dayParse.date(from: String(day.prefix(10))) ?? .distantPast }

private func weekOf(_ day: String) -> String {
    var cal = Calendar(identifier: .gregorian)
    cal.firstWeekday = 2
    let d = date(day)
    let start = cal.dateInterval(of: .weekOfYear, for: d)?.start ?? d
    return dayParse.string(from: start)
}

struct CorrectionsView: View {
    @EnvironmentObject var store: Store
    @State private var data: J? = API.cached("/api/corrections")
    @State private var kind = Snapshot.env["BACKTRAIL_KIND"]
    @State private var week: String?
    @State private var change: String?
    @State private var hover: String?
    @State private var msgs: J?

    private var active: Bool { kind != nil || week != nil }
    private var query: String {
        "/api/corrections/messages?kind=\(API.q(kind ?? ""))&thread=&week=\(API.q(week ?? ""))"
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text("Corrections").font(.system(size: 28, weight: .semibold)).tracking(-0.4)
                    if let d = data {
                        if d["days"].arr.isEmpty {
                            Text("Nothing tagged yet. Run skill/corrections.sh; the sweep keeps it current.")
                                .font(.system(size: 14)).foregroundStyle(Color.soft)
                                .padding(24).frame(maxWidth: .infinity, alignment: .leading).panel(radius: 20)
                        } else {
                            daily(d)
                            kinds(d)
                            if active { messages.id("messages") }
                        }
                    }
                }
                .padding(.horizontal, 32).padding(.top, 30).padding(.bottom, 44)
                .frame(maxWidth: 1080)
                .frame(maxWidth: .infinity)
            }
            .background(PageGlow())
            .task(id: store.tick) { data = try? await API.get("/api/corrections") }
            .task(id: active ? query : "") {
                guard active else { msgs = nil; return }
                msgs = try? await API.get(query)
                withAnimation(.easeOut(duration: 0.25)) { proxy.scrollTo("messages", anchor: .top) }
            }
        }
    }

    private func pick(kind k: String? = nil, week w: String? = nil) {
        withAnimation(.easeOut(duration: 0.15)) {
            if (k == nil || kind == k) && (w == nil || week == w) {
                if k != nil { kind = nil }
                if w != nil { week = nil }
            } else {
                if let k { kind = k }
                if let w { week = w }
            }
        }
    }

    private func daily(_ d: J) -> some View {
        let days = d["days"].arr
        let changes = d["changes"].arr
        let band = d["band"]
        let today = Calendar.current.startOfDay(for: .now)
        let ago = { (n: Int) in Calendar.current.date(byAdding: .day, value: -n, to: today) ?? today }
        let span = { (from: Date, to: Date) -> (Int, Int) in
            let ds = days.filter { let d = date($0["day"].str); return d > from && d <= to }
            return (ds.reduce(0) { $0 + $1["corrections"].int }, ds.reduce(0) { $0 + $1["turns"].int })
        }
        let now7 = span(ago(7), today), prev7 = span(ago(14), ago(7))
        let rate = pct(now7.0, now7.1)
        let delta = prev7.1 > 0 ? rate - pct(prev7.0, prev7.1) : nil
        let low = band["low"].int, high = band["high"].int
        let hasBand = band["days"].int > 0
        let shown = changes.first { $0["day"].str == change } ?? changes.last
        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text("\(rate)%").font(.system(size: 44, weight: .semibold)).monospacedDigit()
                VStack(alignment: .leading, spacing: 2) {
                    Text("of your replies corrected the agent in the last 7 days").font(.system(size: 14))
                    if let delta {
                        Text(delta == 0 ? "same as the week before" : "\(delta < 0 ? "▼" : "▲") \(abs(delta)) pts on the week before")
                            .font(.system(size: 13, weight: .semibold)).monospacedDigit()
                            .foregroundStyle(delta < 0 ? Color.accent : delta > 0 ? Color.dropped : Color.soft)
                    }
                    if hasBand {
                        Text(rate < low ? "Below the usual \(low)–\(high)%" : rate > high ? "Above the usual \(low)–\(high)%" : "Inside the usual \(low)–\(high)%")
                            .font(.system(size: 13)).foregroundStyle(rate < low ? Color.accent : rate > high ? Color.dropped : Color.mut)
                    }
                }
                Spacer()
            }
            chart(days, changes: changes, band: hasBand ? (low, high) : nil, selected: shown?["day"].str)
                .frame(height: 230)
            if let c = shown { changeCard(c) }
        }
        .padding(20).panel(radius: 20)
    }

    private func chart(_ days: [J], changes: [J], band: (Int, Int)?, selected: String?) -> some View {
        let first = days.first.map { date($0["day"].str) } ?? .now
        let last = Calendar.current.date(byAdding: .day, value: 1, to: days.last.map { date($0["day"].str) } ?? .now) ?? .now
        return Chart {
            if let band {
                RectangleMark(xStart: .value("from", first), xEnd: .value("to", last),
                              yStart: .value("low", band.0), yEnd: .value("high", band.1))
                    .foregroundStyle(Color.white.opacity(0.06))
            }
            ForEach(missing(days), id: \.self) { d in
                BarMark(x: .value("Day", d, unit: .day), yStart: .value("Rate", 0), yEnd: .value("Rate", 1.5))
                    .foregroundStyle(Color.white.opacity(0.15))
            }
            ForEach(days, id: \.["day"].str) { day in
                let r = pct(day["corrections"].int, day["turns"].int)
                let color = band.map { r < $0.0 ? Color.accent : r > $0.1 ? Color.dropped : neutral } ?? neutral
                if day["turns"].int < 10 {
                    PointMark(x: .value("Day", date(day["day"].str), unit: .day), y: .value("Rate", r))
                        .symbol(.circle).symbolSize(28)
                        .foregroundStyle(color.opacity(0.6))
                } else {
                    BarMark(x: .value("Day", date(day["day"].str), unit: .day), y: .value("Rate", r))
                        .foregroundStyle(color.opacity(hover == day["day"].str ? 1 : 0.85))
                        .cornerRadius(3)
                }
            }
            ForEach(changes, id: \.["day"].str) { c in
                let on = c["day"].str == selected
                RuleMark(x: .value("Change", date(c["day"].str), unit: .day))
                    .foregroundStyle(Color.white.opacity(on ? 0.9 : 0.35))
                    .lineStyle(StrokeStyle(lineWidth: on ? 2 : 1, dash: on ? [] : [3, 3]))
                    .annotation(position: .top, spacing: 2) {
                        Image(systemName: "flag.fill").font(.system(size: on ? 11 : 9))
                            .foregroundStyle(on ? Color.ink : Color.mut)
                    }
            }
        }
        .chartYScale(domain: 0...100)
        .chartYAxis {
            AxisMarks(values: [0, 25, 50, 75, 100]) { v in
                AxisGridLine().foregroundStyle(Color.white.opacity(0.05))
                AxisValueLabel { Text("\(v.as(Int.self) ?? 0)%").font(.system(size: 11)).foregroundStyle(Color.mut) }
            }
        }
        .chartXAxis {
            AxisMarks(values: .stride(by: .day, count: 7)) { v in
                AxisValueLabel { Text(v.as(Date.self).map { dayFmt(dayParse.string(from: $0)) } ?? "").font(.system(size: 11)).foregroundStyle(Color.mut) }
            }
        }
        .chartOverlay { proxy in
            GeometryReader { g in
                Rectangle().fill(.clear).contentShape(Rectangle())
                    .onContinuousHover { phase in
                        if case .active(let p) = phase, let frame = proxy.plotFrame,
                           let at: Date = proxy.value(atX: p.x - g[frame].origin.x) {
                            hover = dayParse.string(from: at)
                        } else {
                            hover = nil
                        }
                    }
                    .gesture(SpatialTapGesture().onEnded { tap in
                        guard let frame = proxy.plotFrame, let at: Date = proxy.value(atX: tap.location.x - g[frame].origin.x) else { return }
                        let day = dayParse.string(from: at)
                        let near = changes.min { abs(date($0["day"].str).timeIntervalSince(at)) < abs(date($1["day"].str).timeIntervalSince(at)) }
                        if let near, abs(date(near["day"].str).timeIntervalSince(at)) < 86_400 * 0.75 {
                            withAnimation(.easeOut(duration: 0.15)) { change = near["day"].str }
                        } else if days.contains(where: { $0["day"].str == day }) {
                            pick(week: weekOf(day))
                        }
                    })
                if let h = hover, let frame = proxy.plotFrame, let x = proxy.position(forX: date(h)) {
                    let day = days.first { $0["day"].str == h }
                    Text(day.map { "\(dayFmt(h)) · \(pct($0["corrections"].int, $0["turns"].int))% of \($0["turns"].int) replies" } ?? "\(dayFmt(h)) · no replies")
                        .font(.system(size: 11.5, weight: .medium)).monospacedDigit()
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(Color.bg.opacity(0.92), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .fixedSize()
                        .position(x: g[frame].origin.x + x + 20, y: g[frame].origin.y + 10)
                        .allowsHitTesting(false)
                }
            }
        }
        .help("Each bar is one day; a dot is a day with under 10 replies. The band is the middle half of days. Flags mark setup changes: click one for its effect, or a bar for that week's corrections")
    }

    private func missing(_ days: [J]) -> [Date] {
        guard let first = days.first.map({ date($0["day"].str) }) else { return [] }
        let have = Set(days.map { $0["day"].str })
        let today = Calendar.current.startOfDay(for: .now)
        return stride(from: 0, through: Int(today.timeIntervalSince(first) / 86_400), by: 1).compactMap {
            let d = Calendar.current.date(byAdding: .day, value: $0, to: first) ?? first
            return have.contains(dayParse.string(from: d)) ? nil : d
        }
    }

    private func changeCard(_ c: J) -> some View {
        let before = pct(c["before"]["corrections"].int, c["before"]["turns"].int)
        let after = pct(c["after"]["corrections"].int, c["after"]["turns"].int)
        let v = verdictText[c["verdict"].str] ?? ("", Color.soft)
        return HStack(alignment: .center, spacing: 16) {
            Image(systemName: "flag.fill").font(.system(size: 13)).foregroundStyle(Color.ink)
            VStack(alignment: .leading, spacing: 6) {
                Text(dayFmt(c["day"].str) + " – " + (c["end"].str.prefix(10) >= dayParse.string(from: .now) ? "now" : dayFmt(String(c["end"].str.prefix(10)))))
                    .font(.system(size: 12.5)).foregroundStyle(Color.mut)
                FlowLabels(labels: c["files"].arr.map(\.str))
            }
            Spacer(minLength: 12)
            HStack(spacing: 10) {
                rateBox("before", before, c["before"]["turns"].int)
                Image(systemName: "arrow.right").font(.system(size: 11, weight: .semibold)).foregroundStyle(Color.mut)
                rateBox("after", after, c["after"]["turns"].int)
            }
            Text(v.0).font(.system(size: 13.5, weight: .semibold)).foregroundStyle(v.1).frame(width: 150, alignment: .leading)
        }
        .padding(14)
        .background(Color.white.opacity(0.035), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Color.line2, lineWidth: 1))
        .help("Corrections in the 7 days before the change against the days after it, up to the next change")
    }

    private func rateBox(_ label: String, _ rate: Int, _ n: Int) -> some View {
        VStack(spacing: 1) {
            Text("\(rate)%").font(.system(size: 18, weight: .semibold)).monospacedDigit()
            Text("\(label) · \(n)").font(.system(size: 11)).monospacedDigit().foregroundStyle(Color.mut)
        }
        .frame(minWidth: 70)
    }

    private func chip(_ label: String, color: Color?, clear: @escaping () -> Void) -> some View {
        HStack(spacing: 8) {
            if let color { RoundedRectangle(cornerRadius: 3).fill(color).frame(width: 10, height: 10) }
            Text(label).font(.system(size: 13, weight: .medium)).lineLimit(1)
            Button(action: { withAnimation(.easeOut(duration: 0.15)) { clear() } }) {
                Image(systemName: "xmark").font(.system(size: 9, weight: .bold)).foregroundStyle(Color.mut)
                    .frame(width: 20, height: 20).contentShape(Circle())
            }
            .buttonStyle(.plain)
        }
        .padding(.leading, 12).padding(.trailing, 6).frame(height: 32)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.line2, lineWidth: 1))
    }

    private var messages: some View {
        let n = msgs?["n"].int
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                if let k = kind { chip(kindStyle.first { $0.key == k }?.label ?? k, color: kindStyle.first { $0.key == k }?.color) { kind = nil } }
                if let w = week { chip("week of " + dayFmt(w), color: nil) { week = nil } }
                Text(n.map { "\($0) message\($0 == 1 ? "" : "s")" } ?? "…").font(.system(size: 13)).monospacedDigit().foregroundStyle(Color.mut)
                Spacer()
                Button { withAnimation(.easeOut(duration: 0.15)) { kind = nil; week = nil } } label: {
                    Image(systemName: "xmark").font(.system(size: 11, weight: .bold)).foregroundStyle(Color.soft)
                        .frame(width: 28, height: 28).background(Color.white.opacity(0.06), in: Circle()).contentShape(Circle())
                }
                .buttonStyle(.plain).help("Clear")
            }
            if n == 0 {
                Text("No corrections match both filters. Remove one to widen it.").font(.system(size: 13)).foregroundStyle(Color.mut)
            }
            VStack(alignment: .leading, spacing: 2) {
                ForEach(msgs?["items"].arr ?? [], id: \.["chunk_id"].int) { q in
                    let color = kindStyle.first { $0.key == q["kind"].str }?.color ?? Color.mut
                    Button { store.go(.source(q["source_id"].int, chunk: q["chunk_id"].int)) } label: {
                        HStack(alignment: .top, spacing: 10) {
                            RoundedRectangle(cornerRadius: 1.5).fill(color).frame(width: 3)
                            (Text(q["text"].str).foregroundColor(Color.ink)
                                + Text("   " + q["thread"].str + " · " + dayFmt(String(q["ts"].str.prefix(10)))).foregroundColor(Color.mut).font(.system(size: 12)))
                                .font(.system(size: 14)).fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                        }
                        .padding(.horizontal, 8).padding(.vertical, 7)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            if let n, n > (msgs?["items"].arr.count ?? 0) {
                Text("Latest \(msgs?["items"].arr.count ?? 0) of \(n)").font(.system(size: 12)).foregroundStyle(Color.mut)
            }
        }
        .padding(20).frame(maxWidth: .infinity, alignment: .leading).panel(radius: 20)
    }

    private func kinds(_ d: J) -> some View {
        let weeks = Array(d["weeks"].arr.filter { w in kindStyle.contains { w["kinds"][$0.key].int > 0 } }.suffix(6))
        let top = max(weeks.map { w in kindStyle.reduce(0) { $0 + w["kinds"][$1.key].int } * 100 / max(w["turns"].int, 1) }.max() ?? 1, 1)
        let all = d["kinds"].arr
        let total = max(all.reduce(0) { $0 + $1["n"].int }, 1)
        return VStack(alignment: .leading, spacing: 12) {
            Text("What goes wrong, per 100 replies").font(.system(size: 13)).foregroundStyle(Color.mut)
            HStack(alignment: .bottom, spacing: 10) {
                ForEach(weeks, id: \.["week"].str) { w in
                    let n = max(w["turns"].int, 1)
                    let current = weekOf(dayParse.string(from: .now)) == w["week"].str
                    VStack(spacing: 4) {
                        GeometryReader { g in
                            VStack(spacing: 2) {
                                ForEach(kindStyle.reversed(), id: \.key) { k in
                                    let v = w["kinds"][k.key].int
                                    if v > 0 {
                                        let lit = (kind == nil || kind == k.key) && (week == nil || week == w["week"].str)
                                        Rectangle().fill(k.color).opacity(lit ? 1 : 0.18)
                                            .frame(height: max(0, (g.size.height - 10) * CGFloat(v * 100 / n) / CGFloat(top)))
                                            .contentShape(Rectangle())
                                            .onTapGesture { pick(kind: k.key, week: w["week"].str) }
                                            .help("\(k.label), week of \(dayFmt(w["week"].s)): \(v) of \(n) replies")
                                    }
                                }
                            }
                            .frame(maxHeight: .infinity, alignment: .bottom)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        }
                        Button { pick(week: w["week"].str) } label: {
                            Text(dayFmt(w["week"].s) + (current ? " · so far" : "")).font(.system(size: 11.5, weight: week == w["week"].str ? .semibold : .regular))
                                .foregroundStyle(week == w["week"].str ? Color.ink : Color.mut)
                                .frame(maxWidth: .infinity).contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                    .frame(maxWidth: .infinity)
                }
            }
            .frame(height: 180)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 175), spacing: 8, alignment: .leading)], alignment: .leading, spacing: 8) {
                ForEach(all.filter { $0["n"].int > 0 }.sorted { $0["n"].int > $1["n"].int }, id: \.["kind"].str) { k in
                    let style = kindStyle.first { $0.key == k["kind"].str }
                    Button { pick(kind: k["kind"].str) } label: {
                        HStack(spacing: 8) {
                            RoundedRectangle(cornerRadius: 3).fill(style?.color ?? .mut).frame(width: 10, height: 10)
                            Text(style?.label ?? k["kind"].str).foregroundStyle(kind == k["kind"].str ? Color.ink : Color.soft).lineLimit(1).fixedSize()
                            Text("\(pct(k["n"].int, total))%").fontWeight(.semibold).monospacedDigit()
                        }
                        .font(.system(size: 13)).padding(.horizontal, 12).frame(height: 32)
                        .background(Color.white.opacity(kind == k["kind"].str ? 0.1 : 0.04), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.line2, lineWidth: 1))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain).help(style?.hint ?? "")
                }
            }
        }
        .padding(20).panel(radius: 20)
    }
}

private struct FlowLabels: View {
    let labels: [String]

    var body: some View {
        HStack(spacing: 6) {
            ForEach(labels.prefix(3), id: \.self) { l in
                Text(l).font(.system(size: 12.5, weight: .medium)).lineLimit(1).fixedSize()
                    .padding(.horizontal, 8).frame(height: 24)
                    .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            }
            if labels.count > 3 {
                Text("+\(labels.count - 3)").font(.system(size: 12.5)).foregroundStyle(Color.mut)
                    .help(labels.dropFirst(3).joined(separator: ", "))
            }
        }
    }
}
