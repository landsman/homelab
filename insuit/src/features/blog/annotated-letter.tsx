import { useState, type ReactNode } from 'react'
import { PhotoDialog, type Photo } from '@/app/components/photo-dialog'
import { getLocale } from '@/paraglide/runtime.js'
import styles from '@/styles/components/annotated-letter.css?url'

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
 * letter at a size to read. A post imports it itself, so its code and styles
 * load with that post only.
 */
export function AnnotatedLetter({ children, ...letter }: Props) {
  const [open, setOpen] = useState(false)

  return (
    <div className="annotated-letter">
      {/* React puts it in the page's head, in the prerendered file too. */}
      <link rel="stylesheet" href={styles} precedence="post" />
      <figure>
        <button type="button" className="photo-zoom" onClick={() => setOpen(true)}>
          <img src={letter.src} alt={letter.alt} width={letter.width} height={letter.height} />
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
