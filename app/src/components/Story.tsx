import { useEffect, useLayoutEffect, useRef, useState } from 'react'
import { Link } from 'react-router-dom'
import { dayFmt, useApi } from '@/lib/api'
import ItemActions from '@/components/ItemActions'
import { ListPaged, Pager, useList } from '@/components/Paged'
import type { ClaimEdge, FileFocus, MadeRow, SettledRow, SourceRaw, ThreadDetail } from '@/lib/types'

export const you = (t?: string) => !t ? '' : t
  .replace(/\bthe owner's\b/g, 'your').replace(/\bOwner's\b/g, 'Your').replace(/\bowner's\b/g, 'your')
  .replace(/\bThe owner\b/g, 'You').replace(/\bthe owner\b/g, 'you').replace(/\bOwner\b/g, 'You').replace(/\bowner\b/g, 'you')
  .replace(/\bYou (wants|needs|judges|counts|treats|thinks|prefers|likes)\b/g, (_, v) => 'You ' + v.slice(0, -1))
  .replace(/\bYou does\b/g, 'You do')
  .replace(/\ban you\b/g, 'your').replace(/\bAn you\b/g, 'Your')
  .replace(/\b([Yy]ou) (wants|needs|judges|counts|treats|thinks|prefers|likes|asks|says|uses|approves|merges|decides|reviews|accepts|checks|sees|gets|keeps|owns|runs|reads|confirms|rejects|picks|chooses|plays|types|writes|works|starts|builds|has)\b/g, (_, y: string, v: string) => `${y} ${v === 'has' ? 'have' : v.slice(0, -1)}`)
const wclip = (s: string, n: number) => s.length <= n ? s : s.slice(0, s.lastIndexOf(' ', n)).replace(/[,;:]$/, '') + '…'

export function AlsoConsidered({ also }: { also: ClaimEdge[] }) {
  return (
    <span className="block text-fine leading-snug text-mut">Also considered {also.map((a, i) => <span key={a.id}>{i > 0 && ', '}{a.title}{a.reason || a.body ? ` (${a.reason || a.body})` : ''}</span>)}</span>
  )
}

export function useWidth<T extends HTMLElement>() {
  const ref = useRef<T>(null)
  const [w, setW] = useState(0)
  useLayoutEffect(() => {
    if (!ref.current) return
    const ro = new ResizeObserver(([e]) => setW(e.contentRect.width))
    ro.observe(ref.current)
    return () => ro.disconnect()
  }, [])
  return [ref, w] as const
}

export function Thumb({ id, title, sub, href, about }: { id: number; title: string; sub?: string; href?: string; about?: string }) {
  const { data } = useApi<SourceRaw>(`/api/source_raw?id=${id}`)
  const [ref, w] = useWidth<HTMLDivElement>()
  const body = (
    <>
      <div ref={ref} className="relative overflow-hidden rounded-xl border border-line bg-panel transition group-hover:border-white/20" style={{ aspectRatio: '16 / 10' }}>
        {data?.text && w > 0 && <iframe title={title} srcDoc={data.text} sandbox="allow-scripts" tabIndex={-1} className="pointer-events-none absolute left-0 top-0 origin-top-left border-0" style={{ width: 1280, height: 800, transform: `scale(${w / 1280})`, colorScheme: 'dark' }} />}
      </div>
      <div className="text-fine text-mut"><span className="font-medium text-ink">{title}</span>{sub ? `, ${sub}` : ''}{about ? <div className="mt-1 line-clamp-2 text-fine">{about}</div> : null}</div>
    </>
  )
  const cls = 'group flex min-w-0 flex-col gap-2'
  return href ? <a href={href} target="_blank" rel="noreferrer" className={cls}>{body}</a> : <Link to={`/source/${id}`} className={cls}>{body}</Link>
}

export function Settled({ name, stamp, done, focus }: { name: string; stamp: unknown; done: () => void; focus: FileFocus | null }) {
  const size = 12
  const start = focus?.list === 'settled' ? Math.floor(focus.at / size) : 0
  const [page, setPage] = useState(start)
  useEffect(() => setPage(start), [name, start])
  const data = useList<SettledRow>(name, 'settled', page * size, size, stamp)
  if (!data?.total) return null
  return (
    <section className="nx-panel nx-in mt-5 p-5" id="decisions">
      <h3 className="mb-3 flex items-baseline gap-2.5 text-head font-semibold">What you settled<span className="text-fine font-normal text-mut">{data.total} decisions, {data.ok ?? 0} confirmed</span></h3>
      <div className="grid grid-cols-[repeat(auto-fill,minmax(270px,1fr))] gap-3">
        {data.rows.map((x, i) => {
          const lit = !!x.item && x.item.id === focus?.id
          return (
          <div key={x.item?.id ?? `${page}-${i}`} id={x.item ? `item-${x.item.id}` : undefined} className="flex flex-col gap-2 rounded-2xl border bg-white/[.035] p-3.5" style={lit ? { borderColor: '#34d399', boxShadow: 'inset 0 0 0 1.5px #34d399', background: 'rgba(52,211,153,.07)' } : { borderColor: x.ok ? '#34d39944' : 'transparent' }}>
            <div className="text-body font-semibold leading-snug" style={{ textWrap: 'balance' }}>{x.item ? x.text : you(x.text)}</div>
            {x.item?.also?.length ? <AlsoConsidered also={x.item.also} /> : null}
            {x.quote && <div className="border-l-2 border-line pl-2.5 text-fine italic text-mut [overflow-wrap:anywhere]">{x.answer ? x.quote : `“${wclip(x.quote, 150)}”`}</div>}
            <div className="mt-auto flex flex-wrap items-center gap-2 text-cap text-mut">
              <span className="rounded-md px-1.5 py-px font-semibold" style={x.you ? { background: '#34d39922', color: '#34d399' } : { background: '#60a5fa22', color: '#60a5fa' }}>{x.answer ? (x.you ? 'You answered' : 'Claude answered') : x.you ? 'You said' : 'Claude'}</span>
              {x.ok && <span className="text-accent">✓ confirmed</span>}<span>{dayFmt(x.day)}</span>
              {x.item && <span className="ml-auto"><ItemActions i={x.item} done={done} /></span>}
            </div>
          </div>)
        })}
      </div>
      {data.total > size && <div className="-mx-5 -mb-2.5 mt-1"><Pager from={page * size} shown={data.rows.length} total={data.total} at={page} pages={Math.ceil(data.total / size)} go={setPage} /></div>}
    </section>
  )
}

export function Made({ d }: { d: ThreadDetail }) {
  const total = d.counts.made
  if (!total) return null
  return (
    <section className="nx-panel nx-in mt-5 p-5">
      <h3 className="mb-3 flex items-baseline gap-2.5 text-head font-semibold">Made<span className="text-fine font-normal text-mut">{total}</span></h3>
      <div className="-mx-5 -mb-2.5">
        <ListPaged<MadeRow> name={d.thread?.name ?? ''} list="made" size={12} stamp={d}>{(made) => (
          <div className="grid grid-cols-[repeat(auto-fill,minmax(220px,1fr))] gap-3.5 px-5">
            {made.map((m) => m.kind === 'artifact' && m.n > 1 ? <Thumb key={m.id} id={m.id} title={m.title} sub={dayFmt(m.day)} />
              : <Link key={m.id} to={`/source/${m.id}`} className="flex min-w-0 flex-col gap-2"><div className="grid place-items-center rounded-xl border border-line bg-panel text-body text-mut" style={{ aspectRatio: '16 / 10' }}>{m.kind === 'commit' ? 'Commits' : 'No preview'}</div><div className="text-fine text-mut"><span className="font-medium text-ink">{m.title}</span>, {dayFmt(m.day)}</div></Link>)}
          </div>
        )}</ListPaged>
      </div>
    </section>
  )
}
