import { ClickToLoad } from '@/features/blog/click-to-load'
import { m } from '@/paraglide/messages.js'

type Props = {
  /** The post's id, the part after `/p/` or `/reel/` in its address. */
  id: string
  /** What the post is and whose; shown until it is opened, and names it after. */
  title: string
  /** Its picture, 32×18 px as a data: address, shown blurred under the button. */
  blur?: string
}

/**
 * An Instagram post in a post: `<Instagram id="…" title="…" />`. It waits as its
 * title under a play button. Its picture is a hint of one, a few pixels blurred:
 * Instagram gives the real one only to a signed-in visitor or for a while, too
 * shaky for the build to depend on.
 */
export function Instagram({ id, title, blur }: Props) {
  return (
    <ClickToLoad
      label={m.blog_instagram_show({ title })}
      hint={m.blog_instagram_show_hint()}
      frame={{
        className: 'blog-instagram',
        src: `https://www.instagram.com/p/${id}/embed/`,
        title,
        allow: 'encrypted-media; picture-in-picture; fullscreen',
      }}
    >
      {blur && <img className="blog-video-blur" src={blur} alt="" />}
      <span className="blog-video-title">{title}</span>
    </ClickToLoad>
  )
}
