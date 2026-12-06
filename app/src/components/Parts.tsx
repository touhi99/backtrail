import { useState } from 'react'
import { Link } from 'react-router-dom'
import { ChevronDown } from 'lucide-react'
import { dayFmt } from '@/lib/api'
import { builtOn, lifeStart, STEP_LOOK } from '@/components/Recap'
import { useWidth, you } from '@/components/Story'
import type { Item, RecapPart, ThreadDetail } from '@/lib/types'

const DONE = new Set(['done', 'looks_done'])
const GONE = new Set(['rejected', 'parked', 'superseded'])
const when = (i: Item, last: string) => (DONE.has(i.state) ? builtOn(i, last) : (i.source_ts ?? i.created ?? '').slice(0, 10))
const dayMs = (s: string) => Date.parse(s + 'T12:00:00')
const AHEAD = 96
const src = (i: Item) => (i.source_id ? `/source/${i.source_id}${i.chunk_id ? `?c=${i.chunk_id}` : ''}` : '')

type Mark = { i: Item; kind: 'decision' | 'built' | 'open' | 'suggested'; day: string }

function marksOf(p: RecapPart, byId: Map<string, Item>, last: string): Mark[] {
  const out: Mark[] = []
  for (const id of p.decisions) { const i = byId.get(id); if (i && !GONE.has(i.state) && i.state !== 'proposed') out.push({ i, kind: 'decision', day: when(i, last) }) }
  for (const id of p.steps) {
    const i = byId.get(id)
    if (!i || GONE.has(i.state)) continue
    out.push({ i, kind: DONE.has(i.state) ? 'built' : i.state === 'proposed' ? 'suggested' : 'open', day: when(i, last) })
  }
  return out.sort((a, b) => a.day.localeCompare(b.day))
}

function Glyph({ m, color }: { m: Mark; color: string }) {
  const tip = `${m.kind === 'decision' ? 'Decided' : m.kind === 'built' ? 'Built' : m.kind === 'open' ? 'To do' : 'Suggested'}, ${dayFmt(m.day)}: ${you(m.i.title)}`
  const cls = 'block shrink-0 transition hover:scale-125'
  if (m.kind === 'decision') return <span title={tip} className={`${cls} size-[9px] rotate-45 rounded-[2px]`} style={{ background: '#d9d4ff', opacity: 0.85 }} />
  if (m.kind === 'built') return <span title={tip} className={`${cls} size-3 rounded-full`} style={{ background: color, boxShadow: `0 0 10px ${color}88` }} />
  if (m.kind === 'open') return <span title={tip} className={`${cls} size-3 rounded-full`} style={{ boxShadow: `inset 0 0 0 2px ${color}` }} />
  return <span title={tip} className={`${cls} size-3 rounded-full border border-dashed`} style={{ borderColor: '#a9a3ff' }} />
}

function Track({ marks, color, t0 }: { marks: Mark[]; color: string; t0: number }) {
  const [ref, w] = useWidth<HTMLDivElement>()
  const past = marks.filter((m) => m.kind === 'decision' || m.kind === 'built')
  const ahead = marks.filter((m) => m.kind === 'open' || m.kind === 'suggested')
  const t1 = Math.max(Date.now(), t0 + 864e5), span = Math.max(40, w - AHEAD)
  const x = (m: Mark) => ((Math.min(Math.max(dayMs(m.day), t0), t1) - t0) / (t1 - t0)) * (span - 12)
  const fit = Math.max(1, Math.floor((AHEAD - 24) / 15))
  return (
    <div ref={ref} className="relative h-[30px]">
      <span className="absolute left-0 top-[19px] h-px bg-white/10" style={{ width: span }} />
      <span className="absolute top-[4px] h-[26px] border-l border-dashed border-white/15" style={{ left: span + 6 }} />
      {w > 0 && past.map((m) => <span key={m.i.id} className="absolute" style={{ left: x(m), top: m.kind === 'decision' ? 2 : 13 }}><Glyph m={m} color={color} /></span>)}
      {w > 0 && ahead.slice(0, fit).map((m, k) => <span key={m.i.id} className="absolute top-[13px]" style={{ left: span + 16 + k * 15 }}><Glyph m={m} color={color} /></span>)}
      {ahead.length > fit && <span className="absolute top-[11px] text-cap text-mut" style={{ left: span + 16 + fit * 15 }}>+{ahead.length - fit}</span>}
      {marks.length === 0 && <span className="absolute top-[11px] text-fine text-mut">Nothing filed under this part</span>}
    </div>
  )
}

function Axis({ t0 }: { t0: number }) {
  const [ref, w] = useWidth<HTMLDivElement>()
  const span = Math.max(40, w - AHEAD)
  return (
    <div className="grid grid-cols-[minmax(0,300px)_minmax(0,1fr)_20px] gap-6 px-5 text-cap text-mut max-[860px]:hidden">
      <span />
      <div ref={ref} className="relative h-4">
        <span className="absolute left-0">Started {dayFmt(new Date(t0).toISOString())}</span>
        {w > 0 && <span className="absolute -translate-x-full" style={{ left: span }}>Today</span>}
        {w > 0 && <span className="absolute" style={{ left: span + 16 }}>Ahead</span>}
      </div>
      <span />
    </div>
  )
}

function Lane({ p, byId, color, open, toggle, t0, last }: { p: RecapPart; byId: Map<string, Item>; color: string; open: boolean; toggle: () => void; t0: number; last: string }) {
  const marks = marksOf(p, byId, last)
  const steps = marks.filter((m) => m.kind !== 'decision')
  const kept = steps.filter((m) => m.kind !== 'suggested')
  const suggested = steps.length - kept.length
  const built = kept.filter((m) => m.kind === 'built').length
  const todo = steps.find((m) => m.kind === 'open') ?? steps.find((m) => m.kind === 'suggested')
  const latest = [...marks].reverse().find((m) => m.kind === 'built' || m.kind === 'decision')
  const decisions = marks.filter((m) => m.kind === 'decision')
  return (
    <div className={`rounded-2xl border transition ${open ? 'border-line2 bg-white/[.035]' : 'border-transparent hover:bg-white/[.025]'}`}>
      <button type="button" onClick={toggle} aria-expanded={open} className="grid w-full grid-cols-[minmax(0,300px)_minmax(0,1fr)_20px] items-center gap-6 px-5 py-4 text-left max-[860px]:grid-cols-[minmax(0,1fr)_20px] max-[860px]:gap-3">
        <div className="min-w-0">
          <div className="text-head font-semibold">{p.name}</div>
          {p.goal && <div className="mt-1 text-fine leading-snug text-soft">{p.goal}</div>}
        </div>
        <div className="min-w-0 max-[860px]:col-span-2 max-[860px]:row-start-2">
          <Track marks={marks} color={color} t0={t0} />
          <div className="mt-1.5 truncate text-fine text-mut">
            {kept.length > 0 && <span className="mr-3 font-medium" style={{ color: built === kept.length ? color : undefined }}>{built} of {kept.length} built</span>}
            {suggested > 0 && <span className="mr-3 text-[#a9a3ff]">{suggested} suggested</span>}
            {todo ? <>Next here: <span className="text-soft">{you(todo.i.title)}</span></> : latest ? <>Latest: <span className="text-soft">{you(latest.i.title)}</span></> : null}
          </div>
        </div>
        <ChevronDown size={16} className={`text-mut transition ${open ? 'rotate-180' : ''} max-[860px]:col-start-2 max-[860px]:row-start-1`} />
      </button>
      {open && (
        <div className="grid grid-cols-2 gap-6 px-5 pb-5 max-[860px]:grid-cols-1">
          <div>
            <div className="mb-2 text-fine font-medium text-mut">Steps</div>
            {steps.length === 0 && <div className="text-fine text-mut">No steps.</div>}
            <ul className="flex flex-col gap-1.5">{[...steps].reverse().map((m) => (
              <li key={m.i.id} className="flex items-start gap-2.5 text-body">
                <span className="mt-[5px]"><Glyph m={m} color={color} /></span>
                <Link to={`?item=${m.i.id}`} className={`min-w-0 hover:text-ink ${m.kind === 'built' ? 'text-soft' : ''}`}>{you(m.i.title)}<span className="ml-2 text-cap" style={{ color: STEP_LOOK[m.i.state]?.c ?? '#84839a' }}>{m.kind === 'built' ? dayFmt(m.i.updated) : STEP_LOOK[m.i.state]?.label}</span></Link>
              </li>))}
            </ul>
          </div>
          <div>
            <div className="mb-2 text-fine font-medium text-mut">Decisions that shape it</div>
            {decisions.length === 0 && <div className="text-fine text-mut">No decisions.</div>}
            <ul className="flex flex-col gap-1.5">{[...decisions].reverse().map((m) => (
              <li key={m.i.id} className="flex items-start gap-2.5 text-body">
                <span className="mt-[6px]"><Glyph m={m} color={color} /></span>
                <Link to={src(m.i) || `?item=${m.i.id}`} className="min-w-0 text-soft hover:text-ink">{you(m.i.title)}<span className="ml-2 text-cap text-mut">{dayFmt(m.day)}</span></Link>
              </li>))}
            </ul>
          </div>
        </div>
      )}
    </div>
  )
}

export default function Parts({ d, color }: { d: ThreadDetail; color: string }) {
  const parts = d.recap?.recap?.parts ?? []
  const [open, setOpen] = useState<string | null>(null)
  const byId = new Map(d.items.map((i) => [i.id, i]))
  const away = new Set((d.recap?.recap?.elsewhere ?? []).map((e) => e.id))
  for (const id of away) byId.delete(id)
  const t0 = dayMs(lifeStart(d) ?? new Date().toISOString().slice(0, 10))
  if (!parts.length) return <p className="px-1 text-body text-mut">Parts come from the recap. Write one above to see what each part of the project is for.</p>
  return (
    <section className="nx-in flex flex-col gap-1">
      <Axis t0={t0} />
      {parts.map((p) => <Lane key={p.name} p={p} byId={byId} color={color} open={open === p.name} toggle={() => setOpen(open === p.name ? null : p.name)} t0={t0} last={d.recap?.last ?? ''} />)}
      <div className="mt-3 flex flex-wrap gap-5 px-5 text-fine text-mut">
        <span className="flex items-center gap-2"><span className="size-3 rounded-full" style={{ background: color }} />Built</span>
        <span className="flex items-center gap-2"><span className="size-3 rounded-full" style={{ boxShadow: `inset 0 0 0 2px ${color}` }} />To do</span>
        <span className="flex items-center gap-2"><span className="size-3 rounded-full border border-dashed border-[#a9a3ff]" />Suggested</span>
        <span className="flex items-center gap-2"><span className="size-[9px] rotate-45 rounded-[2px] bg-[#d9d4ff]" />Decided</span>
      </div>
    </section>
  )
}
