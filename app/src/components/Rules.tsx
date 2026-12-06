import { Link } from 'react-router-dom'
import { ArrowRight, RotateCcw } from 'lucide-react'
import { dayFmt } from '@/lib/api'
import type { Story } from '@/components/Story'
import type { ThreadDetail } from '@/lib/types'

export default function Rules({ d, story, color }: { d: ThreadDetail; story: Story; color: string }) {
  const byId = new Map(d.items.map((i) => [i.id, i]))
  const rules = (d.recap?.recap?.rules ?? []).map((r) => ({ ...r, i: byId.get(r.id) })).filter((r) => r.i)
  const fallback = rules.length ? [] : d.decided.slice(0, 5)
  const turns = story.turns.slice(-4).reverse()
  const name = d.thread?.name ?? ''
  return (
    <section className="nx-in flex flex-col gap-6">
      <div className="grid grid-cols-[repeat(auto-fill,minmax(300px,1fr))] gap-3.5">
        {rules.map(({ id, why, i }) => (
          <Link key={id} to={i!.source_id ? `/source/${i!.source_id}${i!.chunk_id ? `?c=${i!.chunk_id}` : ''}` : `?item=${id}`}
            className="group flex flex-col gap-2.5 rounded-2xl border border-line bg-white/[.03] p-5 transition hover:-translate-y-px hover:border-line2">
            <span className="h-1 w-8 rounded-full" style={{ background: color, boxShadow: `0 0 12px ${color}` }} />
            <div className="text-[15.5px] font-semibold leading-snug" style={{ textWrap: 'balance' }}>{i!.title}</div>
            {why && <p className="text-body leading-snug text-soft">{why}</p>}
            {i!.quote && <p className="border-l-2 border-line2 pl-3 text-fine italic text-mut [overflow-wrap:anywhere]">“{i!.quote.length > 140 ? i!.quote.slice(0, 140) + '…' : i!.quote}”</p>}
            <span className="mt-auto pt-1 text-cap text-mut">Decided {dayFmt(i!.source_ts ?? i!.created)}</span>
          </Link>
        ))}
        {fallback.map((x) => (
          <Link key={x.id} to={x.source_id ? `/source/${x.source_id}` : '#'} className="flex flex-col gap-2 rounded-2xl border border-line bg-white/[.03] p-5 hover:border-line2">
            <div className="text-[15.5px] font-semibold leading-snug">{x.title}</div>
            <span className="mt-auto text-cap text-mut">Decided {dayFmt(x.day)}</span>
          </Link>
        ))}
      </div>
      {turns.length > 0 && (
        <div>
          <h3 className="mb-3 text-head font-semibold">Where you changed course</h3>
          <div className="grid grid-cols-2 gap-3 max-[860px]:grid-cols-1">
            {turns.map((t, k) => (
              <div key={k} className="grid grid-cols-[28px_minmax(0,1fr)] gap-3 rounded-xl bg-white/[.03] p-3.5">
                <span className="grid size-7 place-items-center rounded-lg bg-open/15 text-open"><RotateCcw size={14} /></span>
                <div><div className="text-body text-mut line-through decoration-dropped/60">{t.t}</div><div className="mt-0.5 text-body">{t.n}</div><div className="mt-1 text-cap text-mut">{dayFmt(t.d)}</div></div>
              </div>
            ))}
          </div>
        </div>
      )}
      <Link to={`/thread/${encodeURIComponent(name)}/decisions`} className="inline-flex items-center gap-1.5 self-start text-fine font-medium text-accent hover:underline">Every decision, with what replaced what<ArrowRight size={13} /></Link>
    </section>
  )
}
