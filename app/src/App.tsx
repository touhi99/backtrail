import { lazy, Suspense, type ComponentType } from 'react'
import { Navigate, Route, Routes } from 'react-router-dom'
import Shell from '@/components/Shell'
import Home from '@/pages/Home'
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

const Source = page(() => import('@/pages/Source'))
const Memory = page(() => import('@/pages/Memory'))
const Read = page(() => import('@/pages/Read'))
const DecisionGraph = page(() => import('@/pages/DecisionGraph'))

export default function App() {
  return (
    <Shell>
      <Suspense>
        <Routes>
          <Route path="/" element={<Home />} />
          <Route path="/read" element={<Read />} />
          <Route path="/memory" element={<Memory />} />
          <Route path="/thread/:name" element={<Thread />} />
          <Route path="/thread/:name/decisions" element={<DecisionGraph />} />
          <Route path="/source/:id" element={<Source />} />
          <Route path="/graph" element={<Navigate to="/memory?view=lanes" replace />} />
          <Route path="/corrections" element={<Navigate to="/memory?view=corrections" replace />} />
          <Route path="*" element={<Home />} />
        </Routes>
      </Suspense>
    </Shell>
  )
}
