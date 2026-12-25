import { ListPaged } from '@/components/Paged'
import { dayFmt } from '@/lib/api'
import type { ChangeRow, ThreadDetail } from '@/lib/types'

const monthOf = (day: string) => new Date(day + 'T12:00:00').toLocaleDateString('en-GB', { month: 'long', year: 'numeric' })

export function ChangeLine({ x }: { x: ChangeRow }) {
  const text = <><span className="w-[58px] shrink-0 text-fine text-mut">{dayFmt(x.day)}</span><span className="min-w-0 flex-1">{x.line}</span></>
  const look = 'flex items-baseline gap-3 py-2 text-[15px] leading-snug'
  return x.url ? <a href={x.url} target="_blank" rel="noreferrer" className={`${look} hover:text-[#b7adff]`}>{text}</a> : <div className={look}>{text}</div>
}

export default function Finished({ d }: { d: ThreadDetail }) {
  return (
    <section className="nx-panel nx-in px-6 pb-2 pt-5">
      <h3 className="flex items-baseline gap-2.5 text-head font-semibold">Every finished change<span className="text-fine font-normal text-mut">newest first, back to the start</span></h3>
      <div className="-mx-1">
        <ListPaged<ChangeRow> name={d.thread?.name ?? ''} list="changes" size={40} stamp={d}>{(rows) => (
          <div className="flex flex-col px-1">
            {rows.map((x, i) => (
              <div key={`${x.day}-${i}`}>
                {(i === 0 || monthOf(rows[i - 1].day) !== monthOf(x.day)) && <h4 className="pb-1 pt-5 text-fine font-semibold text-soft">{monthOf(x.day)}</h4>}
                <ChangeLine x={x} />
              </div>
            ))}
          </div>
        )}</ListPaged>
      </div>
    </section>
  )
}
