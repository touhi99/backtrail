import { useLayoutEffect, useRef, useState, type CSSProperties, type MouseEvent, type ReactNode } from 'react'
import { Asks } from '@/components/Guide'
import { Link, useNavigate } from 'react-router-dom'
import { ArrowRight, Check, CircleCheck, CircleHelp, Hourglass } from 'lucide-react'
import { dayFmt, hueOf, post, useApi } from '@/lib/api'
import { useShell } from '@/components/Shell'
import '@/next.css'

type Change = { id: string; thread: string; title: string; source_id: number | null; chunk_id: number | null; d: string; kind: 'decided' | 'finished' | 'answered' | 'session' | 'commit' }
type HomeData = { since: string; today: string; changes: Change[]; weeks: { week: string; turns: number; corrections: number }[]; top_kind: string }

const VISIT = 'bt-home-visit'
const AMBER = '#fbbf24'
const KIND: Record<Change['kind'], { label: string; color: string; rank: number }> = {
  decided: { label: 'Decided', color: '#93c5fd', rank: 0 },
  finished: { label: 'Finished', color: '#6ee7b7', rank: 1 },
  answered: { label: 'Answered', color: '#fcd34d', rank: 2 },
  session: { label: 'Session', color: '#c4b5fd', rank: 3 },
  commit: { label: 'Commit', color: '#a1a1aa', rank: 4 },
}

function lastVisit() {
  const today = new Date().toLocaleDateString('en-CA')
  let v: { day?: string; prev?: string } = {}
  try { v = JSON.parse(localStorage.getItem(VISIT) ?? '{}') } catch { v = {} }
  const prev = v.day && v.day < today ? v.day : v.prev ?? ''
  localStorage.setItem(VISIT, JSON.stringify({ day: today, prev }))
  return prev
}

function sinceLabel(since: string, today: string) {
  if (since >= today) return 'Today'
  const d = new Date(since + 'T12:00:00'), days = Math.round((new Date(today + 'T12:00:00').getTime() - d.getTime()) / 864e5)
  if (days === 1) return 'Since yesterday'
  return days < 7 ? `Since ${d.toLocaleDateString('en-GB', { weekday: 'long' })}` : `Since ${dayFmt(since)}`
}

const href = (c: Change) => c.source_id ? `/source/${c.source_id}${c.chunk_id ? `?c=${c.chunk_id}` : ''}` : `/thread/${encodeURIComponent(c.thread)}`

function Mark({ kind }: { kind: Change['kind'] | 'step' | 'decision' | 'question' }) {
  if (kind === 'decided' || kind === 'decision') return <span className="size-[7px] rotate-45 rounded-[1.5px] bg-[#93c5fd]" />
  if (kind === 'finished' || kind === 'step') return <span className="size-[9px] rounded-full border-[1.8px] border-[#6ee7b7]" />
  if (kind === 'answered' || kind === 'question') return <span className="size-[9px] rounded-full border-[1.8px] border-[#fcd34d]" />
  if (kind === 'session') return <span className="size-[7px] rounded-[2px] bg-[#c4b5fd]" />
  return <span className="size-[5px] rounded-full bg-[#71717a]" />
}

const Panel = ({ title, aside, children, glow }: { title: ReactNode; aside?: ReactNode; children: ReactNode; glow?: string }) => (
  <section className="nx-panel overflow-hidden">
    {glow && <span className="pointer-events-none absolute -left-24 -top-28 size-72 rounded-full opacity-[.13] blur-3xl" style={{ background: glow }} />}
    <div className="nx-head">{title}<span className="ml-auto flex items-center gap-3 text-fine font-normal text-mut">{aside}</span></div>
    {children}
  </section>
)

const Project = ({ name, color }: { name: string; color: string }) => (
  <Link to={`/thread/${encodeURIComponent(name)}`} className="flex min-w-0 items-center gap-1.5 text-fine text-mut hover:text-ink"><span className="dot" style={{ background: color }} /><span className="truncate">{name}</span></Link>
)

function Ask({ icon, label, title, to, project, children }: { icon: ReactNode; label: string; title: ReactNode; to: string; project?: ReactNode; children: ReactNode }) {
  return (
    <div className="grid min-h-[46px] grid-cols-[16px_118px_minmax(0,1fr)_minmax(0,auto)_auto] items-center gap-x-3 border-t border-line px-4 py-2 first:border-t-0 hover:bg-white/[.02] max-md:grid-cols-[16px_minmax(0,1fr)] max-md:gap-y-2 max-md:py-3">
      <span className="grid place-items-center">{icon}</span>
      <span className="truncate text-fine text-mut max-md:hidden">{label}</span>
      <Link to={to} className="min-w-0 text-body leading-snug hover:underline md:truncate" title={typeof title === 'string' ? title : undefined}>{title}</Link>
      <span className="flex max-w-[160px] justify-end max-md:col-start-2 max-md:max-w-none max-md:justify-start">{project}</span>
      <span className="touch flex items-center justify-end gap-1.5 max-md:col-start-2 max-md:justify-start md:min-w-[150px]">{children}</span>
    </div>
  )
}

function NeedsYou({ done }: { done: () => void }) {
  const { today } = useShell()
  const run = async (url: string, body: Record<string, unknown>) => { await post(url, body); done() }
  if (!today) return null
  const threads = today.threads
  const looks = today.looks.slice(0, 3)
  const asks = today.waiting.slice(0, 3)
  const quiet = today.stale.slice(0, 4)
  const rest = today.looks.length + today.waiting.length + today.stale.length - looks.length - asks.length - quiet.length
  if (!looks.length && !asks.length && !quiet.length) return <Panel title="Needs you"><div className="px-4 py-4 text-body text-mut">Nothing waits on you.</div></Panel>
  const proj = (t: string) => <Project name={t} color={hueOf(t, threads)} />
  return (
    <Panel glow="#fbbf24" title={<><span className="size-2 rounded-full bg-[#fbbf24] shadow-[0_0_10px_#fbbf24]" />Needs you</>}
      aside={rest > 0 ? `${rest} more on their projects` : 'only what you can answer'}>
      {asks.map((i) => (
        <Ask key={i.id} icon={<CircleHelp size={15} color={AMBER} />} label="Asks you" title={i.title} to={`/thread/${encodeURIComponent(i.thread)}?item=${i.id}`} project={proj(i.thread)}>
          <Link to={`/thread/${encodeURIComponent(i.thread)}?item=${i.id}`} className="btn sm">Answer</Link>
        </Ask>
      ))}
      {looks.map((i) => (
        <Ask key={i.id} icon={<CircleCheck size={15} color={AMBER} />} label="Looks done" title={i.title} to={`/thread/${encodeURIComponent(i.thread)}`} project={proj(i.thread)}>
          <button type="button" className="btn sm ok" onClick={() => run('/api/tick', { id: i.id })}><Check size={13} />Done</button>
          <button type="button" className="btn sm" onClick={() => run('/api/notyet', { id: i.id })}>Not yet</button>
        </Ask>
      ))}
      {quiet.map((s) => {
        const n = ageDays(s.since), hue = hueOf(s.thread, threads)
        return (
          <Ask key={s.id} icon={<Hourglass size={14} color={AMBER} />} label={`Open ${n} days`} to={`/thread/${encodeURIComponent(s.thread)}?item=${s.id}`} project={proj(s.thread)}
            title={<span className="flex min-w-0 flex-col gap-1.5"><span className="truncate">{s.title}</span><span className="h-1 w-full max-w-[220px] rounded-full bg-white/[.05]"><span className="block h-full rounded-full" style={{ width: `${Math.min(100, Math.max(8, (n / 60) * 100))}%`, background: `linear-gradient(90deg, ${hue}33, ${hue})`, boxShadow: `0 0 10px -2px ${hue}aa` }} /></span></span>}>
            <button type="button" className="btn sm" title="Still wanted; hide it here for 30 days" onClick={() => run('/api/keep', { id: s.id })}>Keep</button>
            <button type="button" className="btn sm" title="Not valid now; kept on file, out of the way" onClick={() => run('/api/review', { id: s.id, accept: false, park: true, reason: 'parked from Home' })}>Park</button>
          </Ask>
        )
      })}
    </Panel>
  )
}

const DAYS = 14
const DAY = 864e5
const isoDay = (t: number) => new Date(t).toLocaleDateString('en-CA')
const ageDays = (d: string) => Math.max(0, Math.round((Date.now() - new Date(d.slice(0, 10) + 'T12:00:00').getTime()) / DAY))

type Label = { thread: string; d: string; title: string }

function Timeline({ data, since, focus, labels }: { data: HomeData; since: string; focus: string | null; labels: Label[] }) {
  const { today } = useShell()
  const nav = useNavigate()
  const box = useRef<HTMLDivElement>(null)
  const [w, setW] = useState(900)
  const [tip, setTip] = useState<{ x: number; y: number; d: string; rows: Change[] } | null>(null)
  useLayoutEffect(() => { if (!box.current) return; const ro = new ResizeObserver(([e]) => setW(e.contentRect.width)); ro.observe(box.current); return () => ro.disconnect() }, [])
  const end = new Date(data.today + 'T12:00:00').getTime()
  const days = Array.from({ length: DAYS }, (_, i) => isoDay(end - (DAYS - 1 - i) * DAY))
  const threads = today?.threads ?? []
  const lanes: string[] = []
  for (const c of data.changes) if (!lanes.includes(c.thread)) lanes.push(c.thread)
  const moving = threads.filter((t) => t.state === 'moving').map((t) => t.name)
  lanes.sort((a, b) => (moving.includes(a) ? moving.indexOf(a) : 99) - (moving.includes(b) ? moving.indexOf(b) : 99))
  const shown = lanes.slice(0, 8)
  const narrow = w < 560
  const LW = narrow ? 96 : 156, RH = narrow ? 36 : 40, TOP = 34, H = TOP + shown.length * RH + 10
  const cw = (w - LW - 12) / DAYS
  const x = (d: string) => LW + (days.indexOf(d) + 0.5) * cw
  const bandX = days.findIndex((d) => d >= since)
  const bx = LW + Math.max(0, bandX) * cw
  const cell = new Map<string, Change[]>()
  for (const c of data.changes) { const k = `${c.thread}|${c.d}`; cell.set(k, [...(cell.get(k) ?? []), c]) }
  const showTip = (e: MouseEvent, d: string, rows: Change[]) => {
    const b = box.current?.getBoundingClientRect()
    if (!b) return
    const nx = Math.round(e.clientX - b.left)
    const ny = Math.round(e.clientY - b.top)
    setTip((prev) => (prev && prev.d === d && prev.rows === rows && Math.abs(prev.x - nx) < 6 && Math.abs(prev.y - ny) < 6 ? prev : { x: nx, y: ny, d, rows }))
  }
  return (
    <div ref={box} className="relative" onMouseLeave={() => setTip(null)}>
      <svg width={w} height={H} className="block overflow-visible">
        <defs>
          <filter id="bt-glow" filterUnits="userSpaceOnUse" x={-20} y={-20} width={w + 40} height={H + 40}><feGaussianBlur stdDeviation="3.2" result="b" /><feMerge><feMergeNode in="b" /><feMergeNode in="SourceGraphic" /></feMerge></filter>
          <filter id="bt-soft" filterUnits="userSpaceOnUse" x={-20} y={-20} width={w + 40} height={H + 40}><feGaussianBlur stdDeviation="6" /></filter>
          <linearGradient id="bt-band" x1="0" x2="0" y1="0" y2="1"><stop offset="0" stopColor="#8b7bff" stopOpacity={0.22} /><stop offset="1" stopColor="#8b7bff" stopOpacity={0.02} /></linearGradient>
          {shown.map((t, i) => { const hue = hueOf(t, threads); return <linearGradient key={t} id={`bt-lane-${i}`} gradientUnits="userSpaceOnUse" x1={LW} x2={w - 12} y1={0} y2={0}><stop offset="0" stopColor={hue} stopOpacity={0.15} /><stop offset="1" stopColor={hue} stopOpacity={0.9} /></linearGradient> })}
        </defs>
        {bandX >= 0 && <g>
          <rect x={bx} y={0} width={w - bx - 4} height={H} rx={14} fill="url(#bt-band)" />
          <line x1={bx} x2={bx} y1={0} y2={H} stroke="#b7adff" strokeOpacity={0.5} strokeDasharray="2 4" />
          <text x={bx + 10} y={18} fill="#d9d3ff" fontSize={11.5} fontWeight={650}>{sinceLabel(since, data.today)}</text>
        </g>}
        {days.map((d, i) => (i % (narrow ? 4 : 2) === 0 && (bandX < 0 || i < bandX - (narrow ? 3 : 2))) && <text key={d} x={x(d)} y={18} textAnchor="middle" fill="#6f6e86" fontSize={10.5}>{dayFmt(d)}</text>)}
        {shown.map((t, li) => {
          const y = TOP + li * RH + RH / 2, hue = hueOf(t, threads)
          const active = days.filter((d) => cell.has(`${t}|${d}`))
          const x0 = active.length ? x(active[0]) : LW, x1 = active.length ? x(active[active.length - 1]) : LW
          return (
            <g key={t} opacity={focus && focus !== t ? 0.3 : 1} style={{ transition: 'opacity .2s' }}>
              <g className="cursor-pointer" onClick={() => nav(`/thread/${encodeURIComponent(t)}`)}>
                <circle cx={5} cy={y} r={4} fill={hue} filter="url(#bt-glow)" />
                <text x={18} y={y + 4.5} fill="#e4e2f0" fontSize={13} fontWeight={500}>{t.length > (narrow ? 10 : 18) ? t.slice(0, narrow ? 9 : 17) + '…' : t}</text>
              </g>
              <line x1={LW} x2={w - 12} y1={y} y2={y} stroke="#ffffff" strokeOpacity={0.045} />
              {x1 > x0 && <line x1={x0} x2={x1} y1={y} y2={y} stroke={hue} strokeOpacity={0.35} strokeWidth={6} filter="url(#bt-soft)" />}
              {x1 > x0 && <line x1={x0} x2={x1} y1={y} y2={y} stroke={`url(#bt-lane-${li})`} strokeWidth={2.2} strokeLinecap="round" pathLength={1} className="bt-draw" style={{ '--d': `${li * 90}ms` } as CSSProperties} />}
              {active.map((d) => {
                const rows = cell.get(`${t}|${d}`) ?? []
                const has = (k: Change['kind']) => rows.some((r) => r.kind === k)
                const busy = rows.filter((r) => r.kind === 'session' || r.kind === 'commit').length
                const cx = x(d), r = Math.min(6.5, 3 + busy * 1.1), late = d >= since
                const delay = { '--d': `${300 + li * 90 + days.indexOf(d) * 40}ms` } as CSSProperties
                return (
                  <g key={d} className="cursor-pointer" onMouseMove={(e) => showTip(e, d, rows)} onClick={() => nav(href(rows.find((q) => q.kind === 'decided' || q.kind === 'finished') ?? rows[0]))}>
                    <rect x={cx - cw / 2} y={y - RH / 2} width={cw} height={RH} fill="transparent" />
                    {busy > 0 && <g className="bt-pop" style={delay}>
                      {late && <circle cx={cx} cy={y} r={r * 2.4} fill={hue} opacity={0.22} filter="url(#bt-soft)" />}
                      <circle cx={cx} cy={y} r={r} fill={hue} filter="url(#bt-glow)" />
                      <circle cx={cx - r * 0.3} cy={y - r * 0.3} r={r * 0.35} fill="#fff" opacity={0.55} />
                    </g>}
                    {has('decided') && <g className="bt-pop" style={delay}><rect x={cx - 4.5} y={y - 17.5} width={9} height={9} rx={1.8} transform={`rotate(45 ${cx} ${y - 13})`} fill="#a5c8ff" filter="url(#bt-glow)" /></g>}
                    {(has('finished') || has('answered')) && <g className="bt-pop" style={delay}><circle cx={cx} cy={y + 13} r={4.2} fill="#0a0a11" stroke="#7ff0c4" strokeWidth={2.2} filter="url(#bt-glow)" /></g>}
                  </g>
                )
              })}
              {active[active.length - 1] === data.today && <circle cx={x(data.today)} cy={y} r={6} fill="none" stroke={hue} strokeWidth={1.5} className="bt-beat" />}
              {labels.filter((l) => l.thread === t && days.includes(l.d)).map((l) => {
                const cx = x(l.d), lr = cx - LW - 14, rr = w - cx - 22, left = lr >= rr
                const max = Math.min(48, Math.max(8, Math.floor(((left ? lr : rr) - 16) / 6.6)))
                const text = l.title.length > max ? l.title.slice(0, max - 1) + '…' : l.title, tw = text.length * 6.6 + 16
                const lx = left ? cx - 14 - tw : cx + 14
                return <g key={l.d + l.title} className="pointer-events-none bt-pop">
                  <rect x={lx} y={y - 24} width={tw} height={22} rx={7} fill="#15131fee" stroke={hue} strokeOpacity={0.8} />
                  <text x={lx + 8} y={y - 9} fill="#fff" fontSize={12} fontWeight={600}>{text}</text>
                </g>
              })}
            </g>
          )
        })}
      </svg>
      {lanes.length > shown.length && <div className="pl-[18px] pt-1 text-fine text-mut">{lanes.length - shown.length} quieter projects not shown</div>}
      {tip && (
        <div className="pointer-events-none absolute z-20 w-[300px] rounded-xl border border-white/[.1] bg-[#15151fe6] px-3.5 py-2.5 shadow-[0_18px_40px_rgba(0,0,0,.55),inset_0_1px_0_#ffffff14] backdrop-blur-xl" style={{ left: Math.min(tip.x + 14, w - 310), top: tip.y + 14 }}>
          <div className="mb-1 text-cap font-semibold text-[#b7adff]">{dayFmt(tip.d)}</div>
          {tip.rows.slice(0, 6).map((r, i) => <div key={i} className="flex items-start gap-2 py-0.5 text-fine"><span className="mt-[5px] grid w-2.5 shrink-0 place-items-center"><Mark kind={r.kind} /></span><span className={r.kind === 'decided' || r.kind === 'finished' ? 'text-ink' : 'text-soft'}>{r.title}</span></div>)}
          {tip.rows.length > 6 && <div className="pt-0.5 text-cap text-mut">and {tip.rows.length - 6} more</div>}
        </div>
      )}
    </div>
  )
}

type AskKey = 'moved' | 'waiting' | 'decided'

function movers(data: HomeData, since: string) {
  const score = new Map<string, number>()
  for (const c of data.changes) if (c.d >= since) score.set(c.thread, (score.get(c.thread) ?? 0) + (c.kind === 'decided' || c.kind === 'finished' ? 3 : 1))
  return [...score.entries()].sort((a, b) => b[1] - a[1]).map(([t]) => t)
}

const latestDecided = (data: HomeData, since: string, t: string) => data.changes.filter((c) => c.thread === t && c.kind === 'decided' && c.d >= since).sort((a, b) => b.d.localeCompare(a.d))

function Headline({ data, since, days, ask, waiting }: { data: HomeData; since: string; days: number; ask: AskKey; waiting: { looks: number; asks: number; quiet: number } }) {
  const { today } = useShell()
  const top = movers(data, since).slice(0, 2)
  const when = sinceLabel(since, data.today)
  const Name = ({ t }: { t: string }) => { const hue = hueOf(t, today?.threads); return <Link to={`/thread/${encodeURIComponent(t)}`} className="hover:underline decoration-2 underline-offset-8" style={{ color: hue, textShadow: `0 0 28px ${hue}66` }}>{t}</Link> }
  const n = waiting.looks + waiting.asks + waiting.quiet
  const dec = top[0] ? latestDecided(data, since, top[0]) : []
  const parts = [waiting.asks && `${waiting.asks} question${waiting.asks > 1 ? 's' : ''} only you can answer`, waiting.looks && `${waiting.looks} built step${waiting.looks > 1 ? 's' : ''} to check`, waiting.quiet && `${waiting.quiet} step${waiting.quiet > 1 ? 's' : ''} gone quiet`].filter(Boolean)
  const head = ask === 'waiting'
    ? (n ? <><span className="bt-grad">{n} {n === 1 ? 'thing waits' : 'things wait'}</span><br />on you.</> : <span className="bt-grad">Nothing waits on you.</span>)
    : ask === 'decided' && top[0]
      ? <><Name t={top[0]} /> decided<br /><span className="bt-grad">{dec.length} {dec.length === 1 ? 'thing' : 'things'} {when.replace(/^Since/, 'since')}.</span></>
      : top.length === 0 ? <span className="bt-grad">A quiet stretch.</span> : <><span className="bt-grad">{when},</span><br /><Name t={top[0]} />{top[1] && <> and <Name t={top[1]} /></>} moved most.</>
  const sub = ask === 'waiting' ? (parts.length ? `${parts.join(', ')}. Each has its action below.` : 'Every step is either done or still moving.')
    : ask === 'decided' ? (dec[0] ? `Latest: ${dec[0].title}. Each decision is labelled on its lane.` : 'No decisions on this project in that stretch.')
    : `${days > 1 ? `${days} days since your last visit. ` : days === 1 ? 'You were here yesterday. ' : ''}The newest decision on each busy lane is labelled where it sits.`
  return (
    <div className="flex flex-col gap-3">
      <div className="bt-eyebrow">{new Date().toLocaleDateString('en-GB', { weekday: 'long', day: 'numeric', month: 'long' })}</div>
      <h1 className="bt-display max-w-[860px]">{head}</h1>
      <p className="max-w-[640px] text-head leading-relaxed text-soft">{sub}</p>
    </div>
  )
}

function Moved({ rows }: { rows: Change[] }) {
  const { today } = useShell()
  const groups: { thread: string; rows: Change[] }[] = []
  for (const c of rows.filter((r) => r.kind === 'decided' || r.kind === 'finished' || r.kind === 'answered')) {
    const g = groups.find((x) => x.thread === c.thread)
    if (g) g.rows.push(c)
    else groups.push({ thread: c.thread, rows: [c] })
  }
  if (!groups.length) return null
  return (
    <div className="grid grid-cols-[repeat(auto-fill,minmax(300px,1fr))] gap-4">
      {groups.slice(0, 6).map((g) => {
        const hue = hueOf(g.thread, today?.threads)
        const top = [...g.rows].sort((a, b) => KIND[a.kind].rank - KIND[b.kind].rank || b.d.localeCompare(a.d)).slice(0, 3)
        return (
          <div key={g.thread} className="nx-panel bt-lift relative flex flex-col gap-3 overflow-hidden p-5">
            <span className="pointer-events-none absolute -left-16 -top-20 size-56 rounded-full opacity-30 blur-3xl" style={{ background: hue }} />
            <span className="pointer-events-none absolute inset-x-6 top-0 h-px" style={{ background: `linear-gradient(90deg, transparent, ${hue}, transparent)` }} />
            <div className="relative flex items-center gap-2.5">
              <span className="size-2.5 rounded-full" style={{ background: hue, boxShadow: `0 0 12px ${hue}` }} />
              <Link to={`/thread/${encodeURIComponent(g.thread)}`} className="text-head font-semibold tracking-tight hover:underline">{g.thread}</Link>
              {g.rows.length > 3 && <Link to={`/thread/${encodeURIComponent(g.thread)}`} className="ml-auto text-fine text-mut hover:text-ink">{g.rows.length - 3} more</Link>}
            </div>
            {top.map((c, i) => (
              <Link key={i} to={href(c)} className="group relative flex items-start gap-2.5">
                <span className="mt-[6px] grid w-3 shrink-0 place-items-center"><Mark kind={c.kind} /></span>
                <span className="text-body leading-snug text-soft group-hover:text-ink">{c.title}</span>
              </Link>
            ))}
          </div>
        )
      })}
    </div>
  )
}

export default function Home() {
  const { reload, today } = useShell()
  const [prev] = useState(lastVisit)
  const [ask, setAsk] = useState<AskKey>('moved')
  const needs = useRef<HTMLDivElement>(null)
  const from = isoDay(Date.now() - (DAYS - 1) * DAY)
  const { data, reload: reloadHome } = useApi<HomeData>(`/api/home?since=${from}`)
  const done = () => { reload(); reloadHome() }
  const since = prev || isoDay(Date.now() - 3 * DAY)
  const days = prev ? ageDays(prev) : 0
  const recent = data ? data.changes.filter((c) => c.d >= since) : []
  const waiting = { looks: today?.looks.length ?? 0, asks: today?.waiting.length ?? 0, quiet: Math.min(today?.stale.length ?? 0, 4) }
  const top = data ? movers(data, since) : []
  const focus = ask === 'decided' ? top[0] ?? null : null
  const labels: Label[] = !data || ask === 'waiting' ? [] : ask === 'decided' && focus
    ? latestDecided(data, since, focus).filter((c, i, a) => a.findIndex((z) => z.d === c.d) === i).slice(0, 3)
    : top.slice(0, 2).flatMap((t) => latestDecided(data, since, t).slice(0, 1))
  const go = (k: AskKey) => { setAsk(k); if (k === 'waiting') setTimeout(() => needs.current?.scrollIntoView({ behavior: 'smooth', block: 'start' }), 50) }
  const nWait = waiting.looks + waiting.asks + waiting.quiet

  return (
    <div className="nx-page">
      <div className="mx-auto flex max-w-[1120px] flex-col gap-7">
        {data && (
          <section className="nx-in relative flex flex-col gap-6 pt-4">
            <Headline data={data} since={since} days={days} ask={ask} waiting={waiting} />
            <Asks asks={[
              { key: 'moved', label: 'What moved most?', on: () => go('moved'), active: ask === 'moved' },
              { key: 'waiting', label: `What waits on me?${nWait ? ` ${nWait}` : ''}`, on: () => go('waiting'), active: ask === 'waiting' },
              ...(top[0] ? [{ key: 'decided', label: `What did ${top[0]} decide?`, on: () => go('decided'), active: ask === 'decided' }] : []),
            ]} />
            <div>
              <Timeline data={data} since={since} focus={focus} labels={labels} />
              <div className="mt-3 flex flex-wrap items-center gap-x-5 gap-y-2 pl-[18px] text-fine text-mut">
                {(['decided', 'finished', 'session'] as const).map((k) => <span key={k} className="flex items-center gap-2"><span className="grid w-2.5 place-items-center"><Mark kind={k} /></span>{k === 'session' ? 'Worked on' : KIND[k].label}</span>)}
                <Link to={focus ? `/graph?thread=${encodeURIComponent(focus)}` : '/graph?view=tracks'} className="ml-auto flex items-center gap-1 text-soft hover:text-ink">{focus ? `Every ${focus} decision` : 'Any day in Tracks'}<ArrowRight size={13} /></Link>
              </div>
            </div>
          </section>
        )}
        <div ref={needs} className="nx-in scroll-mt-6" style={{ '--d': '80ms' } as CSSProperties}><NeedsYou done={done} /></div>
        {data && recent.some((c) => c.kind === 'decided' || c.kind === 'finished' || c.kind === 'answered') && (
          <section className="nx-in flex flex-col gap-4" style={{ '--d': '140ms' } as CSSProperties}>
            <h2 className="font-[family-name:var(--font-display)] text-[22px] font-bold tracking-[-.02em]">What moved</h2>
            <Moved rows={recent} />
          </section>
        )}
      </div>
    </div>
  )
}
