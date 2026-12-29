import type { ReactNode } from 'react'
import { formatDate } from '@/features/blog/posts'
import { m } from '@/paraglide/messages.js'
import { getLocale } from '@/paraglide/runtime.js'

/**
 * What happened after the post was written, in a frame of its own, so it does
 * not read as a part of the original: `<Postscript day="2026-12-29">…</Postscript>`,
 * its text on lines of its own between blank ones. The post's `updated` in the
 * front matter is set by hand beside it.
 */
export function Postscript({ day, children }: { day: string; children: ReactNode }) {
  const label = m.blog_postscript()
  return (
    <section className="blog-postscript" aria-label={label}>
      <p className="blog-postscript-label" lang={getLocale()}>
        <strong>{label}</strong> <time dateTime={day}>{formatDate(day)}</time>
      </p>
      {children}
    </section>
  )
}
