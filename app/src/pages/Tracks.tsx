import { useMemo, useState, type ReactNode } from 'react'
import { Link, useSearchParams } from 'react-router-dom'
import { dayFmt, hueOf, useApi } from '@/lib/api'
import { useShell } from '@/components/Shell'
import Guide, { type Ask } from '@/components/Guide'
import type { Trail } from '@/lib/types'
import '@/next.css'

type Src = Trail['sources'][number]
type Item = Trail['items'][number]

const DAY = 864e5
const SHOWN = 8
const iso = (t: number) => new Date(t).toISOString().slice(0, 10)
const ts = (d: string) => Date.UTC(+d.slice(0, 4), +d.slice(5, 7) - 1, +d.slice(8, 10))
const weekday = (d: string) => new Date(d + 'T12:00:00').toLocaleDateString('en-GB', { weekday: 'long', day: 'numeric', month: 'long' })

function useTracks(span: number) {
  const now = new Date(), today = iso(Date.UTC(now.getFullYear(), now.getMonth(), now.getDate()))
  const { data } = useApi<Trail>(`/api/trail?since=${iso(ts(today) - 29 * DAY)}`)
  return useMemo(() => {
    if (!data) return null
    const from = iso(ts(today) - (span - 1) * DAY)
    const axis = Array.from({ length: span }, (_, i) => iso(ts(from) + i * DAY))
    const per = new Map<string, { ses: Map<string, Src[]>; dec: Map<string, Item[]>; last: string }>()
    const lane = (t: string) => { let p = per.get(t); if (!p) { p = { ses: new Map(), dec: new Map(), last: '' }; per.set(t, p) } return p }
    for (const s of data.sources) if (s.kind === 'session' && s.d >= from) { const p = lane(s.thread); p.ses.set(s.d, [...(p.ses.get(s.d) ?? []), s]); if (s.d > p.last) p.last = s.d }
    for (const i of data.items) if (i.type === 'decision' && i.d >= from) { const p = lane(i.thread); p.dec.set(i.d, [...(p.dec.get(i.d) ?? []), i]); if (i.d > p.last) p.last = i.d }
    const all = [...per.entries()].map(([name, p]) => ({ name, ...p })).sort((a, b) => b.last.localeCompare(a.last))
    const peak = Math.max(1, ...all.flatMap((l) => [...l.ses.values()].map((v) => v.length)))
    const decDays = axis.filter((d) => all.some((l) => l.dec.has(d)))
    return { axis, all, peak, decDays }
  }, [data, span, today])
}

export default function Tracks({ tabs }: { tabs: ReactNode }) {
  const { today } = useShell()
  const [sp, setSp] = useSearchParams()
  const [span, setSpan] = useState(() => (window.innerWidth < 700 ? 7 : 14))
  const [every, setEvery] = useState(false)
  const m = useTracks(span)
  if (!m) return <div className="nx-page"><div className="text-mut">Loading</div></div>
  const lanes = every ? m.all : m.all.slice(0, SHOWN)
  const asked = sp.get('day')
  const cur = asked && m.axis.includes(asked) ? asked : m.decDays[m.decDays.length - 1] ?? m.axis[m.axis.length - 1]
  const setDay = (d: string) => { const n = new URLSearchParams(sp); n.set('view', 'tracks'); n.set('day', d); setSp(n, { replace: true }) }
  const ci = m.axis.indexOf(cur), n = m.axis.length
  const pct = (i: number) => `${(i / n) * 100}%`
  const decided = m.all.flatMap((l) => (l.dec.get(cur) ?? []).map((i) => ({ thread: l.name, title: i.title })))
  const sessions = m.all.flatMap((l) => (l.ses.get(cur) ?? []).map((s) => ({ thread: l.name, id: s.id, title: s.title })))
  const hue = (t: string) => hueOf(t, today?.threads)
  const di = m.decDays.indexOf(cur)
  const prev = di > 0 ? m.decDays[di - 1] : di < 0 ? [...m.decDays].reverse().find((d) => d < cur) : undefined
  const next = di >= 0 ? m.decDays[di + 1] : m.decDays.find((d) => d > cur)
  const busiest = [...m.decDays].sort((a, b) => m.all.reduce((s, l) => s + (l.dec.get(b)?.length ?? 0), 0) - m.all.reduce((s, l) => s + (l.dec.get(a)?.length ?? 0), 0))[0]
  const projects = [...new Set(decided.map((x) => x.thread))]
  const head = decided.length
    ? <>{weekday(cur)}: {decided.length} {decided.length === 1 ? 'decision' : 'decisions'} in {projects.length > 2 ? `${projects.length} projects` : projects.join(' and ')}.</>
    : <>{weekday(cur)}: {sessions.length ? `${sessions.length} sessions, nothing decided.` : 'nothing logged.'}</>
  const asks: Ask[] = []
  if (prev) asks.push({ key: 'prev', label: `← Decisions on ${dayFmt(prev)}`, on: () => setDay(prev) })
  if (next) asks.push({ key: 'next', label: `Decisions on ${dayFmt(next)} →`, on: () => setDay(next) })
  if (busiest && busiest !== cur) asks.push({ key: 'busy', label: `Busiest day: ${dayFmt(busiest)}`, on: () => setDay(busiest) })
  const LW = 'clamp(110px, 18vw, 200px)'

  return (
    <div className="nx-page">
      <div className="mx-auto flex max-w-[1400px] flex-col gap-4">
        <div className="nx-in flex flex-wrap items-center gap-x-4 gap-y-2"><h1 className="nx-title">Explore</h1>{tabs}<span className="flex-1" />
          <div className="seg">
            {([[7, 'Week'], [14, '2 weeks'], [30, 'Month']] as const).map(([k, l]) => <button key={k} type="button" aria-pressed={span === k} onClick={() => setSpan(k)}>{l}</button>)}
          </div>
        </div>
        <Guide head={head} sub={decided.length ? 'Each decision that day is labelled on its track at the playhead.' : undefined} asks={asks} />
        <div className="overflow-x-auto">
          <section className="nx-panel flex overflow-hidden" style={{ minWidth: 120 + span * 34 }}>
            <div className="shrink-0 border-r border-line" style={{ width: LW }}>
              <div className="flex items-center gap-1.5 px-3.5 text-cap text-mut max-[700px]:invisible" style={{ height: 30 }}><span className="h-2 w-2.5 rounded-sm bg-soft/50" />sessions<span className="ml-2 size-2 rotate-45 bg-soft" />decisions</div>
              {lanes.map((l) => (
                <Link key={l.name} to={`/thread/${encodeURIComponent(l.name)}`} className="flex items-center gap-2.5 border-t border-line px-3.5 text-body hover:bg-white/[.03]" style={{ height: 52 }}>
                  <span className="size-2.5 shrink-0 rounded-[3px]" style={{ background: hue(l.name) }} /><span className="line-clamp-2">{l.name}</span>
                </Link>
              ))}
            </div>
            <div className="relative min-w-0 flex-1 cursor-pointer" style={{ height: 30 + 52 * lanes.length }}
              onClick={(e) => { const r = e.currentTarget.getBoundingClientRect(); const i = Math.floor(((e.clientX - r.left) / r.width) * n); if (m.axis[i]) setDay(m.axis[i]) }}>
              {m.axis.map((d, i) => (
                <div key={d} className="absolute bottom-0 top-0" style={{ left: pct(i), width: pct(1), background: i % 2 === 0 ? 'rgba(255,255,255,.02)' : undefined }}>
                  {i !== ci && (n <= 14 || i % 3 === 0) && <span className="absolute left-1.5 font-mono text-cap text-mut" style={{ top: 8 }}>{d.endsWith('-01') || i === 0 ? dayFmt(d) : String(+d.slice(8))}</span>}
                </div>
              ))}
              {lanes.map((l, k) => (
                <div key={l.name} className="absolute left-0 right-0 border-t border-line" style={{ top: 30 + k * 52, height: 52 }}>
                  {m.axis.map((d, i) => {
                    const s = l.ses.get(d)?.length ?? 0, c = l.dec.get(d)?.length ?? 0, sz = Math.min(5 + c * 1.1, 12)
                    return (
                      <div key={d} className="absolute bottom-0 top-0" style={{ left: pct(i), width: pct(1) }} title={s || c ? `${l.name}, ${dayFmt(d)}: ${s} sessions, ${c} decisions` : undefined}>
                        {s > 0 && <div className="absolute rounded-[3px]" style={{ left: 4, right: 4, bottom: 4, height: Math.max((s / m.peak) * 26, 3), background: hue(l.name), opacity: 0.55 }} />}
                        {c > 0 && <div className="absolute left-1/2 rotate-45" style={{ top: 12, width: sz, height: sz, marginLeft: -sz / 2, marginTop: -sz / 2, background: hue(l.name), boxShadow: i === ci ? `0 0 12px ${hue(l.name)}` : undefined }} />}
                      </div>
                    )
                  })}
                  {(l.dec.get(cur) ?? []).slice(0, 1).map((x) => {
                    const right = ci > n * 0.55
                    return <span key={x.title} className="pointer-events-none absolute max-w-[46%] truncate rounded-md border bg-[#15131fee] px-2 py-0.5 text-fine font-semibold text-white"
                      style={{ top: 3, borderColor: hue(l.name), ...(right ? { right: `calc(${100 - ((ci + 0.5) / n) * 100}% + 12px)` } : { left: `calc(${((ci + 0.5) / n) * 100}% + 12px)` }) }}>{x.title}{(l.dec.get(cur)?.length ?? 0) > 1 ? ` +${(l.dec.get(cur)?.length ?? 0) - 1}` : ''}</span>
                  })}
                </div>
              ))}
              <div className="pointer-events-none absolute bottom-0 w-0.5 bg-ink shadow-[0_0_10px_#fff]" style={{ top: 26, left: `calc(${pct(ci + 0.5)} - 1px)` }} />
              <span className="pointer-events-none absolute -translate-x-1/2 whitespace-nowrap rounded bg-ink px-1.5 py-px font-mono text-cap font-semibold text-[#111114]" style={{ top: 6, left: `clamp(34px, ${pct(ci + 0.5)}, calc(100% - 34px))` }}>{dayFmt(cur)}</span>
            </div>
          </section>
        </div>
        {m.all.length > SHOWN && <button type="button" className="btn ghost self-start" onClick={() => setEvery(!every)}>{every ? `Show the ${SHOWN} most recent` : `Show all ${m.all.length} projects`}</button>}
        <section className="nx-panel flex flex-col gap-2.5 p-[18px]">
          <h3 className="text-sub font-semibold">At the playhead <span className="ml-2 text-fine font-normal text-mut">{dayFmt(cur)}</span></h3>
          {!decided.length && !sessions.length && <div className="text-body text-mut">Nothing logged that day.</div>}
          {decided.slice(0, 8).map((x, i) => (
            <Link key={i} to={`/graph?thread=${encodeURIComponent(x.thread)}`} className="flex items-start gap-2.5 rounded-md py-1 hover:bg-white/[.03]">
              <span className="mt-1.5 size-2 shrink-0 rotate-45" style={{ background: hue(x.thread) }} />
              <span><span className="block text-body leading-snug">{x.title}</span><span className="text-fine text-mut">{x.thread}</span></span>
            </Link>
          ))}
          {sessions.length > 0 && <div className="pt-1 text-fine text-mut">Sessions</div>}
          {sessions.slice(0, 6).map((x) => (
            <Link key={x.id} to={`/source/${x.id}`} className="flex items-center gap-2.5 text-body text-soft hover:text-ink">
              <span className="h-2 w-2.5 shrink-0 rounded-sm" style={{ background: hue(x.thread), opacity: 0.7 }} /><span className="truncate">{x.title}</span>
            </Link>
          ))}
        </section>
      </div>
    </div>
  )
}
