import { useEffect, useRef, useState, useCallback } from 'react'
import type { Item } from '@/lib/types'

export async function get<T>(url: string): Promise<T> {
  const r = await fetch(url)
  if (!r.ok) throw new Error(`${r.status} ${r.statusText}`)
  return r.json() as Promise<T>
}
export async function post<T>(url: string, body: unknown): Promise<T> {
  const r = await fetch(url, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify(body),
  })
  if (!r.ok) throw new Error(`${r.status} ${r.statusText}`)
  return r.json() as Promise<T>
}

export function useApi<T>(url: string | null) {
  const [data, setData] = useState<T | null>(null)
  const [tick, setTick] = useState(0)
  const last = useRef('')
  useEffect(() => {
    if (!url) return
    const ac = new AbortController()
    fetch(url, { signal: ac.signal })
      .then((r) => {
        if (!r.ok) throw new Error(`${r.status}`)
        return r.text()
      })
      .then((text) => {
        if (ac.signal.aborted || text === last.current) return
        last.current = text
        setData(JSON.parse(text) as T)
      })
      .catch(() => {})
    return () => ac.abort()
  }, [url, tick])
  const reload = useCallback(() => setTick((t) => t + 1), [])
  return { data, reload }
}

export const STATE: Record<string, { label: string; color: string }> = {
  moving: { label: 'In development', color: 'var(--color-moving)' },
  built: { label: 'Built', color: 'var(--color-built)' },
  parked: { label: 'Parked', color: 'var(--color-parked)' },
  dropped: { label: 'Dropped', color: 'var(--color-dropped)' },
  open: { label: 'Open idea', color: 'var(--color-open)' },
  unsorted: { label: 'Unsorted', color: '#52525b' },
}

export const STALE_LABEL: Record<string, string> = { in_effect: 'Already in effect', superseded: 'Replaced later', done: 'Said done' }
export const staleOf = (i: (Pick<Item, 'stale'> & Partial<Pick<Item, 'label'>>) | null | undefined): { kind: string; reason: string } | null => {
  const [kind, ...r] = (i?.stale ?? '').split('|')
  return kind && kind !== 'live' && !(kind === 'done' && i?.label) && STALE_LABEL[kind] ? { kind, reason: r.join('|') } : null
}

export const dayFmt = (t?: string | null) => {
  if (!t) return ''
  const d = new Date(t.slice(0, 10) + 'T12:00:00')
  return d.toLocaleDateString('en-GB', { day: 'numeric', month: 'short' })
}
export const agoFmt = (t?: string | null) => {
  if (!t) return ''
  const n = Math.round((Date.now() - new Date(t.slice(0, 10) + 'T12:00:00').getTime()) / 864e5)
  return n <= 0 ? 'today' : n === 1 ? 'yesterday' : `${n} days ago`
}


export const HUES = ['#7aa2ff', '#5fd4c4', '#c99bf0', '#ffb38a', '#ff6fae', '#ffd166', '#43c6ff', '#9b8cff']
export function hueOf(name: string, threads: { name: string; state: string }[] | undefined) {
  const list = threads ?? []
  const moving = list.filter((t) => t.state === 'moving').map((t) => t.name)
  const i = moving.indexOf(name)
  if (i >= 0) return HUES[i % HUES.length]
  return '#71717a'
}
