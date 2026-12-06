import { useState } from 'react'
import { Bug, CircleHelp, ListTodo, Scale, X } from 'lucide-react'
import { post } from '@/lib/api'
import type { Done } from '@/lib/types'
import '@/next.css'
import { useShell } from '@/components/Shell'

const HINT: Record<string, string> = { 'step|todo': 'A todo you own. Claude marks it built when it is, and you confirm.', 'step|bug': 'Something broken. Same flow as a todo.', 'question|': 'Claude answers this in its next session. It does not wait on you.', 'decision|': 'A choice you made, kept as standing.' }

const KINDS = [
  { id: 'step|todo', label: 'Todo', icon: ListTodo },
  { id: 'step|bug', label: 'Bug', icon: Bug },
  { id: 'question|', label: 'Ask Claude', icon: CircleHelp },
  { id: 'decision|', label: 'Decision', icon: Scale },
]

export default function Capture({ thread, onClose, onDone }: { thread?: string; onClose: () => void; onDone: () => void }) {
  const { today } = useShell()
  const threads = (today?.threads ?? []).filter((t) => t.name !== 'Unsorted')
  const [th, setTh] = useState(thread ?? threads.find((t) => t.state === 'moving')?.name ?? threads[0]?.name ?? '')
  const [kind, setKind] = useState('step|todo')
  const [text, setText] = useState('')
  const [body, setBody] = useState('')
  const [err, setErr] = useState('')

  async function submit(e: React.FormEvent) {
    e.preventDefault()
    const [type, tag] = kind.split('|')
    const r = await post<Done>('/api/add', { thread: th, type, tag, text, body })
    if (r.ok) { onDone(); window.dispatchEvent(new Event('tm:changed')); onClose() } else setErr(r.error ?? 'Not added')
  }

  return (
    <div className="fixed inset-0 z-50 grid place-items-start justify-items-center bg-black/55 pt-[12vh] backdrop-blur-[2px]" onMouseDown={onClose}>
      <form onSubmit={submit} onMouseDown={(e) => e.stopPropagation()} className="w-[520px] max-w-[94vw] rounded-2xl border border-line2 bg-panel p-5 shadow-[0_24px_64px_rgba(0,0,0,.6)]">
        <div className="relative mb-4 flex items-center"><div className="text-head font-semibold">New item</div><button type="button" className="btn ghost sm ml-auto" onClick={onClose}><X size={14} /></button></div>
        <label className="relative mb-1 block text-fine text-mut">Thread</label>
        <select className="input relative mb-3" value={th} onChange={(e) => setTh(e.target.value)}>
          {threads.map((t) => <option key={t.name} value={t.name}>{t.name}</option>)}
        </select>
        <div className="seg relative mb-3 !grid w-full grid-cols-4">
          {KINDS.map(({ id, label, icon: Icon }) => (
            <button type="button" key={id} onClick={() => setKind(id)} aria-pressed={kind === id} className="flex items-center justify-center gap-1.5"><Icon size={14} />{label}</button>
          ))}
        </div>
        <input className="input relative mb-2 !h-10" autoFocus maxLength={110} placeholder={kind.endsWith('bug') ? 'What is broken?' : kind === 'question|' ? 'Your question for Claude' : 'One line'} value={text} onChange={(e) => setText(e.target.value)} />
        <textarea className="input relative !h-24 py-2.5" maxLength={320} placeholder="Details (optional)" value={body} onChange={(e) => setBody(e.target.value)} />
        <p className="relative mt-2 text-fine text-mut">{HINT[kind]}</p>
        {err && <div className="mt-2 text-fine text-dropped">{err}</div>}
        <div className="relative mt-4 flex justify-end gap-2"><button type="button" className="btn" onClick={onClose}>Cancel</button><button className="btn primary" disabled={!text.trim()}>Add</button></div>
      </form>
    </div>
  )
}
