import { useEffect, useMemo, useRef, useState } from 'react'
import { ArrowLeft, Search as SearchIcon } from 'lucide-react'
import type { GraphNode, KgGraph } from '@/lib/types'
import { ARC_R, polar, RING_D, RING_R, ringLayout, shortName, type RingLink } from '@/lib/ringLayout'

export const KIND_C: Record<string, string> = { project: '#60a5fa', service: '#c084fc', tool: '#fbbf24', model: '#f87171', site: '#34d399', topic: '#f472b6' }

const OTHER = '#8b8b95'
const ORDER: [string, string][] = [['project', 'Projects'], ['tool', 'Tools'], ['topic', 'Topics'], ['service', 'Services'], ['model', 'Models'], ['site', 'Sites']]
const VW = 760, VH = 500, CX = VW / 2, CY = VH / 2 - 6
const SHOWN = 10

export const kindColor = (k: string) => KIND_C[k] ?? OTHER
const isBig = (claims: number) => claims >= 150
const dotR = (claims: number) => 2.4 + Math.min(Math.sqrt(claims) * 0.24, 6.5)

export function related(id: string, nodes: Map<string, GraphNode>, edges: KgGraph['edges']) {
  const me = nodes.get(id)
  if (!me) return []
  const all = edges.flatMap((e) => e.a === id ? [{ id: e.b, w: e.w }] : e.b === id ? [{ id: e.a, w: e.w }] : []).filter((x) => nodes.has(x.id))
  const strong = all.filter((x) => x.w >= 2)
  const pool = strong.length >= 3 ? strong : all
  const score = (x: { id: string; w: number }) => x.w / Math.sqrt(me.claims * Math.max(nodes.get(x.id)!.claims, 1))
  return pool.sort((a, b) => score(b) - score(a)).slice(0, SHOWN)
}

function wrap(s: string) {
  if (s.length <= 18) return [s]
  const words = s.split(' ')
  let a = ''
  while (words.length && (a + ' ' + words[0]).trim().length <= 18) a = (a + ' ' + words.shift()).trim()
  return a ? [a, words.join(' ')] : [s]
}

function Label({ lines, y, up }: { lines: string[]; y: number; up: boolean }) {
  const top = up ? y - (lines.length - 1) * 16 : y
  return (
    <text textAnchor="middle" fontSize={14} fontWeight={600} fill="#ececf0" style={{ paintOrder: 'stroke', stroke: '#0b0b0c', strokeWidth: 4 }}>
      {lines.map((l, i) => <tspan key={i} x={0} y={top + i * 16}>{l}</tspan>)}
    </text>
  )
}

export default function MentionsMap({ nodes, edges, sel, setSel, wide }: { nodes: GraphNode[]; edges: KgGraph['edges']; sel: string; setSel: (id: string) => void; wide: boolean }) {
  const byId = useMemo(() => new Map(nodes.map((n) => [n.id, n])), [nodes])
  const cur = byId.get(sel)
  return (
    <div className={`nx-canvas overflow-y-auto ${wide ? 'nx-wide' : ''}`}>
      {cur ? <Focus cur={cur} byId={byId} edges={edges} setSel={setSel} /> : <Ring nodes={nodes} edges={edges} setSel={setSel} />}
    </div>
  )
}

function Ring({ nodes, edges, setSel }: { nodes: GraphNode[]; edges: KgGraph['edges']; setSel: (id: string) => void }) {
  const ring = useMemo(() => ringLayout(nodes, edges), [nodes, edges])
  const byId = useMemo(() => new Map(nodes.map((n) => [n.id, n])), [nodes])
  const [hover, setHover] = useState<{ leaf?: string; region?: string }>({})
  const [q, setQ] = useState('')
  const svg = useRef<SVGSVGElement>(null)
  const box = useRef<HTMLDivElement>(null)
  useEffect(() => { const b = box.current; if (b) b.scrollLeft = (b.scrollWidth - b.clientWidth) / 2 }, [])
  const match = q ? new Set(nodes.filter((n) => n.name.toLowerCase().includes(q.toLowerCase())).map((n) => n.id)) : null
  const touches = (l: RingLink) => hover.leaf ? l.a === hover.leaf || l.b === hover.leaf : hover.region ? ring.region.get(l.a) === hover.region || ring.region.get(l.b) === hover.region : false
  const hotIds = new Set<string>()
  if (hover.leaf || hover.region) for (const l of ring.links) if (touches(l)) { hotIds.add(l.a); hotIds.add(l.b) }
  if (hover.leaf) hotIds.add(hover.leaf)
  if (hover.region) for (const id of ring.regions.find((r) => r.id === hover.region)?.ids ?? []) hotIds.add(id)
  const active = !!(hover.leaf || hover.region)
  const lit = (id: string) => (match ? match.has(id) : active ? hotIds.has(id) : true)
  const maxW = Math.max(1, ...ring.links.map((l) => l.w))
  const pick = (e: React.MouseEvent) => {
    const m = svg.current?.getScreenCTM()
    if (!m) return {}
    const p = new DOMPoint(e.clientX, e.clientY).matrixTransform(m.inverse())
    const r = Math.hypot(p.x, p.y)
    let a = Math.atan2(p.x, -p.y)
    if (a < 0) a += Math.PI * 2
    if (r > ARC_R - 12 && r < ARC_R + 14) { const g = ring.regions.find((x) => a >= x.a0 - ring.step && a <= x.a1 + ring.step); return g ? { region: g.id } : {} }
    if (r < RING_R - 16 || r > ARC_R - 12) return {}
    let best = '', bd = ring.step * 0.6
    for (const [id, x] of ring.angle) { const d = Math.min(Math.abs(x - a), Math.PI * 2 - Math.abs(x - a)); if (d < bd) { bd = d; best = id } }
    return best ? { leaf: best } : {}
  }
  const hn = hover.leaf ? byId.get(hover.leaf) : undefined
  const hr = hover.region ? ring.regions.find((r) => r.id === hover.region) : undefined
  const half = RING_D / 2
  return (
    <div className="flex flex-wrap items-start gap-x-6 gap-y-3 px-5 pb-6 pt-1">
      <div className="flex w-[220px] shrink-0 flex-col gap-3 max-[900px]:w-full">
        <div className="relative w-full max-[900px]:max-w-[260px]"><SearchIcon size={14} className="absolute left-3 top-[11px] text-mut" />
          <input className="nx-input !h-9 !w-full !pl-8 !text-body" placeholder="Find an entity" value={q} onChange={(e) => setQ(e.target.value)}
            onKeyDown={(e) => { if (e.key === 'Enter' && match?.size) setSel([...match][0]) }} /></div>
        <div className="text-fine leading-snug text-mut">Arcs are projects; each name sits with the project it is named with most. Hover a name to light its links, click to open it.</div>
        <div className="flex flex-col gap-0.5 max-[900px]:flex-row max-[900px]:flex-wrap">
          {ring.regions.map((r) => (
            <button key={r.id} type="button" onMouseEnter={() => setHover({ region: r.id })} onMouseLeave={() => setHover({})} onClick={() => byId.has(r.id) && setSel(r.id)}
              className="flex h-8 items-center gap-2.5 rounded-lg px-2 text-left text-body transition-colors hover:bg-white/[.06]"
              style={{ background: hover.region === r.id ? 'rgba(255,255,255,.06)' : undefined, color: hover.region === r.id ? '#fff' : 'var(--color-soft)' }}>
              <span className="h-1 w-4 shrink-0 rounded-full" style={{ background: r.color }} /><span className="flex-1 leading-tight">{r.name}</span><span className="tabular-nums text-fine text-mut">{r.ids.length}</span>
            </button>
          ))}
        </div>
        <div className="flex flex-wrap gap-x-3 gap-y-1.5 text-fine text-mut">
          {ORDER.map(([k, l]) => <span key={k} className="flex items-center gap-1.5"><span className="size-2 rounded-full" style={{ background: kindColor(k) }} />{l}</span>)}
        </div>
      </div>
      <div ref={box} className="min-w-0 flex-1 overflow-x-auto">
        <svg ref={svg} viewBox={`${-half} ${-half} ${RING_D} ${RING_D}`} className="mx-auto block cursor-pointer max-[700px]:min-w-[760px]" style={{ width: 'min(100%, max(calc(100vh - 175px), 800px))' }}
          role="img" aria-label="Entities on a ring grouped by project, with links bundled through the middle"
          onMouseMove={(e) => { const h = pick(e); if (h.leaf !== hover.leaf || h.region !== hover.region) setHover(h) }} onMouseLeave={() => setHover({})}
          onClick={(e) => { const h = pick(e); if (h.leaf) setSel(h.leaf); else if (h.region && byId.has(h.region)) setSel(h.region) }}>
          {ring.regions.map((r) => {
            const p0 = polar(r.a0 - ring.step * 0.6, ARC_R), p1 = polar(r.a1 + ring.step * 0.6, ARC_R)
            const on = !active || hover.region === r.id
            return <path key={r.id} d={`M${p0.x},${p0.y}A${ARC_R},${ARC_R} 0 ${r.a1 - r.a0 > Math.PI ? 1 : 0} 1 ${p1.x},${p1.y}`} fill="none" stroke={r.color} strokeWidth={hover.region === r.id ? 6 : 4} strokeLinecap="round" opacity={on ? 0.9 : 0.35} />
          })}
          {ring.links.map((l) => {
            const on = touches(l)
            if (on) return null
            return <path key={l.a + l.b} d={l.d} fill="none" stroke={l.color} strokeOpacity={active || match ? 0.06 : 0.32} strokeWidth={0.9 + (l.w / maxW) * 1.6} strokeLinecap="round" />
          })}
          {ring.links.filter(touches).map((l) => (
            <path key={l.a + l.b} d={l.d} fill="none" stroke={hn ? kindColor(hn.kind) : hr!.color} strokeOpacity={0.95} strokeWidth={1.6 + (l.w / maxW) * 3} strokeLinecap="round" />
          ))}
          {nodes.map((n) => {
            const a = ring.angle.get(n.id)!, p = polar(a, RING_R), t = polar(a, RING_R + 10)
            const deg = (a * 180) / Math.PI - 90, flip = a > Math.PI, on = lit(n.id), me = n.id === hover.leaf, big = isBig(n.claims)
            return (
              <g key={n.id} opacity={on ? 1 : 0.28}>
                <circle cx={p.x} cy={p.y} r={dotR(n.claims)} fill={kindColor(n.kind)} stroke="#0b0b0c" strokeWidth={1} />
                <text transform={`translate(${t.x},${t.y}) rotate(${flip ? deg + 180 : deg})`} textAnchor={flip ? 'end' : 'start'} dominantBaseline="middle"
                  fontSize={me ? 13.5 : 12} fontWeight={me || big ? 650 : 450} fill={me ? '#fff' : big ? '#ececf1' : '#a9aab5'}>{shortName(n.name)}</text>
              </g>
            )
          })}
          {(hn || hr) && (
            <g style={{ pointerEvents: 'none' }}>
              <text textAnchor="middle" y={-4} fontSize={24} fontWeight={700} fill="#fff" style={{ paintOrder: 'stroke', stroke: '#0b0b0c', strokeWidth: 6 }}>{hn ? shortName(hn.name) : hr!.name}</text>
              <text textAnchor="middle" y={20} fontSize={13} fill="#a1a1aa" style={{ paintOrder: 'stroke', stroke: '#0b0b0c', strokeWidth: 5 }}>{hn ? `${hn.claims} claims` : `${hr!.ids.length} entities`}</text>
            </g>
          )}
        </svg>
      </div>
    </div>
  )
}

function Focus({ cur, byId, edges, setSel }: { cur: GraphNode; byId: Map<string, GraphNode>; edges: KgGraph['edges']; setSel: (id: string) => void }) {
  const near = useMemo(() => related(cur.id, byId, edges), [cur, byId, edges])
  const maxW = Math.max(1, ...near.map((x) => x.w))
  const pts = near.map((x, i) => {
    const a = -Math.PI / 2 + (i / Math.max(near.length, 1)) * Math.PI * 2
    return { ...x, n: byId.get(x.id)!, x: CX + Math.cos(a) * 280, y: CY + Math.sin(a) * 180 }
  })
  const r = (c: number) => 7 + Math.min(Math.sqrt(c) * 0.9, 15)
  return (
    <div className="flex flex-col gap-2 px-5 pb-6 pt-2">
      <div className="flex flex-wrap items-center gap-3">
        <button type="button" className="btn ghost sm" onClick={() => setSel('')}><ArrowLeft size={14} />All entities</button>
        <span className="text-fine text-mut">Lines are claims that name both; thicker means more. Click a neighbour to move there</span>
      </div>
      {!near.length && <div className="pt-10 text-center text-body text-mut">{cur.name} has no claims shared with other entities yet.</div>}
      <svg viewBox={`0 0 ${VW} ${VH}`} className="w-full max-w-[900px] self-center" role="img" aria-label={`${cur.name} and the entities it is mentioned with`}>
        {pts.map((p) => {
          const c = kindColor(p.n.kind)
          const mx = (CX + p.x) / 2, my = (CY + p.y) / 2
          return (
            <g key={p.id}>
              <line x1={CX} y1={CY} x2={p.x} y2={p.y} stroke={c} strokeOpacity={0.55} strokeWidth={1.5 + (p.w / maxW) * 6} strokeLinecap="round" />
              <g transform={`translate(${mx},${my})`}>
                <rect x={-15} y={-10} width={30} height={20} rx={10} fill="#111114" stroke="#2f2f36" />
                <text textAnchor="middle" y={4} fontSize={11.5} fill="#c7c7cc" className="tabular-nums">{p.w}</text>
              </g>
            </g>
          )
        })}
        {pts.map((p) => {
          const c = kindColor(p.n.kind), rr = r(p.n.claims), below = p.y >= CY - 40
          return (
            <g key={p.id} transform={`translate(${p.x},${p.y})`} className="cursor-pointer" onClick={() => setSel(p.id)} role="button" aria-label={`Focus ${p.n.name}`}>
              <title>{`${p.n.name}: ${p.w} claims name both`}</title>
              <circle r={rr + 8} fill="transparent" />
              <circle r={rr} fill={c} fillOpacity={0.9} stroke="#0b0b0c" strokeWidth={2} />
              <Label lines={wrap(shortName(p.n.name))} y={below ? rr + 17 : -rr - 10} up={!below} />
            </g>
          )
        })}
        <g transform={`translate(${CX},${CY})`}>
          <circle r={40} fill={kindColor(cur.kind)} fillOpacity={0.18} />
          <circle r={30} fill={kindColor(cur.kind)} stroke="#fff" strokeOpacity={0.8} strokeWidth={2} />
          <text textAnchor="middle" y={58} fontSize={19} fontWeight={700} fill="#fff" style={{ paintOrder: 'stroke', stroke: '#0b0b0c', strokeWidth: 5 }}>{shortName(cur.name)}</text>
          <text textAnchor="middle" y={78} fontSize={12.5} fill="#a1a1a8" style={{ paintOrder: 'stroke', stroke: '#0b0b0c', strokeWidth: 4 }}>{cur.claims} claims</text>
        </g>
      </svg>
      <div className="hidden flex-col gap-1 max-[700px]:flex">
        {pts.map((p) => (
          <button key={p.id} type="button" onClick={() => setSel(p.id)} className="flex items-center gap-2.5 rounded-lg px-2 py-2 text-left hover:bg-white/[.05]">
            <span className="size-2.5 shrink-0 rounded-full" style={{ background: kindColor(p.n.kind) }} />
            <span className="flex-1 text-body">{shortName(p.n.name)}</span>
            <span className="h-1.5 rounded-full" style={{ width: 8 + (p.w / maxW) * 70, background: kindColor(p.n.kind), opacity: 0.6 }} />
            <span className="w-8 text-right text-fine tabular-nums text-mut">{p.w}</span>
          </button>
        ))}
      </div>
    </div>
  )
}
