import type { GraphNode, KgGraph } from '@/lib/types'

export const RING_R = 260
export const ARC_R = RING_R + 218
export const RING_D = 2 * (ARC_R + 8)
export const SHARED = '#shared'
export const LOOSE = '#loose'
const GAP = 3
const HUB_W = 3
const HUB_PROJECTS = 8
const MIN_REGION = 6
const BETA = 0.82
const HUB_RATIO = 0.55
const KIND_ORDER = ['project', 'tool', 'service', 'topic', 'model', 'site']
const PALETTE = ['#6d8cff', '#e8a64f', '#3fbfae', '#c77ddb', '#ee7a63', '#93c95f', '#d9c75b', '#68b0e8', '#c79a7a', '#9aa0b0']
const cmp = (a: string, b: string) => (a < b ? -1 : a > b ? 1 : 0)

export type Backbone = { a: string; b: string; w: number }
export type Region = { id: string; name: string; color: string; ids: string[]; a0: number; a1: number; mid: number }
export type RingLink = Backbone & { d: string; color: string }
export type Ring = { angle: Map<string, number>; region: Map<string, string>; regions: Region[]; links: RingLink[]; step: number }

export const shortName = (s: string) => s.replace(/ \(.*\)/, '')
export const polar = (a: number, r: number) => ({ x: Math.sin(a) * r, y: -Math.cos(a) * r })

export function backbone(nodes: GraphNode[], edges: KgGraph['edges']): Backbone[] {
  const claims = new Map(nodes.map((n) => [n.id, n.claims]))
  const adj = new Map<string, { id: string; w: number }[]>()
  for (const e of edges) {
    if (!claims.has(e.a) || !claims.has(e.b)) continue
    adj.set(e.a, [...(adj.get(e.a) ?? []), { id: e.b, w: e.w }])
    adj.set(e.b, [...(adj.get(e.b) ?? []), { id: e.a, w: e.w }])
  }
  const keep = new Map<string, Backbone>()
  for (const n of nodes) {
    const all = adj.get(n.id) ?? []
    const strong = all.filter((x) => x.w >= 2)
    const pool = strong.length ? strong : all
    const score = (x: { id: string; w: number }) => x.w / Math.sqrt(n.claims * Math.max(claims.get(x.id)!, 1))
    const take = [...pool].sort((a, b) => score(b) - score(a) || cmp(a.id, b.id)).slice(0, strong.length ? 3 : 1)
    for (const x of take) {
      const [a, b] = n.id < x.id ? [n.id, x.id] : [x.id, n.id]
      keep.set(`${a}|${b}`, { a, b, w: x.w })
    }
  }
  return [...keep.values()].sort((p, q) => cmp(p.a + p.b, q.a + q.b))
}

function assign(ns: GraphNode[], adj: Map<string, { id: string; w: number }[]>) {
  const by = new Map(ns.map((n) => [n.id, n]))
  const isProject = (id: string) => by.get(id)!.kind === 'project'
  const score = (a: string, b: string, w: number) => w / Math.sqrt(by.get(a)!.claims * Math.max(by.get(b)!.claims, 1))
  const best = (id: string, ok: (x: string) => boolean) => {
    let pick = '', top = -1
    for (const x of adj.get(id)!) {
      if (!ok(x.id)) continue
      const s = score(id, x.id, x.w)
      if (s > top || (s === top && x.id < pick)) { top = s; pick = x.id }
    }
    return pick
  }
  const home = new Map<string, string>()
  for (const n of ns) {
    if (n.kind === 'project') home.set(n.id, n.id)
    else if (new Set(adj.get(n.id)!.filter((x) => x.w >= HUB_W && isProject(x.id)).map((x) => x.id)).size >= HUB_PROJECTS) home.set(n.id, SHARED)
    else home.set(n.id, best(n.id, isProject))
  }
  for (;;) {
    const size = new Map<string, number>()
    for (const v of home.values()) size.set(v, (size.get(v) ?? 0) + 1)
    const small = ns.filter((n) => home.get(n.id) === n.id && size.get(n.id)! < MIN_REGION)
      .sort((a, b) => size.get(a.id)! - size.get(b.id)! || a.claims - b.claims || cmp(a.id, b.id))[0]
    if (!small) break
    const to = best(small.id, (x) => isProject(x) && home.get(x) === x && x !== small.id)
    for (const [k, v] of home) if (v === small.id) home.set(k, to)
  }
  const before = new Map(home)
  for (const n of ns) {
    if (before.get(n.id) !== '') continue
    let pick = '', top = -1
    for (const x of adj.get(n.id)!) {
      const h = before.get(x.id)!
      if (h === '' || h === SHARED) continue
      if (x.w > top || (x.w === top && x.id < pick)) { top = x.w; pick = x.id }
    }
    home.set(n.id, pick ? before.get(pick)! : LOOSE)
  }
  return home
}

function bundle(pts: { x: number; y: number }[]) {
  const n = pts.length, p0 = pts[0], pn = pts[n - 1]
  const p = pts.map((q, j) => {
    const t = j / (n - 1)
    return { x: BETA * q.x + (1 - BETA) * (p0.x + t * (pn.x - p0.x)), y: BETA * q.y + (1 - BETA) * (p0.y + t * (pn.y - p0.y)) }
  })
  const f = (v: number) => Math.round(v * 10) / 10
  const c = (a: { x: number; y: number }, b: { x: number; y: number }, z: { x: number; y: number }) =>
    `C${f((2 * a.x + b.x) / 3)},${f((2 * a.y + b.y) / 3)} ${f((a.x + 2 * b.x) / 3)},${f((a.y + 2 * b.y) / 3)} ${f((a.x + 4 * b.x + z.x) / 6)},${f((a.y + 4 * b.y + z.y) / 6)}`
  let d = `M${f(p[0].x)},${f(p[0].y)}L${f((5 * p[0].x + p[1].x) / 6)},${f((5 * p[0].y + p[1].y) / 6)}`
  for (let i = 2; i < n; i++) d += c(p[i - 2], p[i - 1], p[i])
  d += c(p[n - 2], p[n - 1], p[n - 1]) + `L${f(p[n - 1].x)},${f(p[n - 1].y)}`
  return d
}

export function ringLayout(nodes: GraphNode[], edges: KgGraph['edges']): Ring {
  const ns = [...nodes].sort((a, b) => cmp(a.id, b.id))
  const by = new Map(ns.map((n) => [n.id, n]))
  const adj = new Map<string, { id: string; w: number }[]>(ns.map((n) => [n.id, []]))
  for (const e of edges) if (by.has(e.a) && by.has(e.b)) { adj.get(e.a)!.push({ id: e.b, w: e.w }); adj.get(e.b)!.push({ id: e.a, w: e.w }) }
  const home = assign(ns, adj)
  const groups = new Map<string, string[]>()
  for (const n of ns) groups.set(home.get(n.id)!, [...(groups.get(home.get(n.id)!) ?? []), n.id])
  const ko = (k: string) => { const i = KIND_ORDER.indexOf(k); return i < 0 ? KIND_ORDER.length : i }
  const keys = [...groups.keys()].filter((k) => k !== SHARED && k !== LOOSE)
    .sort((a, b) => groups.get(b)!.length - groups.get(a)!.length || cmp(by.get(a)!.name, by.get(b)!.name))
  if (groups.has(SHARED)) keys.push(SHARED)
  if (groups.has(LOOSE)) keys.push(LOOSE)
  const total = ns.length - keys.length + keys.length * GAP
  const step = (Math.PI * 2) / total
  const angle = new Map<string, number>()
  const regions: Region[] = []
  let u = GAP / 2
  keys.forEach((k, i) => {
    const ids = groups.get(k)!.sort((a, b) => (a === k ? -1 : b === k ? 1 : 0) || ko(by.get(a)!.kind) - ko(by.get(b)!.kind) || by.get(b)!.claims - by.get(a)!.claims || cmp(a, b))
    const a0 = u * step
    for (const id of ids) { angle.set(id, u * step); u += 1 }
    u += GAP - 1
    const a1 = angle.get(ids[ids.length - 1])!
    const name = k === SHARED ? 'Shared' : k === LOOSE ? 'Not linked yet' : shortName(by.get(k)!.name)
    const color = k === SHARED ? '#d4d4d8' : k === LOOSE ? '#71717a' : PALETTE[i % PALETTE.length]
    regions.push({ id: k, name, color, ids, a0, a1, mid: ids.reduce((s, id) => s + angle.get(id)!, 0) / ids.length })
  })
  const reg = new Map(regions.map((r) => [r.id, r]))
  const links = backbone(ns, edges).map((l) => {
    const ra = reg.get(home.get(l.a)!)!, rb = reg.get(home.get(l.b)!)!
    const pa = polar(angle.get(l.a)!, RING_R), pb = polar(angle.get(l.b)!, RING_R)
    const pts = ra === rb ? [pa, polar(ra.mid, RING_R * HUB_RATIO), pb] : [pa, polar(ra.mid, RING_R * HUB_RATIO), { x: 0, y: 0 }, polar(rb.mid, RING_R * HUB_RATIO), pb]
    const top = by.get(l.a)!.claims > by.get(l.b)!.claims || (by.get(l.a)!.claims === by.get(l.b)!.claims && l.a < l.b) ? ra : rb
    return { ...l, d: bundle(pts), color: top.color }
  })
  return { angle, region: home, regions, links, step }
}
