import { useMemo } from 'react'
import { dayFmt } from '@/lib/api'
import { range } from '@/components/Chapters'
import { useWidth, you } from '@/components/Story'
import type { Thing, ThreadDetail } from '@/lib/types'

const DAY = 864e5
const ms = (d: string) => Date.parse(d.slice(0, 10) + 'T12:00:00')
const span = (a: string, b: string) => (ms(b) - ms(a)) / DAY
const plus = (d: string) => new Date(ms(d) + DAY).toISOString().slice(0, 10)
const todayIso = () => new Date().toISOString().slice(0, 10)
const RELEASE = /\bv?(\d+\.\d+\.\d+)\b/

export const quietFor = (n: number) => (n < 60 ? `${n} days` : n < 365 ? `${Math.round(n / 30)} months` : n < 730 ? 'over a year' : `${Math.floor(n / 365)} years`)

function axis(first: string, last: string, end: string, days: string[]) {
  const lastEnd = plus(last)
  const stop = [end, lastEnd].sort()[1]
  const pts = [...new Set([first, last, lastEnd, stop, ...days.filter((d) => d > first && d < stop)])].sort()
  const segs = pts.slice(1).map((b, k) => ({ a: pts[k], b, n: span(pts[k], b) }))
  const tail = (s: { a: string }) => s.a >= lastEnd
  const big = segs.filter((s) => !tail(s) && s.n > 30)
  const active = Math.max(1, segs.filter((s) => !tail(s) && s.n <= 30).reduce((t, s) => t + s.n, 0))
  const weight = (s: { a: string; n: number }) => (tail(s) ? Math.min(s.n, 0.3 * active) : s.n > 30 ? Math.min(s.n, (0.18 * active) / big.length) : s.n)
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

function mono(p: [number, number][]) {
  const n = p.length
  if (n < 2) return ''
  const dx = p.slice(1).map((q, k) => q[0] - p[k][0])
  const sl = p.slice(1).map((q, k) => (q[1] - p[k][1]) / dx[k])
  const m = p.map((_, k) => {
    if (k === 0) return sl[0]
    if (k === n - 1) return sl[n - 2]
    const [a, b] = [sl[k - 1], sl[k]]
    return a * b <= 0 ? 0 : (3 * (dx[k - 1] + dx[k])) / ((2 * dx[k] + dx[k - 1]) / a + (dx[k] + 2 * dx[k - 1]) / b)
  })
  let o = `M${p[0][0].toFixed(1)} ${p[0][1].toFixed(1)}`
  for (let k = 0; k < n - 1; k++) {
    const h = dx[k] / 3
    o += ` C${(p[k][0] + h).toFixed(1)} ${(p[k][1] + m[k] * h).toFixed(1)} ${(p[k + 1][0] - h).toFixed(1)} ${(p[k + 1][1] - m[k + 1] * h).toFixed(1)} ${p[k + 1][0].toFixed(1)} ${p[k + 1][1].toFixed(1)}`
  }
  return o
}

export function useClimb(d: ThreadDetail) {
  return useMemo(() => {
    const last = d.recap?.last || d.thread?.last?.slice(0, 10) || ''
    const away = new Set((d.recap?.recap?.elsewhere ?? []).map((e) => e.id))
    const made: Record<string, number> = {}
    const decided: Record<string, number> = {}
    const add = (to: Record<string, number>, day: string) => { if (day > '2000') to[day] = (to[day] ?? 0) + 1 }
    for (const i of d.items) {
      if (away.has(i.id)) continue
      if (i.type === 'step' && (i.state === 'done' || i.state === 'looks_done')) { const u = (i.updated ?? i.created ?? '').slice(0, 10); add(made, last && u > last ? last : u) }
      if (i.type === 'decision' && i.state === 'settled') add(decided, (i.source_ts ?? i.created ?? '').slice(0, 10))
    }
    const merged = (d.prs ?? []).filter((p) => p.state === 'MERGED' && p.merged_on)
    merged.forEach((p) => add(made, p.merged_on.slice(0, 10)))
    d.sources.filter((s) => s.kind === 'session' && s.first_ts > '2000').forEach((s) => add(made, s.first_ts.slice(0, 10)))
    const releases = merged.flatMap((p) => { const m = RELEASE.exec(p.title); return m ? [{ day: p.merged_on.slice(0, 10), tag: 'v' + m[1], title: p.title }] : [] })
    const first = d.recap?.first || Object.keys(made).sort()[0] || last
    return { first, last, made, decided, releases }
  }, [d])
}

export default function Climb({ d, color, focus, onHover, onPick }: { d: ThreadDetail; color: string; focus: number | null; onHover: (k: number | null) => void; onPick: (k: number) => void }) {
  const [ref, w] = useWidth<HTMLDivElement>()
  const { first, last, made, decided, releases } = useClimb(d)
  const chs = d.recap?.recap?.chapters ?? []
  const status = d.recap?.recap?.status ?? 'active'
  const ended = status === 'dropped' || status === 'done'
  const end = [todayIso(), last].sort()[1]
  if (!first || !last || w === 0) return <div ref={ref} className="h-[240px]" />

  const phone = w < 640
  const n = chs.length
  const days = [...Object.keys(made), ...Object.keys(decided), ...chs.flatMap((c) => [c.from, c.to])]
  const { frac, gaps } = axis(first, last, end, days)
  const R = ended ? 28 : phone ? 70 : 128
  const AH = phone || !n ? 0 : 70
  const top = AH + 44
  const base = top + (phone ? 150 : 210)
  const H = base + 30
  const cw = w - R
  const X = (s: string) => 10 + frac(s < first ? first : s) * (cw - 20)
  const tot = Math.max(1, Object.values(made).reduce((a, b) => a + b, 0))
  const mid = (s: string) => X(plus(s))
  const Y = (v: number) => base - (v / tot) * (base - top)
  const cum: [string, number][] = []
  let run = 0
  for (const day of Object.keys(made).sort()) { run += made[day]; cum.push([day < first ? first : day, run]) }
  const valueAt = (day: string) => { let v = 0; for (const [dd, c] of cum) { if (dd <= day) v = c; else break } return v }
  const raw: [number, number][] = [[X(first), base], ...cum.map(([dd, c]) => [mid(dd), Y(c)] as [number, number]), [mid(last), Y(run)]]
  const pts = raw.filter((p, k) => k === 0 || p[0] > raw[k - 1][0] + 0.5)
  const ridge = mono(pts)
  const ey = Y(run)
  const ex = Math.max(X(end), mid(last))
  const quiet = Math.round(span(last, end))
  const sc = status === 'dropped' ? '#8b8b95' : '#60a5fa'

  const sw = Math.min(220, (cw + 40) / Math.max(1, n))
  const cs = chs.map((c) => (X(c.from) + X(plus(c.to))) / 2)
  cs.forEach((_, k) => { cs[k] = Math.max(cs[k], sw / 2 - 12, k ? cs[k - 1] + sw : -1e9) })
  for (let k = n - 1; k >= 0; k--) cs[k] = Math.min(cs[k], k === n - 1 ? cw + 24 - sw / 2 : cs[k + 1] - sw)

  return (
    <div ref={ref} className="relative">
      {AH > 0 && chs.map((c, k) => {
        const now = k === n - 1, on = focus === k
        return (
          <button key={'l' + c.from} type="button" onMouseEnter={() => onHover(k)} onClick={() => onPick(k)} className="absolute flex flex-col items-center px-1.5 text-center" style={{ left: cs[k] - sw / 2, width: sw, top: 0 }}>
            <span className="text-[11.5px] font-bold tracking-[.04em]" style={{ color, opacity: now || on ? 1 : 0.75 }}>{now ? 'NOW' : k + 1}</span>
            <span className="mt-1 text-[15px] font-semibold leading-[1.22] transition-colors" style={{ color: now || on ? '#fff' : '#cfcedb', textWrap: 'balance' }}>{c.title}</span>
          </button>
        )
      })}
      <svg width={w} height={H} className="block overflow-visible" role="img" aria-label={`Progress from ${dayFmt(first)} to ${dayFmt(last)} in ${n} chapters`}>
        <defs>
          <linearGradient id="climb-fill" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stopColor={ended ? sc : color} stopOpacity={0.5} /><stop offset="1" stopColor={ended ? sc : color} stopOpacity={0} /></linearGradient>
          <filter id="climb-glow" x="-10%" y="-60%" width="120%" height="220%"><feGaussianBlur stdDeviation="7" /></filter>
          <pattern id="climb-hatch" width="6" height="6" patternUnits="userSpaceOnUse" patternTransform="rotate(45)"><line x1="0" y1="0" x2="0" y2="6" stroke="#ffffff12" strokeWidth="2" /></pattern>
        </defs>
        {AH > 0 && chs.map((c, k) => <path key={'p' + c.from} d={`M${cs[k]} ${AH - 4} C ${cs[k]} ${AH + 16}, ${(X(c.from) + X(plus(c.to))) / 2} ${AH + 8}, ${(X(c.from) + X(plus(c.to))) / 2} ${top - 26}`} fill="none" stroke={color} strokeOpacity={focus === k ? 0.8 : 0.35} />)}
        {chs.map((c, k) => {
          const a = X(c.from) + 2, b = Math.max(X(plus(c.to)) - 2, a + 22), now = k === n - 1, on = focus === k
          return (
            <g key={'b' + c.from} className="cursor-pointer" onMouseEnter={() => onHover(k)} onClick={() => onPick(k)}>
              <rect x={a} y={top - 26} width={b - a} height={base - top + 26} rx={10} fill={now || on ? color : '#fff'} fillOpacity={on ? 0.16 : now ? 0.09 : 0.028} className="transition-[fill-opacity]" />
              {AH === 0 && <text x={(a + b) / 2} y={top - 9} textAnchor="middle" fontSize={11.5} fontWeight={700} fill={color} fillOpacity={now || on ? 1 : 0.7}>{k + 1}</text>}
            </g>
          )
        })}
        {gaps.map((g) => {
          const a = X(g.a), b = X(g.b)
          return (
            <g key={'g' + g.a} className="pointer-events-none">
              <rect x={a + 4} y={top} width={Math.max(0, b - a - 8)} height={base - top} fill="url(#climb-hatch)" />
              <text x={(a + b) / 2} y={base + 19} textAnchor="middle" fontSize={11.5} fill="#9897ab">{quietFor(Math.round(g.n))} quiet</text>
            </g>
          )
        })}
        <path d={`${ridge} L${pts[pts.length - 1][0]} ${base} L${pts[0][0]} ${base} Z`} fill="url(#climb-fill)" className="nx-in pointer-events-none" style={{ '--d': '250ms' } as React.CSSProperties} />
        <path d={ridge} pathLength={1} fill="none" stroke={ended ? sc : color} strokeWidth={8} strokeOpacity={0.55} filter="url(#climb-glow)" className="nx-draw pointer-events-none" />
        <path d={ridge} pathLength={1} fill="none" stroke={ended ? '#c9c8d4' : color} strokeWidth={2.6} strokeLinejoin="round" strokeLinecap="round" className="nx-draw pointer-events-none" />
        <line x1={0} x2={cw} y1={base} y2={base} stroke="#ffffff1f" />
        {Object.entries(decided).filter(([dd]) => dd >= first && dd <= last).map(([dd, c]) => (
          <circle key={'d' + dd} cx={mid(dd)} cy={Y(valueAt(dd))} r={Math.min(4.6, 1.6 + Math.sqrt(c) * 0.55)} fill="#ece9ff" fillOpacity={0.9} className="pointer-events-none"><title>{`${c} decision${c > 1 ? 's' : ''} on ${dayFmt(dd)}`}</title></circle>
        ))}
        {releases.map((r) => {
          const x = mid(r.day), y = Y(valueAt(r.day)), tw = r.tag.length * 7.8 + 18, tx = Math.min(x, cw - tw)
          return (
            <g key={r.tag + r.day}>
              <title>{r.title}</title>
              <line x1={x} x2={x} y1={y} y2={y - 30} stroke="#fff" strokeOpacity={0.7} />
              <rect x={tx} y={y - 52} width={tw} height={23} rx={7} fill="#0d0d14" stroke={color} style={{ filter: `drop-shadow(0 0 8px ${color}aa)` }} />
              <text x={tx + tw / 2} y={y - 36.5} textAnchor="middle" fontFamily="ui-monospace, SFMono-Regular, Menlo, monospace" fontSize={12.5} fontWeight={700} fill="#fff">{r.tag}</text>
            </g>
          )
        })}
        {quiet >= 3 && (
          <g className="pointer-events-none">
            <line x1={mid(last)} x2={ex} y1={ey} y2={ey} stroke="#ffffff55" strokeDasharray="2 5" />
            {!phone && <text x={ex - mid(last) > 150 ? (mid(last) + ex) / 2 : ex} y={ey - 12} textAnchor={ex - mid(last) > 150 ? 'middle' : 'end'} fontSize={12.5} fontWeight={500} fill="#b8b7c6">Quiet for {quietFor(quiet)}</text>}
          </g>
        )}
        {ended ? (
          <g>
            <rect x={mid(last) - 8} y={ey - 8} width={16} height={16} rx={4} fill={sc} style={{ filter: `drop-shadow(0 0 8px ${sc})` }} />
            <text x={mid(last) + 14} y={ey + 30} textAnchor="start" fontSize={12.5} fontWeight={700} fill="#fff">{status === 'dropped' ? 'Dropped' : 'Done'} {dayFmt(last)}</text>
          </g>
        ) : (
          <g>
            <path d={`M${ex + 12} ${ey} C ${ex + R * 0.45} ${ey}, ${ex + R * 0.5} ${ey - 34}, ${w - 16} ${ey - 38}`} fill="none" stroke={color} strokeWidth={2} strokeDasharray="3 6" strokeLinecap="round" />
            <circle cx={w - 10} cy={ey - 38} r={7} fill="#0f0f17" stroke={color} strokeWidth={2} />
            <text x={w - 2} y={ey - 54} textAnchor="end" fontSize={12} fontWeight={700} fill={color}>Next</text>
            <circle cx={ex} cy={ey} r={15} fill={color} fillOpacity={0.35} className="nx-pulse-dot" />
            <circle cx={ex} cy={ey} r={7} fill={color} stroke="#fff" strokeWidth={2.2} style={{ filter: `drop-shadow(0 0 10px ${color})` }} />
            <text x={Math.min(ex, w - 46)} y={ey + 30} textAnchor="middle" fontSize={12.5} fontWeight={700} fill="#fff">You are here</text>
          </g>
        )}
        <text x={0} y={H - 4} fontSize={11.5} fill="#8f8ea0">Started {dayFmt(first)}</text>
      </svg>
      <Became d={d} color={color} cs={cs} sw={sw} phone={phone} focus={focus} onHover={onHover} onPick={onPick} />
    </div>
  )
}

type Cell = { k: number; t: Thing; gone: boolean }

function Chip({ c, color, dim, onHover, onPick }: { c: Cell; color: string; dim: boolean; onHover: (k: number | null) => void; onPick: (k: number) => void }) {
  return (
    <button type="button" onMouseEnter={() => onHover(c.k)} onClick={() => onPick(c.k)} title={c.gone ? `Removed: ${c.t.name}` : c.t.name}
      className="line-clamp-2 max-w-full rounded-[11px] border px-2.5 py-[3px] text-center text-[12.5px] font-medium leading-tight transition-opacity"
      style={c.gone ? { borderColor: '#ffffff26', borderStyle: 'dashed', color: '#9897ab', textDecoration: 'line-through', opacity: dim ? 0.35 : 1 }
        : { borderColor: color + '55', background: color + '1f', color: '#f1f0f7', opacity: dim ? 0.35 : 1, boxShadow: dim ? undefined : `0 0 14px -6px ${color}` }}>
      {c.gone ? '− ' : ''}{c.t.name}
    </button>
  )
}

function Became({ d, color, cs, sw, phone, focus, onHover, onPick }: { d: ThreadDetail; color: string; cs: number[]; sw: number; phone: boolean; focus: number | null; onHover: (k: number | null) => void; onPick: (k: number) => void }) {
  const r = d.recap?.recap
  const chs = r?.chapters ?? []
  const cells: Cell[] = chs.flatMap((c, k) => [...(c.added ?? []).map((t) => ({ k, t, gone: false })), ...(c.removed ?? []).map((t) => ({ k, t, gone: true }))])
  if (!cells.length) return null
  const names = (r?.parts ?? []).map((p) => p.name)
  const rows = [...names, ''].map((name) => ({ name: name || 'Other', cells: cells.filter((c) => (name ? c.t.part === name : !names.includes(c.t.part))) })).filter((row) => row.cells.length)
  const head = (
    <div className="flex flex-wrap items-baseline gap-x-3 gap-y-1">
      <span className="text-fine font-semibold" style={{ color }}>What it became</span>
      {r?.grew && <span className="text-[15px] text-soft">{you(r.grew)}</span>}
    </div>
  )
  if (phone) {
    return (
      <div className="mt-5 flex flex-col gap-3">
        {head}
        {chs.map((c, k) => {
          const mine = cells.filter((x) => x.k === k)
          return (
            <div key={c.from} className="flex flex-col gap-1.5">
              <button type="button" onClick={() => onPick(k)} className="flex items-center gap-2.5 text-left">
                <span className="flex size-[20px] shrink-0 items-center justify-center rounded-full text-[10.5px] font-bold text-[#0b0b12]" style={{ background: color, opacity: k === chs.length - 1 ? 1 : 0.75 }}>{k + 1}</span>
                <span className="min-w-0 flex-1 truncate text-body font-medium">{c.title}</span>
                <span className="shrink-0 text-cap text-mut">{range(c.from, c.to)}</span>
              </button>
              {mine.length > 0 && <div className="flex flex-wrap gap-1.5 pl-[30px]">{mine.map((x) => <Chip key={x.t.name} c={x} color={color} dim={false} onHover={() => {}} onPick={onPick} />)}</div>}
            </div>
          )
        })}
      </div>
    )
  }
  return (
    <div className="mt-6 flex flex-col gap-2">
      {head}
      <div className="relative mt-1 flex flex-col">
        {chs.map((c, k) => <span key={'g' + c.from} className="pointer-events-none absolute inset-y-0 w-px" style={{ left: cs[k], background: `linear-gradient(${color}00, ${color}${focus === k ? '66' : '26'}, ${color}00)` }} />)}
        {rows.map((row) => {
          const per = chs.map((_, k) => row.cells.filter((c) => c.k === k))
          const tall = Math.max(1, ...per.map((p) => p.length))
          return (
            <div key={row.name} className="relative border-t border-white/[.07]" style={{ height: 26 + tall * 30 }}>
              <span className="absolute left-0 top-1.5 text-cap font-medium text-mut">{row.name}</span>
              {per.map((list, k) => list.length > 0 && (
                <div key={k} className="absolute flex flex-col items-center gap-1.5" style={{ left: cs[k] - sw / 2 + 8, width: sw - 16, top: 24 }}>
                  {list.map((c) => <Chip key={c.t.name} c={c} color={color} dim={focus !== null && focus !== k} onHover={onHover} onPick={onPick} />)}
                </div>
              ))}
            </div>
          )
        })}
      </div>
    </div>
  )
}
