import { useState, type ReactNode } from 'react'
import { PhotoDialog, type Photo } from '@/app/components/photo-dialog'
import { getLocale } from '@/paraglide/runtime.js'

type Props = Photo & {
  /** The picture's own size, which holds its place until it loads. */
  width: number
  height: number
  /** A numbered list, each item `**What** Why it matters.` */
  children: ReactNode
}

/**
 * A letter with numbered marks drawn in it and a list saying what is wrong at
 * each: side by side where there is room, or the list below. A click opens the
 * letter at a size to read. A post imports it itself, so its code
 * loads with that post only. Its styles are in blog.css: with a stylesheet of
 * its own, React held the whole post back until that arrived, and a click in
 * the list showed a title over an empty page.
 */
export function AnnotatedLetter({ children, ...letter }: Props) {
  const [open, setOpen] = useState(false)

  return (
    <div className="annotated-letter">
      <figure>
        <button type="button" className="photo-zoom" onClick={() => setOpen(true)}>
          <img
            src={letter.src}
            alt={letter.alt}
            width={letter.width}
            height={letter.height}
            loading="lazy"
          />
        </button>
        {letter.title && <figcaption>{letter.title}</figcaption>}
      </figure>
      <div>{children}</div>
      <div lang={getLocale()} className="annotated-letter-viewer">
        <PhotoDialog
          zoom={open ? { photos: [letter], index: 0 } : null}
          onStep={() => {}}
          onClose={() => setOpen(false)}
        />
      </div>
    </div>
  )
}
