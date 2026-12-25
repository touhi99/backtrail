import { useEffect, useMemo, useState } from 'react'
import { Link } from 'react-router-dom'
import { CircleHelp, ListTodo, Scale, Sparkles } from 'lucide-react'
import { dayFmt, get, STALE_LABEL, staleOf } from '@/lib/api'
import { useShell } from '@/components/Shell'
import { standing } from '@/lib/next'
import type { LucideIcon } from 'lucide-react'
import type { Item } from '@/lib/types'
import ItemActions, { Who } from '@/components/ItemActions'
import Paged from '@/components/Paged'
import '@/next.css'

const OPT = {
  type: [['', 'All types'], ['decision', 'Decisions'], ['step', 'Steps'], ['question', 'Questions'], ['turn', 'Turns']],
  state: [['', 'Any state'], ['open', 'To do'], ['doing', 'In progress'], ['eyes', 'Needs your eyes'], ['proven', 'Proven'], ['confirmed', 'You confirmed'], ['quoted', 'On your words'], ['said', 'Said done'], ['suggested', 'Suggested step'], ['settled', 'Settled'], ['answered', 'Answered'], ['proposed', 'Suggested'], ['rejected', 'Rejected'], ['parked', 'Not valid now']],
  kind: [['', 'Any kind'], ['idea', 'Idea'], ['plan', 'Plan'], ['build', 'Build'], ['study', 'Study'], ['discussion', 'Discussion']],
}
const TYPE: Record<string, { icon: LucideIcon; c: string }> = {
  question: { icon: CircleHelp, c: '#fbbf24' }, step: { icon: ListTodo, c: '#60a5fa' }, decision: { icon: Scale, c: '#c084fc' }, turn: { icon: Sparkles, c: '#8b8b95' },
}
const HELP: Record<string, string> = {
  all: 'Every decision, step and question filed across threads. The tag shows who filed it, You or Claude. Open a title for its thread. Row buttons accept, reject, mark not valid now, mark replaced, or move it.',
  decision: 'Choices made in sessions. A suggested decision is accepted to keep it or rejected to drop it. A kept decision stays standing until marked replaced.',
  step: 'Todos and bugs. The mark shows whether each one was proven.',
  question: 'Questions that wait for an answer. Answer them on Today or on the thread page.',
}
const STATE_LABEL: Record<string, string> = { proposed: 'suggested', open: 'to do', doing: 'in progress', eyes: 'needs your eyes', confirmed: 'you confirmed', quoted: 'on your words', said: 'said done', parked: 'not valid now' }
const isSuggested = (i: Item) => ['proposed', 'suggested'].includes(standing(i))
const CLOSED = ['done', 'proven', 'confirmed', 'quoted', 'said', 'closed', 'answered', 'settled', 'rejected', 'parked', 'superseded']
const STATE_C: Record<string, string> = { open: '#fbbf24', doing: '#60a5fa', done: '#34d399', proven: '#34d399', confirmed: '#34d399', quoted: '#34d399', said: '#8b8b95', eyes: '#fbbf24', suggested: '#8b8b95', settled: '#c084fc', answered: '#34d399', proposed: '#8b8b95', rejected: '#fb7185', parked: '#8b8b95' }

export default function Items() {
  const { today } = useShell()
  const [sp, setSp] = useState(() => new URLSearchParams())
  const f = { type: sp.get('type') ?? '', state: sp.get('state') ?? '', kind: sp.get('kind') ?? '', thread: sp.get('thread') ?? '' }
  const [all, setRows] = useState<Item[] | null>(null)
  const showClosed = sp.get('closed') === '1' || f.state !== ''
  const nClosed = (all ?? []).filter((i) => CLOSED.includes(standing(i))).length
  const showSug = sp.get('sug') === '1' || f.state !== ''
  const nSug = (all ?? []).filter((i) => isSuggested(i)).length
  const rows = all && all.filter((i) => (showClosed || !CLOSED.includes(standing(i))) && (showSug || !isSuggested(i)))
  const [tick, setTick] = useState(0)
  const reloadAll = () => setTick((t) => t + 1)
  useEffect(() => { get<Item[]>(`/api/items?type=${f.type}&state=${f.state}&kind=${f.kind}&thread=${encodeURIComponent(f.thread)}`).then(setRows) }, [f.type, f.state, f.kind, f.thread, tick])
  const set = (k: string, v: string) => { const n = new URLSearchParams(sp); if (v) n.set(k, v); else n.delete(k); setSp(n) }
  const sel = (k: keyof typeof OPT) => <select className="input !w-auto !rounded-md !px-4" value={f[k]} onChange={(e) => set(k, e.target.value)}>{OPT[k].map(([v, l]) => <option key={v} value={v}>{l}</option>)}</select>
  const mix = useMemo(() => { const m: Record<string, number> = {}; (rows ?? []).forEach((i) => (m[standing(i)] = (m[standing(i)] ?? 0) + 1)); return Object.entries(m).sort((a, b) => b[1] - a[1]) }, [rows])
  return (
    <div>
      <div className="nx-in flex items-baseline gap-3"><h2 className="text-head font-semibold" title={HELP[f.type] ?? HELP.all}>Everything filed</h2><span className="text-fine text-mut">Type above to search, or filter the list</span></div>
      <div className="nx-in mt-4 flex flex-wrap items-center gap-2" style={{ '--d': '40ms' }}>{sel('type')}{sel('state')}{sel('kind')}
        <select className="input !w-auto !rounded-md !px-4" value={f.thread} onChange={(e) => set('thread', e.target.value)}><option value="">All threads</option>{(today?.threads ?? []).map((t) => <option key={t.name}>{t.name}</option>)}</select></div>
      {mix.length > 0 && (
        <div className="nx-in mt-4" style={{ '--d': '80ms' }}>
          <div className="flex h-2 gap-[3px] overflow-hidden rounded-full">{mix.map(([s, n]) => <span key={s} title={`${STATE_LABEL[s] ?? s}: ${n}`} className="rounded-full" style={{ flex: n, background: STATE_C[s] ?? '#52525b' }} />)}</div>
          <div className="mt-2 flex flex-wrap gap-x-4 gap-y-1 text-fine text-mut">{mix.map(([s, n]) => <span key={s} className="flex items-center gap-1.5"><span className="size-2 rounded-full" style={{ background: STATE_C[s] ?? '#52525b' }} />{STATE_LABEL[s] ?? s} <span className="tabular-nums">{n}</span></span>)}</div>
        </div>
      )}
      <section className="nx-panel nx-in mt-4 overflow-hidden" style={{ '--d': '120ms' }}>
        <Paged resetKey={sp.toString()} items={rows ?? []} size={15}>{(pageRows) => pageRows.map((i) => {
          const T = TYPE[i.tag === 'bug' ? 'step' : i.type] ?? TYPE.turn, Icon = T.icon, st = staleOf(i)
          return (
            <div key={i.id} className="nx-row grid-cols-[36px_minmax(0,1fr)_auto_auto] max-md:grid-cols-[36px_minmax(0,1fr)] max-md:gap-y-2" style={{ cursor: 'default', opacity: (i.stale ?? '').startsWith('superseded') ? 0.55 : 1 }}>
              <span className="nx-glyph size-9" style={{ background: T.c + '1f', color: T.c }}><Icon size={16} /></span>
              <div className="min-w-0">
                <Link to={`/thread/${encodeURIComponent(i.thread)}?item=${i.id}`} title={[i.body, i.answer].filter(Boolean).join(" · ")} className="block text-body font-medium hover:underline md:truncate">{i.title}</Link>
              </div>
              <div className="flex items-center gap-2 text-fine text-mut max-md:col-start-2 max-md:flex-wrap">
                {st && <span className="nx-chip" style={{ background: '#fbbf2418', color: '#fbbf24' }}>{STALE_LABEL[st.kind]}</span>}
                <Who i={i} /><span className="chip"><span className="size-1.5 rounded-full" style={{ background: STATE_C[standing(i)] ?? '#52525b' }} />{STATE_LABEL[standing(i)] ?? standing(i)}</span>
                <span className="hidden w-[120px] truncate text-right lg:block">{i.thread}</span>
                <span className="w-[52px] text-right tabular-nums">{dayFmt(i.source_ts ?? i.created)}</span>
              </div>
              <div className="flex min-w-[150px] justify-end max-md:col-start-2 max-md:justify-start"><ItemActions i={i} done={reloadAll} /></div>
            </div>
          )
        })}</Paged>
        {all && !showSug && nSug > 0 && <button type="button" className="w-full px-5 py-3 text-left text-body text-mut hover:text-ink" onClick={() => set('sug', '1')}>Show suggested ({nSug}): filed by Claude, not kept automatically</button>}
        {all && !showClosed && nClosed > 0 && <button type="button" className="w-full px-5 py-3 text-left text-body text-mut hover:text-ink" onClick={() => set('closed', '1')}>Show closed ({nClosed}): done, answered, settled, rejected, not valid now, replaced</button>}
        {all && sp.get('closed') === '1' && f.state === '' && <button type="button" className="w-full px-5 py-3 text-left text-body text-mut hover:text-ink" onClick={() => set('closed', '')}>Hide closed</button>}
        {rows && rows.length === 0 && <div className="px-5 py-6 text-body text-mut">No items match.</div>}
      </section>
    </div>
  )
}
