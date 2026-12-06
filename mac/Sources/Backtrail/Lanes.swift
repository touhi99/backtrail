import AppKit
import SwiftUI

let REPLACED_AMBER = Color(hex: 0xf0a646)
let DIFF_OLD = Color(hex: 0xffb3a6)
let DIFF_NEW = Color(hex: 0xa9dcff)


func shortId(_ id: String) -> String { String(id.prefix(8)) }

private let ROW: CGFloat = 52
private let STEP: CGFloat = 18
private let LIMIT = 90

struct LanesView: View {
    @EnvironmentObject var store: Store
    let tabs: AnyView
    @State private var all: [Dec] = []
    @State private var head: [String: String] = [:]
    @State private var why: [String: String] = [:]
    @State private var only: String?
    @State private var showReplaced = true
    @State private var sel: String?
    @State private var loaded = false
    @FocusState private var focused: Bool

    private var heads: [Dec] {
        var seen = Set<String>()
        return all.filter { head[$0.id] == $0.id && seen.insert($0.id).inserted }
            .sorted { $0.day == $1.day ? $0.id > $1.id : $0.day > $1.day }
    }

    private var rows: [Dec] {
        Array(heads.filter { (only == nil || $0.thread == only) && (showReplaced || $0.live) }.prefix(LIMIT))
    }

    private var order: [String] {
        var seen = Set<String>()
        return heads.map(\.thread).filter { seen.insert($0).inserted }
    }

    var body: some View {
        let rows = rows, order = order
        let lanes = order.filter { t in rows.contains { $0.thread == t } }
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 16) {
                    Text("Explore").font(.system(size: 22, weight: .semibold)).tracking(-0.3)
                    tabs
                }
                if let cur = start(rows) { guide(rows, cur: cur).padding(.top, 8) }
            }
            filters(order)
            HStack(spacing: 0) {
                VStack(spacing: 0) {
                    if rows.isEmpty {
                        Text(loaded ? "No decisions in active threads yet." : "Loading decisions…")
                            .font(.system(size: 13)).foregroundStyle(Color.mut)
                            .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        list(rows, lanes: lanes, order: order)
                    }
                    hints
                }
                .frame(maxWidth: .infinity)
                if let d = start(rows) {
                    Rectangle().fill(Color.line).frame(width: 1)
                    LaneInspector(d: d, all: all, head: head, why: why, hue: store.hue(d.thread))
                        .frame(width: 340).id(d.id)
                }
            }
            .panel(radius: 16)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .padding(.horizontal, 32).padding(.top, 28).padding(.bottom, 20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color.clear)
        .task(id: store.tick) { await load() }
        .onAppear { if let t = store.graphThread { only = t; store.graphThread = nil } }
    }

    private func newer(_ d: Dec) -> Dec? {
        d.supersededBy.isEmpty ? nil : all.first { $0.id == (head[d.supersededBy] ?? d.supersededBy) }
    }

    private func start(_ rows: [Dec]) -> Dec? {
        if let s = sel, let d = rows.first(where: { $0.id == s }) { return d }
        if only == nil, let d = rows.first(where: { d in !d.live && (newer(d).map { $0.day >= d.day } ?? false) }) { return d }
        return rows.first
    }

    private func pick(_ id: String, _ rows: [Dec]) {
        if only != nil && !rows.contains(where: { $0.id == id }) { only = nil }
        sel = id
    }

    private func guide(_ rows: [Dec], cur: Dec) -> some View {
        let nw = newer(cur)
        let older = all.filter { !$0.supersededBy.isEmpty && (head[$0.supersededBy] ?? $0.supersededBy) == cur.id }
        let reason: String? = nw.map { n in why["\(cur.supersededBy)|\(cur.id)"] ?? why["\(n.id)|\(cur.id)"] } ?? older.compactMap { why["\(cur.id)|\($0.id)"] }.first
        let i = rows.firstIndex { $0.id == cur.id } ?? 0
        let nextRep = rows.dropFirst(i + 1).first { !$0.live }
        var asks: [GuideAsk] = []
        if let nw { asks.append(GuideAsk(id: "newer", label: "What replaced it?") { pick(nw.id, rows) }) }
        if let o = older.first { asks.append(GuideAsk(id: "older", label: "What did it replace?") { pick(o.id, rows) }) }
        if only != nil {
            asks.append(GuideAsk(id: "all", label: "Back to every project") { only = nil })
        } else {
            asks.append(GuideAsk(id: "thread", label: "What else did \(cur.thread) decide?") { only = cur.thread; sel = cur.id })
        }
        if let nextRep { asks.append(GuideAsk(id: "next", label: "Show the next replacement") { pick(nextRep.id, rows) }) }
        let head: String
        if let nw {
            head = "“\(cur.title)” was replaced\(nw.day >= cur.day ? " on \(dayFmt(nw.day))" : "")."
        } else if !older.isEmpty {
            head = "On \(dayFmt(cur.day)), \(cur.thread) changed its mind: “\(cur.title)”."
        } else {
            head = "On \(dayFmt(cur.day)), \(cur.thread) decided “\(cur.title)”."
        }
        let sub: String?
        if let nw { sub = "Now: \(nw.title)" + (reason.map { ". Why: \($0)" } ?? "") }
        else if let reason { sub = "Why: \(reason)" }
        else if !older.isEmpty { sub = "It replaced: " + older.map(\.title).joined(separator: "; ") }
        else { sub = nil }
        return GuideHeader(head: head, sub: sub, asks: asks)
    }

    private func filters(_ order: [String]) -> some View {
        HStack(spacing: 6) {
            chip("All threads", color: nil, on: only == nil) { only = nil }
            ForEach(order, id: \.self) { t in
                chip(t, color: store.hue(t), on: only == t) { only = only == t ? nil : t }
            }
            Spacer(minLength: 12)
            Button { showReplaced.toggle() } label: {
                HStack(spacing: 6) {
                    Circle().strokeBorder(REPLACED_AMBER, lineWidth: 2).frame(width: 9, height: 9)
                    Text(showReplaced ? "Replaced shown" : "Replaced hidden")
                }
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(showReplaced ? REPLACED_AMBER : Color.soft)
                .padding(.horizontal, 10).frame(height: 26)
                .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(showReplaced ? REPLACED_AMBER.opacity(0.12) : Color.white.opacity(0.04)))
                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(showReplaced ? REPLACED_AMBER.opacity(0.4) : Color.line2, lineWidth: 1))
                .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
            .buttonStyle(.plain).help("Show or hide decisions that were replaced later")
        }
    }

    private func chip(_ label: String, color: Color?, on: Bool, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            HStack(spacing: 6) {
                if let color { RoundedRectangle(cornerRadius: 1.5).fill(color).frame(width: 3, height: 12) }
                Text(label)
            }
            .font(.system(size: 12, weight: .medium))
            .foregroundStyle(on ? Color.ink : Color.soft)
            .padding(.horizontal, 10).frame(height: 26)
            .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(on ? Color.white.opacity(0.1) : Color.white.opacity(0.03)))
            .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(on ? Color.line2 : Color.line, lineWidth: 1))
            .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func list(_ rows: [Dec], lanes: [String], order: [String]) -> some View {
        let gw = CGFloat(max(lanes.count, 1)) * STEP + 34
        let at = Dictionary(rows.enumerated().map { ($1.id, $0) }, uniquingKeysWith: { a, _ in a })
        let current = start(rows)?.id
        return ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(rows, id: \.id) { d in row(d, gw: gw, on: d.id == current).id(d.id) }
                }
                .overlay(alignment: .topLeading) {
                    LaneCanvas(rows: rows, lanes: lanes, order: order, at: at, head: head, sel: current)
                        .frame(width: gw, height: CGFloat(rows.count) * ROW)
                        .allowsHitTesting(false)
                }
            }
            .focusable()
            .focusEffectDisabled()
            .focused($focused)
            .onAppear { focused = true }
            .onKeyPress(phases: .down) { press in
                let i = rows.firstIndex { $0.id == current } ?? 0
                let next: Int?
                switch (press.key, press.characters) {
                case (.downArrow, _), (_, "j"): next = min(i + 1, rows.count - 1)
                case (.upArrow, _), (_, "k"): next = max(i - 1, 0)
                case (.return, _): open(rows[i]); return .handled
                case (_, "c"): copy(rows[i].id); return .handled
                default: next = nil
                }
                guard let next else { return .ignored }
                sel = rows[next].id
                withAnimation(.easeOut(duration: 0.12)) { proxy.scrollTo(rows[next].id) }
                return .handled
            }
            .onChange(of: sel) { _, v in if let v { withAnimation(.easeOut(duration: 0.2)) { proxy.scrollTo(v, anchor: .center) } } }
        }
    }

    private func row(_ d: Dec, gw: CGFloat, on: Bool) -> some View {
        Button { sel = d.id; focused = true } label: {
            HStack(spacing: 14) {
                Color.clear.frame(width: gw - 8)
                Text(shortId(d.id)).font(.system(size: 12, design: .monospaced))
                    .foregroundStyle(d.live ? (on ? Color.ink : Color.mut) : REPLACED_AMBER)
                    .frame(width: 74, alignment: .leading)
                Text(d.title).font(.system(size: 13.5, weight: on ? .medium : .regular))
                    .foregroundStyle(d.live ? Color.ink : Color.mut)
                    .strikethrough(!d.live, color: REPLACED_AMBER.opacity(0.5))
                    .lineLimit(2).frame(maxWidth: .infinity, alignment: .leading)
                if !d.supersededBy.isEmpty {
                    Text("→ \(shortId(head[d.supersededBy] ?? d.supersededBy))")
                        .font(.system(size: 11.5, design: .monospaced)).foregroundStyle(REPLACED_AMBER)
                }
                Text(dayFmt(d.day)).font(.system(size: 12)).foregroundStyle(Color.mut).frame(width: 56, alignment: .trailing)
            }
            .padding(.trailing, 16)
            .frame(height: ROW)
            .frame(maxWidth: .infinity)
            .background(on ? Color.white.opacity(0.06) : Color.clear)
            .overlay(alignment: .bottom) { Rectangle().fill(Color.line.opacity(0.7)).frame(height: 1) }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var hints: some View {
        HStack(spacing: 18) {
            hint("j k", "move")
            hint("⏎", "open session")
            hint("c", "copy id")
            Spacer()
        }
        .padding(.horizontal, 16).frame(height: 34)
        .overlay(alignment: .top) { Rectangle().fill(Color.line).frame(height: 1) }
    }

    private func hint(_ k: String, _ what: String) -> some View {
        HStack(spacing: 5) {
            Text(k).font(.system(size: 11.5, weight: .semibold, design: .monospaced)).foregroundStyle(Color.ink)
            Text(what).font(.system(size: 11.5, design: .monospaced)).foregroundStyle(Color.mut)
        }
    }

    private func open(_ d: Dec) {
        if let s = d.sourceId { store.go(.source(s, chunk: d.chunkId)) }
    }

    private func copy(_ id: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(id, forType: .string)
    }

    private func load() async {
        guard let ov = try? await API.get("/api/kg/decisions") else { return }
        let moving = ov["projects"].arr.filter { $0["state"].str == "moving" }.map { $0["name"].str }
        var byId: [String: Dec] = [:]
        var links: [DLink] = []
        await withTaskGroup(of: J?.self) { g in
            for n in moving { g.addTask { try? await API.get("/api/kg/decisions?project=\(API.q(n))") } }
            for await r in g {
                guard let r else { continue }
                for d in r["decisions"].arr.map(Dec.init) where !d.day.isEmpty { byId[d.id] = d }
                links += r["links"].arr.map(DLink.init)
            }
        }
        let names = Set(moving)
        let mine = byId.values.filter { names.contains($0.thread) }
        var h = restateHeads(mine.filter(\.live), links).mapValues(\.id)
        for d in mine where !d.live { h[d.id] = d.id }
        all = Array(mine)
        head = h
        why = Dictionary(links.filter { $0.kind == "changed" && !$0.reason.isEmpty }.map { ("\($0.a)|\($0.b)", $0.reason) }, uniquingKeysWith: { a, _ in a })
        loaded = true
    }
}

private struct LaneCanvas: View {
    @EnvironmentObject var store: Store
    let rows: [Dec]
    let lanes: [String]
    let order: [String]
    let at: [String: Int]
    let head: [String: String]
    let sel: String?

    var body: some View {
        Canvas { ctx, _ in
            func x(_ t: String) -> CGFloat { 18 + CGFloat(lanes.firstIndex(of: t) ?? 0) * STEP }
            func y(_ i: Int) -> CGFloat { CGFloat(i) * ROW + ROW / 2 }
            for t in lanes {
                let ix = rows.indices.filter { rows[$0].thread == t }
                guard let a = ix.first, let b = ix.last else { continue }
                var p = Path()
                p.move(to: CGPoint(x: x(t), y: a == 0 ? 0 : y(a)))
                p.addLine(to: CGPoint(x: x(t), y: y(b)))
                ctx.stroke(p, with: .color(store.hue(t).opacity(0.8)), lineWidth: 2)
            }
            let bend = 18 + CGFloat(lanes.count) * STEP
            for (i, d) in rows.enumerated() where !d.supersededBy.isEmpty {
                guard let j = at[head[d.supersededBy] ?? d.supersededBy], j != i else { continue }
                let a = CGPoint(x: x(d.thread), y: y(i)), b = CGPoint(x: x(rows[j].thread), y: y(j))
                var p = Path()
                p.move(to: a)
                p.addCurve(to: b, control1: CGPoint(x: bend, y: a.y), control2: CGPoint(x: bend, y: b.y))
                let lit = d.id == sel || rows[j].id == sel
                ctx.stroke(p, with: .color(REPLACED_AMBER.opacity(lit ? 1 : 0.55)),
                           style: StrokeStyle(lineWidth: lit ? 2 : 1.4, dash: [4, 3]))
            }
            for (i, d) in rows.enumerated() {
                let c = CGPoint(x: x(d.thread), y: y(i)), on = d.id == sel
                let r: CGFloat = on ? 7 : 5
                let dot = Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
                if d.live {
                    ctx.fill(dot, with: .color(store.hue(d.thread)))
                } else {
                    ctx.fill(dot, with: .color(Color(hex: 0x141416)))
                    ctx.stroke(dot, with: .color(REPLACED_AMBER), lineWidth: 2)
                }
                if on {
                    let ring = Path(ellipseIn: CGRect(x: c.x - r - 3, y: c.y - r - 3, width: (r + 3) * 2, height: (r + 3) * 2))
                    ctx.stroke(ring, with: .color(Color.ink.opacity(0.9)), lineWidth: 1.5)
                }
            }
        }
    }
}

private struct LaneInspector: View {
    @EnvironmentObject var store: Store
    let d: Dec
    let all: [Dec]
    let head: [String: String]
    let why: [String: String]
    let hue: Color
    @State private var copied = false

    var body: some View {
        let older = all.filter { !$0.supersededBy.isEmpty && (head[$0.supersededBy] ?? $0.supersededBy) == d.id }
            .sorted { $0.day < $1.day }
        let newerId = d.supersededBy.isEmpty ? nil : (head[d.supersededBy] ?? d.supersededBy)
        let newer = newerId.flatMap { id in all.first { $0.id == id } }
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 8) {
                    Text(shortId(d.id)).font(.system(size: 12.5, weight: .medium, design: .monospaced))
                        .padding(.horizontal, 8).frame(height: 24)
                        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 6))
                    Text(d.live ? "Settled" : "Replaced").font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(d.live ? Color(hex: 0x111114) : REPLACED_AMBER)
                        .padding(.horizontal, 9).frame(height: 22)
                        .background(RoundedRectangle(cornerRadius: 6, style: .continuous).fill(d.live ? hue : REPLACED_AMBER.opacity(0.14)))
                }
                HStack(spacing: 8) {
                    RoundedRectangle(cornerRadius: 1.5).fill(hue).frame(width: 3, height: 12)
                    Text(d.thread).font(.system(size: 12.5)).foregroundStyle(Color.soft)
                    Text(dayFmt(d.day)).font(.system(size: 12.5)).foregroundStyle(Color.mut)
                }
                Text(d.title).font(.system(size: 18, weight: .semibold)).fixedSize(horizontal: false, vertical: true)

                if !older.isEmpty {
                    section("Replaces") {
                        diff(old: older.map(\.title), new: d.title)
                        Text(older.map { "\(shortId($0.id)) (\(dayFmt($0.day)))" }.joined(separator: ", ") + " → \(shortId(d.id))")
                            .font(.system(size: 11.5, design: .monospaced)).foregroundStyle(Color.mut)
                        ForEach(older.compactMap { reason(new: d.id, old: $0) }, id: \.self) { r in
                            Text(r).font(.system(size: 13)).foregroundStyle(Color.soft).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                if let newerId {
                    section("Replaced by") {
                        diff(old: [d.title], new: newer?.title ?? newerId)
                        Text("\(shortId(d.id)) → \(shortId(newerId))\(newer.map { " (\(dayFmt($0.day)))" } ?? "")")
                            .font(.system(size: 11.5, design: .monospaced)).foregroundStyle(Color.mut)
                        if let r = reason(new: d.supersededBy, old: d) ?? reason(new: newerId, old: d) {
                            Text(r).font(.system(size: 13)).foregroundStyle(Color.soft).fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
                if !d.quote.isEmpty {
                    section("What you said") {
                        Text("“\(d.quote)”").font(.system(size: 14)).foregroundStyle(Color.ink)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                            .background(Color.white.opacity(0.04), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                }
                HStack(spacing: 8) {
                    if let s = d.sourceId {
                        Button("Open session") { store.go(.source(s, chunk: d.chunkId)) }.buttonStyle(BtnStyle())
                    }
                    Button(copied ? "Copied" : "Copy id") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(d.id, forType: .string)
                        copied = true
                    }
                    .buttonStyle(BtnStyle())
                    Button("Thread") { store.go(.thread(d.thread)) }.buttonStyle(BtnStyle(kind: .ghost))
                }
                .padding(.top, 4)
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
        .background(Color.white.opacity(0.015))
    }

    private func reason(new: String, old: Dec) -> String? { why["\(new)|\(old.id)"] }

    private func section(_ title: String, @ViewBuilder _ body: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.system(size: 12.5)).foregroundStyle(Color.mut)
            body()
        }
    }

    private func diff(old: [String], new: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(old.enumerated()), id: \.offset) { _, t in
                Text("- " + t).foregroundStyle(DIFF_OLD)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, 12).padding(.vertical, 7)
                    .background(DIFF_OLD.opacity(0.08))
            }
            Text("+ " + new).foregroundStyle(DIFF_NEW)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12).padding(.vertical, 7)
                .background(DIFF_NEW.opacity(0.08))
        }
        .font(.system(size: 12.5, design: .monospaced))
        .fixedSize(horizontal: false, vertical: true)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Color.line, lineWidth: 1))
    }
}
