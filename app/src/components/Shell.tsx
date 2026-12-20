import { createContext, useContext, useEffect, useState, type CSSProperties, type ReactNode } from 'react'
import { Link, NavLink, useLocation } from 'react-router-dom'
import { Compass, House, Undo2, ChevronRight, Plus, Search as SearchIcon, X } from 'lucide-react'
import { STATE, hueOf, useApi } from '@/lib/api'
import Capture from '@/components/Capture'
import Search from '@/pages/Search'
import type { ThreadStat, Today } from '@/lib/types'

function TrailMark({ size = 17, className = '' }: { size?: number; className?: string }) {
  return (
    <svg width={size} height={size} viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth={2} strokeLinecap="round" strokeLinejoin="round" className={className}>
      <circle cx="5" cy="5" r="2.5" /><path d="M7.5 5H13a3.5 3.5 0 0 1 0 7h-2a3.5 3.5 0 0 0 0 7h5.5" /><circle cx="19" cy="19" r="2.5" />
    </svg>
  )
}

type Ctx = { today: Today | null; reload: () => void; capture: (thread?: string) => void; search: (q: string, thread?: string) => void }
const ShellCtx = createContext<Ctx>({ today: null, reload: () => {}, capture: () => {}, search: () => {} })
export const useShell = () => useContext(ShellCtx)

const NAV = [
  { to: '/', label: 'Home', icon: House, end: true },
  { to: '/graph', label: 'Explore', icon: Compass, end: false },
  { to: '/corrections', label: 'Corrections', icon: Undo2, end: false },
]
type Sheet = { q: string; thread: string }

function Modal({ onClose, children }: { onClose: () => void; children: ReactNode }) {
  useEffect(() => { const h = (e: KeyboardEvent) => { if (e.key === 'Escape') onClose() }; window.addEventListener('keydown', h); return () => window.removeEventListener('keydown', h) }, [onClose])
  return (
    <div className="fixed inset-0 z-50 grid place-items-start justify-items-center bg-black/55 pt-[8vh] backdrop-blur-[2px] max-md:pt-0" onMouseDown={onClose}>
      <div className="relative flex max-h-[84vh] w-[min(920px,94vw)] flex-col overflow-hidden rounded-2xl border border-line2 bg-panel shadow-[0_24px_64px_rgba(0,0,0,.6)] max-md:max-h-full max-md:w-full max-md:rounded-none" onMouseDown={(e) => e.stopPropagation()}>
        <button type="button" className="btn ghost sm absolute right-3 top-3 z-10" onClick={onClose} title="Close (Esc)"><X size={14} /></button>
        <div className="overflow-auto p-6">{children}</div>
      </div>
    </div>
  )
}

function NavItem({ to, label, icon: Icon, end }: { to: string; label: string; icon: typeof House; end: boolean }) {
  return (
    <NavLink to={to} end={end} className={({ isActive }) => `group flex h-[30px] items-center gap-2.5 rounded-md px-2.5 text-body transition-colors ${isActive ? 'bg-[linear-gradient(90deg,#8b7bff2e,#8b7bff0a)] text-ink shadow-[inset_0_1px_0_#ffffff12,inset_0_0_0_1px_#8b7bff2a]' : 'text-soft hover:bg-white/[.04] hover:text-ink'}`}>
      <Icon size={15} strokeWidth={1.8} className="shrink-0 opacity-80 group-aria-[current=page]:text-[#b7adff] group-aria-[current=page]:opacity-100" />{label}
    </NavLink>
  )
}

function ThreadLink({ t, color, nested }: { t: ThreadStat; color: string; nested: boolean }) {
  return (
    <NavLink to={`/thread/${encodeURIComponent(t.name)}`} className={({ isActive }) => `flex h-[28px] items-center gap-2.5 rounded-md pr-2.5 text-body transition-colors ${nested ? 'pl-[26px]' : 'pl-2.5'} ${isActive ? 'bg-white/[.07] text-ink' : 'text-soft hover:bg-white/[.04] hover:text-ink'}`}>
      <span className="dot" style={{ background: color, boxShadow: `0 0 8px ${color}99` }} /><span className="truncate">{t.name}</span>
    </NavLink>
  )
}

export default function Shell({ children }: { children: ReactNode }) {
  const { data: today, reload } = useApi<Today>('/api/today')
  const [cap, setCap] = useState<{ open: boolean; thread?: string }>({ open: false })
  const [sheet, setSheet] = useState<Sheet | null>(null)
  const loc = useLocation()
  useEffect(() => { if (new URLSearchParams(loc.search).get('add')) setCap({ open: true, thread: new URLSearchParams(loc.search).get('thread') ?? undefined }) }, [loc.search])
  const scope = loc.pathname.startsWith('/thread/') ? decodeURIComponent(loc.pathname.split('/')[2] ?? '') : ''
  useEffect(() => { setSheet(null) }, [loc.pathname, loc.search])
  useEffect(() => {
    const h = (e: KeyboardEvent) => { if ((e.metaKey || e.ctrlKey) && e.key.toLowerCase() === 'k') { e.preventDefault(); setSheet({ q: '', thread: scope }) } }
    window.addEventListener('keydown', h); return () => window.removeEventListener('keydown', h)
  }, [scope])
  const threads = today?.threads ?? []
  const live = threads.filter((t) => t.state === 'moving')
  const nested = (t: ThreadStat, list: ThreadStat[]) => !!t.parent && list.some((p) => p.name === t.parent)
  const others = threads.filter((t) => t.state !== 'moving' && t.name !== 'Unsorted')
  const [showOthers, setShowOthers] = useState(false)
  const toggleOthers = () => setShowOthers((v) => !v)
  const openSearch = () => setSheet({ q: '', thread: scope })
  const hues = live.map((t) => hueOf(t.name, threads))
  const glow = { '--g1': '#8b7bff', '--g2': hues[1] ?? '#5fd4c4', '--g3': hues[3] ?? '#ff6fae' } as CSSProperties
  useEffect(() => {
    let raf = 0
    let last: PointerEvent | null = null
    const h = (e: PointerEvent) => {
      last = e
      if (raf) return
      raf = requestAnimationFrame(() => {
        raf = 0
        const ev = last
        if (!ev) return
        const el = (ev.target as HTMLElement | null)?.closest?.('.nx-panel, .bt-glass') as HTMLElement | null
        if (!el) return
        const r = el.getBoundingClientRect()
        el.style.setProperty('--mx', `${ev.clientX - r.left}px`)
        el.style.setProperty('--my', `${ev.clientY - r.top}px`)
      })
    }
    window.addEventListener('pointermove', h, { passive: true })
    return () => {
      window.removeEventListener('pointermove', h)
      if (raf) cancelAnimationFrame(raf)
    }
  }, [])

  return (
    <ShellCtx.Provider value={{ today, reload, capture: (thread) => setCap({ open: true, thread }), search: (q, thread = '') => setSheet({ q, thread }) }}>
      <div className="flex h-full bg-side">
        <aside className="hidden w-[232px] shrink-0 flex-col overflow-y-auto px-2.5 pb-3 pt-3 md:flex">
          <div className="mb-2 flex h-8 items-center gap-2 pl-2 pr-0.5">
            <Link to="/" className="flex min-w-0 flex-1 items-center gap-2.5"><span className="grid size-[26px] place-items-center rounded-[8px] bg-[linear-gradient(160deg,#b0a4ff,#6a56ff)] shadow-[inset_0_1px_0_#ffffff55,0_6px_16px_-4px_#7563ffaa]"><TrailMark size={15} className="text-white" /></span><span className="text-head font-semibold tracking-tight">Backtrail</span></Link>
            <button type="button" className="btn ghost sm icon" title="New item" aria-label="New item" onClick={() => setCap({ open: true, thread: scope || undefined })}><Plus size={15} /></button>
          </div>
          <button type="button" onClick={openSearch} className="mb-3 flex h-[30px] items-center gap-2 rounded-md border border-line bg-white/[.025] px-2.5 text-fine text-mut transition-colors hover:border-line2 hover:text-soft">
            <SearchIcon size={13} />{scope ? `Search ${scope}` : 'Search'}<span className="kbd ml-auto">⌘K</span>
          </button>
          <div className="flex flex-col gap-px">
            {NAV.map((n) => <NavItem key={n.to} {...n} />)}
          </div>
          <div className="px-2.5 pb-1.5 pt-6 text-cap font-medium text-mut" title="Threads whose state is In development.">Projects</div>
          <div className="flex flex-col gap-px">
            {live.map((t) => <ThreadLink key={t.name} t={t} color={hueOf(t.name, threads)} nested={nested(t, live)} />)}
          </div>
          {others.length > 0 && (
            <>
              <button type="button" onClick={toggleOthers} className="mt-1 flex h-[28px] items-center gap-2 rounded-md px-2.5 text-left text-body text-mut transition-colors hover:bg-white/[.04] hover:text-soft" title="Built, parked, dropped and open-idea threads">
                <ChevronRight size={13} className={`transition-transform ${showOthers ? 'rotate-90' : ''}`} />{showOthers ? 'Fewer' : `${others.length} more`}
              </button>
              {showOthers && <div className="flex flex-col gap-px">{['built', 'parked', 'open', 'dropped'].map((st) => {
                const g = others.filter((t) => t.state === st)
                return g.length === 0 ? null : (
                  <div key={st} className="flex flex-col gap-px">
                    <div className="px-2.5 pb-1 pt-3 text-cap text-mut">{STATE[st]?.label ?? st}</div>
                    {g.map((t) => <ThreadLink key={t.name} t={t} color={STATE[st]?.color ?? '#52525b'} nested={nested(t, g)} />)}
                  </div>
                )
              })}</div>}
            </>
          )}
        </aside>

        <main className="bt-atmos m-2 ml-0 flex min-w-0 flex-1 flex-col overflow-hidden rounded-2xl border border-white/[.07] shadow-[inset_0_1px_0_#ffffff0f,0_30px_80px_-30px_#000] max-md:m-0 max-md:rounded-none max-md:border-0" style={glow}>
          <header className="flex h-12 shrink-0 items-center gap-2 border-b border-white/[.06] bg-side/40 px-3 backdrop-blur-xl md:hidden">
            <Link to="/" className="flex flex-1 items-center gap-2.5 pl-1"><span className="grid size-[26px] place-items-center rounded-[8px] bg-[linear-gradient(160deg,#b0a4ff,#6a56ff)] shadow-[inset_0_1px_0_#ffffff55,0_6px_16px_-4px_#7563ffaa]"><TrailMark size={15} className="text-white" /></span><span className="text-head font-semibold">Backtrail</span></Link>
            <button type="button" className="btn ghost icon" aria-label="Search" onClick={openSearch}><SearchIcon size={16} /></button>
            <button type="button" className="btn primary icon" aria-label="New item" onClick={() => setCap({ open: true, thread: scope || undefined })}><Plus size={16} /></button>
          </header>
          <div className="min-h-0 flex-1 overflow-auto">{children}</div>
          <nav className="grid shrink-0 grid-cols-3 border-t border-white/[.06] bg-side/70 pb-[env(safe-area-inset-bottom)] backdrop-blur-xl md:hidden">
            {NAV.map(({ to, label, icon: Icon, end }) => (
              <NavLink key={to} to={to} end={end} className={({ isActive }) => `relative flex h-14 flex-col items-center justify-center gap-1 text-cap ${isActive ? 'text-ink' : 'text-mut'}`}>
                <Icon size={18} strokeWidth={1.8} />{label}
              </NavLink>
            ))}
          </nav>
        </main>
      </div>
      {sheet && <Modal onClose={() => setSheet(null)}><Search initial={sheet.q} scope={sheet.thread} /></Modal>}
      {cap.open && <Capture thread={cap.thread} onClose={() => setCap({ open: false })} onDone={reload} />}
    </ShellCtx.Provider>
  )
}
