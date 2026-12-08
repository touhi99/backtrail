import { useEffect, useState, type ReactNode } from 'react'
import { ChevronLeft, ChevronRight } from 'lucide-react'
import { get } from '@/lib/api'
import type { ListPage, ThreadList } from '@/lib/types'

export const listUrl = (name: string, list: ThreadList, offset: number, limit: number) =>
  `/api/thread/list?name=${encodeURIComponent(name)}&list=${list}&offset=${offset}&limit=${limit}`

export function useList<T>(name: string, list: ThreadList, offset: number, limit: number, stamp: unknown) {
  const [data, setData] = useState<ListPage<T> | null>(null)
  useEffect(() => {
    if (!limit) return
    let live = true
    get<ListPage<T>>(listUrl(name, list, offset, limit)).then((r) => live && setData(r))
    return () => { live = false }
  }, [name, list, offset, limit, stamp])
  return data
}

export function Pager({ from, shown, total, at, pages, go }: { from: number; shown: number; total: number; at: number; pages: number; go: (p: number) => void }) {
  return (
    <div className="flex items-center justify-between px-5 py-2.5 text-fine text-mut">
      <span className="tabular-nums">{from + 1}–{from + shown} of {total}</span>
      <div className="flex gap-1.5">
        <button type="button" aria-label="Previous page" disabled={at === 0} onClick={() => go(at - 1)} className="btn sm !px-2 disabled:opacity-30"><ChevronLeft size={14} /></button>
        <button type="button" aria-label="Next page" disabled={at >= pages - 1} onClick={() => go(at + 1)} className="btn sm !px-2 disabled:opacity-30"><ChevronRight size={14} /></button>
      </div>
    </div>
  )
}

export function ListPaged<T>({ name, list, size, stamp, start = 0, children }: { name: string; list: ThreadList; size: number; stamp: unknown; start?: number; children: (rows: T[]) => ReactNode }) {
  const [page, setPage] = useState(Math.floor(start / size))
  useEffect(() => { setPage(Math.floor(start / size)) }, [name, list, start, size])
  const data = useList<T>(name, list, page * size, size, stamp)
  if (!data) return null
  const pages = Math.max(1, Math.ceil(data.total / size))
  return (
    <>
      {children(data.rows)}
      {data.total > size && <Pager from={page * size} shown={data.rows.length} total={data.total} at={page} pages={pages} go={setPage} />}
    </>
  )
}

export default function Paged<T>({ items, size, children, resetKey = '' }: { items: T[]; size: number; resetKey?: string; children: (rows: T[]) => ReactNode }) {
  const [page, setPage] = useState(0)
  const pages = Math.max(1, Math.ceil(items.length / size))
  useEffect(() => { setPage((p) => Math.min(p, pages - 1)) }, [pages])
  useEffect(() => { setPage(0) }, [resetKey])
  const at = Math.min(page, pages - 1), from = at * size
  return (
    <>
      {children(items.slice(from, from + size))}
      {items.length > size && <Pager from={from} shown={Math.min(from + size, items.length) - from} total={items.length} at={at} pages={pages} go={setPage} />}
    </>
  )
}
