import type { ReadingPage } from '@/lib/types'

const cover = (p: ReadingPage) => `/api/reading/cover?id=${p.id}`

export function Book({ p }: { p: ReadingPage }) {
  return (
    <a href={p.url} target="_blank" rel="noreferrer" className="nx-panel bt-lift flex flex-col overflow-hidden">
      {p.picture && <img src={cover(p)} alt="" className="aspect-[32/17] w-full object-cover" />}
      <span className="flex flex-col gap-1 px-[18px] py-4"><span className="text-[17px] font-semibold">{p.title}</span><span className="text-body text-soft">{p.about}</span></span>
    </a>
  )
}

export function BookLink({ p }: { p: ReadingPage }) {
  return (
    <a href={p.url} target="_blank" rel="noreferrer" title={p.about} className="nx-panel bt-lift flex items-center gap-3 overflow-hidden py-2 pl-2 pr-5">
      {p.picture && <img src={cover(p)} alt="" className="h-[42px] w-[74px] rounded-lg object-cover" />}
      <span className="text-body font-medium">{p.title}</span>
    </a>
  )
}
