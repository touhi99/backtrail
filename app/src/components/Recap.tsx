import { useEffect, useState } from 'react'
import { Check, ChevronDown, LoaderCircle, RefreshCw, Sparkles } from 'lucide-react'
import { dayFmt, post } from '@/lib/api'
import { you } from '@/components/Story'
import { StoryStrip } from '@/components/Chapters'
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

export const lifeStart = (d: ThreadDetail) => d.recap?.first || [
  ...d.sources.filter((s) => s.kind === 'session' && s.first_ts > '2000').map((s) => s.first_ts.slice(0, 10)),
  ...d.items.filter((i) => i.type === 'decision' && i.state === 'settled').map((i) => (i.source_ts ?? i.created ?? '').slice(0, 10)).filter((x) => x > '2000'),
].sort()[0]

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

export default function Recap({ d, color, done, onChapter }: { d: ThreadDetail; color: string; done: () => void; onChapter: (k: number) => void }) {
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
  const status = STATUS[r?.status ?? 'active']
  const next = pickNext(d)
  const partOf = new Map<string, string>()
  r?.parts.forEach((p) => p.steps.forEach((id) => partOf.set(id, p.name)))
  const away = (r?.elsewhere ?? []).filter((e) => d.items.some((i) => i.id === e.id))
  const awayTo = [...new Set(away.map((e) => e.to))]
  const moveAway = async (list: { id: string; to: string }[]) => { for (const e of list) await post('/api/move', { id: e.id, thread: e.to }); done() }
  const fallback = d.decided[0]?.title
  const showStopped = !!r?.stopped && (days >= 7 || r.status !== 'active')

  return (
    <section className="nx-panel nx-in overflow-hidden !rounded-[22px]" style={{ background: `radial-gradient(120% 140% at 0% 0%, ${color}1f, transparent 55%), linear-gradient(180deg, #15151f, #0f0f17)` }}>
      <div className="px-8 pt-7 max-sm:px-5">
        <div className="flex flex-wrap items-center gap-3 text-fine">
          <span className="inline-flex items-center gap-1.5 rounded-full px-2.5 py-1 font-semibold" style={{ background: status.c + '1c', color: status.c, boxShadow: `inset 0 0 0 1px ${status.c}33` }}>
            <span className="size-1.5 rounded-full" style={{ background: status.c, boxShadow: `0 0 8px ${status.c}` }} />{r ? status.label : 'No recap yet'}
          </span>
          {last && <span className="text-soft">Last worked {dayFmt(last)}, {elapsed(days)}</span>}
        </div>
        <h2 className="mt-4 max-w-[920px] font-[family-name:var(--font-display)] text-[30px] font-bold leading-[1.18] tracking-[-.022em] max-sm:text-[23px]" style={{ textWrap: 'balance' }}>
          {r ? headlineOf(r) : (fallback ? `Latest decision: ${fallback}` : d.thread?.summary || d.thread?.name)}
        </h2>
        <div className="mt-9"><StoryStrip d={d} color={color} onPick={onChapter} /></div>
      </div>

      <div className="mt-6 flex flex-col gap-5 border-t border-line bg-black/20 px-8 pb-7 pt-6 max-sm:px-5">
        {r ? (
          <div className="grid gap-x-10 gap-y-4" style={{ gridTemplateColumns: showStopped ? 'repeat(auto-fit, minmax(280px, 1fr))' : '1fr' }}>
            {r.stands && <Fact label="Where it stands" color={color}>{you(r.stands)}</Fact>}
            {showStopped && <Fact label="When you stopped">{you(r.stopped)}</Fact>}
          </div>
        ) : (
          <div className="flex flex-col items-start gap-3 rounded-xl border border-dashed border-line2 p-4">
            <p className="text-body text-soft">A recap tells this project's story from its first session to now, written from its own sessions and decisions.</p>
            <button className="btn primary" disabled={running} onClick={write}>{running ? <LoaderCircle size={14} className="animate-spin" /> : <Sparkles size={14} />}{running ? 'Writing the recap' : 'Write a recap'}</button>
          </div>
        )}
        <div className="flex flex-col gap-3">
          <div className="flex flex-wrap items-baseline gap-x-3 gap-y-1">
            <h3 className="text-head font-semibold">{r?.status === 'dropped' || r?.status === 'done' ? 'If you come back to it' : days >= 7 || r?.status === 'paused' ? 'Pick it up' : 'Up next'}</h3>
            {r?.restart && <p className="text-body text-soft">{you(r.restart)}</p>}
          </div>
          {next.length === 0 && <p className="text-body text-mut">{r?.status === 'done' || r?.status === 'dropped' ? 'Nothing open. This project is closed.' : 'No open step.'}</p>}
          {next.length > 0 && <div className="grid grid-cols-3 gap-3 max-[860px]:grid-cols-1">{next.map((i) => <NextRow key={i.id} i={i} part={partOf.get(i.id)} done={done} />)}</div>}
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
                  <span className="line-clamp-2 min-w-0 flex-1 text-body text-soft">{you(d.items.find((i) => i.id === e.id)?.title ?? e.id)}</span>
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

function Fact({ label, color, children }: { label: string; color?: string; children: React.ReactNode }) {
  return (
    <div className="flex flex-col gap-1.5">
      <span className="flex items-center gap-2 text-fine font-medium text-mut">{color && <span className="size-1.5 rounded-full" style={{ background: color, boxShadow: `0 0 8px ${color}` }} />}{label}</span>
      <p className="max-w-[760px] text-[15px] leading-relaxed text-ink/90">{children}</p>
    </div>
  )
}
