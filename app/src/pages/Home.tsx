import { type CSSProperties } from 'react'
import { Link } from 'react-router-dom'
import { Check, Plus } from 'lucide-react'
import { HUES, dayFmt, hueOf, post, useApi } from '@/lib/api'
import { useShell } from '@/components/Shell'
import type { ChangeRow, HomeData, Need, Project } from '@/lib/types'
import '@/next.css'

const AMBER = '#fbbf24'
const DAY = 864e5
const ROWS = 5
const STRIP = 14

const page = (name: string) => `/thread/${encodeURIComponent(name)}`
const dayName = (day: string, today: string) => (day === today ? 'Today' : dayFmt(day))
const listed = (names: string[]) => (names.length < 2 ? names.join('') : `${names.slice(0, -1).join(', ')} and ${names[names.length - 1]}`)

function headline(projects: Project[], today: string) {
  const moved = projects.filter((p) => p.last === today).map((p) => p.thread)
  if (moved.length > 3) return `${moved.slice(0, 2).join(', ')} and ${moved.length - 2} more moved forward today`
  if (moved.length) return `${listed(moved)} moved forward today`
  const newest = [...projects].sort((a, b) => b.last.localeCompare(a.last))[0]
  return newest?.last ? `Nothing finished yet today. ${newest.thread} moved last, on ${dayFmt(newest.last)}` : 'Nothing finished yet'
}

function Strip({ days, today, color, most }: { days: Record<string, number>; today: string; color: string; most: number }) {
  const end = Date.parse(today + 'T12:00:00Z')
  const cells = Array.from({ length: STRIP }, (_, i) => new Date(end - (STRIP - 1 - i) * DAY).toISOString().slice(0, 10))
  return (
    <div className="flex flex-col gap-1.5">
      <div className="flex h-[52px] items-end gap-1">
        {cells.map((day) => {
          const n = days[day] ?? 0
          return <span key={day} title={`${dayFmt(day)}: ${n} finished`} className="flex-1 rounded-[3px]" style={n ? { height: `${22 + 78 * Math.sqrt(n / most)}%`, background: color, boxShadow: `0 0 14px -4px ${color}` } : { height: 4, background: '#ffffff1a' }} />
        })}
      </div>
      <div className="flex justify-between text-cap text-mut"><span>{dayFmt(cells[0])}</span><span>today</span></div>
    </div>
  )
}

function NeedLine({ need, done }: { need: Need; done: () => void }) {
  const seen = async (works: boolean) => { await post('/api/seen', { id: need.id, works }); done() }
  return (
    <div className="relative z-10 flex flex-wrap items-center gap-x-2.5 gap-y-1.5 text-body text-[#ffd98a]" title={need.place || undefined}>
      <span className="min-w-0"><b className="mr-2 font-semibold text-open">Needs you</b>{need.text}</span>
      {need.kind === 'eyes' ? (
        <span className="flex gap-1.5">
          <button type="button" className="btn sm ok" onClick={() => seen(true)}><Check size={13} />Works</button>
          <button type="button" className="btn sm" onClick={() => seen(false)}>Doesn’t</button>
        </span>
      ) : <Link className="btn sm" to={`${page(need.thread)}?item=${need.id}`}>Answer</Link>}
    </div>
  )
}

function Row({ p, today, color, most, done }: { p: Project; today: string; color: string; most: number; done: () => void }) {
  const waits = p.needs.length > 0
  return (
    <section className="nx-panel bt-lift relative grid items-center gap-x-6 gap-y-3 px-6 py-5 md:grid-cols-[158px_minmax(0,1fr)_262px]" style={waits ? { borderColor: `${AMBER}80`, background: `linear-gradient(100deg, ${AMBER}24, transparent 55%), #12121b` } : undefined}>
      <Link to={page(p.thread)} aria-label={p.thread} className="absolute inset-0 rounded-[inherit]" />
      <div className="min-w-0">
        <h2 className="truncate text-[21px] font-semibold tracking-[-.015em]">{p.thread}</h2>
        <div className="mt-0.5 text-fine text-mut">{p.last ? dayName(p.last, today) : 'Just started'}</div>
      </div>
      <div className="flex min-w-0 flex-col gap-2">
        {p.latest.map((x: ChangeRow) => <p key={x.line} className="text-[16px] leading-snug">{x.line}</p>)}
        {p.open && <p className="text-body text-soft">Worked on {dayFmt(p.open.day)}, nothing finished yet: {p.open.title}</p>}
        {p.needs.slice(0, 2).map((n) => <NeedLine key={n.id} need={n} done={done} />)}
        {!waits && p.next && <p className="line-clamp-2 text-body text-soft"><b className="mr-2 font-semibold text-[#b7adff]">Next</b>{p.next.title}</p>}
      </div>
      <Strip days={p.days} today={today} color={color} most={most} />
    </section>
  )
}

export default function Home() {
  const { today: shell, reload, capture } = useShell()
  const { data, reload: reloadHome } = useApi<HomeData>('/api/home')
  if (!data) return null
  const done = () => { reload(); reloadHome() }
  const { today, projects } = data
  const rows = projects.slice(0, ROWS)
  const quieter = projects.slice(ROWS)
  const from = new Date(Date.parse(today + 'T12:00:00Z') - (STRIP - 1) * DAY).toISOString().slice(0, 10)
  const most = Math.max(1, ...rows.flatMap((p) => Object.entries(p.days).filter(([d]) => d >= from).map(([, n]) => n)))
  const own = rows.map((p) => hueOf(p.thread, shell?.threads))
  const spare = HUES.filter((h) => !own.includes(h)).reverse()
  const colors = own.map((h) => (HUES.includes(h) ? h : spare.pop() ?? h))
  const long = new Date(today + 'T12:00:00').toLocaleDateString('en-GB', { weekday: 'long', day: 'numeric', month: 'long' })

  return (
    <div className="nx-page">
      <div className="mx-auto flex max-w-[1080px] flex-col gap-3">
        <header className="nx-in mb-4 flex items-start gap-6">
          <div className="min-w-0 flex-1">
            <h1 className="max-w-[760px] font-[family-name:var(--font-display)] text-[42px] font-bold leading-[1.1] tracking-[-.03em] max-sm:text-[28px]" style={{ textWrap: 'balance' }}>{projects.length ? headline(projects, today) : 'No projects yet'}</h1>
            <p className="mt-2 text-[15.5px] text-soft">{projects.length ? `${long}. Bars show finished changes per day. Open a project for its whole story.` : 'Run bt build in a terminal to read your sessions.'}</p>
          </div>
          <button type="button" onClick={() => capture()} className="nx-btn mt-2 flex items-center gap-1.5"><Plus size={15} />Jot</button>
        </header>
        {data.needs.length > 0 && <section className="nx-panel flex flex-col gap-3 px-6 py-4">{data.needs.map((n) => <NeedLine key={n.id} need={n} done={done} />)}</section>}
        {rows.map((p, i) => (
          <div key={p.thread} className="nx-in" style={{ '--d': `${50 * (i + 1)}ms` } as CSSProperties}>
            <Row p={p} today={today} color={colors[i]} most={most} done={done} />
          </div>
        ))}
        {quieter.length > 0 && (
          <>
            <h2 className="mt-5 text-body text-mut">Quieter lately</h2>
            <div className="grid grid-cols-3 gap-3 max-lg:grid-cols-2 max-sm:grid-cols-1">
              {quieter.map((p) => (
                <Link key={p.thread} to={page(p.thread)} className="nx-panel bt-lift flex flex-col gap-1 px-5 py-4">
                  <span className="text-[16px] font-semibold">{p.thread}</span>
                  <span className="line-clamp-2 text-body text-soft">{p.open ? `Worked on ${dayFmt(p.open.day)}, nothing finished yet: ${p.open.title}` : p.latest[0] ? `${dayFmt(p.last)}: ${p.latest[0].line}` : ''}</span>
                </Link>
              ))}
            </div>
          </>
        )}
      </div>
    </div>
  )
}
