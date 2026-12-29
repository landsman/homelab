import { youtubeThumbnail } from '@/app/assets'
import { ClickToLoad } from '@/features/blog/click-to-load'
import { m } from '@/paraglide/messages.js'

type Props = {
  /** The video's id, the `v=` of its watch address. */
  id: string
  /** What the video is; it names the play button and the player. */
  title: string
  /** A picture under the play button, in place of the video's thumbnail. */
  poster?: string
  /** Filmed upright, such as a Short: a 9:16 frame instead of 16:9. */
  portrait?: boolean
}

/**
 * A YouTube video in a post: `<YouTube id="…" title="…" />`. It waits as a play
 * button over the video's thumbnail, which the build fetches and the site
 * serves itself (vite/post-pictures.ts), so nothing loads from YouTube until it is
 * pressed, and
 * youtube-nocookie sets no cookies until playback — the CV's videos do the
 * same (features/cv/project-dialog.tsx).
 */
export function YouTube({ id, title, poster, portrait }: Props) {
  // One shape for the button and the player, so nothing moves on play.
  const className = portrait ? 'blog-video blog-video-portrait' : 'blog-video'
  return (
    <ClickToLoad
      className={className}
      label={m.common_video_play({ title })}
      hint={m.common_video_play_hint()}
      frame={{
        className,
        src: `https://www.youtube-nocookie.com/embed/${id}?autoplay=1`,
        // The player, named by its video; "Play the video" was the button.
        title,
        allow: 'autoplay; encrypted-media; picture-in-picture; fullscreen',
      }}
    >
      <img src={poster ?? youtubeThumbnail(id)} alt="" />
    </ClickToLoad>
  )
}
