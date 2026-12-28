import { useState, type ReactNode } from 'react'
import { createPortal } from 'react-dom'
import { commonsPhoto } from '@/app/assets'
import { PhotoDialog } from '@/app/components/photo-dialog'
import { getLocale } from '@/paraglide/runtime.js'

type Props = {
  /** The number of the photo's page on Wikimedia Commons, "Page ID" there. */
  commons: string
  alt: string
  /** The caption: what, when, and the author with the licence. */
  title: string
  children: ReactNode
}

/**
 * A few words in a post with a photo behind them:
 * `<PhotoHint commons="…" alt="…" title="…">words</PhotoHint>`. A mouse sees it
 * small on hover; a click, a tap or Enter opens it full size. The build fetches
 * the photo (vite/post-pictures.ts).
 */
export function PhotoHint({ commons, alt, title, children }: Props) {
  const [open, setOpen] = useState(false)
  const src = commonsPhoto(commons)

  return (
    <>
      {/* A link rather than a button: its words wrap with the text around. */}
      <a
        className="blog-hint blog-photo-hint"
        href={src}
        aria-haspopup="dialog"
        onClick={event => {
          // With a modifier it is a link like any other: a new tab.
          if (event.metaKey || event.ctrlKey || event.shiftKey) return
          event.preventDefault()
          setOpen(true)
        }}
      >
        {children}
        <img src={src} alt="" loading="lazy" />
      </a>
      {/* In the body: a <dialog> cannot stand inside the text's <p>. */}
      {open &&
        createPortal(
          <div lang={getLocale()}>
            <PhotoDialog
              zoom={{ photos: [{ src, alt, title }], index: 0 }}
              onStep={() => {}}
              onClose={() => setOpen(false)}
            />
          </div>,
          document.body
        )}
    </>
  )
}
