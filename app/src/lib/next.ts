export const STATE_HEX: Record<string, string> = {
  moving: '#60a5fa', built: '#34d399', parked: '#8b8b95', dropped: '#fb7185', open: '#fbbf24', unsorted: '#52525b',
}
export const STATE_NAME: Record<string, string> = { moving: 'In development', built: 'Built', parked: 'Parked', dropped: 'Dropped', open: 'Open idea' }

export const STEP_STATUS: Record<string, { label: string; hint: string; color: string }> = {
  open: { label: 'To do', hint: 'Not started', color: '#8b8b95' },
  doing: { label: 'In progress', hint: 'You marked it in progress with Start. Claude does not set this.', color: '#60a5fa' },
  looks_done: { label: 'Built, check it', hint: 'Claude or a commit says it is built. Confirm if it works, or say not yet.', color: '#34d399' },
  done: { label: 'Done', hint: 'You confirmed it.', color: '#34d399' },
}
