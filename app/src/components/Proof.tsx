import { Check as Tick, CheckCheck, Circle, CircleDashed, CircleDot, CircleDotDashed, Eye, MessageSquareQuote, Minus, X, type LucideIcon } from 'lucide-react'
import { dayFmt } from '@/lib/api'
import { stepLook } from '@/lib/next'
import More from '@/components/More'
import type { Check, Item, StepLabel } from '@/lib/types'

const MARK: Record<StepLabel, LucideIcon> = { proven: CheckCheck, confirmed: Tick, quoted: MessageSquareQuote, said: CircleDotDashed, eyes: Eye, doing: CircleDot, open: Circle, suggested: CircleDashed, closed: Minus }
const CHECK: Record<Check['state'], [LucideIcon, string]> = { passed: [Tick, '#34d399'], failed: [X, '#fb7185'], eyes: [Eye, '#fbbf24'], unrun: [Minus, '#8b8b95'], unsaved: [Minus, '#8b8b95'] }

export function StepMark({ i }: { i: Item }) {
  const look = stepLook(i)
  const Icon = MARK[i.label ?? 'open']
  return <span className="mt-0.5 grid size-5 place-items-center" title={look.hint}><Icon size={17} color={look.color} /></span>
}

export function StepChip({ i }: { i: Item }) {
  const look = stepLook(i)
  if (!i.label || i.label === 'open') return null
  return <span title={look.hint} className="nx-chip ml-2 align-middle" style={{ background: look.color + '22', color: look.color }}>{look.label}</span>
}

const said = (k: Check) => {
  const day = dayFmt(k.checked_at ?? '')
  if (k.state === 'eyes') return k.place ?? ''
  if (k.state === 'unrun') return 'Not run yet'
  if (k.state === 'unsaved') return 'Ran with unsaved changes, so it does not count'
  if (k.state === 'failed') return `Failed on ${day}`
  if (k.owner) return `You: ${k.output ?? ''}`
  return `${k.failed_before ? 'Failed before, passes now, ' : 'Never seen failing, passed '}${day}${k.kind === 'merge' && k.sha ? ` for ${k.sha.slice(0, 7)}` : ''}`
}

export function ProofLines({ checks }: { checks?: Check[] }) {
  if (!checks?.length) return null
  const failed = checks.some((k) => k.state === 'failed')
  return (
    <More label={failed ? 'Check failed' : `${checks.length} check${checks.length === 1 ? '' : 's'}`} className={`mr-3 mt-1 text-fine ${failed ? 'text-dropped' : 'text-mut'}`}>
      <span className="mt-2 flex flex-col gap-2.5">
        {checks.map((k) => {
          const [Icon, color] = CHECK[k.state]
          return (
            <span key={k.id} className="flex items-start gap-2.5">
              <span className="grid size-[18px] shrink-0 place-items-center rounded-full" style={{ background: color + '24', color }}><Icon size={11} strokeWidth={3} /></span>
              <span className="flex min-w-0 flex-col gap-1">
                <span className="text-body text-ink">{k.claim}</span>
                <span title={[k.command, k.output].filter(Boolean).join('\n\n')}>{said(k)}</span>
                {k.pictured ? <img src={`/api/proof/picture?id=${k.proof_id}`} alt={k.claim} className="max-h-[220px] max-w-[360px] rounded-lg" /> : null}
              </span>
            </span>
          )
        })}
      </span>
    </More>
  )
}
