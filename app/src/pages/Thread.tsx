import { useCallback, useEffect, useState } from 'react'
import { Link, useParams, useSearchParams } from 'react-router-dom'
import { ArrowRight, Network, Plus } from 'lucide-react'
import { hueOf, useApi } from '@/lib/api'
import { useShell } from '@/components/Shell'
import { Made } from '@/components/Story'
import { ChapterList } from '@/components/Chapters'
import { Asks } from '@/components/Guide'
import Recap from '@/components/Recap'
import Parts from '@/components/Parts'
import Filed, { type Shelf } from '@/components/Filed'
import { STATE_HEX } from '@/lib/next'
import type { ThreadDetail } from '@/lib/types'
import '@/next.css'

type View = 'parts' | 'history' | 'filed'

export default function Thread() {
  const { name = '' } = useParams()
  const [sp] = useSearchParams()
  const focus = sp.get('item')
  const { data: d, reload } = useApi<ThreadDetail>(`/api/thread/page?name=${encodeURIComponent(name)}${focus ? `&item=${encodeURIComponent(focus)}` : ''}`)
  const { capture, reload: reloadShell, today } = useShell()
  const [view, setView] = useState<View>('parts')
  const [shelf, setShelf] = useState<Shelf>('steps')
  const [chapter, setChapter] = useState<number | null>(null)
  useEffect(() => { setView('parts'); setShelf('steps'); setChapter(null) }, [name])
  useEffect(() => { const h = () => reload(); window.addEventListener('tm:changed', h); return () => window.removeEventListener('tm:changed', h) }, [reload])
  const refresh = useCallback(() => { reload(); reloadShell() }, [reload, reloadShell])

  const target = d?.focus ?? null
  useEffect(() => {
    if (!target) return
    setView('filed')
    setShelf(target.tab)
    let tries = 0
    const t = setInterval(() => {
      const el = document.getElementById(`item-${target.id}`)
      if (el || ++tries > 40) { clearInterval(t); el?.scrollIntoView({ block: 'center', behavior: 'smooth' }) }
    }, 100)
    return () => clearInterval(t)
  }, [target])

  if (!d?.thread) return <div className="p-8 text-mut">Loading</div>
  const th = d.thread
  const hue = hueOf(th.name, today?.threads)
  const color = hue === '#71717a' ? STATE_HEX[th.state] ?? '#8b8b95' : hue
  const asks = [
    { key: 'parts', label: 'What is each part for?', active: view === 'parts', on: () => setView('parts') },
    { key: 'history', label: 'How did it get here?', active: view === 'history', on: () => setView('history') },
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

        <Recap d={d} color={color} done={refresh} onChapter={(k) => { setView('history'); setChapter(k); setTimeout(() => document.getElementById(`chapter-${k}`)?.scrollIntoView({ behavior: 'smooth', block: 'center' }), 80) }} />

        <div className="nx-in flex flex-col gap-4" id="filed" style={{ '--d': '80ms' } as React.CSSProperties}>
          <Asks asks={asks} />
          {view === 'parts' && <Parts d={d} color={color} />}
          {view === 'history' && (
            <div className="flex flex-col gap-4">
              <ChapterList d={d} color={color} focus={chapter} />
              <Made d={d} />
              <Link to={`/thread/${encodeURIComponent(th.name)}/decisions`} className="flex items-center gap-2 self-start text-body text-soft hover:text-ink">Every decision, with what replaced what<ArrowRight size={13} /></Link>
              <Link to={`/thread/${encodeURIComponent(th.name)}/map`} className="flex items-center gap-2 self-start text-body text-soft hover:text-ink"><Network size={15} style={{ color }} />Map of how its notes, items and other projects connect<ArrowRight size={13} /></Link>
            </div>
          )}
          {view === 'filed' && <Filed d={d} shelf={shelf} setShelf={setShelf} focus={target} color={color} done={refresh} />}
        </div>
      </div>
    </div>
  )
}
