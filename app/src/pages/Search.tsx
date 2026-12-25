import { useEffect, useState } from 'react'
import { Link } from 'react-router-dom'
import { Search as SearchIcon } from 'lucide-react'
import { dayFmt, get } from '@/lib/api'
import { useShell } from '@/components/Shell'
import Paged from '@/components/Paged'
import Items from '@/pages/Items'
import type { SearchResult } from '@/lib/types'
import '@/next.css'

const KIND = [['', 'Any source'], ['session', 'Conversations'], ['note', 'Notes'], ['artifact', 'Artifacts'], ['commit', 'Commits']]
const STATE = [['', 'Any item state'], ['open', 'Open'], ['done', 'Done'], ['settled', 'Settled'], ['answered', 'Answered'], ['proposed', 'Suggested'], ['rejected', 'Rejected']]
const STATE_C: Record<string, string> = { open: '#fbbf24', doing: '#60a5fa', done: '#34d399', proven: '#34d399', confirmed: '#34d399', quoted: '#34d399', said: '#8b8b95', eyes: '#fbbf24', suggested: '#8b8b95', settled: '#c084fc', answered: '#34d399', proposed: '#8b8b95', rejected: '#fb7185' }
const KEYS = ['thread', 'kind', 'state', 'from', 'to', 'mode'] as const

export default function Search({ initial, scope }: { initial: string; scope: string }) {
  const { today } = useShell()
  const [sp, setSp] = useState(() => new URLSearchParams(Object.entries({ q: initial, thread: scope }).filter(([, v]) => v)))
  const q = sp.get('q') ?? ''
  const [text, setText] = useState(q)
  const [r, setR] = useState<SearchResult | null>(null)
  const f = Object.fromEntries(KEYS.map((k) => [k, sp.get(k) ?? ''])) as Record<(typeof KEYS)[number], string>
  const qs = sp.toString()
  useEffect(() => {
    const url = new URLSearchParams(qs)
    const query = url.get('q') ?? ''
    if (!query) { setR(null); return }
    const p = new URLSearchParams({ q: query })
    for (const k of KEYS) { const v = url.get(k); if (v) p.set(k, v) }
    get<SearchResult>(`/api/search?${p}`).then(setR)
  }, [qs])
  const set = (k: string, v: string) => { const n = new URLSearchParams(sp); if (v) n.set(k, v); else n.delete(k); setSp(n) }
  const submit = () => { const n = new URLSearchParams(sp); n.set('q', text); setSp(n) }
  const active = KEYS.some((k) => k !== 'mode' && f[k])
  return (
    <div className="flex flex-col gap-4">
      <form onSubmit={(e) => { e.preventDefault(); submit() }} className="relative">
        <SearchIcon size={16} className="absolute left-4 top-1/2 -translate-y-1/2 text-mut" /><input autoFocus className="input !h-11 !rounded-xl !pl-11 !text-head" placeholder="Search notes, artifacts, conversations and commits" value={text} onChange={(e) => setText(e.target.value)} />
      </form>
      {q && <div className="flex flex-wrap items-center gap-2">
        <select className="input !w-auto !px-3" value={f.thread} onChange={(e) => set('thread', e.target.value)}><option value="">All threads</option>{(today?.threads ?? []).map((t) => <option key={t.name}>{t.name}</option>)}</select>
        <select className="input !w-auto !px-3" value={f.kind} onChange={(e) => set('kind', e.target.value)}>{KIND.map(([v, l]) => <option key={v} value={v}>{l}</option>)}</select>
        <select className="input !w-auto !px-3" value={f.state} onChange={(e) => set('state', e.target.value)}>{STATE.map(([v, l]) => <option key={v} value={v}>{l}</option>)}</select>
        <label className="flex items-center gap-1.5 text-fine text-mut">From<input type="date" className="input !w-auto !px-3" value={f.from} onChange={(e) => set('from', e.target.value)} /></label>
        <label className="flex items-center gap-1.5 text-fine text-mut">to<input type="date" className="input !w-auto !px-3" value={f.to} onChange={(e) => set('to', e.target.value)} /></label>
        <label className="flex items-center gap-1.5 text-fine text-mut"><input type="checkbox" checked={f.mode === 'text'} onChange={(e) => set('mode', e.target.checked ? 'text' : '')} />Keywords only</label>
        {active && <button className="text-fine text-mut underline" onClick={() => { const n = new URLSearchParams(); if (q) n.set('q', q); setSp(n) }}>Clear filters</button>}
      </div>}
      {r && <div className="text-fine text-mut">{r.mode === 'hybrid' ? 'Meaning and keyword match' : 'Keyword match'}{r.note ? ` · ${r.note}` : ''}</div>}
      {r && r.items.length > 0 && <section className="nx-panel nx-in overflow-hidden"><div className="px-5 pb-2 pt-4 text-head font-semibold">Filed items</div>{r.items.map((i) => <Link key={i.id} to={`/thread/${encodeURIComponent(i.thread)}`} className="nx-row !block"><div className="flex items-center gap-2 text-fine text-mut"><span className="chip !h-[20px] !text-cap">{i.type}</span>{i.thread}<span className="ml-auto flex items-center gap-1.5"><span className="size-2 rounded-full" style={{ background: STATE_C[i.state] ?? '#52525b' }} />{i.state.replace('_', ' ')}</span></div><div className="text-body font-medium">{i.title}</div></Link>)}</section>}
      {r && <section className="nx-panel nx-in overflow-hidden" style={{ '--d': '60ms' }}><div className="px-5 pb-2 pt-4 text-head font-semibold">Passages <span className="text-fine font-normal text-mut">{r.results.length} best matches</span></div>
        <Paged resetKey={qs} items={r.results} size={10}>{(pageRows) => pageRows.map((x) => <Link key={x.chunk_id} to={`/source/${x.source_id}?c=${x.chunk_id}`} className="nx-row !block"><div className="flex items-center gap-2 text-fine text-mut"><span className="chip !h-[20px] !text-cap capitalize">{x.kind}</span>{x.thread && <span>{x.thread}</span>}<span className="ml-auto">{dayFmt(x.last_ts)}</span></div><div className="text-body font-medium">{x.title}</div><div className="mt-0.5 line-clamp-2 text-body text-soft [&_mark]:rounded [&_mark]:bg-open/30 [&_mark]:px-0.5 [&_mark]:text-ink" dangerouslySetInnerHTML={{ __html: x.snip }} />
          {(x.why.length > 0 || x.items.length > 0) && <div className="mt-1.5 flex flex-wrap items-center gap-1.5 text-cap text-mut">{x.why.map((w) => <span key={w} className="chip !h-[20px] !text-cap">{w}</span>)}{x.items.slice(0, 2).map((i) => <span key={i.id} className="flex items-center gap-1.5"><span className="size-1.5 rounded-full" style={{ background: i.dead ? '#fb7185' : STATE_C[i.state] ?? '#52525b' }} />{i.type}: {i.title.length > 60 ? i.title.slice(0, 60) + '…' : i.title}</span>)}</div>}
        </Link>)}</Paged>
        {r.results.length === 0 && <div className="px-5 pb-4 text-body text-mut">No match.</div>}</section>}
      {!q && <Items />}
    </div>
  )
}
