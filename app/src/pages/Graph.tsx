import { useEffect, useMemo, useState } from 'react'
import { Link, Navigate, useSearchParams } from 'react-router-dom'
import { Search as SearchIcon, Sparkles, User, X, PanelRightClose, PanelRightOpen } from 'lucide-react'
import { dayFmt, useApi } from '@/lib/api'
import Lanes from '@/pages/Lanes'
import Tracks from '@/pages/Tracks'
import Guide, { type Ask } from '@/components/Guide'
import MentionsMap, { KIND_C, related } from '@/pages/Mentions'
import More from '@/components/More'
import Paged from '@/components/Paged'
import type { GraphNode, KgClaim, KgClaims, KgEvidence, KgGraph, LineageClaim } from '@/lib/types'
import '@/next.css'

const STATUS_C: Record<string, string> = { active: '#34d399', proposed: '#8b8b95', superseded: '#fbbf24', retracted: '#fb7185' }
const STATUS_L: Record<string, string> = { active: 'kept', proposed: 'suggested', superseded: 'replaced', retracted: 'rejected' }
const WHO: Record<string, string> = { owner: 'You', assistant: 'Claude', unknown: 'Unknown' }
function ClaimCard({ c, ev, showEntities, kindOf, onPick }: { c: KgClaim; ev: KgEvidence[]; showEntities?: boolean; kindOf: (n: string) => string | undefined; onPick: (n: string) => void }) {
  const col = STATUS_C[c.status] ?? '#8b8b95'
  const names: string[] = showEntities && c.entities ? String(c.entities).split(' | ').filter(Boolean) : []
  return (
    <div className="rounded-xl border border-line bg-white/[.025] py-2.5 pl-3.5 pr-3" style={{ borderLeft: `3px solid ${col}` }}>
      <div className="flex items-center gap-2 text-cap text-mut">
        <span className="tabular-nums">{dayFmt(c.asserted_at)}</span>
        <span className="inline-flex items-center gap-1 rounded-md bg-white/[.06] px-1.5 py-px text-soft">{c.speaker === 'owner' ? <User size={10} /> : <Sparkles size={10} />}{WHO[c.speaker] ?? c.speaker}</span>
        <span className="ml-auto inline-flex items-center gap-1" style={{ color: col }}><span className="size-1.5 rounded-full" style={{ background: col }} />{STATUS_L[c.status] ?? c.status}</span>
      </div>
      <div className={`mt-1.5 line-clamp-3 text-body leading-snug ${c.status === 'superseded' ? 'text-soft' : ''}`}>{c.text}</div>
      {names.length > 0 && (
        <div className="mt-2 flex flex-wrap gap-1">
          {names.slice(0, 4).map((n) => (
            <button key={n} onClick={() => onPick(n)} className="inline-flex items-center gap-1 rounded-md border border-line2 px-2 py-px text-cap text-soft hover:bg-white/10"><span className="size-1.5 rounded-full" style={{ background: KIND_C[kindOf(n) ?? ''] ?? '#8b8b95' }} />{n.replace(/ \(.*\)/, '')}</button>
          ))}
        </div>
      )}
      {ev.length > 0 && <More label="Quote" className="mt-1.5">{ev.slice(0, 2).map((v, i) => (
        <div key={i} className="mt-1.5 border-l-2 border-line2 pl-2.5 text-fine leading-snug text-soft">
          “{v.quote}”
          <div className="mt-0.5 text-cap text-mut">{v.stated === 'inferred' ? 'inferred · ' : ''}<Link className="underline decoration-line2" to={`/source/${v.source_id}`}>{v.source_title ?? v.source}</Link></div>
        </div>
      ))}</More>}
    </div>
  )
}

const shownTabOf = (t: string) => t === 'lineage' ? 'lineage' : 'claims'

function Network({ tabs }: { tabs: React.ReactNode }) {
  const { data: lin } = useApi<LineageClaim[]>('/api/kg/lineage')
  const { data: g } = useApi<KgGraph>('/api/kg/graph')
  const [sp] = useSearchParams()
  const [sel, setSel] = useState('')
  const [q, setQ] = useState('')
  const [debouncedQ, setDebouncedQ] = useState('')
  const [status, setStatus] = useState('')
  const [speaker, setSpeaker] = useState('')
  const [open, setOpen] = useState(false)
  useEffect(() => {
    const t = window.setTimeout(() => setDebouncedQ(q), 200)
    return () => window.clearTimeout(t)
  }, [q])
  const { data: det } = useApi<KgClaims>(open ? `/api/kg/claims?entity=${encodeURIComponent(sel)}&q=${encodeURIComponent(debouncedQ)}&status=${status}&speaker=${speaker}` : null)

  const nodes = useMemo(() => (g?.nodes ?? []).filter((n) => n.claims > 0), [g])
  useEffect(() => { const e = sp.get('e'); if (e && nodes.length) { const n = nodes.find((x) => x.name.toLowerCase() === e.toLowerCase()); if (n) setSel(n.id) } }, [sp, nodes])
  const cur = nodes.find((n) => n.id === sel)
  const byId = useMemo(() => new Map<string, GraphNode>(nodes.map((n) => [n.id, n])), [nodes])
  useEffect(() => { setOpen(!!sel && window.innerWidth > 900) }, [sel])
  useEffect(() => { if (window.innerWidth <= 700 && !sp.get('e') && nodes.length) setSel((s) => s || [...nodes].sort((a, b) => b.claims - a.claims)[0].id) }, [nodes, sp])
  const nbr = useMemo(() => {
    const m = new Map<string, number>()
    if (sel) for (const x of related(sel, byId, g?.edges ?? [])) m.set(x.id, x.w)
    return m
  }, [g, sel, byId])
  const aliases = cur ? (g?.nodes.find((n) => n.id === cur.id)?.aliases ?? '') : ''
  const [tab, setTab] = useState(sp.get('tab') ?? 'claims')
  useEffect(() => { const t = sp.get('tab'); if (t) setTab(t) }, [sp])
  const kindOfName = (n: string) => nodes.find((x) => x.name === n)?.kind
  const pickByName = (n: string) => { const m = nodes.find((x) => x.name === n); if (m) { setSel(m.id); setTab('claims') } }
  const entLineage = (lin ?? []).filter((l) => !cur || (l.path ?? '').split(' → ').includes(cur.name))

  useEffect(() => {
    const onKey = (e: KeyboardEvent) => { if (e.key === 'Escape') setSel('') }
    window.addEventListener('keydown', onKey)
    return () => window.removeEventListener('keydown', onKey)
  }, [])

  const ranked = [...nodes].sort((a, b) => b.claims - a.claims)
  const strongest = [...nbr.entries()].sort((a, b) => b[1] - a[1]).map(([id]) => byId.get(id)).filter((n): n is GraphNode => !!n)
  const asks: Ask[] = cur ? [
    { key: 'decided', label: `What did we decide about ${cur.name}?`, on: () => { setOpen(true); setTab('claims'); setStatus('active') }, active: open && shownTabOf(tab) === 'claims' && status === 'active' },
    ...(entLineage.length ? [{ key: 'lineage', label: `Where did ${cur.name} come from?`, on: () => { setOpen(true); setTab('lineage') }, active: open && tab === 'lineage' }] : []),
    ...(strongest[0] ? [{ key: 'next', label: `Go to ${strongest[0].name}`, on: () => setSel(strongest[0].id) }] : []),
    { key: 'ring', label: 'Back to every topic', on: () => setSel('') },
  ] : ranked.slice(0, 3).map((n) => ({ key: n.id, label: `What links to ${n.name}?`, on: () => setSel(n.id) }))
  const guideHead = cur
    ? <>{cur.name}: {cur.claims} claims{strongest[0] ? <>, linked most to {strongest[0].name}</> : null}.</>
    : ranked[0] ? <>{ranked[0].name} is named most, in {ranked[0].claims} claims; {ranked[1]?.name} and {ranked[2]?.name} follow.</> : <>No topics yet.</>
  const Chip = ({ v, cur: c, set, label, dot }: { v: string; cur: string; set: (v: string) => void; label: string; dot?: string }) => <button onClick={() => set(c === v ? '' : v)} className="inline-flex items-center gap-1.5 rounded-md px-2 text-fine font-medium transition-colors" style={{ height: 26, border: '1px solid var(--color-line2)', background: c === v ? '#34d39926' : 'rgba(255,255,255,.04)', color: c === v ? '#34d399' : 'var(--color-soft)' }}>{dot && <span className="size-1.5 rounded-full" style={{ background: dot }} />}{label}</button>
  const shownTab = shownTabOf(tab)

  return (
    <div className="nx-gmap">
      <div className="flex max-w-[calc(100%-400px)] shrink-0 flex-col gap-2.5 p-5 pb-2 max-[900px]:max-w-[calc(100%-60px)]">
        <div className="flex flex-wrap items-center gap-x-4 gap-y-2"><h1 className="nx-title">Explore</h1>{tabs}</div>
        <div className="rounded-2xl border border-line2 bg-panel/80 p-4 backdrop-blur-md"><Guide compact head={guideHead} asks={asks} /></div>
      </div>
      <MentionsMap nodes={nodes} edges={g?.edges ?? []} sel={sel} setSel={(id) => { setSel(id); if (id) setTab('claims') }} wide={!open} />

      <button title={open ? 'Hide panel' : 'Show panel'} onClick={() => setOpen((v) => !v)} className="absolute right-5 top-5 z-10 inline-flex h-8 items-center gap-2 rounded-lg border border-line2 bg-raised/90 px-2.5 text-fine font-medium text-soft transition hover:bg-white/[.06]" style={{ display: open ? 'none' : undefined }}><PanelRightOpen size={15} /><span className="max-[900px]:hidden">Claims</span></button>

      <aside style={{ display: open ? undefined : 'none' }} className="absolute bottom-5 right-5 top-5 flex w-[360px] max-w-[calc(100%-40px)] flex-col overflow-hidden rounded-2xl border border-line2 bg-panel/95 shadow-[0_16px_48px_rgba(0,0,0,.5)] backdrop-blur-md">
        <div className="border-b border-line px-4 pb-3 pt-3.5">
          {cur && (
            <div className="mb-3">
              <div className="flex items-start gap-2">
                <div className="min-w-0 flex-1"><div className="truncate text-sub font-semibold tracking-tight">{cur.name}</div>
                  <div className="mt-0.5 flex flex-wrap items-center gap-1.5 text-fine text-mut"><span className="size-2 rounded-full" style={{ background: KIND_C[cur.kind] ?? '#8b8b95' }} /><span>{cur.kind}</span><span>{cur.claims} claims</span>{aliases && <span>also {aliases}</span>}</div></div>
                <button onClick={() => setSel('')} title="Deselect (Esc)" className="grid size-7 place-items-center rounded-lg text-mut hover:bg-white/10"><X size={15} /></button>
              </div>
              {nbr.size > 0 && (
                <div className="mt-2.5 flex flex-wrap gap-1.5">
                  {[...nbr.entries()].sort((a, b) => b[1] - a[1]).slice(0, 10).map(([id, w]) => (
                    <button key={id} onClick={() => setSel(id)} className="inline-flex items-center gap-1 rounded-md border border-line2 bg-white/[.04] px-2 text-cap text-soft hover:bg-white/10" style={{ height: 24 }}><span className="size-1.5 rounded-full" style={{ background: KIND_C[byId.get(id)?.kind ?? ''] ?? '#8b8b95' }} />{byId.get(id)?.name.replace(/ \(.*\)/, '')} <span className="text-mut">{w}</span></button>
                  ))}
                </div>
              )}
            </div>
          )}
          <div className="flex items-center gap-1.5"><div className="flex flex-1 gap-1 rounded-lg bg-white/[.05] p-1">
            {([['claims', 'Claims', det?.total ?? ''], ['lineage', 'Lineage', entLineage.length || '']] as [string, string, number | ''][]).map(([k, l, n]) => (
              <button key={k} type="button" onClick={() => setTab(k)} className="flex h-8 flex-1 items-center justify-center gap-1.5 rounded-lg text-body font-medium transition-colors" style={{ background: shownTab === k ? '#2a2a30' : 'transparent', color: shownTab === k ? '#fff' : 'var(--color-soft)' }}>
                {l}{n !== '' && <span className="rounded-md px-1.5 text-cap tabular-nums" style={{ color: 'var(--color-mut)' }}>{n}</span>}
              </button>
            ))}
          </div><button title="Hide panel" onClick={() => setOpen(false)} className="grid size-8 shrink-0 place-items-center rounded-lg text-mut hover:bg-white/10"><PanelRightClose size={15} /></button></div>
        </div>
        <div className="flex-1 overflow-y-auto px-4 py-3">
          {shownTab === 'lineage' && (
            <div className="flex flex-col gap-2">
              {entLineage.length === 0 && <div className="text-body text-mut">No lineage recorded{cur ? ' for this one' : ''}.</div>}
              {entLineage.slice(0, 40).map((l) => (
                <div key={l.id} className="rounded-xl border border-line bg-white/[.025] px-3 py-2.5">
                  <div className="flex flex-wrap items-center gap-1.5 text-body">
                    {(l.path ?? '').split(' → ').map((n, i) => (
                      <span key={i} className="inline-flex items-center gap-1.5">{i > 0 && <span className="text-mut">→</span>}<button onClick={() => pickByName(n)} className="inline-flex items-center gap-1 rounded-md border border-line2 px-2 py-px hover:bg-white/10"><span className="size-1.5 rounded-full" style={{ background: KIND_C[kindOfName(n) ?? ''] ?? '#8b8b95' }} />{n.replace(/ \(.*\)/, '')}</button></span>
                    ))}
                  </div>
                  <div className="mt-1.5 flex items-center gap-2 text-cap text-mut"><span className="rounded-md bg-white/[.06] px-1.5 py-px text-soft">{l.type.replace('relation:', '')}</span><span className="tabular-nums">{dayFmt(l.asserted_at)}</span></div>
                  <More label="Quote" className="mt-1 text-cap leading-snug text-soft">“{l.quote}”</More>
                </div>
              ))}
            </div>
          )}
          {shownTab === 'claims' && (
            <>
              <div className="mb-3 grid gap-2">
                <div className="relative"><SearchIcon size={14} className="absolute left-3 top-[11px] text-mut" /><input className="nx-input !h-9 !w-full !pl-8 !text-body" placeholder="Search the claims" value={q} onChange={(e) => setQ(e.target.value)} /></div>
                <div className="flex flex-wrap items-center gap-1.5">
                  <Chip v="active" cur={status} set={setStatus} label="Kept" dot={STATUS_C.active} /><Chip v="proposed" cur={status} set={setStatus} label="Suggested" dot={STATUS_C.proposed} /><Chip v="superseded" cur={status} set={setStatus} label="Replaced" dot={STATUS_C.superseded} />
                  <span className="mx-1 h-4 w-px bg-line2" />
                  <Chip v="owner" cur={speaker} set={setSpeaker} label="You" /><Chip v="assistant" cur={speaker} set={setSpeaker} label="Claude" />
                </div>
              </div>
              <div className="flex flex-col gap-2">
                <Paged resetKey={`${sel}|${q}|${status}|${speaker}`} items={det?.claims ?? []} size={8}>{(pageRows) => pageRows.map((c) => <ClaimCard key={c.id} c={c} ev={(det?.evidence ?? []).filter((v) => v.claim_id === c.id)} showEntities={!cur} kindOf={kindOfName} onPick={pickByName} />)}</Paged>
                {det && det.claims.length === 0 && <div className="text-body text-mut">Nothing matches.</div>}
              </div>
            </>
          )}
        </div>
      </aside>
    </div>
  )
}

export default function Graph() {
  const [sp, setSp] = useSearchParams()
  const view = sp.get('view') ?? ''
  const tabs = (
    <div className="seg">
      {([['', 'Lanes'], ['tracks', 'Tracks'], ['mentions', 'Mentions']] as const).map(([k, l]) => (
        <button key={k} type="button" aria-pressed={view === k} onClick={() => { const n = new URLSearchParams(); if (k) n.set('view', k); setSp(n) }}>{l}</button>
      ))}
    </div>
  )
  if (view === 'decisions' && sp.get('p')) return <Navigate to={`/thread/${encodeURIComponent(sp.get('p') ?? '')}/decisions`} replace />
  if (view === 'mentions' || sp.get('e')) return <Network tabs={tabs} />
  if (view === 'tracks') return <Tracks tabs={tabs} />
  return <Lanes tabs={tabs} />
}
