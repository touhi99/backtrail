import type { Item, StepLabel } from './types'
export const STATE_HEX: Record<string, string> = {
  moving: '#60a5fa', built: '#34d399', parked: '#8b8b95', dropped: '#fb7185', open: '#fbbf24', unsorted: '#52525b',
}
export const STATE_NAME: Record<string, string> = { moving: 'In development', built: 'Built', parked: 'Parked', dropped: 'Dropped', open: 'Open idea' }

export const STEP_LOOK: Record<StepLabel, { label: string; hint: string; color: string }> = {
  proven: { label: 'Proven', hint: 'Every check passed, one of them on the running app.', color: '#34d399' },
  confirmed: { label: 'You confirmed', hint: 'You ticked it.', color: '#34d399' },
  quoted: { label: 'On your words', hint: 'An agent closed it on a line you wrote. The line is shown below the step.', color: '#34d399' },
  said: { label: 'Said done', hint: 'An agent or a session says it is finished. Nothing checked it.', color: '#8b8b95' },
  eyes: { label: 'Needs your eyes', hint: 'Built. Only you can see or hear whether it works.', color: '#fbbf24' },
  doing: { label: 'In progress', hint: 'You marked it in progress.', color: '#60a5fa' },
  open: { label: 'To do', hint: 'Not finished.', color: '#f1f0f7' },
  suggested: { label: 'Suggested', hint: 'Taken from a session. Keep it or skip it.', color: '#a9a3ff' },
  closed: { label: 'Closed', hint: 'Replaced or not needed any more.', color: '#8b8b95' },
}

export const stepLook = (i: Item) => STEP_LOOK[i.label ?? 'open']
export const isFinished = (i: Item) => i.label === 'proven' || i.label === 'confirmed' || i.label === 'quoted' || i.label === 'said'
export const standing = (i: Item) => i.label ?? i.state
