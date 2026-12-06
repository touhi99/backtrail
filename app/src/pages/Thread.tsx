import { useCallback, useEffect, useMemo, useState } from 'react'
import { Link, useParams, useSearchParams } from 'react-router-dom'
import { ArrowRight, GitMerge, Network, Plus } from 'lucide-react'
import { dayFmt, hueOf, useApi } from '@/lib/api'
import { useShell } from '@/components/Shell'
import { buildStory, JourneyRail, Made } from '@/components/Story'
import { Asks } from '@/components/Guide'
import Recap from '@/components/Recap'
import Parts from '@/components/Parts'
import Rules from '@/components/Rules'
import Filed, { type Shelf } from '@/components/Filed'
import { STATE_HEX } from '@/lib/next'
import type { ThreadDetail } from '@/lib/types'
import '@/next.css'

type View = 'parts' | 'rules' | 'history' | 'filed'

export default function Thread() {
  const { name = '' } = useParams()
  const { data: d, reload } = useApi<ThreadDetail>(`/api/thread?name=${encodeURIComponent(name)}`)
  const { capture, reload: reloadShell, today } = useShell()
  const [sp] = useSearchParams()
  const focus = sp.get('item')
  const [view, setView] = useState<View>('parts')
  const [shelf, setShelf] = useState<Shelf>('steps')
  useEffect(() => { setView('parts'); setShelf('steps') }, [name])
  useEffect(() => { const h = () => reload(); window.addEventListener('tm:changed', h); return () => window.removeEventListener('tm:changed', h) }, [reload])
  const story = useMemo(() => (d?.thread ? buildStory(d) : null), [d])
  const refresh = useCallback(() => { reload(); reloadShell() }, [reload, reloadShell])

  useEffect(() => {
    if (!focus || !d) return
    const it = d.items.find((i) => i.id === focus)
    if (!it) return
    setView('filed')
    setShelf(['proposed', 'rejected', 'parked'].includes(it.state) ? 'suggestions' : it.type === 'decision' ? 'decisions' : 'steps')
    setTimeout(() => document.getElementById(`item-${focus}`)?.scrollIntoView({ block: 'center', behavior: 'smooth' }), 200)
  }, [focus, d])

  if (!d?.thread || !story) return <div className="p-8 text-mut">Loading</div>
  const th = d.thread
  const hue = hueOf(th.name, today?.threads)
  const color = hue === '#71717a' ? STATE_HEX[th.state] ?? '#8b8b95' : hue
  const prs = d.prs ?? []
  const merged = prs.filter((p) => p.state === 'MERGED')
  const asks = [
    { key: 'parts', label: 'What is each part for?', active: view === 'parts', on: () => setView('parts') },
    { key: 'rules', label: 'Which rules hold?', active: view === 'rules', on: () => setView('rules') },
    { key: 'history', label: 'What happened, when?', active: view === 'history', on: () => setView('history') },
    { key: 'filed', label: 'Everything filed', active: view === 'filed', on: () => setView('filed') },
  ]

  return (
    <div className="nx-page">
      <div className="relative mx-auto flex max-w-[1120px] flex-col gap-6">
        <header className="nx-in flex flex-wrap items-center gap-3.5">
          <span className="nx-glyph size-10 text-head font-semibold" style={{ background: color + '1a', color, boxShadow: `inset 0 0 0 1px ${color}33` }}>{th.name[0]}</span>
          <div className="min-w-0 flex-1 max-sm:basis-[calc(100%-60px)]">
            <h1 className="nx-title truncate">{th.name}</h1>
            <p className="truncate text-body text-mut">
              {th.parent && <>Part of <Link className="text-soft hover:text-ink" to={`/thread/${encodeURIComponent(th.parent)}`}>{th.parent}</Link>{th.summary ? '. ' : ''}</>}
              {th.summary}
            </p>
          </div>
          {d.children.map((k) => (
            <Link key={k.name} to={`/thread/${encodeURIComponent(k.name)}`} className="btn ghost">
              <span className="size-2 rounded-full" style={{ background: hueOf(k.name, today?.threads) }} />{k.name}
            </Link>
          ))}
          <button className="btn primary" onClick={() => capture(th.name)}><Plus size={14} />Add</button>
        </header>

        <Recap d={d} color={color} done={refresh} onSuggestions={() => { setView('filed'); setShelf('suggestions'); setTimeout(() => document.getElementById('filed')?.scrollIntoView({ behavior: 'smooth', block: 'start' }), 80) }} />

        <div className="nx-in flex flex-col gap-4" id="filed" style={{ '--d': '80ms' } as React.CSSProperties}>
          <Asks asks={asks} />
          {view === 'parts' && <Parts d={d} color={color} />}
          {view === 'rules' && <Rules d={d} story={story} color={color} />}
          {view === 'history' && (
            <div className="flex flex-col gap-4">
              {merged.length > 0 && (
                <a href={merged[0].url} target="_blank" rel="noreferrer" className="flex items-center gap-2.5 self-start text-body text-soft hover:text-ink">
                  <GitMerge size={15} className="text-built" />{prs.length} pull requests, {merged.length} merged. Latest: {merged[0].title || `#${merged[0].number}`}{merged[0].merged_on ? `, ${dayFmt(merged[0].merged_on)}` : ''}
                </a>
              )}
              <Link to={`/thread/${encodeURIComponent(th.name)}/map`} className="flex items-center gap-2 self-start text-body text-soft hover:text-ink"><Network size={15} style={{ color }} />Map of how its notes, items and other projects connect<ArrowRight size={13} /></Link>
              <JourneyRail s={story} color={color} />
              <Made s={story} />
            </div>
          )}
          {view === 'filed' && <Filed d={d} story={story} shelf={shelf} setShelf={setShelf} focus={focus} color={color} done={refresh} />}
        </div>
      </div>
    </div>
  )
}
