import { useSearchParams } from 'react-router-dom'
import Corrections from '@/pages/Corrections'
import Lanes from '@/pages/Lanes'
import Search from '@/pages/Search'
import Tracks from '@/pages/Tracks'
import '@/next.css'

const TABS = [['', 'Search'], ['lanes', 'Decisions over time'], ['tracks', 'Day by day'], ['corrections', 'Corrections']] as const

export default function Memory() {
  const [sp, setSp] = useSearchParams()
  const view = sp.get('view') ?? ''
  const tabs = (
    <div className="seg">
      {TABS.map(([k, label]) => <button key={k} type="button" aria-pressed={view === k} onClick={() => setSp(k ? { view: k } : {})}>{label}</button>)}
    </div>
  )
  if (view === 'lanes') return <Lanes tabs={tabs} />
  if (view === 'tracks') return <Tracks tabs={tabs} />
  if (view === 'corrections') return <Corrections tabs={tabs} />
  return (
    <div className="nx-page">
      <div className="mx-auto flex max-w-[1080px] flex-col gap-4">
        <div className="nx-in flex flex-wrap items-center gap-x-4 gap-y-2"><h1 className="nx-title">Memory</h1>{tabs}</div>
        <Search initial="" scope="" />
      </div>
    </div>
  )
}
