import { useEffect, useMemo, useRef, useState, type ReactNode } from 'react'
import { Link, useNavigate, useSearchParams } from 'react-router-dom'
import Guide, { type Ask } from '@/components/Guide'
import { dayFmt, get, hueOf, useApi } from '@/lib/api'
import { useShell } from '@/components/Shell'
import type { DDecision, DLink, DOverview, DProjectView } from '@/lib/types'
import '@/next.css'

export const AMBER = '#f0a646'
const OLD = '#ffb3a6', NEW = '#a9dcff'
const short = (id: string) => id.slice(0, 8)
const live = (d: DDecision) => d.state === 'settled' && !d.superseded_by
const ROW = 52, STEP = 18, LIMIT = 90
const srcLink = (d: DDecision) => d.source_id ? `/source/${d.source_id}${d.chunk_id ? `?c=${d.chunk_id}` : ''}` : ''

function restateHeads(decs: DDecision[], links: DLink[]) {
  const parent = new Map<string, string>(decs.map((d) => [d.id, d.id]))
  const find = (x: string): string => { const p = parent.get(x) ?? x; if (p === x) return x; const r = find(p); parent.set(x, r); return r }
  for (const l of links) if (l.kind === 'restates' && parent.has(l.a) && parent.has(l.b)) parent.set(find(l.a), find(l.b))
  const by = new Map<string, DDecision[]>()
  for (const d of decs) { const r = find(d.id); by.set(r, [...(by.get(r) ?? []), d]) }
  const head = new Map<string, string>()
  for (const ms of by.values()) {
    const sorted = ms.slice().sort((a, b) => a.day.localeCompare(b.day))
    const top = sorted.find(live) ?? sorted[sorted.length - 1]
    for (const m of ms) head.set(m.id, top.id)
  }
  return head
}

function useLanes() {
  const { data: ov } = useApi<DOverview>('/api/kg/decisions')
  const [res, setRes] = useState<{ all: DDecision[]; head: Map<string, string>; why: Map<string, string> } | null>(null)
  useEffect(() => {
    if (!ov) return
    const moving = ov.projects.filter((p) => p.state === 'moving').map((p) => p.name)
    let on = true
    Promise.all(moving.map((n) => get<DProjectView>(`/api/kg/decisions?project=${encodeURIComponent(n)}`))).then((views) => {
      if (!on) return
      const byId = new Map<string, DDecision>(), links: DLink[] = []
      for (const v of views) { for (const d of v.decisions) if (d.day) byId.set(d.id, d); links.push(...v.links) }
      const names = new Set(moving)
      const all = [...byId.values()].filter((d) => names.has(d.thread))
      const head = restateHeads(all.filter(live), links)
      for (const d of all) if (!live(d)) head.set(d.id, d.id)
      const why = new Map(links.filter((l) => l.kind === 'changed' && l.reason).map((l) => [`${l.a}|${l.b}`, l.reason]))
      setRes({ all, head, why })
    })
    return () => { on = false }
  }, [ov])
  return res
}

export default function Lanes({ tabs }: { tabs: ReactNode }) {
  const { today } = useShell()
  const data = useLanes()
  const nav = useNavigate()
  const [sp] = useSearchParams()
  const [only, setOnly] = useState<string | null>(sp.get('thread'))
  const [showReplaced, setShowReplaced] = useState(true)
  const [sel, setSel] = useState<string | null>(sp.get('id'))
  const listRef = useRef<HTMLDivElement>(null)

  const heads = useMemo(() => {
    if (!data) return []
    return data.all.filter((d) => data.head.get(d.id) === d.id).sort((a, b) => b.day.localeCompare(a.day) || b.id.localeCompare(a.id))
  }, [data])
  const order = useMemo(() => [...new Set(heads.map((d) => d.thread))], [heads])
  const rows = useMemo(() => heads.filter((d) => (!only || d.thread === only) && (showReplaced || live(d))).slice(0, LIMIT), [heads, only, showReplaced])
  const lanes = order.filter((t) => rows.some((d) => d.thread === t))
  const at = new Map(rows.map((d, i) => [d.id, i]))
  const headOf = (id: string) => data?.head.get(id) ?? id
  const newerOf = (d: DDecision) => d.superseded_by ? data?.all.find((o) => o.id === headOf(d.superseded_by ?? '')) : undefined
  const start = rows.find((d) => { const n = newerOf(d); return !live(d) && !!n && n.day >= d.day })
  const cur = rows.find((d) => d.id === sel) ?? (only ? rows[0] : start ?? rows[0])
  const gw = Math.max(lanes.length, 1) * STEP + 34

  useEffect(() => {
    const onKey = (e: KeyboardEvent) => {
      const t = e.target as HTMLElement | null
      if (t && (t.tagName === 'INPUT' || t.tagName === 'TEXTAREA' || t.isContentEditable) || e.metaKey || e.ctrlKey || e.altKey || !rows.length) return
      const i = Math.max(rows.findIndex((d) => d.id === cur?.id), 0)
      let n: number | null = null
      if (e.key === 'j' || e.key === 'ArrowDown') n = Math.min(i + 1, rows.length - 1)
      else if (e.key === 'k' || e.key === 'ArrowUp') n = Math.max(i - 1, 0)
      else if (e.key === 'Enter') { const l = srcLink(rows[i]); if (l) nav(l); e.preventDefault(); return }
      else if (e.key === 'c') { void navigator.clipboard?.writeText(rows[i].id); return }
      if (n === null) return
      e.preventDefault()
      setSel(rows[n].id)
      listRef.current?.querySelector(`[data-id="${rows[n].id}"]`)?.scrollIntoView({ block: 'nearest' })
    }
    window.addEventListener('keydown', onKey)
    return () => window.removeEventListener('keydown', onKey)
  }, [rows, cur, nav])

  const pick = (id: string) => {
    if (only && !rows.some((d) => d.id === id)) setOnly(null)
    setSel(id)
    setTimeout(() => listRef.current?.querySelector(`[data-id="${id}"]`)?.scrollIntoView({ block: 'nearest', behavior: 'smooth' }), 60)
  }
  const guide = (() => {
    if (!cur || !data) return null
    const newerId = cur.superseded_by ? headOf(cur.superseded_by) : ''
    const newer = data.all.find((o) => o.id === newerId)
    const older = data.all.filter((o) => o.superseded_by && headOf(o.superseded_by) === cur.id)
    const reason = newer ? data.why.get(`${cur.superseded_by}|${cur.id}`) ?? data.why.get(`${newerId}|${cur.id}`) : older.map((o) => data.why.get(`${cur.id}|${o.id}`)).find(Boolean)
    const i = rows.findIndex((d) => d.id === cur.id)
    const nextRep = rows.slice(i + 1).find((d) => !live(d))
    const asks: Ask[] = []
    if (newer) asks.push({ key: 'newer', label: 'What replaced it?', on: () => pick(newer.id) })
    if (older[0]) asks.push({ key: 'older', label: 'What did it replace?', on: () => pick(older[0].id) })
    asks.push(only ? { key: 'all', label: 'Back to every project', on: () => setOnly(null) } : { key: 'thread', label: `What else did ${cur.thread} decide?`, on: () => { setOnly(cur.thread); setSel(cur.id) } })
    if (nextRep) asks.push({ key: 'next', label: 'Show the next replacement', on: () => pick(nextRep.id) })
    const head = newer ? <>“{cur.title}” was replaced{newer.day >= cur.day ? ` on ${dayFmt(newer.day)}` : ''}.</> : older.length ? <>On {dayFmt(cur.day)}, {cur.thread} changed its mind: “{cur.title}”.</> : <>On {dayFmt(cur.day)}, {cur.thread} decided “{cur.title}”.</>
    const sub = newer ? `Now: ${newer.title}${reason ? `. Why: ${reason}` : ''}` : reason ? `Why: ${reason}` : older.length ? `It replaced: ${older.map((o) => o.title).join('; ')}` : undefined
    return <Guide head={head} sub={sub} asks={asks} />
  })()
  const x = (t: string) => 18 + Math.max(lanes.indexOf(t), 0) * STEP
  const y = (i: number) => i * ROW + ROW / 2
  const bend = 18 + lanes.length * STEP

  return (
    <div className="nx-page">
      <div className="mx-auto flex max-w-[1400px] flex-col gap-4">
        <div className="nx-in flex flex-wrap items-center gap-x-4 gap-y-2"><h1 className="nx-title">Explore</h1>{tabs}</div>
        {guide}
        <div className="flex flex-wrap items-center gap-1.5">
          <Chip on={!only} onClick={() => setOnly(null)}>All threads</Chip>
          {order.map((t) => <Chip key={t} on={only === t} hue={hueOf(t, today?.threads)} onClick={() => setOnly(only === t ? null : t)}>{t}</Chip>)}
          <span className="flex-1" />
          <button type="button" onClick={() => setShowReplaced(!showReplaced)} title="Show or hide decisions that were replaced later" className="inline-flex h-[26px] items-center gap-1.5 rounded-md px-2.5 text-fine font-medium"
            style={{ color: showReplaced ? AMBER : 'var(--color-soft)', background: showReplaced ? AMBER + '1f' : 'rgba(255,255,255,.04)', border: `1px solid ${showReplaced ? AMBER + '66' : 'var(--color-line2)'}` }}>
            <span className="size-2.5 rounded-full" style={{ border: `2px solid ${AMBER}` }} />{showReplaced ? 'Replaced shown' : 'Replaced hidden'}
          </button>
        </div>
        <section className="nx-panel flex overflow-hidden max-[900px]:flex-col" style={{ minHeight: 560 }}>
          <div className="flex min-w-0 flex-1 flex-col">
            <div ref={listRef} className="relative overflow-y-auto" style={{ maxHeight: 'calc(100vh - 290px)', minHeight: 420 }}>
              {!data && <div className="p-6 text-body text-mut">Loading decisions…</div>}
              {data && !rows.length && <div className="p-6 text-body text-mut">No decisions in active threads yet.</div>}
              <svg width={gw} height={rows.length * ROW} className="pointer-events-none absolute left-0 top-0 max-[700px]:hidden" aria-hidden="true">
                {lanes.map((t) => {
                  const ix = rows.flatMap((d, i) => d.thread === t ? [i] : [])
                  return <line key={t} x1={x(t)} x2={x(t)} y1={ix[0] === 0 ? 0 : y(ix[0])} y2={y(ix[ix.length - 1])} stroke={hueOf(t, today?.threads)} strokeOpacity={0.8} strokeWidth={2} />
                })}
                {rows.map((d, i) => {
                  if (!d.superseded_by) return null
                  const j = at.get(headOf(d.superseded_by))
                  if (j === undefined || j === i) return null
                  const lit = cur && (d.id === cur.id || rows[j].id === cur.id)
                  const a = { x: x(d.thread), y: y(i) }, b = { x: x(rows[j].thread), y: y(j) }
                  return <path key={d.id} d={`M${a.x} ${a.y} C${bend} ${a.y} ${bend} ${b.y} ${b.x} ${b.y}`} fill="none" stroke={AMBER} strokeOpacity={lit ? 1 : 0.55} strokeWidth={lit ? 2 : 1.4} strokeDasharray="4 3" />
                })}
                {rows.map((d, i) => {
                  const on = d.id === cur?.id, r = on ? 7 : 5
                  return <g key={d.id}>
                    <circle cx={x(d.thread)} cy={y(i)} r={r} fill={live(d) ? hueOf(d.thread, today?.threads) : '#141416'} stroke={live(d) ? 'none' : AMBER} strokeWidth={2} />
                    {on && <circle cx={x(d.thread)} cy={y(i)} r={r + 3} fill="none" stroke="var(--color-ink)" strokeOpacity={0.9} strokeWidth={1.5} />}
                  </g>
                })}
              </svg>
              {rows.map((d) => {
                const on = d.id === cur?.id
                return (
                  <button key={d.id} data-id={d.id} type="button" onClick={() => setSel(d.id)} aria-pressed={on} className="flex w-full items-center gap-3.5 border-b border-line/70 pr-4 text-left transition-colors hover:bg-white/[.04] max-[700px]:!h-auto max-[700px]:py-3 max-[700px]:!pl-4"
                    style={{ height: ROW, paddingLeft: gw + 6, background: on ? 'rgba(255,255,255,.06)' : undefined }}>
                    <span className="w-[74px] shrink-0 font-mono text-fine" style={{ color: live(d) ? (on ? 'var(--color-ink)' : 'var(--color-mut)') : AMBER }}>{short(d.id)}</span>
                    <span className="line-clamp-2 min-w-0 flex-1 text-body leading-snug" style={{ color: live(d) ? 'var(--color-ink)' : 'var(--color-mut)', fontWeight: on ? 500 : 400, textDecoration: live(d) ? undefined : `line-through ${AMBER}80` }}>{d.title}</span>
                    {d.superseded_by && <span className="shrink-0 font-mono text-cap" style={{ color: AMBER }}>→ {short(headOf(d.superseded_by))}</span>}
                    <span className="w-14 shrink-0 text-right text-fine text-mut">{dayFmt(d.day)}</span>
                  </button>
                )
              })}
            </div>
            <div className="mt-auto flex flex-wrap gap-4 border-t border-line px-4 py-2 font-mono text-cap text-mut">
              <span><b className="font-semibold text-ink">j k</b> move</span><span><b className="font-semibold text-ink">⏎</b> open session</span><span><b className="font-semibold text-ink">c</b> copy id</span>
            </div>
          </div>
          {cur && data && <Inspector key={cur.id} d={cur} all={data.all} headOf={headOf} why={data.why} hue={hueOf(cur.thread, today?.threads)} />}
        </section>
      </div>
    </div>
  )
}

function Chip({ on, hue, onClick, children }: { on: boolean; hue?: string; onClick: () => void; children: ReactNode }) {
  return (
    <button type="button" onClick={onClick} className="inline-flex h-[26px] items-center gap-1.5 rounded-md px-2.5 text-fine font-medium"
      style={{ color: on ? 'var(--color-ink)' : 'var(--color-soft)', background: on ? 'rgba(255,255,255,.1)' : 'rgba(255,255,255,.03)', border: `1px solid ${on ? 'var(--color-line2)' : 'var(--color-line)'}` }}>
      {hue && <span className="h-3 w-[3px] rounded-sm" style={{ background: hue }} />}{children}
    </button>
  )
}

function Inspector({ d, all, headOf, why, hue }: { d: DDecision; all: DDecision[]; headOf: (id: string) => string; why: Map<string, string>; hue: string }) {
  const [copied, setCopied] = useState(false)
  const older = all.filter((o) => o.superseded_by && headOf(o.superseded_by) === d.id).sort((a, b) => a.day.localeCompare(b.day))
  const newerId = d.superseded_by ? headOf(d.superseded_by) : ''
  const newer = all.find((o) => o.id === newerId)
  const src = srcLink(d)
  const reasons = older.flatMap((o) => why.get(`${d.id}|${o.id}`) ?? [])
  const replacedWhy = why.get(`${d.superseded_by}|${d.id}`) ?? why.get(`${newerId}|${d.id}`)
  return (
    <aside className="flex w-[340px] shrink-0 flex-col gap-4 overflow-y-auto border-l border-line bg-white/[.015] p-5 max-[900px]:w-auto max-[900px]:border-l-0 max-[900px]:border-t">
      <div className="flex items-center gap-2">
        <span className="rounded-md bg-white/[.06] px-2 py-0.5 font-mono text-fine font-medium">{short(d.id)}</span>
        <span className="rounded-md px-2.5 py-0.5 text-cap font-semibold" style={live(d) ? { background: hue, color: '#111114' } : { background: AMBER + '24', color: AMBER }}>{live(d) ? 'Settled' : 'Replaced'}</span>
      </div>
      <div className="flex items-center gap-2 text-fine"><span className="h-3 w-[3px] rounded-sm" style={{ background: hue }} /><span className="text-soft">{d.thread}</span><span className="text-mut">{dayFmt(d.day)}</span></div>
      <h3 className="text-sub font-semibold leading-snug">{d.title}</h3>
      {older.length > 0 && (
        <Section title="Replaces">
          <Diff old={older.map((o) => o.title)} next={d.title} />
          <div className="font-mono text-cap text-mut">{older.map((o) => `${short(o.id)} (${dayFmt(o.day)})`).join(', ')} → {short(d.id)}</div>
          {reasons.map((r) => <p key={r} className="text-body leading-snug text-soft">{r}</p>)}
        </Section>
      )}
      {newerId && (
        <Section title="Replaced by">
          <Diff old={[d.title]} next={newer?.title ?? newerId} />
          <div className="font-mono text-cap text-mut">{short(d.id)} → {short(newerId)}{newer ? ` (${dayFmt(newer.day)})` : ''}</div>
          {replacedWhy && <p className="text-body leading-snug text-soft">{replacedWhy}</p>}
        </Section>
      )}
      {d.quote && <Section title="What you said"><div className="rounded-lg bg-white/[.04] p-3 text-body">“{d.quote}”</div></Section>}
      <div className="flex flex-wrap gap-2 pt-1">
        {src && <Link className="btn" to={src}>Open session</Link>}
        <button type="button" className="btn" onClick={() => { void navigator.clipboard?.writeText(d.id); setCopied(true) }}>{copied ? 'Copied' : 'Copy id'}</button>
        <Link className="btn ghost" to={`/thread/${encodeURIComponent(d.thread)}`}>Thread</Link>
      </div>
    </aside>
  )
}

function Section({ title, children }: { title: string; children: ReactNode }) {
  return <div className="flex flex-col gap-2"><div className="text-fine text-mut">{title}</div>{children}</div>
}

function Diff({ old, next }: { old: string[]; next: string }) {
  return (
    <div className="overflow-hidden rounded-lg border border-line font-mono text-fine leading-snug">
      {old.map((t, i) => <div key={i} className="px-3 py-1.5" style={{ color: OLD, background: OLD + '14' }}>- {t}</div>)}
      <div className="px-3 py-1.5" style={{ color: NEW, background: NEW + '14' }}>+ {next}</div>
    </div>
  )
}
