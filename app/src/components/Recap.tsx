import { useEffect, useMemo, useState } from 'react'
import { ArrowRight, Check, ChevronDown, LoaderCircle, RefreshCw, Sparkles } from 'lucide-react'
import { dayFmt, post } from '@/lib/api'
import { useWidth, you } from '@/components/Story'
import type { Item, Recap as RecapT, ThreadDetail } from '@/lib/types'

const DAY = 864e5
const dayMs = (d: string) => Date.parse(d.slice(0, 10) + 'T12:00:00')
export const daysSince = (d?: string) => (d ? Math.max(0, Math.round((Date.now() - dayMs(d)) / DAY)) : 0)
export const elapsed = (n: number) =>
  n === 0 ? 'today' : n === 1 ? 'yesterday' : n < 60 ? `${n} days ago` : n < 365 ? `${Math.round(n / 30)} months ago` : `${Math.floor(n / 365)} year${n >= 730 ? 's' : ''} ago`

export const headlineOf = (r: RecapT) => {
  const h = r.headline.replace(/^(active|done|dropped|paused)\s*:\s*/i, '')
  return h.charAt(0).toUpperCase() + h.slice(1)
}

export const STATUS: Record<RecapT['status'], { label: string; c: string }> = {
  active: { label: 'Active', c: '#34d399' },
  paused: { label: 'Paused', c: '#fbbf24' },
  done: { label: 'Done', c: '#60a5fa' },
  dropped: { label: 'Dropped', c: '#8b8b95' },
}

export const STEP_LOOK: Record<string, { label: string; c: string }> = {
  proposed: { label: 'Suggested', c: '#a9a3ff' },
  open: { label: 'To do', c: '#f1f0f7' },
  doing: { label: 'In progress', c: '#60a5fa' },
  looks_done: { label: 'Built, check it', c: '#fbbf24' },
}

export const builtOn = (i: Item, last: string) => {
  const u = (i.updated ?? i.created ?? '').slice(0, 10)
  return last && u > last ? last : u
}

export const lifeStart = (d: ThreadDetail) => [
  ...d.sources.filter((s) => s.kind === 'session' && s.first_ts > '2000').map((s) => s.first_ts.slice(0, 10)),
  ...d.items.filter((i) => i.type === 'decision' && i.state === 'settled').map((i) => (i.source_ts ?? i.created ?? '').slice(0, 10)).filter((x) => x > '2000'),
].sort()[0]

const live = (i: Item) => !['rejected', 'parked', 'superseded'].includes(i.state)

function Strip({ d, color, last }: { d: ThreadDetail; color: string; last: string }) {
  const [ref, w] = useWidth<HTMLDivElement>()
  const marks = useMemo(() => {
    const sessions = d.sources.filter((s) => s.kind === 'session' && s.first_ts > '2000').map((s) => s.first_ts.slice(0, 10))
    const decided = d.items.filter((i) => i.type === 'decision' && i.state === 'settled').map((i) => (i.source_ts ?? i.created ?? '').slice(0, 10)).filter((x) => x > '2000')
    const built = d.items.filter((i) => i.type === 'step' && (i.state === 'done' || i.state === 'looks_done')).map((i) => builtOn(i, last)).filter((x) => x > '2000')
    return { sessions, decided, built, first: lifeStart(d) }
  }, [d, last])
  if (!marks.first || w === 0) return <div ref={ref} className="h-[74px]" />
  const today = new Date().toISOString().slice(0, 10)
  const t0 = dayMs(marks.first), t1 = Math.max(dayMs(today), t0 + DAY)
  const L = 4, R = 4, x = (s: string) => L + ((Math.min(Math.max(dayMs(s), t0), t1) - t0) / (t1 - t0)) * (w - L - R)
  const per: Record<string, number> = {}
  marks.sessions.forEach((s) => { per[s] = (per[s] ?? 0) + 1 })
  const mx = Math.max(1, ...Object.values(per))
  const AX = 46, quiet = daysSince(last), qx = x(last)
  const bar = Math.max(2, Math.min(6, (w - L - R) / ((t1 - t0) / DAY) - 1))
  return (
    <div ref={ref} className="relative h-[74px]">
      <svg width={w} height={74} className="absolute inset-0 overflow-visible">
        <defs>
          <pattern id="quiet" width="6" height="6" patternUnits="userSpaceOnUse" patternTransform="rotate(45)"><line x1="0" y1="0" x2="0" y2="6" stroke="#ffffff14" strokeWidth="2" /></pattern>
        </defs>
        {quiet >= 3 && <rect x={qx} y={4} width={Math.max(0, w - R - qx)} height={AX - 4} fill="url(#quiet)" rx={4} />}
        <line x1={L} x2={w - R} y1={AX} y2={AX} stroke="#ffffff1c" />
        {Object.entries(per).map(([s, n]) => <rect key={s} x={x(s) - bar / 2} y={AX - 4 - (n / mx) * 26} width={bar} height={4 + (n / mx) * 26} rx={1.5} fill={color} fillOpacity={0.75} style={{ filter: `drop-shadow(0 0 4px ${color}66)` }} />)}
        {marks.decided.map((s, k) => <rect key={k} x={x(s) - 3} y={8} width={6} height={6} transform={`rotate(45 ${x(s)} 11)`} fill="#d9d4ff" fillOpacity={0.8} />)}
        {marks.built.map((s, k) => <circle key={k} cx={x(s)} cy={AX} r={3} fill="#34d399" stroke="#0a0a11" strokeWidth={1.5} />)}
        <circle cx={qx} cy={AX} r={4.5} fill={color} style={{ filter: `drop-shadow(0 0 6px ${color})` }} />
      </svg>
      <div className="absolute left-0 top-[52px] text-cap text-mut">Started {dayFmt(marks.first)}</div>
      {quiet >= 3 && w - R - qx > 120 && <div className="absolute top-[18px] text-cap font-medium text-soft" style={{ left: qx + 10 }}>Quiet for {quiet} days</div>}
      <div className="absolute top-[52px] -translate-x-1/2 whitespace-nowrap text-cap font-medium" style={{ left: Math.min(Math.max(qx, 150), w - 60), color }}>Last worked {dayFmt(last)}</div>
      {w - qx > 150 && <div className="absolute right-0 top-[52px] text-cap text-mut">Today</div>}
    </div>
  )
}

function NextRow({ i, part, done }: { i: Item; part?: string; done: () => void }) {
  const look = STEP_LOOK[i.state] ?? STEP_LOOK.open
  const run = async (url: string, body: Record<string, unknown>) => { await post(url, body); done() }
  return (
    <div className="flex flex-col gap-1 rounded-xl border border-line bg-white/[.025] px-3.5 py-2.5 transition hover:border-line2 hover:bg-white/[.04]">
      <div className="flex items-center gap-2 text-cap">
        <span className="font-semibold" style={{ color: look.c }}>{look.label}</span>
        {part && <span className="truncate rounded-md bg-white/[.06] px-1.5 py-px text-soft">{part}</span>}
        <span className="ml-auto flex shrink-0 gap-1">
          {i.state === 'proposed' && <>
            <button className="btn sm ok !h-6" onClick={() => run('/api/review', { id: i.id, accept: true })}><Check size={12} />Keep</button>
            <button className="btn sm ghost !h-6" title="Not needed. Kept on file, out of the list." onClick={() => run('/api/review', { id: i.id, accept: false, park: true, reason: 'Skipped from the project page' })}>Skip</button>
          </>}
          {(i.state === 'open' || i.state === 'doing') && <button className="btn sm ok !h-6" onClick={() => run('/api/tick', { id: i.id })}><Check size={12} />Done</button>}
          {i.state === 'looks_done' && <button className="btn sm ok !h-6" onClick={() => run('/api/tick', { id: i.id })}><Check size={12} />It works</button>}
        </span>
      </div>
      <div className="line-clamp-2 text-body font-medium leading-snug" title={i.title}>{you(i.title)}</div>
    </div>
  )
}

export function pickNext(d: ThreadDetail): Item[] {
  const byId = new Map(d.items.map((i) => [i.id, i]))
  const r = d.recap?.recap
  const away = new Set((r?.elsewhere ?? []).map((e) => e.id))
  const wanted = (r?.next ?? []).map((id) => byId.get(id)).filter((i): i is Item => !!i && ['open', 'doing', 'looks_done', 'proposed'].includes(i.state))
  const rest = d.items.filter((i) => i.type === 'step' && ['doing', 'open', 'looks_done'].includes(i.state) && !away.has(i.id) && !wanted.includes(i))
    .sort((a, b) => Number(b.state === 'doing') - Number(a.state === 'doing') || b.created.localeCompare(a.created))
  return [...wanted, ...rest].slice(0, 3)
}

export default function Recap({ d, color, done, onSuggestions }: { d: ThreadDetail; color: string; done: () => void; onSuggestions: () => void }) {
  const view = d.recap
  const r = view?.recap ?? null
  const [asked, setAsked] = useState(false)
  const [showAway, setShowAway] = useState(false)
  const running = asked || !!view?.running
  useEffect(() => { if (!view?.running) setAsked(false) }, [view?.running, view?.written])
  useEffect(() => {
    if (!running) return
    const t = setInterval(done, 4000)
    const stop = setTimeout(() => setAsked(false), 180000)
    return () => { clearInterval(t); clearTimeout(stop) }
  }, [running, done])
  const write = async () => { setAsked(true); await post('/api/recap', { thread: d.thread!.name }); done() }

  const last = view?.last || d.thread?.last?.slice(0, 10) || ''
  const days = daysSince(last)
  const cold = days >= 60
  const status = STATUS[r?.status ?? 'active']
  const next = pickNext(d)
  const partOf = new Map<string, string>()
  r?.parts.forEach((p) => p.steps.forEach((id) => partOf.set(id, p.name)))
  const shown = new Set(next.map((i) => i.id))
  const suggestions = d.items.filter((i) => i.type === 'step' && i.state === 'proposed' && live(i) && !shown.has(i.id)).length
  const away = (r?.elsewhere ?? []).filter((e) => d.items.some((i) => i.id === e.id))
  const awayTo = [...new Set(away.map((e) => e.to))]
  const moveAway = async (list: { id: string; to: string }[]) => { for (const e of list) await post('/api/move', { id: e.id, thread: e.to }); done() }
  const fallback = d.decided[0]?.title

  return (
    <section className="nx-panel nx-in overflow-hidden !rounded-[22px]" style={{ background: `radial-gradient(120% 140% at 0% 0%, ${color}1f, transparent 55%), linear-gradient(180deg, #15151f, #0f0f17)` }}>
      <div className="px-8 pb-2 pt-7 max-sm:px-5">
        <div className="flex flex-wrap items-center gap-3 text-fine">
          <span className="inline-flex items-center gap-1.5 rounded-full px-2.5 py-1 font-semibold" style={{ background: status.c + '1c', color: status.c, boxShadow: `inset 0 0 0 1px ${status.c}33` }}>
            <span className="size-1.5 rounded-full" style={{ background: status.c, boxShadow: `0 0 8px ${status.c}` }} />{r ? status.label : 'No recap yet'}
          </span>
          {last && <span className="text-soft">Last worked {dayFmt(last)}, {elapsed(days)}</span>}
        </div>
        <h2 className="mt-4 max-w-[920px] font-[family-name:var(--font-display)] text-[30px] font-bold leading-[1.18] tracking-[-.022em] max-sm:text-[23px]" style={{ textWrap: 'balance' }}>
          {r ? headlineOf(r) : (fallback ? `Latest decision: ${fallback}` : d.thread?.summary || d.thread?.name)}
        </h2>
        {r?.what && cold && <p className="mt-3 max-w-[820px] text-[16px] leading-relaxed text-soft">{r.what}</p>}
        <div className="mt-6"><Strip d={d} color={color} last={last} /></div>
      </div>

      <div className="mt-2 grid grid-cols-[minmax(0,1fr)_minmax(300px,380px)] gap-0 border-t border-line max-[960px]:grid-cols-1">
        <div className="flex flex-col gap-4 px-8 pb-6 pt-5 max-sm:px-5">
          {r ? <Facts r={r} days={days} /> : (
            <div className="flex flex-col items-start gap-3 rounded-xl border border-dashed border-line2 p-4">
              <p className="text-body text-soft">A recap says what this project is, where it stands and how to pick it up, written from its own sessions and decisions.</p>
              <button className="btn primary" disabled={running} onClick={write}>{running ? <LoaderCircle size={14} className="animate-spin" /> : <Sparkles size={14} />}{running ? 'Writing the recap' : 'Write a recap'}</button>
            </div>
          )}
        </div>

        <div className="flex flex-col gap-3 border-l border-line bg-black/20 px-6 pb-6 pt-5 max-[960px]:border-l-0 max-[960px]:border-t max-sm:px-5">
          <div className="flex items-baseline justify-between gap-3">
            <h3 className="text-head font-semibold">{days >= 7 || r?.status === 'paused' ? 'Pick it up' : 'Up next'}</h3>
          </div>
          {r?.restart && <p className="text-body leading-snug text-soft">{r.restart}</p>}
          {next.length === 0 && <p className="text-body text-mut">{r?.status === 'done' || r?.status === 'dropped' ? 'Nothing open. This project is closed.' : 'No open step.'}</p>}
          {next.map((i) => <NextRow key={i.id} i={i} part={partOf.get(i.id)} done={done} />)}
          {suggestions > 0 && <button type="button" onClick={onSuggestions} className="flex items-center gap-1.5 self-start text-fine font-medium text-accent hover:underline">{suggestions} more suggestion{suggestions > 1 ? 's' : ''} to keep or skip<ArrowRight size={13} /></button>}
        </div>
      </div>

      {(r || away.length > 0) && (
        <div className="flex flex-wrap items-center gap-x-4 gap-y-2 border-t border-line px-8 py-3 text-fine text-mut max-sm:px-5">
          {r && <span>Recap written {dayFmt(view?.written)} from this project's sessions and decisions.</span>}
          {r && !view?.fresh && !running && <button className="inline-flex items-center gap-1.5 font-medium text-soft hover:text-ink" onClick={write}><RefreshCw size={12} />Newer work since then. Rewrite it</button>}
          {r && running && <span className="inline-flex items-center gap-1.5 text-soft"><LoaderCircle size={12} className="animate-spin" />Rewriting</span>}
          {away.length > 0 && (
            <button type="button" className="ml-auto inline-flex items-center gap-2 hover:text-ink" aria-expanded={showAway} onClick={() => setShowAway(!showAway)}>
              <span className="size-1.5 rounded-full bg-open" />{away.length} item{away.length > 1 ? 's' : ''} here look{away.length > 1 ? '' : 's'} like {awayTo.join(' and ')}
              <ChevronDown size={13} className={showAway ? 'rotate-180' : ''} />
            </button>
          )}
          {showAway && (
            <div className="flex w-full flex-col gap-1.5 pt-1">
              {away.map((e) => (
                <div key={e.id} className="flex items-center gap-3 rounded-lg bg-white/[.03] px-3 py-2">
                  <span className="min-w-0 flex-1 truncate text-body text-soft">{you(d.items.find((i) => i.id === e.id)?.title ?? e.id)}</span>
                  <button className="btn sm" onClick={() => moveAway([e])}>Move to {e.to}</button>
                </div>
              ))}
              {away.length > 1 && <button className="btn sm self-end" onClick={() => moveAway(away)}>Move all {away.length}</button>}
            </div>
          )}
        </div>
      )}
    </section>
  )
}

function Facts({ r, days }: { r: RecapT; days: number }) {
  const [more, setMore] = useState(false)
  const all: [string, string, string][] = [['what', 'What it is', r.what], ['stands', 'Where it stands', r.stands], ['stopped', 'When you stopped', r.stopped]]
  const lead = days >= 60 ? ['stopped'] : days >= 7 ? [r.stopped ? 'stopped' : 'stands'] : ['stands']
  const first = all.filter(([k, , v]) => v && lead.includes(k))
  const rest = all.filter(([k, , v]) => v && !lead.includes(k) && !(k === 'what' && days >= 60))
  return (
    <>
      {first.map(([k, l, v]) => <Fact key={k} label={l}>{v}</Fact>)}
      {more && rest.map(([k, l, v]) => <Fact key={k} label={l}>{v}</Fact>)}
      {rest.length > 0 && <button type="button" aria-expanded={more} className="inline-flex items-center gap-1.5 self-start rounded-full border border-line2 px-3 py-1 text-fine font-medium text-soft transition hover:border-white/25 hover:text-ink" onClick={() => setMore(!more)}>{more ? 'Show less' : `Also: ${rest.map(([, l]) => l.toLowerCase()).join(', ')}`}<ChevronDown size={13} className={more ? 'rotate-180' : ''} /></button>}
    </>
  )
}

function Fact({ label, children }: { label: string; children: React.ReactNode }) {
  return (
    <div className="grid grid-cols-[132px_minmax(0,1fr)] gap-4 max-sm:grid-cols-1 max-sm:gap-1">
      <span className="pt-px text-fine font-medium text-mut">{label}</span>
      <p className="text-[14.5px] leading-relaxed text-ink/90">{children}</p>
    </div>
  )
}
