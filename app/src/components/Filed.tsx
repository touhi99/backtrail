import { Link } from 'react-router-dom'
import { Bug, CheckCheck, CircleHelp, Copy, FileText, Sparkles } from 'lucide-react'
import { dayFmt, post, STALE_LABEL, staleOf } from '@/lib/api'
import { Settled, Thumb, type Story } from '@/components/Story'
import ItemActions, { Who } from '@/components/ItemActions'
import More from '@/components/More'
import Paged from '@/components/Paged'
import Fold from '@/components/Fold'
import { STEP_STATUS } from '@/lib/next'
import type { Item, ThreadDetail } from '@/lib/types'

export type Shelf = 'steps' | 'suggestions' | 'decisions' | 'artifacts' | 'sources' | 'agent'
export const SHELVES: [Shelf, string][] = [['steps', 'Steps'], ['suggestions', 'Suggestions'], ['decisions', 'Decisions'], ['artifacts', 'Artifacts'], ['sources', 'Sources'], ['agent', 'Coding agent']]

const SRC_COLOR: Record<string, string> = { session: '#60a5fa', note: '#8b8b95', artifact: '#c084fc', commit: '#34d399', owner: '#f4f4f5' }
const ts = (i: Pick<Item, 'source_ts' | 'created'>) => Date.parse(i.source_ts ?? i.created ?? '') || 0

function Panel({ title, count, children }: { title: string; count?: number | string; children: React.ReactNode }) {
  return (
    <section className="nx-panel nx-in overflow-hidden">
      <div className="flex items-baseline justify-between px-5 pb-2 pt-4"><h3 className="text-head font-semibold">{title}</h3>{count != null && <span className="text-fine text-mut tabular-nums">{count}</span>}</div>
      {children}
    </section>
  )
}
const Sub = ({ name }: { name?: string }) => name ? <span className="nx-chip mr-2 align-middle text-mut" style={{ background: '#ffffff0f' }}>{name}</span> : null
const Empty = ({ children }: { children: React.ReactNode }) => <div className="px-5 pb-5 text-body text-mut">{children}</div>
const Src = ({ i }: { i: Item }) => i.source_id ? <Link to={`/source/${i.source_id}${i.chunk_id ? `?c=${i.chunk_id}` : ''}`} className="mt-1 inline-flex items-center gap-1.5 text-fine text-mut hover:text-ink" title={i.state === 'looks_done' ? 'Where the step was planned. It does not show the built result.' : undefined}><FileText size={12} />{i.state === 'looks_done' ? 'Planned in: ' : ''}{i.source_title}</Link> : null

export default function Filed({ d, story, shelf, setShelf, focus, color, done }: { d: ThreadDetail; story: Story; shelf: Shelf; setShelf: (s: Shelf) => void; focus: string | null; color: string; done: () => void }) {
  const name = d.thread?.name ?? ''
  const items = d.items
  const steps = items.filter((i) => i.type === 'step' && !['proposed', 'rejected', 'parked', 'superseded'].includes(i.state))
  const stepIds = new Set(steps.map((s) => s.id))
  const doneSteps = steps.filter((s) => s.state === 'done')
  const openSteps = steps.filter((s) => s.state !== 'done')
  const suggested = items.filter((i) => i.state === 'proposed').sort((a, b) => ts(b) - ts(a))
  const rej = items.filter((i) => i.state === 'rejected' || i.state === 'parked' || (i.state === 'superseded' && i.type !== 'decision'))
  const asks = items.filter((i) => i.type === 'question' && i.state === 'open' && i.origin === 'owner')
  const hl = (id: string) => (id === focus ? { boxShadow: 'inset 0 0 0 1.5px #34d399', background: 'rgba(52,211,153,.07)' } : {})
  const tick = async (url: string, body: Record<string, unknown>) => { await post(url, body); done() }
  const copy = (t: string) => navigator.clipboard?.writeText(t)

  const stepRow = (s: Item) => (
    <div key={s.id} id={`item-${s.id}`} className="nx-row" style={{ gridTemplateColumns: '24px minmax(0,1fr) auto', alignItems: 'start', cursor: 'default', ...hl(s.id) }}>
      <button type="button" aria-label="Done" onClick={() => tick('/api/tick', { id: s.id })} className="mt-0.5 grid size-5 place-items-center rounded-full border transition active:scale-90" style={{ borderColor: s.state === 'done' ? color : '#3a3a42', background: s.state === 'done' ? color : 'transparent' }}>
        {s.state === 'done' && <CheckCheck size={12} color="#04130c" strokeWidth={3} />}
      </button>
      <div className="min-w-0">
        <div className={`text-head ${s.state === 'done' ? 'text-mut line-through' : 'font-medium'}`}><Sub name={s.sub} />{s.tag === 'bug' && <Bug size={13} className="mr-1.5 inline text-dropped" />}{s.title}{STEP_STATUS[s.state] && <span title={STEP_STATUS[s.state].hint} className="nx-chip ml-2 align-middle" style={{ background: STEP_STATUS[s.state].color + '22', color: STEP_STATUS[s.state].color }}>{STEP_STATUS[s.state].label}</span>}</div>
        {s.state !== 'done' && s.check_how && <More label="How to check" className="mr-3 mt-1 text-fine text-mut">{s.check_how}</More>}
        {s.state === 'looks_done' && s.answer && <p className="mr-3 mt-1 text-body text-soft"><span className="text-mut">Claude says it built: </span>{s.answer}</p>}
        {s.body && s.state !== 'done' && <p className="mr-3 mt-1 text-body text-soft">{s.body}</p>}
        {s.blocked_by?.length ? <p className="mr-3 mt-1 text-fine text-mut">Blocked by {s.blocked_by.map((b, i) => <span key={b.id}>{i > 0 && ', '}{stepIds.has(b.id) ? <a href={`#item-${b.id}`} className="hover:text-ink">{b.title}</a> : b.title}</span>)}</p> : null}
        {s.state === 'done' && (s.body || s.answer) && <More label="Detail" className="mr-3 text-fine text-mut">{s.body}{s.answer ? <span style={{ color }}> {s.answer}</span> : null}</More>}
        <Src i={s} />
        {s.origin === 'owner' && s.state !== 'done' && <div className="mt-1.5"><ItemActions i={s} done={done} /></div>}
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
      <div key={i.id} id={`item-${i.id}`} className="nx-row max-sm:!flex max-sm:flex-wrap" style={{ gridTemplateColumns: '32px minmax(0,1fr) auto', cursor: 'default', ...hl(i.id) }}>
        <span className="nx-glyph size-8" style={{ background: '#60a5fa1f', color: '#60a5fa' }}><Sparkles size={15} /></span>
        <div className="min-w-0 max-sm:basis-[calc(100%-46px)]"><div className="text-body font-medium">{i.title}</div>
          <div className="mt-0.5 text-fine text-mut">{i.type === 'step' ? 'Step' : i.type === 'decision' ? 'Decision' : 'Question'}, {dayFmt(i.source_ts ?? i.created)}{st && <>, <span className="text-open" title={st.reason}>{STALE_LABEL[st.kind]}</span></>}</div>{i.body && <More label="Detail" className="text-fine text-mut">{i.body}</More>}</div>
        <ItemActions i={i} done={done} />
      </div>
    )
  }

  return (
    <div className="flex flex-col gap-4">
      <nav className="flex flex-wrap gap-1 rounded-xl border border-line bg-white/[.02] p-1 self-start max-sm:self-stretch" role="tablist">
        {SHELVES.map(([k, l]) => <button key={k} role="tab" aria-selected={shelf === k} onClick={() => setShelf(k)} className={`rounded-lg px-3 py-1.5 text-fine font-medium transition ${shelf === k ? 'bg-white/[.09] text-ink' : 'text-mut hover:text-ink'}`}>{l}{k === 'suggestions' && suggested.length > 0 && <span className="ml-1.5 tabular-nums text-accent">{suggested.length}</span>}</button>)}
      </nav>
      {shelf === 'steps' && <>
        {asks.map((i) => (
          <section key={i.id} id={`item-${i.id}`} className="nx-panel nx-in px-5 py-4" style={hl(i.id)}>
            <div className="flex items-start gap-3"><CircleHelp size={18} className="mt-0.5 text-soft" />
              <div className="min-w-0 flex-1"><div className="flex items-center gap-2 text-fine text-mut"><Who i={i} />Your question, {dayFmt(i.created)}</div><h3 className="mt-1 text-head font-semibold">{i.title}</h3>{i.body && <p className="mt-1 text-body text-soft">{i.body}</p>}</div></div>
          </section>
        ))}
        <Panel title="Steps" count={`${doneSteps.length} of ${steps.length} done`}>
          {openSteps.length === 0 && <Empty>No open steps.</Empty>}
          {focus ? openSteps.map(stepRow) : <Paged resetKey={name} items={openSteps} size={10}>{(rows) => rows.map(stepRow)}</Paged>}
          <Fold key={focus ?? ''} label="Done" count={doneSteps.length} defaultOpen={!!focus && doneSteps.some((s) => s.id === focus)}>{focus ? doneSteps.map(stepRow) : <Paged resetKey={name} items={doneSteps} size={10}>{(rows) => rows.map(stepRow)}</Paged>}</Fold>
        </Panel>
      </>}
      {shelf === 'suggestions' && <>
        <Panel title="Suggested by Claude, not kept yet" count={suggested.length}>
          {suggested.length === 0 && <Empty>Nothing waiting.</Empty>}
          {focus ? suggested.map(propRow) : <Paged resetKey={name} items={suggested} size={12}>{(rows) => rows.map(propRow)}</Paged>}
        </Panel>
        {rej.length > 0 && <section className="nx-panel nx-in overflow-hidden"><Fold label="Rejected or not valid now" count={rej.length}>{rej.map((i) => <div key={i.id} id={`item-${i.id}`} className="nx-row" style={{ gridTemplateColumns: 'minmax(0,1fr)', cursor: 'default', ...hl(i.id) }}><div><div className="text-body text-mut line-through">{i.title}</div><More label={i.state === 'parked' ? 'Why not valid' : 'Why rejected'} className="text-fine text-mut">{i.answer || 'No reason given.'}</More></div></div>)}</Fold></section>}
      </>}
      {shelf === 'decisions' && <Settled s={story} done={done} />}
      {shelf === 'artifacts' && (
        <Panel title="Artifacts" count={d.artifacts.length}>
          {d.artifacts.length === 0 ? <Empty>No artifact links found for this project.</Empty> : (
            <Paged resetKey={name} items={d.artifacts} size={12}>{(rows) => (
              <div className="grid gap-5 px-5 pb-5" style={{ gridTemplateColumns: 'repeat(auto-fill, minmax(260px, 1fr))' }}>
                {rows.map((a) => a.source_id
                  ? <Thumb key={a.id} id={a.source_id} title={a.title || a.url} sub={a.ts ? dayFmt(a.ts) : undefined} href={a.url} about={a.about} />
                  : <a key={a.id} href={a.url} target="_blank" rel="noreferrer" className="rounded-xl border border-line p-3 text-fine text-mut">{a.title || a.url}</a>)}
              </div>
            )}</Paged>
          )}
        </Panel>
      )}
      {shelf === 'sources' && (
        <Panel title="Sources" count={d.sources.length}>
          <Paged resetKey={name} items={d.sources} size={12}>{(rows) => rows.map((s) => <Link key={s.id} to={`/source/${s.id}`} className="nx-row" style={{ gridTemplateColumns: '10px minmax(0,1fr) auto', padding: '10px 18px' }}><span className="size-2 rounded-full" style={{ background: SRC_COLOR[s.kind] }} /><span className="truncate text-body">{s.title}</span><span className="text-fine text-mut">{dayFmt(s.last_ts)}</span></Link>)}</Paged>
        </Panel>
      )}
      {shelf === 'agent' && (
        <Panel title={`Work on it in ${d.agent.name}`}>
          <div className="flex flex-wrap items-center gap-2 px-5 pb-4">
            <code className="min-w-0 flex-1 truncate rounded-xl border border-line bg-[#0c0c0e] px-3.5 py-2.5 text-fine text-soft">{d.agent.start}</code>
            <button className="btn" onClick={() => copy(d.agent.start)}><Copy size={13} />Copy</button>
            {['Review', 'Extend', 'Explore'].map((v) => <button key={v} className="btn" onClick={() => copy(`${v} the Backtrail thread "${name}". Use backtrail brief, search and show; file proposed items with a source and a verbatim quote (skill/SKILL.md).`)}>{v}</button>)}
          </div>
        </Panel>
      )}
    </div>
  )
}
