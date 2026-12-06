import SwiftUI

let RING_R: Double = 260
let ARC_R: Double = RING_R + 218
let RING_D: Double = 2 * (ARC_R + 8)
private let GAP = 3.0
private let HUB_W = 3
private let HUB_PROJECTS = 8
private let MIN_REGION = 6
private let BETA = 0.82
private let HUB_RATIO = 0.55
private let KIND_ORDER = ["project", "tool", "service", "topic", "model", "site"]
private let PALETTE: [UInt32] = [0x6d8cff, 0xe8a64f, 0x3fbfae, 0xc77ddb, 0xee7a63, 0x93c95f, 0xd9c75b, 0x68b0e8, 0xc79a7a, 0x9aa0b0]
private let NONE = -1, SHARED = -2, LOOSE = -3

struct RingRegion {
    let key: Int
    let name: String
    let color: Color
    let ids: [Int]
    let a0: Double, a1: Double, mid: Double
}

struct RingLink {
    let a: Int, b: Int, w: Int
    let path: Path
    let color: Color
}

struct RingLayout {
    var angle: [Double] = []
    var region: [Int] = []
    var regions: [RingRegion] = []
    var links: [RingLink] = []
    var step: Double = 0
}

func ringPolar(_ a: Double, _ r: Double) -> CGPoint { CGPoint(x: sin(a) * r, y: -cos(a) * r) }

func ringBackbone(ids: [String], claims: [Int], adj: [[(n: Int, w: Int)]]) -> [(a: Int, b: Int, w: Int)] {
    var keep: [String: (a: Int, b: Int, w: Int)] = [:]
    for i in ids.indices.sorted(by: { ids[$0] < ids[$1] }) {
        let all = adj[i]
        let strong = all.filter { $0.w >= 2 }
        let pool = strong.isEmpty ? all : strong
        func score(_ x: (n: Int, w: Int)) -> Double { Double(x.w) / (Double(claims[i]) * Double(max(claims[x.n], 1))).squareRoot() }
        let take = pool.sorted { score($0) != score($1) ? score($0) > score($1) : ids[$0.n] < ids[$1.n] }.prefix(strong.isEmpty ? 1 : 3)
        for x in take {
            let (a, b) = ids[i] < ids[x.n] ? (i, x.n) : (x.n, i)
            keep["\(ids[a])|\(ids[b])"] = (a, b, x.w)
        }
    }
    return keep.sorted { ids[$0.value.a] + ids[$0.value.b] < ids[$1.value.a] + ids[$1.value.b] }.map(\.value)
}

private func bundlePath(_ pts: [CGPoint]) -> Path {
    let n = pts.count, p0 = pts[0], pn = pts[n - 1]
    let p = pts.enumerated().map { j, q in
        let t = Double(j) / Double(n - 1)
        return CGPoint(x: BETA * q.x + (1 - BETA) * (p0.x + t * (pn.x - p0.x)), y: BETA * q.y + (1 - BETA) * (p0.y + t * (pn.y - p0.y)))
    }
    var path = Path()
    func curve(_ a: CGPoint, _ b: CGPoint, _ z: CGPoint) {
        path.addCurve(to: CGPoint(x: (a.x + 4 * b.x + z.x) / 6, y: (a.y + 4 * b.y + z.y) / 6),
                      control1: CGPoint(x: (2 * a.x + b.x) / 3, y: (2 * a.y + b.y) / 3),
                      control2: CGPoint(x: (a.x + 2 * b.x) / 3, y: (a.y + 2 * b.y) / 3))
    }
    path.move(to: p[0])
    path.addLine(to: CGPoint(x: (5 * p[0].x + p[1].x) / 6, y: (5 * p[0].y + p[1].y) / 6))
    for i in 2..<n { curve(p[i - 2], p[i - 1], p[i]) }
    curve(p[n - 2], p[n - 1], p[n - 1])
    path.addLine(to: p[n - 1])
    return path
}

func ringLayout(ids: [String], names: [String], kinds: [String], claims: [Int], adj: [[(n: Int, w: Int)]]) -> RingLayout {
    let count = ids.count
    let order = ids.indices.sorted { ids[$0] < ids[$1] }
    func score(_ a: Int, _ b: Int, _ w: Int) -> Double { Double(w) / (Double(claims[a]) * Double(max(claims[b], 1))).squareRoot() }
    func best(_ i: Int, _ ok: (Int) -> Bool) -> Int {
        var pick = NONE, top = -1.0
        for x in adj[i] where ok(x.n) {
            let s = score(i, x.n, x.w)
            if s > top || (s == top && ids[x.n] < ids[pick]) { top = s; pick = x.n }
        }
        return pick
    }
    let isProject = { (i: Int) in kinds[i] == "project" }
    var home = [Int](repeating: NONE, count: count)
    for i in order {
        if isProject(i) { home[i] = i }
        else if Set(adj[i].filter { $0.w >= HUB_W && isProject($0.n) }.map(\.n)).count >= HUB_PROJECTS { home[i] = SHARED }
        else { home[i] = best(i, isProject) }
    }
    while true {
        var size: [Int: Int] = [:]
        for v in home { size[v, default: 0] += 1 }
        let small = order.filter { home[$0] == $0 && size[$0, default: 0] < MIN_REGION }.sorted {
            let sa = size[$0, default: 0], sb = size[$1, default: 0]
            return sa != sb ? sa < sb : claims[$0] != claims[$1] ? claims[$0] < claims[$1] : ids[$0] < ids[$1]
        }.first
        guard let p = small else { break }
        let to = best(p) { isProject($0) && home[$0] == $0 && $0 != p }
        for k in home.indices where home[k] == p { home[k] = to }
    }
    let before = home
    for i in order where before[i] == NONE {
        var pick = NONE, top = -1
        for x in adj[i] where before[x.n] != NONE && before[x.n] != SHARED {
            if x.w > top || (x.w == top && ids[x.n] < ids[pick]) { top = x.w; pick = x.n }
        }
        home[i] = pick == NONE ? LOOSE : before[pick]
    }
    var groups: [Int: [Int]] = [:]
    for i in order { groups[home[i], default: []].append(i) }
    func ko(_ k: String) -> Int { KIND_ORDER.firstIndex(of: k) ?? KIND_ORDER.count }
    var keys = groups.keys.filter { $0 >= 0 }.sorted {
        let a = groups[$0]!.count, b = groups[$1]!.count
        return a != b ? a > b : names[$0] < names[$1]
    }
    if groups[SHARED] != nil { keys.append(SHARED) }
    if groups[LOOSE] != nil { keys.append(LOOSE) }
    let total = Double(count - keys.count) + Double(keys.count) * GAP
    let step = .pi * 2 / total
    var out = RingLayout(angle: Array(repeating: 0, count: count), region: home, step: step)
    var u = GAP / 2
    for (i, k) in keys.enumerated() {
        let members = groups[k]!.sorted { a, b in
            if a == k || b == k { return a == k }
            let ka = ko(kinds[a]), kb = ko(kinds[b])
            if ka != kb { return ka < kb }
            if claims[a] != claims[b] { return claims[a] > claims[b] }
            return ids[a] < ids[b]
        }
        for m in members { out.angle[m] = u * step; u += 1 }
        u += GAP - 1
        let name = k == SHARED ? "Shared" : k == LOOSE ? "Not linked yet" : shortName(names[k])
        let color = k == SHARED ? Color(hex: 0xd4d4d8) : k == LOOSE ? Color(hex: 0x71717a) : Color(hex: PALETTE[i % PALETTE.count])
        let angles = members.map { out.angle[$0] }
        out.regions.append(RingRegion(key: k, name: name, color: color, ids: members, a0: angles.first!, a1: angles.last!, mid: angles.reduce(0, +) / Double(angles.count)))
    }
    let reg = Dictionary(uniqueKeysWithValues: out.regions.map { ($0.key, $0) })
    for l in ringBackbone(ids: ids, claims: claims, adj: adj) {
        let ra = reg[home[l.a]]!, rb = reg[home[l.b]]!
        let pa = ringPolar(out.angle[l.a], RING_R), pb = ringPolar(out.angle[l.b], RING_R)
        let pts = ra.key == rb.key ? [pa, ringPolar(ra.mid, RING_R * HUB_RATIO), pb]
            : [pa, ringPolar(ra.mid, RING_R * HUB_RATIO), .zero, ringPolar(rb.mid, RING_R * HUB_RATIO), pb]
        out.links.append(RingLink(a: l.a, b: l.b, w: l.w, path: bundlePath(pts), color: claims[l.a] >= claims[l.b] ? ra.color : rb.color))
    }
    return out
}
