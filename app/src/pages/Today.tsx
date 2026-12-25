import { type CSSProperties, type ReactNode } from 'react'
import { Link } from 'react-router-dom'
import { Check, Eye, CircleHelp, Hourglass, Plus, Search } from 'lucide-react'
import { dayFmt, hueOf, post, useApi } from '@/lib/api'
import { useShell } from '@/components/Shell'
import '@/next.css'

type Chapter = { from: string; label: string }
type Card = { thread: string; last: string; now: string; next: string; chapters: Chapter[] }
type HomeData = { today: string; cards: Card[] }

const AMBER = '#fbbf24'
const BLAZE = '#ff8a4c'
const DAY = 864e5
const ageDays = (d: string) => Math.max(0, Math.round((Date.now() - new Date(d.slice(0, 10) + 'T12:00:00').getTime()) / DAY))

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
  const eyes = today.eyes.slice(0, 3)
  const asks = today.waiting.slice(0, 3)
  const quiet = today.stale.slice(0, 4)
  const rest = today.eyes.length + today.waiting.length + today.stale.length - eyes.length - asks.length - quiet.length
  if (!eyes.length && !asks.length && !quiet.length) return null
  const proj = (t: string) => <Project name={t} color={hueOf(t, threads)} />
  return (
    <Panel glow="#fbbf24" title={<><span className="size-2 rounded-full bg-[#fbbf24] shadow-[0_0_10px_#fbbf24]" />Needs you</>}
      aside={rest > 0 ? `${rest} more on their projects` : 'only what you can answer'}>
      {asks.map((i) => (
        <Ask key={i.id} icon={<CircleHelp size={15} color={AMBER} />} label="Asks you" title={i.title} to={`/thread/${encodeURIComponent(i.thread)}?item=${i.id}`} project={proj(i.thread)}>
          <Link to={`/thread/${encodeURIComponent(i.thread)}?item=${i.id}`} className="btn sm">Answer</Link>
        </Ask>
      ))}
      {eyes.map((i) => (
        <Ask key={i.id} icon={<Eye size={15} color={AMBER} />} label="Needs your eyes" title={i.claim} to={`/thread/${encodeURIComponent(i.thread)}`} project={proj(i.thread)}>
          <button type="button" className="btn sm ok" title={i.place} onClick={() => run('/api/seen', { id: i.id, works: true })}><Check size={13} />Works</button>
          <button type="button" className="btn sm" title={i.place} onClick={() => run('/api/seen', { id: i.id, works: false })}>Doesn’t</button>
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

function Trail({ chapters, lead }: { chapters: Chapter[]; lead: boolean }) {
  return (
    <div className="flex gap-1.5">
      {chapters.map((c, i) => {
        const last = i === chapters.length - 1
        const size = last ? (lead ? 15 : 11) : lead ? 10 : 8
        const color = last ? BLAZE : 'var(--color-built)'
        return (
          <div key={c.from + c.label} className={`flex min-w-0 flex-1 flex-col ${lead ? 'gap-2.5' : 'gap-1.5'}`}>
            <div className="flex items-center gap-2">
              <span className="grid shrink-0 place-items-center rounded-full" style={{ width: lead ? 26 : 18, height: lead ? 26 : 18, background: last ? `${BLAZE}38` : 'transparent' }}>
                <span className="rounded-full" style={{ width: size, height: size, background: color, boxShadow: `0 0 ${last ? 14 : 6}px ${color}` }} />
              </span>
              {!last && <span className="h-0.5 flex-1 rounded-full bg-built/40" />}
            </div>
            <span className={`${lead ? 'text-body' : 'text-fine'} leading-snug ${last ? 'font-semibold text-ink' : 'text-soft'}`}>{c.label}</span>
            <span className="text-[11px] text-mut">{dayFmt(c.from)}</span>
          </div>
        )
      })}
    </div>
  )
}

function ProjectCard({ card, lead }: { card: Card; lead: boolean }) {
  const now = card.now && <p className={`${lead ? 'text-body' : 'text-fine'} line-clamp-2 leading-snug text-soft`}>{card.now}</p>
  const next = card.next && (
    <p className={`${lead ? 'text-body' : 'text-fine'} flex items-baseline gap-2 rounded-lg px-3 py-2 leading-snug text-ink`} style={{ background: `${BLAZE}1f` }}>
      <b className="text-[12px]" style={{ color: BLAZE }}>Next</b>
      <span className="line-clamp-2">{card.next}</span>
    </p>
  )
  return (
    <Link to={`/thread/${encodeURIComponent(card.thread)}`} className="nx-panel bt-lift relative block overflow-hidden">
      {lead ? (
        <div className="flex flex-col gap-4 p-6">
          <span className="pointer-events-none absolute -right-16 -top-32 size-64 rounded-full opacity-20 blur-3xl" style={{ background: BLAZE }} />
          <h2 className="font-[family-name:var(--font-display)] text-[26px] font-bold tracking-[-.02em]">{card.thread}</h2>
          <Trail chapters={card.chapters} lead />
          <div className="grid items-center gap-4 md:grid-cols-[minmax(0,1fr)_360px]">{now}{next}</div>
        </div>
      ) : (
        <div className="grid items-center gap-5 px-5 py-3.5 md:grid-cols-[minmax(0,1fr)_280px]">
          <div className="flex flex-col gap-2.5">
            <h2 className="text-head font-semibold">{card.thread}</h2>
            <Trail chapters={card.chapters} lead={false} />
          </div>
          <div className="flex flex-col gap-2">{now}{next}</div>
        </div>
      )}
    </Link>
  )
}

export default function Home() {
  const { reload, capture, search } = useShell()
  const { data, reload: reloadHome } = useApi<HomeData>('/api/home')
  const done = () => { reload(); reloadHome() }

  return (
    <div className="nx-page">
      <div className="mx-auto flex max-w-[1120px] flex-col gap-3.5">
        <div className="nx-in flex gap-2.5">
          <button type="button" onClick={() => search('')} className="nx-panel flex h-11 flex-1 items-center gap-2.5 px-4 text-body text-mut hover:text-soft">
            <Search size={15} />Search what was decided
          </button>
          <button type="button" onClick={() => capture()} className="nx-btn flex h-11 items-center gap-1.5"><Plus size={15} />Jot</button>
        </div>
        <NeedsYou done={done} />
        {data && !data.cards.length && <p className="nx-panel p-6 text-body text-soft">No projects yet. Run bt build in a terminal to read your sessions.</p>}
        {data?.cards.map((card, i) => (
          <div key={card.thread} className="nx-in" style={{ '--d': `${60 * (i + 1)}ms` } as CSSProperties}>
            <ProjectCard card={card} lead={i === 0} />
          </div>
        ))}
      </div>
    </div>
  )
}
