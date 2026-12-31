import { useState, type ReactNode } from 'react'
import { PhotoDialog, type Photo } from '@/app/components/photo-dialog'
import { getLocale } from '@/paraglide/runtime.js'

type Props = Photo & {
  /** A numbered list: its numbers look like the ones drawn in the picture. */
  children: ReactNode
}

/**
 * A page of a document with numbers drawn in it, and a list saying what they
 * mark: `<Document src="…" alt="…" title="…">` around the list. Side by side
 * where there is room, or the list below; a click opens the page at a size to read.
 */
export function Document({ children, ...page }: Props) {
  const [open, setOpen] = useState(false)

  return (
    <div className="blog-document">
      <figure>
        <button type="button" className="photo-zoom" onClick={() => setOpen(true)}>
          <img src={page.src} alt={page.alt} />
        </button>
        {page.title && <figcaption>{page.title}</figcaption>}
      </figure>
      <div>{children}</div>
      <div lang={getLocale()} className="blog-document-viewer">
        <PhotoDialog
          zoom={open ? { photos: [page], index: 0 } : null}
          onStep={() => {}}
          onClose={() => setOpen(false)}
        />
      </div>
    </div>
  )
}
