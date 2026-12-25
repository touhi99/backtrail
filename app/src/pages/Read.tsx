import { useApi } from '@/lib/api'
import { Book } from '@/components/Books'
import type { ReadingPage } from '@/lib/types'
import '@/next.css'

const WORDS = ['No', 'One', 'Two', 'Three', 'Four', 'Five', 'Six', 'Seven', 'Eight', 'Nine']

export default function Read() {
  const { data } = useApi<ReadingPage[]>('/api/reading')
  if (!data) return null
  return (
    <div className="nx-page">
      <div className="mx-auto flex max-w-[1080px] flex-col gap-6">
        <header className="nx-in">
          <h1 className="font-[family-name:var(--font-display)] text-[42px] font-bold leading-[1.1] tracking-[-.03em] max-sm:text-[28px]">{WORDS[data.length] ?? data.length} page{data.length === 1 ? '' : 's'} worth reading</h1>
          <p className="mt-2 max-w-[720px] text-[15.5px] text-soft">Only pages that are kept up to date. When a project changes, its page is checked again. Older drafts are in Memory.</p>
        </header>
        <div className="nx-in grid grid-cols-3 gap-5 max-lg:grid-cols-2 max-sm:grid-cols-1">{data.map((p) => <Book key={p.id} p={p} />)}</div>
      </div>
    </div>
  )
}
