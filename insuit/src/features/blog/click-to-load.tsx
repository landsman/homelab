import { useEffect, useRef, useState, type ComponentProps, type ReactNode } from 'react'

type Props = {
  /** The play button's name for a screen reader, and its tooltip. */
  label: string
  hint: string
  /** The frame that takes the button's place; its title names it. */
  frame: ComponentProps<'iframe'> & { src: string; title: string }
  /** The button's shape, where it is not 16:9. */
  className?: string
  /** What shows under the play badge until then. */
  children: ReactNode
}

/**
 * Somebody else's page in a post, as a play button until it is pressed: nothing
 * loads from them, and no cookie is set, before that.
 */
export function ClickToLoad({ label, hint, frame, className = 'blog-video', children }: Props) {
  const [loaded, setLoaded] = useState(false)
  // The button goes when it is pressed; focus goes on to the frame in its
  // place, or it would drop to the top of the page (WCAG 2.4.3).
  const ref = useRef<HTMLIFrameElement>(null)
  useEffect(() => {
    if (loaded) ref.current?.focus()
  }, [loaded])

  if (loaded)
    return (
      <iframe
        ref={ref}
        allowFullScreen
        referrerPolicy="strict-origin-when-cross-origin"
        {...frame}
      />
    )

  return (
    <button
      type="button"
      className={className}
      aria-label={label}
      data-tooltip={hint}
      onClick={() => setLoaded(true)}
    >
      {children}
      <span className="video-badge" aria-hidden="true">
        <span className="icon-play" />
      </span>
    </button>
  )
}
