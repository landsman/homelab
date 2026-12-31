import { useState, useSyncExternalStore, type ComponentProps } from 'react'

type Props = ComponentProps<'img'> & {
  /** A blur of the picture as a data: address (rehypePictureHints, vite/blog.ts). */
  'data-blur'?: string
}

const never = () => () => {}

/**
 * A picture in a post. One of our own waits as a blur of itself and fades in
 * once it is loaded. Not on the page the browser opened first: there the
 * picture shows as it arrives, with no script needed, so it is never hidden
 * again after it started to show.
 */
export function Picture({ 'data-blur': blur, ...props }: Props) {
  const prerendered = useSyncExternalStore(
    never,
    () => false,
    () => true
  )
  const [waiting, setWaiting] = useState(!prerendered)
  if (!blur) return <img {...props} />

  const show = () => setWaiting(false)
  return (
    <span
      className={waiting ? 'blog-picture blog-picture-waiting' : 'blog-picture'}
      style={{ backgroundImage: `url("${blur}")` }}
    >
      <img
        {...props}
        // One the browser already has shows at once.
        ref={img => {
          if (img?.complete) show()
        }}
        onLoad={show}
        onError={show}
      />
    </span>
  )
}
