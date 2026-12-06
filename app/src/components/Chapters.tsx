import { useMemo } from 'react'
import { FileText, GitMerge } from 'lucide-react'
import { dayFmt } from '@/lib/api'
import { useWidth, you } from '@/components/Story'
import type { Chapter, Item, ThreadDetail } from '@/lib/types'

const DAY = 864e5
const ms = (d: string) => Date.parse(d.slice(0, 10) + 'T12:00:00')
const todayIso = () => new Date().toISOString().slice(0, 10)
const span = (a: string, b: string) => (ms(b) - ms(a)) / DAY

export const range = (a: string, b: string) => {
  if (a === b) return dayFmt(a)
  const [da, db] = [new Date(a + 'T12:00:00'), new Date(b + 'T12:00:00')]
  return da.getMonth() === db.getMonth() ? `${da.getDate()}–${dayFmt(b)}` : `${dayFmt(a)} – ${dayFmt(b)}`
}

const quietText = (n: number) => (n < 60 ? `Quiet for ${n} days` : n < 365 ? `Quiet for ${Math.round(n / 30)} months` : n < 730 ? 'Quiet for over a year' : `Quiet for ${Math.floor(n / 365)} years`)

export function axis(days: string[], first: string, end: string) {
  const pts = [...new Set([first, end, ...days.filter((d) => d > first && d < end)])].sort()
  const segs = pts.slice(1).map((b, k) => ({ a: pts[k], b, n: span(pts[k], b) }))
  const big = segs.filter((s) => s.n > 30)
  const active = Math.max(7, segs.filter((s) => s.n <= 30).reduce((t, s) => t + s.n, 0))
  const weight = (s: { n: number }) => (s.n > 30 ? Math.min(s.n, (0.18 * active) / big.length) : s.n)
  const total = Math.max(1, segs.reduce((t, s) => t + weight(s), 0))
  const frac = (d: string) => {
    if (d <= first) return 0
    let acc = 0
    for (const s of segs) {
      if (d <= s.b) return (acc + (s.n ? weight(s) * (span(s.a, d) / s.n) : 0)) / total
      acc += weight(s)
    }
    return 1
  }
  return { frac, gaps: big }
}

const dateOf = (i: Item) => (i.source_ts ?? i.created ?? '').slice(0, 10)

export function chapterOf(chs: Chapter[], d: string) {
  if (!chs.length || !d) return -1
  const k = chs.findIndex((c) => d >= c.from && d <= c.to)
  if (k >= 0) return k
  const before = chs.map((c, j) => (c.from <= d ? j : -1)).filter((j) => j >= 0)
  return before.length ? before[before.length - 1] : 0
}

export function StoryStrip({ d, color, onPick }: { d: ThreadDetail; color: string; onPick: (k: number) => void }) {
  const [ref, w] = useWidth<HTMLDivElement>()
  const chs = useMemo(() => d.recap?.recap?.chapters ?? [], [d])
  const last = d.recap?.last || ''
  const marks = useMemo(() => {
    const sessions = d.sources.filter((s) => s.kind === 'session' && s.first_ts > '2000').map((s) => s.first_ts.slice(0, 10))
    const decided = d.items.filter((i) => i.type === 'decision' && i.state === 'settled').map(dateOf).filter((x) => x > '2000')
    return { sessions, decided }
  }, [d])
  const first = d.recap?.first || [...marks.sessions].sort()[0] || last
  const end = [todayIso(), last].sort()[1]
  if (!first || w === 0) return <div ref={ref} className="h-[90px]" />
  const days = [...marks.sessions, ...marks.decided, ...chs.flatMap((c) => [c.from, c.to]), last]
  const { frac, gaps } = axis(days, first, end)
  const phone = w < 640
  const L = 6, R = 6, x = (s: string) => L + frac(s) * (w - L - R)
  const per: Record<string, number> = {}
  marks.sessions.forEach((s) => { if (s >= first) per[s] = (per[s] ?? 0) + 1 })
  const mx = Math.max(1, ...Object.values(per))
  const AX = 48, SY = 66
  const quiet = Math.round(span(last, end)), qx = x(last)
  const bar = Math.max(2, Math.min(6, (w - L - R) / Math.max(1, Object.keys(per).length * 2.2)))
  const badges: number[] = []
  chs.forEach((c, k) => {
    const mid = (x(c.from) + x(c.to)) / 2
    badges.push(Math.min(w - 10, Math.max(k ? badges[k - 1] + 20 : 10, mid)))
  })
  const n = chs.length, gap = 12, cw = n ? (w - gap * (n - 1)) / n : 0
  const H = phone || !n ? SY + 22 : SY + 40
  return (
    <div ref={ref}>
      <div className="relative" style={{ height: H }}>
        <svg width={w} height={H} className="absolute inset-0 overflow-visible">
          <defs>
            <pattern id="quiet" width="6" height="6" patternUnits="userSpaceOnUse" patternTransform="rotate(45)"><line x1="0" y1="0" x2="0" y2="6" stroke="#ffffff14" strokeWidth="2" /></pattern>
          </defs>
          {gaps.filter((g) => g.b !== end).map((g) => <rect key={g.a} x={x(g.a) + 4} y={6} width={Math.max(0, x(g.b) - x(g.a) - 8)} height={AX - 6} fill="url(#quiet)" rx={4} />)}
          {quiet >= 3 && <rect x={qx + 4} y={6} width={Math.max(0, w - R - qx - 4)} height={AX - 6} fill="url(#quiet)" rx={4} />}
          <line x1={L} x2={w - R} y1={AX} y2={AX} stroke="#ffffff1c" />
          {gaps.map((g) => { const m = (x(g.a) + x(g.b)) / 2; return <g key={'b' + g.a} stroke="#ffffff55" strokeWidth={1.5}><line x1={m - 5} y1={AX + 5} x2={m - 1} y2={AX - 5} /><line x1={m + 1} y1={AX + 5} x2={m + 5} y2={AX - 5} /></g> })}
          {chs.map((c, k) => (
            <rect key={c.from} x={x(c.from) - 2} y={AX - 34} width={Math.max(4, x(c.to) - x(c.from) + 4)} height={34} rx={6} fill={color} fillOpacity={k === n - 1 ? 0.1 : 0.05} />
          ))}
          {Object.entries(per).map(([s, v]) => <rect key={s} x={x(s) - bar / 2} y={AX - 4 - (v / mx) * 24} width={bar} height={4 + (v / mx) * 24} rx={1.5} fill={color} fillOpacity={0.75} style={{ filter: `drop-shadow(0 0 4px ${color}66)` }} />)}
          {marks.decided.filter((s) => s >= first).map((s, k) => <rect key={k} x={x(s) - 3} y={4} width={6} height={6} transform={`rotate(45 ${x(s)} 7)`} fill="#d9d4ff" fillOpacity={0.75} />)}
          <circle cx={qx} cy={AX} r={4.5} fill={color} style={{ filter: `drop-shadow(0 0 6px ${color})` }} />
          {chs.map((c, k) => (
            <g key={'s' + c.from}>
              <line x1={x(c.from)} x2={Math.max(x(c.from) + 2, x(c.to))} y1={SY} y2={SY} stroke={color} strokeOpacity={k === n - 1 ? 1 : 0.55} strokeWidth={4} strokeLinecap="round" />
              {!phone && n > 0 && <path d={`M${badges[k]} ${SY + 9} C ${badges[k]} ${SY + 26}, ${k * (cw + gap) + cw / 2} ${SY + 20}, ${k * (cw + gap) + cw / 2} ${H}`} fill="none" stroke={color} strokeOpacity={0.35} />}
            </g>
          ))}
        </svg>
        {chs.map((c, k) => (
          <button key={'n' + c.from} type="button" onClick={() => onPick(k)} title={c.title} className="absolute flex size-[18px] -translate-x-1/2 -translate-y-1/2 items-center justify-center rounded-full text-[10.5px] font-bold text-[#0b0b12]" style={{ left: badges[k], top: SY, background: color, opacity: k === n - 1 ? 1 : 0.8 }}>{k + 1}</button>
        ))}
        {quiet >= 3 && (w - R - qx > 150
          ? <div className="absolute top-[18px] text-cap font-medium text-soft" style={{ left: qx + 12 }}>{quietText(quiet)}</div>
          : <div className="absolute right-0 top-[-2px] rounded-md bg-[#0f0f17]/90 px-1.5 text-cap font-medium text-soft">{quietText(quiet)}</div>)}
        <div className="absolute -top-5 left-0 text-cap text-mut">Started {dayFmt(first)}</div>
        <div className="absolute -top-5 right-0 text-cap text-mut">Today</div>
      </div>
      {n > 0 && (
        <div className={phone ? 'mt-1 flex flex-col gap-2' : 'grid gap-3'} style={phone ? undefined : { gridTemplateColumns: `repeat(${n}, minmax(0, 1fr))` }}>
          {chs.map((c, k) => <ChapterCard key={c.from} c={c} k={k} now={k === n - 1} d={d} color={color} onPick={() => onPick(k)} />)}
        </div>
      )}
    </div>
  )
}

function ChapterCard({ c, k, now, d, color, onPick }: { c: Chapter; k: number; now: boolean; d: ThreadDetail; color: string; onPick: () => void }) {
  const turn = c.turn ? d.items.find((i) => i.id === c.turn) : undefined
  return (
    <button type="button" onClick={onPick} className="group flex min-w-0 flex-col gap-1.5 rounded-xl border px-3.5 py-3 text-left transition hover:bg-white/[.045]"
      style={{ borderColor: now ? color + '66' : 'var(--color-line)', background: now ? color + '12' : '#ffffff05', boxShadow: now ? `0 0 24px -8px ${color}88` : undefined }}>
      <div className="flex items-center gap-2 text-cap">
        <span className="flex size-[18px] shrink-0 items-center justify-center rounded-full text-[10.5px] font-bold text-[#0b0b12]" style={{ background: color, opacity: now ? 1 : 0.8 }}>{k + 1}</span>
        <span className="truncate text-mut">{range(c.from, c.to)}</span>
        {now && <span className="ml-auto shrink-0 rounded-full px-1.5 py-px font-semibold" style={{ color, background: color + '1f' }}>Now</span>}
      </div>
      <div className="line-clamp-2 text-[14.5px] font-semibold leading-snug">{c.title}</div>
      {c.result && <div className="line-clamp-3 text-fine leading-snug text-soft">{you(c.result)}</div>}
      {turn && (
        <div className="mt-auto flex items-center gap-1.5 pt-1 text-cap text-mut" title={turn.quote ? `“${turn.quote}”` : turn.title}>
          <span className="size-[6px] shrink-0 rotate-45 bg-[#d9d4ff]/80" /><span className="truncate">{you(turn.title)}</span>
        </div>
      )}
    </button>
  )
}

export function ChapterList({ d, color, focus }: { d: ThreadDetail; color: string; focus: number | null }) {
  const chs = useMemo(() => d.recap?.recap?.chapters ?? [], [d])
  const groups = useMemo(() => {
    const away = new Set((d.recap?.recap?.elsewhere ?? []).map((e) => e.id))
    const g = chs.map(() => ({ decisions: [] as Item[], built: [] as Item[], prs: [] as ThreadDetail['prs'], arts: [] as ThreadDetail['artifacts'] }))
    for (const i of d.items) {
      if (away.has(i.id)) continue
      const k = chapterOf(chs, dateOf(i))
      if (k < 0) continue
      if (i.type === 'decision' && i.state === 'settled') g[k].decisions.push(i)
      if (i.type === 'step' && (i.state === 'done' || i.state === 'looks_done')) g[k].built.push(i)
    }
    for (const p of d.prs ?? []) { const k = chapterOf(chs, (p.merged_on || p.ts).slice(0, 10)); if (k >= 0 && p.state === 'MERGED') g[k].prs.push(p) }
    for (const a of (d.artifacts ?? []).filter((x) => x.title)) { const k = chapterOf(chs, a.ts.slice(0, 10)); if (k >= 0) g[k].arts.push(a) }
    return g
  }, [d, chs])
  if (!chs.length) return <p className="text-body text-mut">The story comes from the recap. Write one above to see the chapters.</p>
  return (
    <ol className="flex flex-col">
      {chs.map((c, k) => {
        const g = groups[k]
        const turn = c.turn ? d.items.find((i) => i.id === c.turn) : undefined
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
                {g.built.length > 0 && <Group label="Built" items={g.built.slice(0, 6).map((i) => you(i.title))} more={g.built.length - 6} dot={color} />}
                {g.decisions.filter((i) => i.id !== c.turn).length > 0 && <Group label="Decided" items={g.decisions.filter((i) => i.id !== c.turn).slice(0, 6).map((i) => you(i.title))} more={g.decisions.length - 7} diamond />}
              </div>
              {(g.prs.length > 0 || g.arts.length > 0) && (
                <div className="flex flex-wrap gap-1.5">
                  {g.prs.slice(0, 8).map((p) => <a key={p.url} href={p.url} target="_blank" rel="noreferrer" className="inline-flex max-w-[320px] items-center gap-1.5 rounded-full bg-white/[.05] px-2.5 py-1 text-cap text-soft hover:text-ink"><GitMerge size={12} className="shrink-0 text-built" /><span className="truncate">{p.title || `#${p.number}`}</span></a>)}
                  {g.arts.slice(0, 6).map((a) => <a key={a.id} href={a.url} target="_blank" rel="noreferrer" className="inline-flex max-w-[320px] items-center gap-1.5 rounded-full bg-white/[.05] px-2.5 py-1 text-cap text-soft hover:text-ink"><FileText size={12} className="shrink-0 text-accent" /><span className="truncate">{a.title}</span></a>)}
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
