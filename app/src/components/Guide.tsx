import type { ReactNode } from 'react'
import { ArrowRight } from 'lucide-react'

export type Ask = { key: string; label: ReactNode; on: () => void; active?: boolean }

export function Asks({ asks }: { asks: Ask[] }) {
  return (
    <div className="flex flex-wrap gap-2" role="group" aria-label="Next questions">
      {asks.map((a) => (
        <button key={a.key} type="button" className={`bt-ask${a.active ? ' on' : ''}`} aria-pressed={!!a.active} onClick={a.on}>{a.label}<ArrowRight size={14} className="opacity-70" /></button>
      ))}
    </div>
  )
}

export default function Guide({ head, sub, asks, compact }: { head: ReactNode; sub?: ReactNode; asks: Ask[]; compact?: boolean }) {
  return (
    <div className="flex flex-col gap-2.5">
      <h2 className={`max-w-[900px] font-[family-name:var(--font-display)] font-bold leading-tight tracking-[-.02em] ${compact ? 'text-[19px]' : 'text-[24px] max-[700px]:text-[20px]'}`}>{head}</h2>
      {sub && <p className="max-w-[760px] text-body leading-relaxed text-soft">{sub}</p>}
      <Asks asks={asks} />
    </div>
  )
}
