import { lazy, Suspense, type ComponentType } from 'react'
import { Navigate, Route, Routes, useSearchParams } from 'react-router-dom'
import Shell from '@/components/Shell'
import Today from '@/pages/Today'
import Thread from '@/pages/Thread'

const RELOADED = 'backtrail-chunk-reload'

function page(load: () => Promise<{ default: ComponentType }>) {
  return lazy(() => load().then((m) => {
    sessionStorage.removeItem(RELOADED)
    return m
  }, (e: unknown) => {
    if (sessionStorage.getItem(RELOADED)) throw e
    sessionStorage.setItem(RELOADED, '1')
    location.reload()
    return new Promise<never>(() => {})
  }))
}

const MapPage = page(() => import('@/pages/MapPage'))
const Source = page(() => import('@/pages/Source'))
const Graph = page(() => import('@/pages/Graph'))
const DecisionGraph = page(() => import('@/pages/DecisionGraph'))
const Corrections = page(() => import('@/pages/Corrections'))

function MapRoute() {
  const [sp] = useSearchParams()
  const t = sp.get('thread')
  return <Navigate to={t ? `/thread/${encodeURIComponent(t)}/map` : '/graph'} replace />
}

export default function App() {
  return (
    <Shell>
      <Suspense>
        <Routes>
          <Route path="/" element={<Today />} />
          <Route path="/map" element={<MapRoute />} />
          <Route path="/thread/:name" element={<Thread />} />
          <Route path="/thread/:name/decisions" element={<DecisionGraph />} />
          <Route path="/thread/:name/map" element={<MapPage />} />
          <Route path="/source/:id" element={<Source />} />
          <Route path="/graph" element={<Graph />} />
          <Route path="/corrections" element={<Corrections />} />
          <Route path="*" element={<Today />} />
        </Routes>
      </Suspense>
    </Shell>
  )
}
