import { useEffect, useMemo, useState } from 'react'
import { Link, useParams, useSearchParams } from 'react-router-dom'
import { Bug, Check, CheckCheck, CircleHelp, Copy, FileText, GitMerge, GitPullRequest, GitPullRequestClosed, Lightbulb, Network, Plus, Sparkles } from 'lucide-react'
import { agoFmt, dayFmt, post, STALE_LABEL, staleOf, useApi } from '@/lib/api'
import { useShell } from '@/components/Shell'
import { AlsoConsidered, buildStory, JourneyRail, Made, Milestones, Settled, Thumb } from '@/components/Story'
import ItemActions, { Who } from '@/components/ItemActions'
import More from '@/components/More'
import Paged from '@/components/Paged'
import Fold from '@/components/Fold'
import { SegRing } from '@/components/Viz'
import { STATE_HEX, STEP_STATUS } from '@/lib/next'
import type { Item, SourceStat, ThreadDetail } from '@/lib/types'
import '@/next.css'

const ts = (i: Pick<Item, 'source_ts' | 'created'>) => Date.parse(i.source_ts ?? i.created ?? '') || 0

const PR_LOOK = {
  MERGED: { Icon: GitMerge, color: 'var(--color-built)', label: 'merged' },
  OPEN: { Icon: GitPullRequest, color: 'var(--color-open)', label: 'open' },
  CLOSED: { Icon: GitPullRequestClosed, color: 'var(--color-dropped)', label: 'closed unmerged' },
  '': { Icon: GitPullRequest, color: 'var(--color-mut)', label: 'unchecked' },
} as const

const SRC_COLOR: Record<string, string> = { session: '#60a5fa', note: '#8b8b95', artifact: '#c084fc', commit: '#34d399', owner: '#f4f4f5' }
const HOW: Record<string, string> = { 'owner-stated': '#34d399', 'owner-accepted': '#60a5fa', 'from a note': '#8b8b95' }

function Panel({ title, count, children, className = '', id }: { title: string; count?: number | string; children: React.ReactNode; className?: string; id?: string }) {
  return (
    <section id={id} className={`nx-panel nx-in overflow-hidden ${className}`}>
      <div className="flex items-baseline justify-between px-5 pb-2 pt-4"><h3 className="text-[15px] font-semibold">{title}</h3>{count != null && <span className="text-[12.5px] text-mut tabular-nums">{count}</span>}</div>
      {children}
    </section>
  )
}
const Sub = ({ name }: { name?: string }) => name ? <span className="nx-chip mr-2 align-middle text-mut" style={{ background: '#ffffff0f' }}>{name}</span> : null
const Empty = ({ children }: { children: React.ReactNode }) => <div className="px-5 pb-5 text-[13px] text-mut">{children}</div>
const Src = ({ i }: { i: Item }) => i.source_id ? <Link to={`/source/${i.source_id}${i.chunk_id ? `?c=${i.chunk_id}` : ''}`} className="mt-1 inline-flex items-center gap-1.5 text-[12px] text-mut hover:text-ink" title={i.state === 'looks_done' ? 'Where the step was planned. It does not show the built result.' : undefined}><FileText size={12} />{i.state === 'looks_done' ? 'Planned in: ' : ''}{i.source_title}</Link> : null

const OUTCOME = {
  finished: { label: 'Finished', icon: Check, col: '#34d399' },
  decided: { label: 'Decided', icon: Lightbulb, col: '#60a5fa' },
} as const
type Outcome = keyof typeof OUTCOME
const outcomeOf = (i: Item): Outcome | null =>
  i.type === 'decision' && i.state === 'settled' ? 'decided'
    : i.type === 'step' && (i.state === 'done' || i.state === 'looks_done') ? 'finished' : null
const when = (i: Item) => (outcomeOf(i) === 'finished' ? i.updated : i.source_ts) || i.created

function lastGains(items: Item[]) {
  const gained = items.filter((i) => outcomeOf(i))
  const day = gained.map((i) => when(i).slice(0, 10)).sort().pop()
  const shown = gained
    .filter((i) => when(i).slice(0, 10) === day)
    .sort((a, b) => Number(outcomeOf(a) === 'decided') - Number(outcomeOf(b) === 'decided') || when(b).localeCompare(when(a)))
    .slice(0, 3)
  return { day, shown }
}

function LeftOff({ sources, gains, next, onNext }: { sources: SourceStat[]; gains: ReturnType<typeof lastGains>; next?: Item; onNext: (i: Item) => void }) {
  const last = sources.filter((x) => x.kind === 'session').sort((a, b) => b.last_ts.localeCompare(a.last_ts))[0]
  if (!last) return null
  const ago = agoFmt(last.last_ts)
  return (
    <section className="nx-panel nx-in grid grid-cols-[210px_minmax(0,1fr)_280px] gap-0 overflow-hidden !rounded-2xl max-[900px]:grid-cols-1" style={{ background: 'linear-gradient(135deg, rgba(52,211,153,.07), transparent 55%)' }}>
      <div className="flex flex-col justify-center gap-1 border-r border-[#232329] px-6 py-5 max-[900px]:border-b max-[900px]:border-r-0">
        <span className="text-[12.5px] text-mut">Where you left off</span>
        <span className="text-[26px] font-semibold leading-tight tracking-tight">{ago.charAt(0).toUpperCase() + ago.slice(1)}</span>
        <Link to={`/source/${last.id}`} className="line-clamp-2 text-[13px] text-soft hover:text-ink">{last.title}</Link>
      </div>
      <div className="flex flex-col justify-center gap-3 px-6 py-5">
        <span className="text-[12.5px] text-mut">{gains.day ? `What moved forward on ${dayFmt(gains.day)}` : 'Nothing decided or finished yet'}</span>
        {gains.shown.map((i) => {
          const o = OUTCOME[outcomeOf(i) ?? 'decided']
          return (
            <Link key={i.id} to={`/source/${i.source_id}${i.chunk_id ? `?c=${i.chunk_id}` : ''}`} className="flex items-start gap-3 transition hover:opacity-80">
              <span className="mt-[1px] inline-flex shrink-0 items-center gap-1 rounded-full px-2 py-0.5 text-[11.5px] font-medium" style={{ background: o.col + '22', color: o.col }}><o.icon size={11} strokeWidth={2.6} />{o.label}</span>
              <span className="line-clamp-2 text-[15px] font-medium leading-snug">{i.title}</span>
            </Link>
          )
        })}
      </div>
      <button type="button" disabled={!next} onClick={() => next && onNext(next)} className="flex flex-col justify-center gap-2.5 border-l border-[#232329] px-6 py-5 text-left transition hover:bg-white/[.02] max-[900px]:border-l-0 max-[900px]:border-t">
        <span className="flex items-center gap-2 text-[12.5px] text-mut"><span className="size-2 rounded-full" style={{ background: next ? '#34d399' : '#3f3f46', boxShadow: next ? '0 0 10px #34d399' : 'none' }} />Next</span>
        <span className="line-clamp-3 text-[16px] font-semibold leading-snug">{next ? next.title : 'No open step'}</span>
      </button>
    </section>
  )
}

type View = 'steps' | 'journey' | 'decisions' | 'made' | 'artifacts' | 'sources' | 'archive' | 'agent'
const VIEWS: [View, string][] = [['steps', 'All steps'], ['journey', 'Journey'], ['decisions', 'Decisions'], ['made', 'Made'], ['artifacts', 'Artifacts'], ['sources', 'Sources'], ['archive', 'Archive'], ['agent', 'Coding agent']]

export default function Thread() {
  const { name = '' } = useParams()
  const { data: d, reload } = useApi<ThreadDetail>(`/api/thread?name=${encodeURIComponent(name)}`)
  const { capture, reload: reloadShell } = useShell()
  const [sp] = useSearchParams()
  const focus = sp.get('item')
  const [view, setView] = useState<View | null>(null)
  useEffect(() => { setView(null) }, [name])
  useEffect(() => { const h = () => reload(); window.addEventListener('tm:changed', h); return () => window.removeEventListener('tm:changed', h) }, [reload])
  const story = useMemo(() => (d?.thread ? buildStory(d) : null), [d])

  const items = d?.items ?? []

  useEffect(() => {
    if (!focus || !d) return
    const it = d.items.find((i) => i.id === focus)
    if (!it) return
    setView(it.type === 'step' && it.state !== 'proposed' ? 'steps' : it.state === 'proposed' || it.state === 'rejected' || it.state === 'parked' ? 'archive' : it.type === 'decision' ? 'decisions' : 'steps')
    setTimeout(() => document.getElementById(`item-${focus}`)?.scrollIntoView({ block: 'center', behavior: 'smooth' }), 200)
  }, [focus, d])

  if (!d?.thread || !story) return <div className="p-8 text-mut">Loading</div>
  const th = d.thread
  const c = STATE_HEX[th.state] ?? '#8b8b95'
  const refresh = () => { reload(); reloadShell() }
  const steps = items.filter((i) => i.type === 'step' && !['proposed', 'rejected', 'parked', 'superseded'].includes(i.state))
  const stepIds = new Set(steps.map((s) => s.id))
  const doneN = steps.filter((s) => s.state === 'done').length
  const checkN = steps.filter((s) => s.state === 'looks_done').length
  const todo = steps.filter((s) => s.state === 'open' || s.state === 'doing').sort((a, b) => Number(b.state === 'doing') - Number(a.state === 'doing') || b.created.localeCompare(a.created))

  const gains = lastGains(items)
  const prs = d.prs ?? []
  const inCard = new Set(gains.shown.map((i) => i.id))
  const decidedRest = d.decided.filter((x) => !inCard.has(x.id))
  const prop = items.filter((i) => i.state === 'proposed')
  const archived = prop.slice().sort((a, b) => ts(b) - ts(a))
  const rej = items.filter((i) => i.state === 'rejected' || i.state === 'parked' || (i.state === 'superseded' && i.type !== 'decision'))
  const asks = items.filter((i) => i.type === 'question' && i.state === 'open' && i.origin === 'owner')
  const copy = (t: string) => navigator.clipboard?.writeText(t)
  const hl = (id: string) => (id === focus ? { boxShadow: 'inset 0 0 0 1.5px #34d399', background: 'rgba(52,211,153,.07)' } : {})
  const tick = async (url: string, body: Record<string, unknown>) => { await post(url, body); refresh() }

  const stepRow = (s: Item) => (
    <div key={s.id} id={`item-${s.id}`} className="nx-row" style={{ gridTemplateColumns: '24px minmax(0,1fr) auto', alignItems: 'start', cursor: 'default', ...hl(s.id) }}>
      <button type="button" aria-label="Done" onClick={() => tick('/api/tick', { id: s.id })} className="mt-0.5 grid size-5 place-items-center rounded-full border transition active:scale-90" style={{ borderColor: s.state === 'done' ? c : '#3a3a42', background: s.state === 'done' ? c : 'transparent' }}>
        {s.state === 'done' && <CheckCheck size={12} color="#04130c" strokeWidth={3} />}
      </button>
      <div className="min-w-0">
        <div className={`text-[16px] ${s.state === 'done' ? 'text-mut line-through' : 'font-medium'}`}><Sub name={s.sub} />{s.tag === 'bug' && <Bug size={13} className="mr-1.5 inline text-dropped" />}{s.title}{STEP_STATUS[s.state] && <span title={STEP_STATUS[s.state].hint} className="nx-chip ml-2 align-middle" style={{ background: STEP_STATUS[s.state].color + '22', color: STEP_STATUS[s.state].color }}>{STEP_STATUS[s.state].label}</span>}</div>
        {s.state !== 'done' && s.check_how && <More label="How to check" className="mr-3 mt-1 text-[12.5px] text-mut">{s.check_how}</More>}
        {s.state === 'looks_done' && s.answer && <p className="mr-3 mt-1 text-[13px] text-soft"><span className="text-mut">Claude says it built: </span>{s.answer}</p>}
        {s.body && s.state !== 'done' && <p className="mr-3 mt-1 text-[13px] text-soft">{s.body}</p>}
        {s.blocked_by?.length ? <p className="mr-3 mt-1 text-[12.5px] text-mut">Blocked by {s.blocked_by.map((b, i) => <span key={b.id}>{i > 0 && ', '}{stepIds.has(b.id) ? <a href={`#item-${b.id}`} className="hover:text-ink">{b.title}</a> : b.title}</span>)}</p> : null}
        {s.state === 'done' && (s.body || s.answer) && <More label="Detail" className="mr-3 text-[12.5px] text-mut">{s.body}{s.state === 'done' && s.answer ? <span style={{ color: c }}> {s.answer}</span> : null}</More>}
        <Src i={s} />
        {s.origin === 'owner' && s.state !== 'done' && <div className="mt-1.5"><ItemActions i={s} done={refresh} /></div>}
      </div>
      <div className="flex items-center gap-2">
        {(s.state === 'open' || s.state === 'doing') && <button className={`btn sm ${s.state === 'doing' ? '' : 'ghost'}`} onClick={() => tick('/api/doing', { id: s.id })}>{s.state === 'doing' ? 'Back to to-do' : 'Mark in progress'}</button>}
        {s.state !== 'done' && <button className="btn sm" onClick={() => tick('/api/tick', { id: s.id })}>Done</button>}
        {s.state !== 'done' && <button className="btn sm ghost" title="Not a problem or not needed any more. Kept on file, out of the list." onClick={() => { const reason = prompt('Why ignore it?'); if (reason !== null) tick('/api/review', { id: s.id, accept: false, park: true, reason }) }}>Ignore</button>}
      </div>
    </div>
  )
  const propRow = (i: Item) => {
    const st = staleOf(i)
    return (
      <div key={i.id} id={`item-${i.id}`} className="nx-row" style={{ gridTemplateColumns: '32px minmax(0,1fr) auto', cursor: 'default', ...hl(i.id) }}>
        <span className="nx-glyph size-8" style={{ background: '#60a5fa1f', color: '#60a5fa' }}><Sparkles size={15} /></span>
        <div className="min-w-0"><div className="text-[14px] font-medium">{i.title}</div>
          <div className="mt-0.5 text-[12px] text-mut">{dayFmt(i.source_ts ?? i.created)}{st && <> · <span className="text-open" title={st.reason}>{STALE_LABEL[st.kind]}</span></>}</div>{i.body && <More label="Detail" className="text-[12.5px] text-mut">{i.body}</More>}</div>
        <ItemActions i={i} done={refresh} />
      </div>
    )
  }

  return (
    <div className="nx-page">
      <div className="pointer-events-none absolute inset-x-0 top-0 h-[420px]" style={{ background: 'radial-gradient(900px 420px at 30% -80px, rgba(52,211,153,.09), transparent 70%)' }} />
      <div className="relative mx-auto flex max-w-[1080px] flex-col gap-7">
        <header className="nx-in flex flex-wrap items-center gap-3.5">
          <span className="nx-glyph size-11 text-[18px] font-semibold" style={{ background: c + '1f', color: c, boxShadow: `0 0 30px ${c}33` }}>{th.name[0]}</span>
          <div className="min-w-0 flex-1">
            <h2 className="text-[26px] font-semibold leading-tight tracking-tight">{th.name}</h2>
            {th.summary && <p className="truncate text-[13.5px] text-mut">{th.summary}</p>}
            {th.parent && <p className="text-[12.5px] text-mut">Sub-thread of <Link className="text-soft hover:text-ink" to={`/thread/${encodeURIComponent(th.parent)}`}>{th.parent}</Link></p>}
          </div>
          <Link className="btn ghost" to={`/graph?p=${encodeURIComponent(th.name)}`}><Network size={14} />Decisions</Link>
          <Link className="btn ghost" to={`/map?thread=${encodeURIComponent(th.name)}`}>Map</Link>
          <button className="btn" onClick={() => capture(th.name)}><Plus size={14} />Add</button>
        </header>

        {d.children.length > 0 && (
          <section className="nx-in flex flex-wrap items-center gap-2">
            <span className="text-[12px] text-mut">Sub-threads</span>
            {d.children.map((k) => (
              <Link key={k.name} to={`/thread/${encodeURIComponent(k.name)}`} className="btn ghost">
                <span className="size-2 rounded-full" style={{ background: STATE_HEX[k.state] ?? '#8b8b95' }} />{k.name}
                <span className="tabular-nums text-mut">{k.open_s} open · {k.done_s} done</span>
              </Link>
            ))}
          </section>
        )}

        <LeftOff sources={d.sources} gains={gains} next={todo[0]} onNext={(s) => { setView('steps'); setTimeout(() => document.getElementById(`item-${s.id}`)?.scrollIntoView({ block: 'center', behavior: 'smooth' }), 120) }} />

        {prs.length > 0 && (
          <section className="nx-in flex flex-wrap items-center gap-2">
            <span className="text-[12px] text-mut">Pull requests</span>
            {prs.slice(0, 6).map((p) => {
              const look = PR_LOOK[p.state]
              return (
                <a key={`${p.repo}#${p.number}`} href={p.url} target="_blank" rel="noreferrer" className="btn ghost" title={`${p.title || p.repo} · ${look.label}${p.merged_on ? ` ${dayFmt(p.merged_on)}` : ''}`}>
                  <look.Icon size={13} style={{ color: look.color }} />{p.repo.split('/').pop()}#{p.number}
                  {p.state !== 'MERGED' && <span className="text-[11px]" style={{ color: look.color }}>{look.label}</span>}
                </a>
              )
            })}
            {prs.length > 6 && <span className="text-[12px] text-mut">+{prs.length - 6} more</span>}
          </section>
        )}

        <div className="flex flex-wrap items-stretch gap-5">
          <section className="nx-panel nx-in min-w-0 overflow-hidden !rounded-2xl" style={{ flex: '999 1 520px' }}>
            <div className="flex items-baseline justify-between px-5 pb-2 pt-4"><h3 className="text-[15px] font-semibold">Earlier decisions</h3><button className="text-[13px] text-mut hover:text-ink" onClick={() => setView('decisions')}>All decisions</button></div>
            {decidedRest.length === 0 && <Empty>No other settled decisions.</Empty>}
            {decidedRest.map((x) => (
              <Link key={x.id} to={x.source_id ? `/source/${x.source_id}${x.chunk_id ? `?c=${x.chunk_id}` : ''}` : '#'} className="nx-row" style={{ gridTemplateColumns: '60px minmax(0,1fr) auto' }} title="Open the source">
                <span className="text-[12.5px] tabular-nums text-mut">{x.day === 'undated' ? '' : dayFmt(x.day)}</span>
                <span className="min-w-0"><span className="block text-[14px]"><Sub name={x.sub} />{x.title}</span>{x.also?.length ? <AlsoConsidered also={x.also} /> : null}</span>
                <span className="size-2 rounded-full" title={x.how === 'owner-stated' ? 'You said it' : x.how === 'owner-accepted' ? 'You confirmed it' : 'From a note'} style={{ background: HOW[x.how] ?? '#8b8b95' }} />
              </Link>
            ))}
          </section>

          <aside className="flex flex-col gap-3" style={{ flex: '1 1 260px' }}>
            <div className="nx-panel nx-in flex items-center gap-4 !rounded-2xl p-[18px]">
              <div className="relative grid place-items-center" title={`${doneN} confirmed, ${checkN} built and waiting for your OK, ${steps.length - doneN - checkN} open`}>
                <SegRing size={84} stroke={9} segs={[{ v: doneN, c: '#34d399' }, { v: checkN, c: '#fbbf24' }, { v: Math.max(steps.length - doneN - checkN, 0), c: 'transparent' }]} />
                <span className="absolute text-[17px] font-semibold">{steps.length ? Math.round(((doneN + checkN) / steps.length) * 100) : 0}%</span>
              </div>
              <div><div className="text-[26px] font-semibold tracking-tight tabular-nums">{doneN + checkN}<span className="text-[18px] text-mut">/{steps.length}</span></div><div className="text-[13px] text-mut">steps built</div></div>
            </div>
          </aside>
        </div>

        <section className="nx-in">
          <div className="mb-3 flex items-baseline justify-between"><h3 className="text-[17px] font-semibold">Up next</h3><button className="text-[13px] text-mut hover:text-ink" onClick={() => setView('steps')}>All steps</button></div>
          {todo.length === 0 ? <div className="text-[13.5px] text-mut">No open steps.</div> : (
            <div className="grid grid-cols-3 gap-3 max-[760px]:grid-cols-1">
              {todo.slice(0, 3).map((s, n) => (
                <button key={s.id} onClick={() => { setView('steps'); setTimeout(() => document.getElementById(`item-${s.id}`)?.scrollIntoView({ block: 'center', behavior: 'smooth' }), 120) }}
                  className="nx-panel flex min-h-[108px] flex-col gap-2.5 !rounded-2xl px-4 py-3.5 text-left transition hover:-translate-y-px hover:border-[#34343c]" style={n === 0 ? { borderColor: '#2b3a33' } : {}}>
                  <span className="flex items-center gap-2"><span className="size-2 rounded-full" style={n === 0 ? { background: '#34d399', boxShadow: '0 0 10px #34d399' } : { background: '#3f3f46' }} />{s.sub && <span className="text-[12px] text-mut">{s.sub}</span>}</span>
                  <span className="line-clamp-3 text-[15px] font-semibold leading-snug">{s.title}</span>
                </button>
              ))}
            </div>
          )}
        </section>

        <nav className="nx-in flex flex-wrap gap-2">
          {VIEWS.map(([v, l]) => <button key={v} className={`btn ${view === v ? '' : 'ghost'} !border-[#26262c]`} aria-pressed={view === v} onClick={() => setView(view === v ? null : v)}>{l}</button>)}
        </nav>

        {view === 'steps' && (
          <div className="flex flex-col gap-4">
            {asks.map((i) => (
              <section key={i.id} id={`item-${i.id}`} className="nx-panel nx-in px-5 py-4" style={hl(i.id)}>
                <div className="flex items-start gap-3"><CircleHelp size={18} className="mt-0.5 text-soft" />
                  <div className="min-w-0 flex-1"><div className="flex items-center gap-2 text-[12px] text-mut"><Who i={i} />your question · {dayFmt(i.created)}</div><h3 className="mt-1 text-[16px] font-semibold">{i.title}</h3>{i.body && <p className="mt-1 text-[13px] text-soft">{i.body}</p>}</div></div>
              </section>
            ))}
            <Panel title="Steps" count={`${doneN} of ${steps.length} done`}>
              {steps.length === 0 && <Empty>No steps.</Empty>}
              {focus ? steps.filter((s) => s.state !== 'done').map(stepRow) : <Paged resetKey={name} items={steps.filter((s) => s.state !== 'done')} size={10}>{(rows) => rows.map(stepRow)}</Paged>}
              <Fold key={focus ?? ''} label="Done" count={doneN} defaultOpen={!!focus && steps.some((s) => s.id === focus && s.state === 'done')}>{focus ? steps.filter((s) => s.state === 'done').map(stepRow) : <Paged resetKey={name} items={steps.filter((s) => s.state === 'done')} size={10}>{(rows) => rows.map(stepRow)}</Paged>}</Fold>
            </Panel>
          </div>
        )}
        {view === 'journey' && <div className="flex flex-col gap-4"><JourneyRail s={story} color={c} /><Milestones s={story} color={c} /></div>}
        {view === 'decisions' && <Settled s={story} done={refresh} />}
        {view === 'made' && <Made s={story} />}
        {view === 'artifacts' && (
          <Panel title="Artifacts" count={d.artifacts.length}>
            {d.artifacts.length === 0 ? <Empty>No artifact links found for this project.</Empty> : (
              <Paged resetKey={name} items={d.artifacts} size={12}>{(rows) => (
                <div className="grid gap-5 px-5 pb-5" style={{ gridTemplateColumns: 'repeat(auto-fill, minmax(260px, 1fr))' }}>
                  {rows.map((a) => a.source_id
                    ? <Thumb key={a.id} id={a.source_id} title={a.title || a.url} sub={a.ts ? dayFmt(a.ts) : undefined} href={a.url} about={a.about} />
                    : <a key={a.id} href={a.url} target="_blank" rel="noreferrer" className="rounded-xl border border-line p-3 text-[12.5px] text-mut">{a.title || a.url}</a>)}
                </div>
              )}</Paged>
            )}
          </Panel>
        )}
        {view === 'sources' && (
          <Panel title="Sources" count={d.sources.length}>
            <Paged resetKey={name} items={d.sources} size={12}>{(rows) => rows.map((s) => <Link key={s.id} to={`/source/${s.id}`} className="nx-row" style={{ gridTemplateColumns: '10px minmax(0,1fr) auto', padding: '10px 18px' }}><span className="size-2 rounded-full" style={{ background: SRC_COLOR[s.kind] }} /><span className="truncate text-[13.5px]">{s.title}</span><span className="text-[12px] text-mut">{dayFmt(s.last_ts)}</span></Link>)}</Paged>
          </Panel>
        )}
        {view === 'archive' && (
          <div className="flex flex-col gap-4">
            <Panel title="Unconfirmed suggestions" count={archived.length}>
              {archived.length === 0 && <Empty>Nothing here.</Empty>}
              {archived.map(propRow)}
            </Panel>
            {rej.length > 0 && <section className="nx-panel nx-in overflow-hidden"><Fold label="Rejected or not valid now" count={rej.length}>{rej.map((i) => <div key={i.id} id={`item-${i.id}`} className="nx-row" style={{ gridTemplateColumns: 'minmax(0,1fr)', cursor: 'default', ...hl(i.id) }}><div><div className="text-[14px] text-mut line-through">{i.title}</div><More label={i.state === 'parked' ? 'Why not valid' : 'Why rejected'} className="text-[12.5px] text-mut">{i.answer || 'No reason given.'}</More></div></div>)}</Fold></section>}
          </div>
        )}
        {view === 'agent' && (
          <Panel title={`Work on it in ${d.agent.name}`}>
            <div className="flex flex-wrap items-center gap-2 px-5 pb-4">
              <code className="min-w-0 flex-1 truncate rounded-xl border border-line bg-[#0c0c0e] px-3.5 py-2.5 text-[12px] text-soft">{d.agent.start}</code>
              <button className="btn" onClick={() => copy(d.agent.start)}><Copy size={13} />Copy</button>
              {['Review', 'Extend', 'Explore'].map((v) => <button key={v} className="btn" onClick={() => copy(`${v} the Backtrail thread "${th.name}". Use backtrail brief, search and show; file proposed items with a source and a verbatim quote (skill/SKILL.md).`)}>{v}</button>)}
            </div>
          </Panel>
        )}
      </div>
    </div>
  )
}
