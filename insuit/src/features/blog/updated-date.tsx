import { useSyncExternalStore } from 'react'
import { formatDate } from '@/features/blog/posts'
import { m } from '@/paraglide/messages.js'
import { getLocale } from '@/paraglide/runtime.js'

/**
 * The day a post was updated, as short as it can be said: "updated today", the
 * day without its year in the same year, and the whole date after that. The
 * whole date is on hover, on keyboard focus and for a screen reader.
 *
 * The HTML file holds the whole date: it is built once and read on any day, so
 * only the reader's browser knows what today is.
 */
export function UpdatedDate({ day }: { day: string }) {
  const today = useSyncExternalStore(neverChanges, localDay, () => null)
  const full = formatDate(day)
  const length = today === null ? 'full' : dateLength(day, today)
  if (length === 'full') return <time dateTime={day}>{m.blog_updated({ date: full })}</time>
  return (
    <time dateTime={day} className="blog-updated" data-tooltip={full} tabIndex={0}>
      {length === 'today' ? m.blog_updated_today() : m.blog_updated({ date: dayAndMonth(day) })}
      <span className="visually-hidden"> ({full})</span>
    </time>
  )
}

/** How much of a day has to be said on another, both YYYY-MM-DD. */
export function dateLength(day: string, today: string): 'today' | 'year' | 'full' {
  if (day === today) return 'today'
  return day.slice(0, 4) === today.slice(0, 4) ? 'year' : 'full'
}

// Czech writes the month as a number, "29. 12."; in English 12/29 and 29/12
// are both read, so the month is a word there.
const dayAndMonth = (day: string) =>
  new Intl.DateTimeFormat(getLocale(), {
    day: 'numeric',
    month: getLocale() === 'cs' ? 'numeric' : 'long',
    timeZone: 'UTC',
  }).format(new Date(day))

/** Today by the reader's own clock, YYYY-MM-DD: Swedish writes a date so. */
const localDay = () => new Date().toLocaleDateString('sv')
const neverChanges = () => () => {}
