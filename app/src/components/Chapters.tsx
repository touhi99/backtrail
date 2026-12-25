import { FileText, GitMerge } from 'lucide-react'
import { dayFmt } from '@/lib/api'
import { you } from '@/components/Story'
import type { Item, ThreadDetail } from '@/lib/types'

export const range = (a: string, b: string) => {
  if (a === b) return dayFmt(a)
  const [da, db] = [new Date(a + 'T12:00:00'), new Date(b + 'T12:00:00')]
  return da.getMonth() === db.getMonth() ? `${da.getDate()}–${dayFmt(b)}` : `${dayFmt(a)} – ${dayFmt(b)}`
}

const dateOf = (i: Item) => (i.source_ts ?? i.created ?? '').slice(0, 10)

export function ChapterList({ d, color, focus, onAll }: { d: ThreadDetail; color: string; focus: number | null; onAll: () => void }) {
  const chs = d.recap?.recap?.chapters ?? []
  if (!chs.length) return <p className="text-body text-mut">The story comes from the recap. Write one above to see the chapters.</p>
  return (
    <ol className="flex flex-col">
      {chs.map((c, k) => {
        const g = d.chapters[k]
        const turn = c.turn ? d.refs[c.turn] : undefined
        return (
          <li key={c.from} id={`chapter-${k}`} className="relative grid grid-cols-[40px_minmax(0,1fr)] gap-x-4 pb-8 last:pb-2">
            {k < chs.length - 1 && <span className="absolute bottom-0 left-[19px] top-9 w-px" style={{ background: color + '40' }} />}
            <span className="flex size-10 items-center justify-center rounded-full text-[15px] font-bold text-[#0b0b12]" style={{ background: color, boxShadow: focus === k ? `0 0 0 4px ${color}40, 0 0 20px ${color}` : undefined }}>{k + 1}</span>
            <div className="flex min-w-0 flex-col gap-3 pt-1">
              <div>
                <div className="text-fine text-mut">{range(c.from, c.to)}{k === chs.length - 1 ? ', now' : ''}</div>
                <h3 className="mt-0.5 text-[19px] font-semibold leading-snug">{c.title}</h3>
                {c.result && <p className="mt-1 text-[15px] text-soft">{you(c.result)}</p>}
              </div>
              {turn && (
                <div className="rounded-xl border border-line bg-white/[.03] px-4 py-3">
                  <div className="flex items-center gap-2 text-cap font-medium text-mut"><span className="size-[7px] rotate-45 bg-[#d9d4ff]/80" />The decision that set its direction, {dayFmt(dateOf(turn))}</div>
                  <div className="mt-1 text-body font-medium">{you(turn.title)}</div>
                  {turn.quote && <div className="mt-1 border-l-2 border-line2 pl-2.5 text-fine italic text-mut">“{turn.quote.length > 180 ? turn.quote.slice(0, 180) + '…' : turn.quote}”</div>}
                </div>
              )}
              <div className="grid grid-cols-2 gap-x-8 gap-y-3 max-md:grid-cols-1">
                {g && g.built.n > 0 && <Group label="Built" items={g.built.top.map((i) => you(i.title))} more={g.built.n - 6} dot={color} />}
                {g && g.decided.n > 0 && <Group label="Decided" items={g.decided.top.map((i) => you(i.title))} more={g.decided.n - 6} diamond />}
              </div>
              {g && (g.prs.length > 0 || g.arts.length > 0) && (
                <div className="flex flex-wrap gap-1.5">
                  {g.prs.map((p) => <a key={p.url} href={p.url} target="_blank" rel="noreferrer" className="inline-flex max-w-[320px] items-center gap-1.5 rounded-full bg-white/[.05] px-2.5 py-1 text-cap text-soft hover:text-ink"><GitMerge size={12} className="shrink-0 text-built" /><span className="truncate">{p.title || `#${p.number}`}</span></a>)}
                  {g.arts.map((a) => <a key={a.id} href={a.url} target="_blank" rel="noreferrer" className="inline-flex max-w-[320px] items-center gap-1.5 rounded-full bg-white/[.05] px-2.5 py-1 text-cap text-soft hover:text-ink"><FileText size={12} className="shrink-0 text-accent" /><span className="truncate">{a.title}</span></a>)}
                  {g.merged > g.prs.length && <button type="button" onClick={onAll} className="px-1.5 py-1 text-cap text-mut hover:text-ink">and {g.merged - g.prs.length} more finished</button>}
                </div>
              )}
            </div>
          </li>
        )
      })}
    </ol>
  )
}

function Group({ label, items, more, dot, diamond }: { label: string; items: string[]; more: number; dot?: string; diamond?: boolean }) {
  return (
    <div className="flex flex-col gap-1.5">
      <div className="text-cap font-medium text-mut">{label}</div>
      {items.map((t, k) => (
        <div key={k} className="flex items-baseline gap-2.5 text-body text-soft">
          {diamond ? <span className="size-[6px] shrink-0 -translate-y-px rotate-45 bg-[#d9d4ff]/70" /> : <span className="size-[7px] shrink-0 rounded-full" style={{ background: dot }} />}
          <span className="line-clamp-2">{t}</span>
        </div>
      ))}
      {more > 0 && <div className="text-cap text-mut">and {more} more</div>}
    </div>
  )
}
