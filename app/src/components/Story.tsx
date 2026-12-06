import { useEffect, useLayoutEffect, useRef, useState } from 'react'
import { Link } from 'react-router-dom'
import { dayFmt, useApi } from '@/lib/api'
import ItemActions from '@/components/ItemActions'
import type { ClaimEdge, Item, SourceRaw, ThreadClaim, ThreadDetail } from '@/lib/types'

type Session = { d: string; t: string; id: number }
type Made = { d: string; t: string; id: number; kind: string; n: number }
type StoryEvent = ThreadClaim & { d: string; t: string }
type SettledEntry = { t: string; q: string | null; who: string; ok: boolean; d: string | null; item?: Item; answer?: boolean }

const isYou = (who?: string) => who === 'owner' || who === 'you'
export const you = (t?: string) => !t ? '' : t
  .replace(/\bthe owner's\b/g, 'your').replace(/\bOwner's\b/g, 'Your').replace(/\bowner's\b/g, 'your')
  .replace(/\bThe owner\b/g, 'You').replace(/\bthe owner\b/g, 'you').replace(/\bOwner\b/g, 'You').replace(/\bowner\b/g, 'you')
  .replace(/\bYou (wants|needs|judges|counts|treats|thinks|prefers|likes)\b/g, (_, v) => 'You ' + v.slice(0, -1))
  .replace(/\bYou does\b/g, 'You do')
  .replace(/\ban you\b/g, 'your').replace(/\bAn you\b/g, 'Your')
  .replace(/\b([Yy]ou) (wants|needs|judges|counts|treats|thinks|prefers|likes|asks|says|uses|approves|merges|decides|reviews|accepts|checks|sees|gets|keeps|owns|runs|reads|confirms|rejects|picks|chooses|plays|types|writes|works|starts|builds|has)\b/g, (_, y: string, v: string) => `${y} ${v === 'has' ? 'have' : v.slice(0, -1)}`)
const wclip = (s: string, n: number) => s.length <= n ? s : s.slice(0, s.lastIndexOf(' ', n)).replace(/[,;:]$/, '') + '…'
const words = (s: string) => new Set(s.toLowerCase().split(/\W+/).filter((w) => w.length > 2))
const similar = (a: string, b: string) => { const A = words(a), B = words(b); const i = [...A].filter((w) => B.has(w)).length; return i / Math.max(1, Math.min(A.size, B.size)) }
const DONE = (s: string) => s === 'done' || s === 'looks_done'

export function AlsoConsidered({ also }: { also: ClaimEdge[] }) {
  return (
    <span className="block text-fine leading-snug text-mut">Also considered {also.map((a, i) => <span key={a.id}>{i > 0 && ', '}{a.title}{a.reason || a.body ? ` (${a.reason || a.body})` : ''}</span>)}</span>
  )
}

export function useWidth<T extends HTMLElement>() {
  const ref = useRef<T>(null)
  const [w, setW] = useState(0)
  useLayoutEffect(() => {
    if (!ref.current) return
    const ro = new ResizeObserver(([e]) => setW(e.contentRect.width))
    ro.observe(ref.current)
    return () => ro.disconnect()
  }, [])
  return [ref, w] as const
}

export type Story = ReturnType<typeof buildStory>

export function buildStory(d: ThreadDetail) {
  const live = d.items.filter((i) => !['proposed', 'rejected', 'parked'].includes(i.state))
  const sessions: Session[] = d.sources.filter((s) => s.kind === 'session' && s.first_ts).map((s) => ({ d: s.first_ts.slice(0, 10), t: s.title ?? '', id: s.id }))
  const made: Made[] = d.sources.filter((s) => (s.kind === 'artifact' || s.kind === 'commit') && (s.first_ts || s.last_ts))
    .map((s) => ({ d: (s.kind === 'commit' ? s.last_ts : s.first_ts).slice(0, 10), t: s.title ?? '', id: s.id, kind: s.kind, n: s.nchunks ?? 0 }))
    .sort((a, b) => a.d.localeCompare(b.d))
  const steps = live.filter((i) => i.type === 'step')
  const claims = d.claims ?? []
  const events: StoryEvent[] = claims.filter((c) => (c.type === 'state' || c.type === 'rationale') && c.d).map((c) => ({ ...c, d: c.d ?? '', t: you(c.text) }))
  const turns = claims.filter((c) => c.type === 'decision' && c.status === 'superseded' && c.newer && similar(c.text, c.newer) < 0.6)
    .map((c) => ({ d: c.d ?? '', t: you(c.text), n: you(c.newer ?? '') }))
  const seen = new Set<string>()
  const settled: SettledEntry[] = []
  const add = (x: SettledEntry) => { const k = x.t.toLowerCase(); if (!seen.has(k)) { seen.add(k); settled.push(x) } }
  live.filter((i) => i.type === 'decision' && !(i.stale ?? '').startsWith('superseded')).forEach((i) => add({ t: i.title, q: i.quote, who: i.origin === 'owner' ? 'owner' : 'claude', ok: true, d: (i.created ?? '').slice(0, 10), item: i }))
  live.filter((i) => i.type === 'question' && i.state !== 'open' && i.answer).forEach((i) => add({ t: i.title, q: i.answer, who: i.origin === 'owner' ? 'claude' : 'owner', ok: true, d: (i.created ?? '').slice(0, 10), answer: true }))
  claims.filter((c) => c.type === 'decision' && c.status === 'active').forEach((c) => add({ t: you(c.text), q: c.q, who: c.speaker, ok: true, d: c.d }))
  claims.filter((c) => c.type === 'decision' && c.status === 'proposed').sort((a, b) => Number(!isYou(a.speaker)) - Number(!isYou(b.speaker)) || (b.d ?? '').localeCompare(a.d ?? ''))
    .forEach((c) => add({ t: you(c.text), q: c.q, who: c.speaker, ok: false, d: c.d }))
  const openSteps = steps.filter((s) => !DONE(s.state))
  const dates = [...sessions.map((s) => s.d), ...made.filter((m) => m.kind === 'artifact').map((m) => m.d), ...events.map((e) => e.d)].filter((x) => x > '2000').sort()
  return { sessions, made, steps, events, turns, settled, openSteps, first: dates[0], last: dates[dates.length - 1] }
}

export function Thumb({ id, title, sub, href, about }: { id: number; title: string; sub?: string; href?: string; about?: string }) {
  const { data } = useApi<SourceRaw>(`/api/source_raw?id=${id}`)
  const [ref, w] = useWidth<HTMLDivElement>()
  const body = (
    <>
      <div ref={ref} className="relative overflow-hidden rounded-xl border border-line bg-panel transition group-hover:border-white/20" style={{ aspectRatio: '16 / 10' }}>
        {data?.text && w > 0 && <iframe title={title} srcDoc={data.text} sandbox="allow-scripts" tabIndex={-1} className="pointer-events-none absolute left-0 top-0 origin-top-left border-0" style={{ width: 1280, height: 800, transform: `scale(${w / 1280})`, colorScheme: 'dark' }} />}
      </div>
      <div className="text-fine text-mut"><span className="font-medium text-ink">{title}</span>{sub ? `, ${sub}` : ''}{about ? <div className="mt-1 line-clamp-2 text-fine">{about}</div> : null}</div>
    </>
  )
  const cls = 'group flex min-w-0 flex-col gap-2'
  return href ? <a href={href} target="_blank" rel="noreferrer" className={cls}>{body}</a> : <Link to={`/source/${id}`} className={cls}>{body}</Link>
}

export function Settled({ s, done }: { s: Story; done: () => void }) {
  const [all, setAll] = useState(false)
  useEffect(() => setAll(false), [s])
  if (!s.settled.length) return null
  const ok = s.settled.filter((x) => x.ok).length
  return (
    <section className="nx-panel nx-in mt-5 p-5" id="decisions">
      <h3 className="mb-3 flex items-baseline gap-2.5 text-head font-semibold">What you settled<span className="text-fine font-normal text-mut">{s.settled.length} decisions, {ok} confirmed</span></h3>
      <div className="grid grid-cols-[repeat(auto-fill,minmax(270px,1fr))] gap-3">
        {(all ? s.settled : s.settled.slice(0, 8)).map((x, i) => (
          <div key={i} className="flex flex-col gap-2 rounded-2xl border bg-white/[.035] p-3.5" style={{ borderColor: x.ok ? '#34d39944' : 'transparent' }}>
            <div className="text-body font-semibold leading-snug" style={{ textWrap: 'balance' }}>{x.t}</div>
            {x.item?.also?.length ? <AlsoConsidered also={x.item.also} /> : null}
            {x.q && <div className="border-l-2 border-line pl-2.5 text-fine italic text-mut [overflow-wrap:anywhere]">{x.answer ? x.q : `“${wclip(x.q, 150)}”`}</div>}
            <div className="mt-auto flex flex-wrap items-center gap-2 text-cap text-mut">
              <span className="rounded-md px-1.5 py-px font-semibold" style={isYou(x.who) ? { background: '#34d39922', color: '#34d399' } : { background: '#60a5fa22', color: '#60a5fa' }}>{x.answer ? (isYou(x.who) ? 'You answered' : 'Claude answered') : isYou(x.who) ? 'You said' : 'Claude'}</span>
              {x.ok && <span className="text-accent">✓ confirmed</span>}<span>{dayFmt(x.d)}</span>
              {x.item && <span className="ml-auto"><ItemActions i={x.item} done={done} /></span>}
            </div>
          </div>))}
      </div>
      {s.settled.length > 8 && <button type="button" className="mt-3 text-fine font-medium text-accent hover:underline" onClick={() => setAll(!all)}>{all ? 'Show fewer' : `Show all ${s.settled.length}`}</button>}
    </section>
  )
}

export function Made({ s }: { s: Story }) {
  if (!s.made.length) return null
  return (
    <section className="nx-panel nx-in mt-5 p-5">
      <h3 className="mb-3 flex items-baseline gap-2.5 text-head font-semibold">Made<span className="text-fine font-normal text-mut">{s.made.length}</span></h3>
      <div className="grid grid-cols-[repeat(auto-fill,minmax(220px,1fr))] gap-3.5">
        {[...s.made].reverse().map((m) => m.kind === 'artifact' && m.n > 1 ? <Thumb key={m.id} id={m.id} title={m.t} sub={dayFmt(m.d)} />
          : <Link key={m.id} to={`/source/${m.id}`} className="flex min-w-0 flex-col gap-2"><div className="grid place-items-center rounded-xl border border-line bg-panel text-body text-mut" style={{ aspectRatio: '16 / 10' }}>{m.kind === 'commit' ? 'Commits' : 'No preview'}</div><div className="text-fine text-mut"><span className="font-medium text-ink">{m.t}</span>, {dayFmt(m.d)}</div></Link>)}
      </div>
    </section>
  )
}
